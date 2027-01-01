#include <metal_stdlib>
using namespace metal;

// 41-wavelength (380..780 nm, 10 nm step) physical silver-halide film & print paper pipeline
// v1.2.0: True 16-bit linear float ProRAW input, physical film-gauge halation/grain scaling,
//         and CAM16-inspired perceptual gamut compression.
// Powered by open-source CC BY-SA 4.0 / GPL-3.0 spektrafilm spectral data.

constant int WL_COUNT = 41;
constant int CURVE_LEN = 128;
constant float LOG2_10 = 3.32192809f; // pow(10, x) == exp2(x * LOG2_10)

struct FilmUniforms {
    // 1. Pass 1: input & camera exposure (16 bytes)
    float exposureGain;
    float wbGainR;
    float wbGainG;
    float wbGainB;

    // 2-4. 3x3 linear sRGB -> film channel spectral exposure matrix (48 bytes)
    // Note: expMatRow0.w packs highlightChroma (0..1); expMatRow1.w packs renderMode (0/1/2).
    float4 expMatRow0;
    float4 expMatRow1;
    float4 expMatRow2;

    // 5. Film curve & model parameters (16 bytes)
    float filmLogEMin;
    float filmLogEMax;
    float slideExpOffset;
    int isSlide;

    // 6. Optical & input flags (16 bytes)
    int isBW;
    int isLinearInput;
    float halationStrength;
    float grainStrength;

    // 7. Paper & printing parameters (16 bytes)
    float paperLogEMin;
    float paperLogEMax;
    float printExpOffset;
    float paperContrast;

    // 8. Couplers, grain, halation threshold (16 bytes)
    float dirStrength;
    float grainScale;
    float grainSeed;
    float halationThreshold;

    // 9. White-point adaptation vectors: D65_white / substrate_white_XYZ (16 bytes)
    float4 whiteAdapt;

    // 10-12. 3x3 XYZ -> linear sRGB matrix (48 bytes)
    float4 xyzToSRGBRow0;
    float4 xyzToSRGBRow1;
    float4 xyzToSRGBRow2;

    // 13. Normalized [0..1] crop rectangle (16 bytes)
    float4 cropRect;

    // 14. Physical film gauge, perceptual gamut compression & darkroom latitude (16 bytes) -> Total 14 * 16 = 224 bytes
    float halationRadiusScale;
    float gamutCompress;
    float styleMix;
    float latitudeStrength;
};

struct FilmTile {
    uint4 output;   // Core written to the assembled output
    uint4 exposure; // Core plus exposure texels needed to extract the halo
    uint4 halation; // Core plus the low-resolution blur and interpolation support
    uint4 fullSize; // Output width/height followed by full-frame halation width/height
};

static inline float2 clampScratchPixel(float2 pixel, uint2 size) {
    return clamp(pixel, float2(0.5f), float2(size) - 0.5f);
}

static inline float srgbToLinear(float c) {
    return (c <= 0.04045f) ? (c / 12.92f) : pow((c + 0.055f) / 1.055f, 2.4f);
}

static inline float linearToSrgb(float c) {
    c = clamp(c, 0.0f, 1.0f);
    return (c <= 0.0031308f) ? (12.92f * c) : (1.055f * pow(c, 1.0f / 2.4f) - 0.055f);
}

/// Smooth perceptual achromatic-distance gamut compression (inspired by CAM16-UCS / ACES RRT).
/// Prevents ugly hard-clipping and hue-twists on high-saturation neon signs, stage lights, and sunset clouds
/// while leaving in-gamut midtones and skin tones completely untouched.
static inline float3 compressPerceptualGamut(float3 rgb, float strength) {
    if (strength <= 0.001f) {
        return max(rgb, float3(0.0f));
    }

    // Smooth highlight shoulder above 0.96 for high-latitude ProRAW highlights
    float peak = max(rgb.r, max(rgb.g, rgb.b));
    if (peak > 0.96f) {
        float shoulder = 0.96f + 0.04f * tanh((peak - 0.96f) / 0.14f);
        rgb *= (shoulder / max(peak, 1e-5f));
    }

    float ach = max(rgb.r, max(rgb.g, rgb.b));
    if (ach <= 1e-5f) {
        return float3(0.0f);
    }

    // Distance of each channel from achromatic upper envelope; >1.0 means negative/out-of-gamut
    float3 dist = (ach - rgb) / ach;

    // Channel-aware perceptual thresholds (cyan/red/blue edges roll off smoothly)
    float3 th = mix(float3(0.95f), float3(0.80f, 0.84f, 0.78f), clamp(strength, 0.0f, 1.0f));
    float3 lim = float3(1.0f);
    float3 span = max(lim - th, float3(0.02f));

    // Hyperbolic smooth compression mapping [th, +inf) -> [th, 1.0) continuously with C1 derivative
    float3 excess = max(dist - th, float3(0.0f));
    float3 compressed = th + span * (excess / (span + excess * (0.65f + 0.60f * strength)));
    float3 finalDist = select(dist, compressed, dist > th);

    // Subtle CAM16 opponent hue preservation blend
    float3 outRGB = ach * (1.0f - finalDist);
    return max(outRGB, float3(0.0f));
}

static inline float3 sampleCurve128(device const float* curves, float logEMin, float logEMax, float3 logE) {
    float span = max(logEMax - logEMin, 0.001f);
    float3 t = clamp((logE - logEMin) / span, 0.0f, 1.0f) * float(CURVE_LEN - 1);
    int3 i0 = clamp(int3(floor(t)), int3(0), int3(CURVE_LEN - 2));
    float3 frac = t - float3(i0);

    float r = mix(curves[i0.x * 3 + 0], curves[(i0.x + 1) * 3 + 0], frac.x);
    float g = mix(curves[i0.y * 3 + 1], curves[(i0.y + 1) * 3 + 1], frac.y);
    float b = mix(curves[i0.z * 3 + 2], curves[(i0.z + 1) * 3 + 2], frac.z);
    return float3(r, g, b);
}

static inline float hash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

/// Generates approximate zero-mean unit-variance Gaussian noise using sum of 3 hashes (fast & artifact-free).
static inline float gaussianNoise(float2 coord, float seed) {
    float n1 = hash21(coord + float2(seed * 17.3f, seed * 31.7f));
    float n2 = hash21(coord * 1.37f + float2(seed * 53.1f + 11.4f, seed * 19.9f + 7.2f));
    float n3 = hash21(coord * 0.73f + float2(seed * 29.3f + 41.8f, seed * 67.1f + 23.5f));
    return ((n1 + n2 + n3) - 1.5f) * 1.15f;
}

static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
}

static inline float2 transformUV(float2 uv, float aspect, constant float* p) {
    float angle = p[14] * 0.0174532925f;
    float c = cos(angle);
    float s = sin(angle);
    float2 rowX = float2(c, -s / aspect);
    float2 rowY = float2(s * aspect, c);
    float2 perspective = float2(p[19], p[18]) * 0.55f;
    float2 center = uv - 0.5f;
    float2 shift = float2(p[16], p[17]) * 0.30f;
    // Bound the inverse projection at the four output corners. The positive
    // denominator makes their extrema bound the entire output rectangle.
    float2 extent = float2(0.0f);
    for (int y = -1; y <= 1; y += 2) {
        for (int x = -1; x <= 1; x += 2) {
            float2 corner = float2(float(x), float(y)) * 0.5f;
            float w = 1.0f + dot(corner, perspective);
            extent = max(extent, abs(float2(dot(corner, rowX), dot(corner, rowY)) / w));
        }
    }
    float2 scale = extent / (0.5f - abs(shift));
    float fit = max(1.0f, max(scale.x, scale.y));
    float w = 1.0f + dot(center, perspective);
    return 0.5f + shift + float2(dot(center, rowX), dot(center, rowY)) / (w * fit * p[15]);
}

static inline float3 decodeInput(float3 rgb, int isLinear) {
    return isLinear != 0 ? max(rgb, float3(0.0f))
        : float3(srgbToLinear(rgb.r), srgbToLinear(rgb.g), srgbToLinear(rgb.b));
}

static inline float3 neighborhood(
    texture2d<float, access::sample> tex, sampler s, float2 uv, float2 step,
    float3 center, int isLinear, float edgeProtection
) {
    float3 total = center;
    float weightSum = 1.0f;
    float centerY = luminance(center);
    for (int i = 0; i < 4; i++) {
        float2 direction = i < 2 ? float2(step.x, 0.0f) : float2(0.0f, step.y);
        float3 sampleRGB = decodeInput(tex.sample(s, uv + direction * (i % 2 == 0 ? 1.0f : -1.0f)).rgb, isLinear);
        float delta = (luminance(sampleRGB) - centerY) / (0.06f + centerY);
        float weight = 1.0f / (1.0f + edgeProtection * delta * delta);
        total += sampleRGB * weight;
        weightSum += weight;
    }
    return total / weightSum;
}

static inline float3 applyDetail(
    texture2d<float, access::sample> tex, sampler s, float2 uv, float3 rgb, int isLinear,
    constant float* p
) {
    float2 pixel = 1.0f / float2(tex.get_width(), tex.get_height());
    float3 result = rgb;
    if (p[11] != 0.0f || p[12] != 0.0f || p[13] != 0.0f) {
        float3 fine = neighborhood(tex, s, uv, pixel, rgb, isLinear, 5.0f);
        float3 residual = rgb - fine;
        float fineLuma = luminance(residual);
        float detail = smoothstep(0.008f, 0.14f, abs(fineLuma) / (0.06f + luminance(rgb)));
        result += fineLuma * (1.25f * p[11] * detail - p[12] * (0.85f - 0.50f * detail));
        result -= (residual - fineLuma) * (0.85f * p[13]);
    }
    if (p[7] != 0.0f || p[8] != 0.0f) {
        float3 medium = neighborhood(tex, s, uv, 3.0f * pixel, rgb, isLinear, 2.0f);
        result += luminance(rgb - medium) * (0.90f * p[8]);
        if (p[7] != 0.0f) {
            float2 radius = max(10.0f * pixel, float2(0.005f));
            float3 broad = neighborhood(tex, s, uv, radius, rgb, isLinear, 0.75f);
            float midtone = 1.0f - abs(2.0f * sqrt(saturate(luminance(rgb))) - 1.0f);
            result += luminance(medium - broad) * p[7] * (0.35f + midtone);
        }
    }
    return max(result, float3(0.0f));
}

#include "NightModel.h"

static inline float3 sourcePixel(texture2d<float, access::sample> inTex, sampler s,
    uint2 gid, float2 outputSize, constant FilmUniforms& u, constant float* p, thread float2& srcUV, float night = 0.0f) {
    float2 uv = (float2(gid) + 0.5f) / outputSize;
    if (p[14] != 0.0f || p[15] > 1.0f || p[16] != 0.0f || p[17] != 0.0f || p[18] != 0.0f || p[19] != 0.0f) {
        uv = transformUV(uv, outputSize.x / outputSize.y, p);
    }
    srcUV = u.cropRect.xy + uv * u.cropRect.zw;

    float3 lin = decodeInput(inTex.sample(s, srcUV).rgb, u.isLinearInput);
    if (night > 0.0f) lin = nightPixel(inTex, s, srcUV, lin, u.isLinearInput, night);
    // Source samples use the same inverse projection as the target, before film and grain.
    float2 gateUV = (float2(gid) + 0.5f) / outputSize;
    for (int i = 0; i < min(int(p[148]), 24); ++i) {
        constant float* spot = p + 149 + i * 7;
        float2 delta = gateUV - float2(spot[0],spot[1]);
        float radius = max(0.001f,spot[4]);
        float dist = length(delta * outputSize) / min(outputSize.x, outputSize.y);
        if (dist >= radius) continue;
        float2 sampleUV = delta + float2(spot[2],spot[3]);
        sampleUV = transformUV(sampleUV, outputSize.x / outputSize.y, p);
        float2 coord = u.cropRect.xy + saturate(sampleUV) * u.cropRect.zw;
        float3 patch = decodeInput(inTex.sample(s,coord).rgb, u.isLinearInput);
        if (night > 0.0f) patch = nightPixel(inTex, s, coord, patch, u.isLinearInput, night);
        lin = mix(lin, patch, spot[6]*(1.0f-smoothstep(radius*(1.0f-max(spot[5],0.001f)),radius,dist)));
    }
    return lin;
}

static inline float3 blendStyle(float3 graded, texture2d<float, access::sample> source,
    uint2 gid, float2 outputSize, constant FilmUniforms& u, constant float* p) {
    if (u.styleMix >= 1.0f) return graded;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 srcUV;
    float3 raw = sourcePixel(source, s, gid, outputSize, u, p, srcUV);
    float3 original = float3(linearToSrgb(raw.r),linearToSrgb(raw.g),linearToSrgb(raw.b));
    return mix(original,saturate(graded),u.styleMix);
}

// =================================================================================================
// PASS 0: Optical Darkroom Latitude (low-res log2-luminance base for edge-guarded Dodge & Burn)
// =================================================================================================
constant float LAT_W[9] = {
    0.13298f, 0.12579f, 0.10648f, 0.08066f, 0.05467f, 0.03316f, 0.01799f, 0.00874f, 0.00380f
};
constant float LAT_W_INV = 1.0f / 0.99556f;

kernel void agxLatitudeExtract(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outLat [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    constant float* p [[buffer(1)]],
    constant uint2& fullSize [[buffer(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint2 latSize = uint2(outLat.get_width(), outLat.get_height());
    if (any(gid >= latSize)) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(latSize);
    uint2 fullGid = min(uint2(floor(uv * float2(fullSize))), fullSize - uint2(1));
    float2 srcUV;
    float3 lin = sourcePixel(inTex, s, fullGid, float2(fullSize), u, p, srcUV, p[317]);
    lin *= float3(u.wbGainR, u.wbGainG, u.wbGainB) * u.exposureGain;
    float yLin = max(luminance(lin), 1e-4f);
    outLat.write(float4(log2(yLin), 0.0f, 0.0f, 1.0f), gid);
}

static inline float blurLat1D(texture2d<float, access::sample> src, uint2 gid, float2 dirStep) {
    constexpr sampler s(coord::pixel, address::clamp_to_edge, filter::linear);
    uint2 sz = uint2(src.get_width(), src.get_height());
    float2 pos = float2(gid) + 0.5f;
    float sum = src.sample(s, pos).r * LAT_W[0];
    for (int i = 1; i <= 8; i++) {
        float2 off = float(i) * dirStep;
        sum += (src.sample(s, clampScratchPixel(pos + off, sz)).r +
                src.sample(s, clampScratchPixel(pos - off, sz)).r) * LAT_W[i];
    }
    return sum * LAT_W_INV;
}

kernel void agxLatitudeBlurH(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant float& step [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= dstTex.get_width() || gid.y >= dstTex.get_height()) return;
    dstTex.write(float4(blurLat1D(srcTex, gid, float2(step, 0.0f)), 0.0f, 0.0f, 1.0f), gid);
}

kernel void agxLatitudeBlurV(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant float& step [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= dstTex.get_width() || gid.y >= dstTex.get_height()) return;
    dstTex.write(float4(blurLat1D(srcTex, gid, float2(0.0f, step)), 0.0f, 0.0f, 1.0f), gid);
}

// =================================================================================================
// PASS 1: Linearize scene (or ingest native 16-bit linear float ProRAW!), apply WB + Exposure EV,
//         optional Optical Darkroom Latitude (Dodge & Burn), and project onto Film Spectral Sensitivity.
// =================================================================================================
kernel void agxExpose(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outExposure [[texture(1)]],
    texture2d<float, access::sample> latitudeTex [[texture(2)]],
    constant FilmUniforms& u [[buffer(0)]],
    constant float* p [[buffer(1)]],
    constant FilmTile& tile [[buffer(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (any(gid >= tile.exposure.zw)) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 outputSize = float2(tile.fullSize.xy);
    float2 srcUV;
    float3 lin = sourcePixel(inTex, s, gid + tile.exposure.xy, outputSize, u, p, srcUV, p[317]);
    if (p[7] != 0.0f || p[8] != 0.0f || p[11] != 0.0f || p[12] != 0.0f || p[13] != 0.0f) {
        lin = applyDetail(inTex, s, srcUV, lin, u.isLinearInput, p);
    }

    // White balance & Exposure EV
    lin *= float3(u.wbGainR, u.wbGainG, u.wbGainB) * u.exposureGain;

    if (p[147] != 0.0f) {
        outExposure.write(float4(lin,1.0f),gid);
        return;
    }

    // Edge-guarded log-domain Dodge & Burn: lifts shadows/underexposed midtones while gently
    // burning bright skies into the film's richest chromatic straight-line region with zero halos.
    if (u.latitudeStrength > 0.001f) {
        float yLin = max(luminance(lin), 1e-4f);
        float logY = log2(yLin);
        float2 fullUV = (float2(gid + tile.exposure.xy) + 0.5f) / outputSize;
        float logBase = latitudeTex.sample(s, fullUV).r;
        float logEff = 0.72f * logBase + 0.28f * logY;
        float diff = logEff - (-1.52f);
        float blackGuard = smoothstep(-6.8f, -3.4f, logY);
        float skyGuard = 1.0f - smoothstep(-1.45f, -0.55f, logY);
        float shadowGuard = smoothstep(-2.60f, -1.20f, logY);
        float dodge = (diff < 0.0f) ? min((-0.56f * diff) * blackGuard * skyGuard, 0.95f) : 0.0f;
        float burn = (diff > 0.0f) ? max((-1.18f * diff) * shadowGuard, -0.90f) : 0.0f;
        lin *= exp2(u.latitudeStrength * (dodge + burn));
    }
    // Project linear scene radiance (supports >1.0 HDR ProRAW stops!) onto film spectral sensitivity
    float3 filmE = float3(
        dot(u.expMatRow0.xyz, lin),
        dot(u.expMatRow1.xyz, lin),
        dot(u.expMatRow2.xyz, lin)
    );
    filmE = max(filmE, float3(1e-5f));
    outExposure.write(float4(filmE, 1.0f), gid);
}

// =================================================================================================
// PASS 2A: Downsample bright highlight excess for physical halation scatter
// =================================================================================================
kernel void agxHalationExtract(
    texture2d<float, access::sample> exposureTex [[texture(0)]],
    texture2d<float, access::write> halationOut [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    constant FilmTile& tile [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (any(gid >= tile.halation.zw)) return;

    constexpr sampler s(coord::pixel, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid + tile.halation.xy) + 0.5f) / float2(tile.fullSize.zw);
    float2 pixel = uv * float2(tile.fullSize.xy) - float2(tile.exposure.xy);
    float3 e = exposureTex.sample(s, clampScratchPixel(pixel, tile.exposure.zw)).rgb;
    float3 excess = max(e - float3(u.halationThreshold), float3(0.0f));
    // Soft-clamp extreme HDR ProRAW speculars so halation blooms warmly rather than exploding
    excess = excess / (1.0f + excess * 0.22f);
    halationOut.write(float4(excess, 1.0f), gid);
}

// =================================================================================================
// PASS 2B & 2C: Separable 17-tap physical Gaussian scatter scaled by Film Gauge (18mm/35mm/120/4x5)
// =================================================================================================
constant float HAL_W[9] = {
    0.13298f, 0.12579f, 0.10648f, 0.08066f, 0.05467f, 0.03316f, 0.01799f, 0.00874f, 0.00380f
};

static inline float3 blurHalation(texture2d<float, access::sample> source, uint2 gid,
                                 uint4 region, float2 step) {
    constexpr sampler s(coord::pixel, address::clamp_to_edge, filter::linear);
    float2 pixel = float2(gid + region.xy) + 0.5f;
    float2 origin = float2(region.xy);
    float3 sum = source.sample(s, pixel - origin).rgb * HAL_W[0];
    for (int i = 1; i <= 8; i++) {
        float2 off = float(i) * step;
        sum += (source.sample(s, clampScratchPixel((pixel + off) - origin, region.zw)).rgb +
                source.sample(s, clampScratchPixel((pixel - off) - origin, region.zw)).rgb) * HAL_W[i];
    }
    return sum;
}

kernel void agxHalationBlurH(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    constant FilmTile& tile [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (any(gid >= tile.halation.zw)) return;
    float step = 1.75f * max(0.30f, u.halationRadiusScale);
    dstTex.write(float4(blurHalation(srcTex, gid, tile.halation, float2(step, 0.0f)), 1.0f), gid);
}

kernel void agxHalationBlurV(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    constant FilmTile& tile [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (any(gid >= tile.halation.zw)) return;
    float step = 1.75f * max(0.30f, u.halationRadiusScale);
    dstTex.write(float4(blurHalation(srcTex, gid, tile.halation, float2(0.0f, step)), 1.0f), gid);
}

static inline float adjustedCurve(float x, constant float* points) {
    float index = saturate(x) * 4.0f;
    int i = min(int(index), 3);
    // Interpolate offsets from the identity so untouched curves are exact.
    return x + mix(points[i] - float(i) * 0.25f,
                   points[i + 1] - float(i + 1) * 0.25f, index - float(i));
}

static inline float3 hueRGB(float hue) {
    return saturate(abs(fract(hue + float3(0.0f, 2.0f / 3.0f, 1.0f / 3.0f)) * 6.0f - 3.0f) - 1.0f);
}

constant float hueCenters[8] = { 0.0f, 0.08333f, 0.16667f, 0.33333f, 0.5f, 0.66667f, 0.76667f, 0.86667f };

static inline float3 applyMixer(float3 rgb, constant float* mixer) {
    float hi = max(rgb.r, max(rgb.g, rgb.b));
    float lo = min(rgb.r, min(rgb.g, rgb.b));
    float chroma = hi - lo;
    if (chroma <= 1e-5f) return rgb;

    float hue = hi == rgb.r ? (rgb.g - rgb.b) / chroma
        : (hi == rgb.g ? 2.0f + (rgb.b - rgb.r) / chroma : 4.0f + (rgb.r - rgb.g) / chroma);
    hue = fract(hue / 6.0f);
    int band = 0;
    for (int i = 1; i < 8; i++) {
        if (hue >= hueCenters[i]) band = i;
    }
    int next = (band + 1) % 8;
    float end = next == 0 ? 1.0f : hueCenters[next];
    float blend = smoothstep(hueCenters[band], end, hue);
    float3 a = float3(mixer[band * 3], mixer[band * 3 + 1], mixer[band * 3 + 2]);
    float3 b = float3(mixer[next * 3], mixer[next * 3 + 1], mixer[next * 3 + 2]);
    float3 adjustment = mix(a, b, blend) * smoothstep(0.0f, 0.12f, chroma);
    if (all(adjustment == float3(0.0f))) return rgb;

    float lightness = 0.5f * (hi + lo);
    float saturation = chroma / max(1e-5f, 1.0f - abs(2.0f * lightness - 1.0f));
    hue += adjustment.x / 12.0f;
    saturation = saturate(saturation * (1.0f + adjustment.y));
    lightness = saturate(lightness + adjustment.z * 0.65f * min(lightness, 1.0f - lightness));
    return lightness + (hueRGB(hue) - 0.5f) * saturation * (1.0f - abs(2.0f * lightness - 1.0f));
}

static inline float2 maskDeltas( float2 uv, constant float* mask) {
    if (mask[5] == 0.0f && mask[6] == 0.0f) return float2(0.0f);
    float2 offset = uv - float2(mask[0], mask[1]);
    float radius = max(mask[2], 0.01f);
    float feather = max(radius * mask[3], 0.001f);
    float weight;
    if (mask[7] == 1.0f) {
        weight = 1.0f - smoothstep(radius - feather, radius, length(offset));
    } else if (mask[7] == 2.0f) {
        float angle = mask[4] * 0.0174532925f;
        float distance = dot(offset, float2(cos(angle), sin(angle)));
        weight = 1.0f - smoothstep(-0.5f * feather, 0.5f * feather, distance);
    } else {
        return float2(0.0f);
    }
    if (mask[8] != 0.0f) weight = 1.0f - weight;
    return float2(mask[5],mask[6])*weight;
}

static inline float3 applyPostGrade(float3 rgb, float2 uv, constant float* p) {
    float y = luminance(rgb);
    float shadows = 1.0f - smoothstep(0.04f, 0.55f, y);
    float highlights = smoothstep(0.45f, 0.96f, y);
    float blacks = 1.0f - smoothstep(0.0f, 0.31f, y);
    float whites = smoothstep(0.69f, 1.0f, y);
    float tone = p[0] * (y - 0.5f) * 2.0f * y * (1.0f - y)
        + p[1] * highlights * 0.23f + p[2] * shadows * 0.23f
        + p[3] * whites * 0.24f + p[4] * blacks * 0.24f
        + p[9] * (y - 0.75f) * (0.28f + 0.40f * shadows);
    rgb += tone;

    float chroma = max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
    rgb += (rgb - luminance(rgb)) * (p[6] + p[5] * 0.85f * (1.0f - saturate(chroma)));
    rgb = applyMixer(saturate(rgb), p + 50);

    rgb = float3(adjustedCurve(rgb.r, p + 30), adjustedCurve(rgb.g, p + 30), adjustedCurve(rgb.b, p + 30));
    rgb = float3(adjustedCurve(rgb.r, p + 35), adjustedCurve(rgb.g, p + 40), adjustedCurve(rgb.b, p + 45));

    y = saturate(luminance(rgb));
    float shadowWeight = 1.0f - smoothstep(0.06f, 0.55f, y);
    float highlightWeight = smoothstep(0.45f, 0.94f, y);
    float3 weights = float3(shadowWeight, 1.0f - shadowWeight - highlightWeight, highlightWeight);
    for (int i = 0; i < 3; i++) {
        constant float* wheel = p + 74 + 3 * i;
        if (wheel[1] != 0.0f || wheel[2] != 0.0f) {
            float3 tint = hueRGB(wheel[0]);
            rgb += weights[i] * ((tint - luminance(tint)) * wheel[1] * 0.40f + wheel[2] * 0.25f);
        }
    }

    float edge = smoothstep(0.25f, 0.71f, length(uv - 0.5f));
    rgb *= 1.0f - 0.60f * p[10] * edge;
    float2 localGrade = maskDeltas(uv, p + 20);
    int maskCount = clamp(int(p[83]), 0, 7);
    for (int i = 0; i < maskCount; i++) {
        localGrade += maskDeltas(uv, p + 84 + 9 * i);
    }
    if (localGrade.x != 0.0f) {
        float3 exposed = decodeInput(saturate(rgb),0)*exp2(clamp(localGrade.x,-12.0f,12.0f));
        rgb = float3(linearToSrgb(exposed.r),linearToSrgb(exposed.g),linearToSrgb(exposed.b));
    }
    rgb += (rgb-luminance(rgb))*clamp(localGrade.y,-1.0f,2.0f);
    return saturate(rgb);
}

// =================================================================================================
// PASS 3: Full 41-Wavelength Physical Development, DIR Couplers, Silver-Halide Grain,
//         Enlarger Spectral Printing (Negatives) OR D50 Lightbox Viewing (Slides)
// =================================================================================================
kernel void agxDevelopAndPrint(
    texture2d<float, access::read> exposureTex [[texture(0)]],
    texture2d<float, access::sample> halationTex [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
    texture2d<float, access::sample> source [[texture(3)]],
    constant FilmUniforms& u [[buffer(0)]],
    device const float* filmCurves [[buffer(1)]],          // 128 * 3
    device const float* filmChannelD [[buffer(2)]],        // 41 * 3
    device const float* filmBaseD [[buffer(3)]],           // 41
    device const float* enlargerFiltered [[buffer(4)]],    // 41 (enlargerSPD * 10^(-dichroicCMY))
    device const float* paperSens [[buffer(5)]],           // 41 * 3
    device const float* paperCurves [[buffer(6)]],         // 128 * 3
    device const float* paperChannelD [[buffer(7)]],       // 41 * 3
    device const float* paperBaseD [[buffer(8)]],          // 41
    device const float* viewXYZ [[buffer(9)]],             // 3 * 41 row-major
    constant float* p [[buffer(10)]],
    constant FilmTile& tile [[buffer(11)]],
    uint2 localID [[thread_position_in_grid]]
) {
    if (any(localID >= tile.output.zw)) return;
    uint2 gid = localID + tile.output.xy;
    uint W = tile.fullSize.x;
    uint H = tile.fullSize.y;

    if (u.styleMix <= 0.0f) {
        outTex.write(float4(blendStyle(float3(0.0f), source, gid, float2(W,H), u, p),1.0f),gid);
        return;
    }
    float3 filmE = exposureTex.read(gid - tile.exposure.xy).rgb;

    if (p[147] != 0.0f) {
        float3 base = float3(linearToSrgb(filmE.r),linearToSrgb(filmE.g),linearToSrgb(filmE.b));
        float2 pos = (float2(gid) + 0.5f) / float2(W,H);
        outTex.write(float4(blendStyle(applyPostGrade(base,pos,p),source,gid,float2(W,H),u,p),1.0f),gid);
        return;
    }
    // 1. Physical optical halation reflected from film base BEFORE H&D curve
    if (u.halationStrength > 0.001f) {
        constexpr sampler s(coord::pixel, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid) + 0.5f) / float2(W, H);
        float2 halPixel = uv * float2(tile.fullSize.zw) - float2(tile.halation.xy);
        float3 hal = halationTex.sample(s, clampScratchPixel(halPixel, tile.halation.zw)).rgb;
        float halLum = dot(hal, float3(0.55f, 0.35f, 0.10f));
        float3 scatter = (u.isBW != 0)
            ? float3(halLum) * 0.45f
            : float3(halLum * 1.15f + hal.r * 0.55f, halLum * 0.20f, halLum * 0.03f);
        filmE += scatter * u.halationStrength;
    }

    // 2. Log10 exposure relative to 18% neutral card + H&D characteristic curve
    float3 logE = log10(max(filmE, float3(1e-5f)) / 0.18f);
    if (u.isSlide != 0) {
        logE += u.slideExpOffset;
    }

    float3 dFilm = sampleCurve128(filmCurves, u.filmLogEMin, u.filmLogEMax, logE);

    // 3. DIR (Developer Inhibitor Releasing) chemical couplers: inter-layer inhibition
    if (u.isBW == 0 && u.dirStrength > 0.001f) {
        float k = 0.09f * u.dirStrength;
        float3 dNorm = dFilm - float3(0.85f);
        float3 dirShift = float3(
            -k * (0.55f * dNorm.y + 0.45f * dNorm.z),
            -k * (0.50f * dNorm.x + 0.50f * dNorm.z),
            -k * (0.45f * dNorm.x + 0.55f * dNorm.y)
        );
        dFilm = sampleCurve128(filmCurves, u.filmLogEMin, u.filmLogEMax, logE + dirShift);
    }

    if (u.isBW != 0) {
        dFilm = float3(dFilm.y);
    }

    // 4. Physical density-modulated silver-halide dye-cloud grain (scaled by film gauge mm)
    if (u.grainStrength > 0.001f) {
        float2 gCoord = floor(float2(gid) / max(u.grainScale, 0.5f));
        float3 dClamp = clamp(dFilm, float3(0.02f), float3(3.0f));
        float3 grainAmp = u.grainStrength * 0.065f * sqrt(dClamp) * (1.0f - 0.18f * clamp(dClamp / 2.2f, 0.0f, 1.0f));
        if (u.isBW != 0) {
            float n = gaussianNoise(gCoord, u.grainSeed);
            dFilm = max(dFilm + float3(n) * grainAmp.y * 1.15f, float3(0.0f));
        } else {
            float nR = gaussianNoise(gCoord, u.grainSeed + 1.0f);
            float nG = gaussianNoise(gCoord, u.grainSeed + 2.0f);
            float nB = gaussianNoise(gCoord, u.grainSeed + 3.0f);
            float nL = gaussianNoise(gCoord * 0.5f, u.grainSeed + 4.0f);
            float3 noise = float3(nR, nG, nB) * 0.78f + float3(nL) * 0.22f;
            dFilm = max(dFilm + noise * grainAmp, float3(0.0f));
        }
    }

    float3 linRGB = float3(0.0f);
    int renderMode = int(round(u.expMatRow1.w));

    if (u.isSlide == 0 && renderMode > 0) {
        // 5C. Modern Negative Scan / Modern Film (Frontier/Noritsu 41-wavelength optical scanner inversion)
        // Bypasses high-gamma RA-4 paper double-S-curve to preserve full wide negative latitude,
        // natural greens, and unbleached pastel skies (ideal for compressed HEIC/JPEG inputs).
        // paperSens carries 41*3 optical scanner LED spectral weights; paperCurves[0..5] carries [dMid, invGamma].
        float3 tScan = float3(0.0f);
        for (int w = 0; w < WL_COUNT; w++) {
            float dSpec = filmBaseD[w]
                + dFilm.x * filmChannelD[w * 3 + 0]
                + dFilm.y * filmChannelD[w * 3 + 1]
                + dFilm.z * filmChannelD[w * 3 + 2];
            float t = exp2(-dSpec * LOG2_10);
            tScan.x += paperSens[w * 3 + 0] * t;
            tScan.y += paperSens[w * 3 + 1] * t;
            tScan.z += paperSens[w * 3 + 2] * t;
        }
        float3 dScan = -log10(max(tScan, float3(1e-10f)));
        float3 dMid = float3(paperCurves[0], paperCurves[1], paperCurves[2]);
        float3 invGamma = float3(paperCurves[3], paperCurves[4], paperCurves[5]);
        float3 logPos = ((dScan - dMid) * invGamma) * u.paperContrast;
        if (u.isBW != 0) {
            logPos = float3(logPos.y);
        }
        float3 linPos = 0.18f * exp2(logPos * LOG2_10);
        // Hue-preserving creamy filmic highlight shoulder + subtle optical viewing glare
        float knee = (renderMode == 2) ? 0.65f : 0.72f;
        float span = (renderMode == 2) ? 0.42f : 0.45f;
        float peak = max(linPos.r, max(linPos.g, linPos.b));
        if (peak > knee) {
            float sh = knee + 0.24f * tanh((peak - knee) / span);
            linPos *= (sh / max(peak, 1e-5f));
        }
        float glare = (renderMode == 2) ? 0.005f : 0.008f;
        linRGB = max(linPos * (1.0f - glare) + float3(glare * 0.5f), float3(0.0f));
    } else {
        float3 xyz = float3(0.0f);

        if (u.isSlide != 0) {
            // 5A. Positive / Slide Film: direct 41-wavelength D50 lightbox transmittance -> XYZ
            for (int w = 0; w < WL_COUNT; w++) {
                float dSpec = filmBaseD[w]
                    + dFilm.x * filmChannelD[w * 3 + 0]
                    + dFilm.y * filmChannelD[w * 3 + 1]
                    + dFilm.z * filmChannelD[w * 3 + 2];
                float t = exp2(-dSpec * LOG2_10);
                xyz.x += viewXYZ[0 * WL_COUNT + w] * t;
                xyz.y += viewXYZ[1 * WL_COUNT + w] * t;
                xyz.z += viewXYZ[2 * WL_COUNT + w] * t;
            }
        } else {
            // 5B. Negative Film -> Virtual Tungsten Enlarger + Dichroic CMY -> Print Paper Exposure
            float3 ePaper = float3(0.0f);
            for (int w = 0; w < WL_COUNT; w++) {
                float dSpec = filmBaseD[w]
                    + dFilm.x * filmChannelD[w * 3 + 0]
                    + dFilm.y * filmChannelD[w * 3 + 1]
                    + dFilm.z * filmChannelD[w * 3 + 2];
                float light = enlargerFiltered[w] * exp2(-dSpec * LOG2_10);
                ePaper.x += paperSens[w * 3 + 0] * light;
                ePaper.y += paperSens[w * 3 + 1] * light;
                ePaper.z += paperSens[w * 3 + 2] * light;
            }

            float3 logEPaper = (log10(max(ePaper, float3(1e-10f))) + u.printExpOffset) * u.paperContrast;
            float3 dPaper = sampleCurve128(paperCurves, u.paperLogEMin, u.paperLogEMax, logEPaper);
            if (u.isBW != 0) {
                dPaper = float3(dPaper.y);
            }

            for (int w = 0; w < WL_COUNT; w++) {
                float dSpec = paperBaseD[w]
                    + dPaper.x * paperChannelD[w * 3 + 0]
                    + dPaper.y * paperChannelD[w * 3 + 1]
                    + dPaper.z * paperChannelD[w * 3 + 2];
                float refl = exp2(-dSpec * LOG2_10);
                xyz.x += viewXYZ[0 * WL_COUNT + w] * refl;
                xyz.y += viewXYZ[1 * WL_COUNT + w] * refl;
                xyz.z += viewXYZ[2 * WL_COUNT + w] * refl;
            }
        }

        // 6. Von Kries paper-white adaptation -> linear sRGB
        float3 xyzAdapted = xyz * u.whiteAdapt.xyz;
        linRGB = max(float3(
            dot(u.xyzToSRGBRow0.xyz, xyzAdapted),
            dot(u.xyzToSRGBRow1.xyz, xyzAdapted),
            dot(u.xyzToSRGBRow2.xyz, xyzAdapted)
        ), float3(0.0f));
    }

    // Preserves scene chromaticity across the RA-4 paper Dmin toe & foliage so blue/pink sunset skies
    // never bleach into neutral gray while extreme speculars still roll off cleanly to paper white.
    float hiChroma = u.expMatRow0.w;
    if (u.isBW == 0 && hiChroma > 0.001f) {
        constexpr sampler sRef(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 refUV;
        float3 linRef = sourcePixel(source, sRef, gid, float2(W, H), u, p, refUV, p[317])
            * float3(u.wbGainR, u.wbGainG, u.wbGainB);
        float yOut = max(luminance(linRGB), 1e-5f);
        float yRef = max(luminance(linRef), 1e-5f);
        float3 chromaTarget = linRef * (yOut / yRef);
        float hiW = smoothstep(0.08f, 0.34f, yOut) * (1.0f - smoothstep(0.88f, 1.12f, yOut));
        float baseW = 0.32f * smoothstep(0.004f, 0.035f, yOut);
        float wC = clamp(hiChroma * max(hiW, baseW), 0.0f, 0.85f);
        linRGB = mix(linRGB, chromaTarget, wC);
    }

    linRGB = compressPerceptualGamut(linRGB, u.gamutCompress);
    float3 outRGB = float3(linearToSrgb(linRGB.r), linearToSrgb(linRGB.g), linearToSrgb(linRGB.b));
    if (p[29] != 0.0f) {
        float2 uv = (float2(gid) + 0.5f) / float2(W, H);
        outRGB = applyPostGrade(outRGB, uv, p);
    }
    outTex.write(float4(blendStyle(outRGB,source,gid,float2(W,H),u,p), 1.0f), gid);
}
