#include <metal_stdlib>
using namespace metal;

/// Must match `MazeVertex` in MazeGeometry.swift.
struct MazeVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
    float2 uv       [[attribute(2)]];
};

/// Must match `MazeUniforms` in MazeRenderer.swift.
struct MazeUniforms {
    float4x4 viewProjection;
    float4x4 model;
    float4 tint;     // rgb multiplies the texture
    float4 eye;      // xyz: camera position; w: overall brightness (fades)
    float4 params;   // x: emissive 0…1; y: light falloff
};

struct MazeVertexOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
};

vertex MazeVertexOut mazeVertex(MazeVertexIn in [[stage_in]],
                                constant MazeUniforms &u [[buffer(1)]]) {
    float4 world = u.model * float4(in.position, 1);
    MazeVertexOut out;
    out.position = u.viewProjection * world;
    out.world = world.xyz;
    out.normal = (u.model * float4(in.normal, 0)).xyz;
    out.uv = in.uv;
    return out;
}

/// A lamp carried at the camera: surfaces facing it are brightest, and
/// light fades with distance down the corridors. Walls are lit from either
/// side (they're single quads).
fragment float4 mazeFragment(MazeVertexOut in [[stage_in]],
                             constant MazeUniforms &u [[buffer(1)]],
                             texture2d<float> tex [[texture(0)]],
                             sampler smp [[sampler(0)]]) {
    float3 base = tex.sample(smp, in.uv).rgb * u.tint.rgb;
    float3 toEye = u.eye.xyz - in.world;
    float d = max(length(toEye), 1e-4);
    float facing = abs(dot(normalize(in.normal), toEye / d));
    float light = (0.3 + 0.7 * facing) / (1.0 + u.params.y * d * d);
    float3 color = base * mix(light, 1.0, u.params.x);
    return float4(color * u.eye.w, 1);
}
