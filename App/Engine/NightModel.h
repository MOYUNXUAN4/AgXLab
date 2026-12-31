#include "NightWeights.h"

// A shared single-channel residual MLP in a variance-stabilizing sqrt domain.
// Opposite samples encode center contrast and directional texture independently.
static inline float3 nightPixel(texture2d<float, access::sample> tex, sampler s,
    float2 uv, float3 rgb, int isLinear, float strength) {
    float amount = strength * (1.0f - smoothstep(0.10f, 0.52f, luminance(rgb)));
    if (amount <= 0.0f) return rgb;
    float2 stepUV = 1.0f / float2(tex.get_width(), tex.get_height());
    float3 center = sqrt(max(rgb, 0.0f));
    float3 features[24];
    for (int i = 0; i < 12; ++i) {
        float2 d = float2(i % 5 - 2, i / 5 - 2) * stepUV;
        float3 a = sqrt(saturate(decodeInput(tex.sample(s, uv + d).rgb, isLinear)));
        float3 b = sqrt(saturate(decodeInput(tex.sample(s, uv - d).rgb, isLinear)));
        features[i] = ((a + b) * 0.5f - center) * 10.0f;
        features[i+12] = abs(a - b) * 10.0f;
    }
    float3 delta = 0.0f;
    for (int h = 0; h < 24; ++h) {
        float3 activation = float3(nightBias[h]);
        for (int i = 0; i < 24; ++i)
            activation += features[i] * nightW[24*h+i];
        delta += (max(activation, 0.0f) - max(nightBias[h], 0.0f)) * nightOut[h];
    }
    float3 corrected = max(center + clamp(delta * 0.1f, -0.12f, 0.12f), 0.0f);
    return mix(rgb, corrected * corrected, amount * (1.0f - smoothstep(float3(0.55f), float3(1.0f), rgb)));
}
