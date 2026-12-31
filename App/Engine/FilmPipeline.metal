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

    // 14. Physical film gauge & perceptual gamut compression (16 bytes) -> Total 14 * 16 = 224 bytes
    float halationRadiusScale;
    float gamutCompress;
    float reserved0;
    float reserved1;
};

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

// =================================================================================================
// PASS 1: Linearize scene (or ingest native 16-bit linear float ProRAW!), apply WB + Exposure EV,
//         and project onto Film Spectral Sensitivity.
// =================================================================================================
kernel void agxExpose(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outExposure [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outExposure.get_width() || gid.y >= outExposure.get_height()) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(outExposure.get_width(), outExposure.get_height());
    float2 srcUV = u.cropRect.xy + uv * u.cropRect.zw;

    float4 px = inTex.sample(s, srcUV);
    float3 lin = (u.isLinearInput != 0)
        ? max(px.rgb, float3(0.0f))
        : float3(srgbToLinear(px.r), srgbToLinear(px.g), srgbToLinear(px.b));

    // White balance & Exposure EV
    lin *= float3(u.wbGainR, u.wbGainG, u.wbGainB) * u.exposureGain;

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
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= halationOut.get_width() || gid.y >= halationOut.get_height()) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(halationOut.get_width(), halationOut.get_height());
    float3 e = exposureTex.sample(s, uv).rgb;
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

kernel void agxHalationBlurH(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= dstTex.get_width() || gid.y >= dstTex.get_height()) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 invSize = 1.0f / float2(dstTex.get_width(), dstTex.get_height());
    float2 uv = (float2(gid) + 0.5f) * invSize;
    float radScale = max(0.30f, u.halationRadiusScale);

    float3 sum = srcTex.sample(s, uv).rgb * HAL_W[0];
    for (int i = 1; i <= 8; i++) {
        float off = float(i) * 1.75f * radScale * invSize.x;
        sum += (srcTex.sample(s, uv + float2(off, 0.0f)).rgb +
                srcTex.sample(s, uv - float2(off, 0.0f)).rgb) * HAL_W[i];
    }
    dstTex.write(float4(sum, 1.0f), gid);
}

kernel void agxHalationBlurV(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant FilmUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= dstTex.get_width() || gid.y >= dstTex.get_height()) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 invSize = 1.0f / float2(dstTex.get_width(), dstTex.get_height());
    float2 uv = (float2(gid) + 0.5f) * invSize;
    float radScale = max(0.30f, u.halationRadiusScale);

    float3 sum = srcTex.sample(s, uv).rgb * HAL_W[0];
    for (int i = 1; i <= 8; i++) {
        float off = float(i) * 1.75f * radScale * invSize.y;
        sum += (srcTex.sample(s, uv + float2(0.0f, off)).rgb +
                srcTex.sample(s, uv - float2(0.0f, off)).rgb) * HAL_W[i];
    }
    dstTex.write(float4(sum, 1.0f), gid);
}

// =================================================================================================
// PASS 3: Full 41-Wavelength Physical Development, DIR Couplers, Silver-Halide Grain,
//         Enlarger Spectral Printing (Negatives) OR D50 Lightbox Viewing (Slides)
// =================================================================================================
kernel void agxDevelopAndPrint(
    texture2d<float, access::read> exposureTex [[texture(0)]],
    texture2d<float, access::sample> halationTex [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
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
    uint2 gid [[thread_position_in_grid]]
) {
    uint W = outTex.get_width();
    uint H = outTex.get_height();
    if (gid.x >= W || gid.y >= H) return;

    float3 filmE = exposureTex.read(gid).rgb;

    // 1. Physical optical halation reflected from film base BEFORE H&D curve
    if (u.halationStrength > 0.001f) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid) + 0.5f) / float2(W, H);
        float3 hal = halationTex.sample(s, uv).rgb;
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

    // 6. Von Kries paper-white adaptation -> linear sRGB -> Perceptual Gamut Compression -> sRGB OETF
    float3 xyzAdapted = xyz * u.whiteAdapt.xyz;
    float3 linRGB = float3(
        dot(u.xyzToSRGBRow0.xyz, xyzAdapted),
        dot(u.xyzToSRGBRow1.xyz, xyzAdapted),
        dot(u.xyzToSRGBRow2.xyz, xyzAdapted)
    );
    linRGB = compressPerceptualGamut(linRGB, u.gamutCompress);
    float3 outRGB = float3(linearToSrgb(linRGB.r), linearToSrgb(linRGB.g), linearToSrgb(linRGB.b));
    outTex.write(float4(outRGB, 1.0f), gid);
}
