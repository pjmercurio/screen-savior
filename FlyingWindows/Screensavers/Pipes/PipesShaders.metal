#include <metal_stdlib>
using namespace metal;

/// Must match `PipesUniforms` in PipesRenderer.swift.
struct PipesUniforms {
    float4x4 viewProjection;
    float4x4 model;         // the structure's pose (rotation + translation only)
    float4 lightDirection;  // xyz: unit vector toward the light
    float fade;             // 1 = full brightness, 0 = black
};

struct PipesVertexIn {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float3 color [[attribute(2)]];
};

struct PipesVertexOut {
    float4 position [[position]];
    float3 worldPosition;
    float3 normal;
    float3 color;
};

vertex PipesVertexOut pipesVertex(PipesVertexIn in [[stage_in]],
                                  constant PipesUniforms &u [[buffer(1)]])
{
    PipesVertexOut out;
    float4 world = u.model * float4(in.position, 1);
    out.position = u.viewProjection * world;
    out.worldPosition = world.xyz;
    out.normal = (u.model * float4(in.normal, 0)).xyz;
    out.color = in.color;
    return out;
}

/// Plastic-looking Phong shading with one directional light; the camera
/// sits at the origin, so the view vector is just -position.
fragment float4 pipesFragment(PipesVertexOut in [[stage_in]],
                              constant PipesUniforms &u [[buffer(1)]])
{
    float3 n = normalize(in.normal);
    float3 l = u.lightDirection.xyz;
    float3 v = normalize(-in.worldPosition);
    float3 h = normalize(l + v);

    // Key light plus a soft headlight from the camera, so pipes running
    // toward the viewer still read as round instead of going dark.
    float key = max(dot(n, l), 0.0);
    float fill = max(dot(n, v), 0.0);
    float specular = pow(max(dot(n, h), 0.0), 40.0) * (key > 0.0 ? 1.0 : 0.0);
    float3 color = in.color * (0.15 + 0.65 * key + 0.35 * fill) + float3(0.35) * specular;
    return float4(color * u.fade, 1);
}
