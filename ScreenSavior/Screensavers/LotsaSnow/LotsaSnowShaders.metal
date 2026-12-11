#include <metal_stdlib>
using namespace metal;

// Lotsa Snow — a Metal port of the original's fixed-function OpenGL.
// Positions are in the original's coordinates: y −1…1 bottom to top,
// x −aspect…aspect, mapped to clip space by dividing x by the aspect.

struct LSFlakeUniforms {
    float2 center;
    float2 scale;     // half-width, half-height (the original's size, size·√3/2)
    float2 rotation;  // cos, sin of the flake's angle
    float aspect;
    float brightness;
};

struct LSTexturedOut {
    float4 position [[position]];
    float2 uv;
    float brightness;
};

// The four corners of a quad as a triangle strip, with the texture
// coordinates the original gave them (v = 0 at the top).
constant float2 lsQuadCorners[4] = { float2(-1, 1), float2(1, 1), float2(-1, -1), float2(1, -1) };

vertex LSTexturedOut lotsaSnowFlakeVertex(uint vid [[vertex_id]],
                                          constant LSFlakeUniforms &u [[buffer(0)]]) {
    float2 corner = lsQuadCorners[vid];
    float2 p = corner * u.scale;
    p = float2(p.x * u.rotation.x - p.y * u.rotation.y, p.x * u.rotation.y + p.y * u.rotation.x);
    p += u.center;
    LSTexturedOut out;
    out.position = float4(p.x / u.aspect, p.y, 0, 1);
    out.uv = float2((corner.x + 1) * 0.5, (1 - corner.y) * 0.5);
    out.brightness = u.brightness;
    return out;
}

// GL_ALPHA texture under GL_MODULATE: the grey level comes from the
// vertex colour, the coverage from the flake image.
fragment float4 lotsaSnowFlakeFragment(LSTexturedOut in [[stage_in]],
                                       texture2d<float> flake [[texture(0)]],
                                       sampler s [[sampler(0)]]) {
    return float4(float3(in.brightness), flake.sample(s, in.uv).r);
}

struct LSColorVertex {
    float2 position;  // already in clip space
    float4 color;
};

struct LSColorOut {
    float4 position [[position]];
    float4 color;
};

vertex LSColorOut lotsaSnowColorVertex(uint vid [[vertex_id]],
                                       const device LSColorVertex *vertices [[buffer(0)]]) {
    LSColorOut out;
    out.position = float4(vertices[vid].position, 0, 1);
    out.color = vertices[vid].color;
    return out;
}

fragment float4 lotsaSnowColorFragment(LSColorOut in [[stage_in]]) {
    return in.color;
}

// The desktop screenshot, full screen, darkened to `brightness`.
vertex LSTexturedOut lotsaSnowDesktopVertex(uint vid [[vertex_id]],
                                            constant float &brightness [[buffer(0)]]) {
    float2 corner = lsQuadCorners[vid];
    LSTexturedOut out;
    out.position = float4(corner, 0, 1);
    out.uv = float2((corner.x + 1) * 0.5, (1 - corner.y) * 0.5);
    out.brightness = brightness;
    return out;
}

fragment float4 lotsaSnowDesktopFragment(LSTexturedOut in [[stage_in]],
                                         texture2d<float> desktop [[texture(0)]],
                                         sampler s [[sampler(0)]]) {
    float4 c = desktop.sample(s, in.uv);
    return float4(c.rgb * in.brightness, c.a);
}
