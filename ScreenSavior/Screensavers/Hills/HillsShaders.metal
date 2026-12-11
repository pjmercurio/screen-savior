#include <metal_stdlib>
using namespace metal;

/// Shared per-frame uniforms for both the terrain and sky dome passes.
struct HillsUniforms {
    float4x4 modelMatrix;
    float4x4 viewMatrix;
    float4x4 projectionMatrix;
    float4 fogColor;
    float fogDensity; // 0 = no fog, matching the original's GL_EXP2 density
};

// MARK: - Terrain

struct TerrainVertexIn {
    float3 position [[attribute(0)]];
    float2 uv0 [[attribute(1)]]; // detail (grass) texture coordinate
    float2 uv1 [[attribute(2)]]; // lightmap texture coordinate
};

struct TerrainVertexOut {
    float4 position [[position]];
    float2 uv0;
    float2 uv1;
    float fogFactor;
};

vertex TerrainVertexOut hillsTerrainVertex(TerrainVertexIn in [[stage_in]],
                                            constant HillsUniforms &uniforms [[buffer(1)]])
{
    TerrainVertexOut out;
    float4 worldPosition = uniforms.modelMatrix * float4(in.position, 1.0);
    float4 eyePosition = uniforms.viewMatrix * worldPosition;
    out.position = uniforms.projectionMatrix * eyePosition;
    out.uv0 = in.uv0;
    out.uv1 = in.uv1;

    // GL_EXP2 fog: factor = exp(-(density * eyeDistance)^2). 1 = no fog,
    // 0 = fully fogged. density == 0 makes this always 1 (disabled),
    // matching the original without needing a separate enable flag.
    float eyeDistance = length(eyePosition.xyz);
    float d = uniforms.fogDensity * eyeDistance;
    out.fogFactor = saturate(exp(-(d * d)));
    return out;
}

fragment float4 hillsTerrainFragment(TerrainVertexOut in [[stage_in]],
                                      texture2d<float> detailTexture [[texture(0)]],
                                      texture2d<float> lightTexture [[texture(1)]],
                                      constant HillsUniforms &uniforms [[buffer(1)]],
                                      sampler textureSampler [[sampler(0)]])
{
    float4 detail = detailTexture.sample(textureSampler, in.uv0);
    float4 light = lightTexture.sample(textureSampler, in.uv1);
    float4 modulated = detail * light; // GL_MODULATE: multiply the two textures
    float3 finalColor = mix(uniforms.fogColor.rgb, modulated.rgb, in.fogFactor);
    return float4(finalColor, 1.0);
}

// MARK: - Sky dome

struct SkyVertexIn {
    float3 position [[attribute(0)]];
    float3 color [[attribute(1)]];
};

struct SkyVertexOut {
    float4 position [[position]];
    float3 color;
    float fogFactor;
};

vertex SkyVertexOut hillsSkyVertex(SkyVertexIn in [[stage_in]],
                                    constant HillsUniforms &uniforms [[buffer(1)]])
{
    SkyVertexOut out;
    float4 worldPosition = uniforms.modelMatrix * float4(in.position, 1.0);
    float4 eyePosition = uniforms.viewMatrix * worldPosition;
    out.position = uniforms.projectionMatrix * eyePosition;
    out.color = in.color;

    float eyeDistance = length(eyePosition.xyz);
    float d = uniforms.fogDensity * eyeDistance;
    out.fogFactor = saturate(exp(-(d * d)));
    return out;
}

fragment float4 hillsSkyFragment(SkyVertexOut in [[stage_in]],
                                  constant HillsUniforms &uniforms [[buffer(1)]])
{
    float3 finalColor = mix(uniforms.fogColor.rgb, in.color, in.fogFactor);
    return float4(finalColor, 1.0);
}
