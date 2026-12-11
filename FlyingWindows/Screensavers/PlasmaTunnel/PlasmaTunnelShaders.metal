#include <metal_stdlib>
using namespace metal;

/// Must match `PlasmaTunnelUniforms` in PlasmaTunnelRenderer.swift.
struct PlasmaTunnelUniforms {
    float4x4 modelView;
    float4x4 projection;
    float4 wallColor;     // rgb
    float4 fogColor;      // rgb
    float4 causticPlaneS; // GL_OBJECT_LINEAR texgen planes
    float4 causticPlaneT;
    float fogStart;
    float fogEnd;
    float causticIndex;
};

struct PlasmaTunnelVertexIn {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv [[attribute(2)]];
    float wallIndex [[attribute(3)]];
};

struct PlasmaTunnelVertexOut {
    float4 position [[position]];
    float2 uv;
    float2 causticUV;
    float3 lit;
    float fog;
    float wallIndex [[flat]];
};

/// Reproduces the original's fixed-function OpenGL state: one positional
/// light at eye-space (0, 0, 2) with ambient 0.5 / diffuse 1, the wall
/// color driving the diffuse material via GL_COLOR_MATERIAL (ambient
/// material left at GL's default 0.2, plus the default 0.2 scene ambient),
/// per-vertex (Gouraud) lighting, and linear fog on eye-space depth.
vertex PlasmaTunnelVertexOut plasmaTunnelVertex(PlasmaTunnelVertexIn in [[stage_in]],
                                                 constant PlasmaTunnelUniforms &u [[buffer(1)]])
{
    PlasmaTunnelVertexOut out;
    float4 objectPosition = float4(in.position, 1.0);
    float4 eye = u.modelView * objectPosition;
    out.position = u.projection * eye;

    float3 n = normalize((u.modelView * float4(in.normal, 0.0)).xyz);
    float3 l = normalize(float3(0.0, 0.0, 2.0) - eye.xyz);
    float ambient = 0.2 * 0.2 + 0.5 * 0.2;
    out.lit = saturate(ambient + u.wallColor.rgb * max(dot(n, l), 0.0));

    out.fog = saturate((u.fogEnd - (-eye.z)) / (u.fogEnd - u.fogStart));
    out.uv = in.uv;
    out.causticUV = float2(dot(u.causticPlaneS, objectPosition), dot(u.causticPlaneT, objectPosition));
    out.wallIndex = in.wallIndex;
    return out;
}

/// Both of the original's passes in one: the lit, textured, fogged wall,
/// then the caustics pass that was drawn over the same geometry with
/// glBlendFunc(GL_ZERO, GL_SRC_COLOR) — i.e. multiplied in — after being
/// fogged itself.
fragment float4 plasmaTunnelFragment(PlasmaTunnelVertexOut in [[stage_in]],
                                      texture2d_array<float> wallTextures [[texture(0)]],
                                      texture2d_array<float> causticTextures [[texture(1)]],
                                      constant PlasmaTunnelUniforms &u [[buffer(1)]],
                                      sampler textureSampler [[sampler(0)]])
{
    float wall = wallTextures.sample(textureSampler, in.uv, uint(in.wallIndex)).r;
    float3 wallColor = mix(u.fogColor.rgb, in.lit * wall, in.fog);

    float caustic = causticTextures.sample(textureSampler, in.causticUV, uint(u.causticIndex)).r;
    float3 causticColor = mix(u.fogColor.rgb, float3(caustic), in.fog);

    return float4(wallColor * causticColor, 1.0);
}
