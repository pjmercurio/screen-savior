#include <metal_stdlib>
using namespace metal;

/// Must match `FenetresVolantesSpriteUniforms` in FenetresVolantesRenderer.swift.
struct FVSpriteUniforms {
    float4x4 model;
    float4x4 viewProjection;
    float4 color;          // straight rgba
    float4 lights;         // ambient, light 1 colour, light 2 colour, lit (0/1)
};

struct FVSpriteVertexIn {
    float3 position [[attribute(0)]];
    float2 uv [[attribute(1)]];
};

struct FVSpriteVertexOut {
    float4 position [[position]];
    float2 uv;
    float3 litFront;
    float3 litBack;
};

/// Quartz Composer's Lighting patch is GL fixed-function lighting with the
/// sprite colour as material: colour · (ambient + Σ light · max(N·L, 0) ·
/// 1/(1 + 0.01·d)), clamped — computed per vertex, for both faces
/// ("light two sides"), so the fragment stage can pick by facing.
static float3 fvLight(float3 color, float3 worldPos, float3 normal, float4 lights) {
    const float3 p1 = float3(-2.0, 2.0, 2.0);
    const float3 p2 = float3(2.0, -2.0, 2.0);
    float3 d1 = p1 - worldPos;
    float3 d2 = p2 - worldPos;
    float l1 = max(dot(normal, normalize(d1)), 0.0) / (1.0 + 0.01 * length(d1));
    float l2 = max(dot(normal, normalize(d2)), 0.0) / (1.0 + 0.01 * length(d2));
    return saturate(color * (lights.x + lights.y * l1 + lights.z * l2));
}

vertex FVSpriteVertexOut fvSpriteVertex(FVSpriteVertexIn in [[stage_in]],
                                         constant FVSpriteUniforms &u [[buffer(1)]])
{
    FVSpriteVertexOut out;
    float4 world = u.model * float4(in.position, 1.0);
    out.position = u.viewProjection * world;
    out.uv = in.uv;
    if (u.lights.w > 0.5) {
        float3 normal = normalize((u.model * float4(0.0, 0.0, 1.0, 0.0)).xyz);
        out.litFront = fvLight(u.color.rgb, world.xyz, normal, u.lights);
        out.litBack = fvLight(u.color.rgb, world.xyz, -normal, u.lights);
    } else {
        out.litFront = u.color.rgb;
        out.litBack = u.color.rgb;
    }
    return out;
}

/// Output is premultiplied, so "over" is (one, 1−srcα), "add" is (one, one)
/// and "replace" is no blending at all.
fragment float4 fvSpriteFragment(FVSpriteVertexOut in [[stage_in]],
                                  bool frontFacing [[front_facing]],
                                  texture2d<float> image [[texture(0)]],
                                  sampler imageSampler [[sampler(0)]],
                                  constant FVSpriteUniforms &u [[buffer(1)]])
{
    float4 texel = image.sample(imageSampler, in.uv);   // premultiplied
    float3 lit = frontFacing ? in.litFront : in.litBack;
    return float4(texel.rgb * lit * u.color.a, texel.a * u.color.a);
}

// MARK: - Screen-space gradients

struct FVGradientVertexIn {
    float2 position [[attribute(0)]];
    float4 color [[attribute(1)]];   // straight rgba
};

struct FVGradientVertexOut {
    float4 position [[position]];
    float4 color;
};

vertex FVGradientVertexOut fvGradientVertex(FVGradientVertexIn in [[stage_in]])
{
    FVGradientVertexOut out;
    out.position = float4(in.position, 0.0, 1.0);
    // Quartz Composer interpolates gradients premultiplied (measured).
    out.color = float4(in.color.rgb * in.color.a, in.color.a);
    return out;
}

fragment float4 fvGradientFragment(FVGradientVertexOut in [[stage_in]])
{
    return in.color;
}
