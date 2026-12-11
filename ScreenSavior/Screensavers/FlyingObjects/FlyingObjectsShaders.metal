#include <metal_stdlib>
using namespace metal;

/// One flying object. Must match `FlyingObjectsInstance` in FlyingObjectsRenderer.swift.
struct FOInstance {
    float2 center;    // clip space
    float halfSize;   // in units of half the screen height
    float rotation;   // radians
    float alpha;
    float pad;
    float2 uvOrigin;  // atlas cell, top-left origin
    float2 uvSize;
};

struct FOVertexOut {
    float4 position [[position]];
    float2 uv;
    float alpha;
};

vertex FOVertexOut flyingObjectsVertex(uint vid [[vertex_id]],
                                       uint iid [[instance_id]],
                                       const device FOInstance *instances [[buffer(0)]],
                                       constant float &aspect [[buffer(1)]]) {
    const float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    FOInstance o = instances[iid];
    float2 c = corners[vid];
    float s = sin(o.rotation), k = cos(o.rotation);
    float2 p = float2(c.x * k - c.y * s, c.x * s + c.y * k) * o.halfSize;

    FOVertexOut out;
    out.position = float4(o.center + float2(p.x / aspect, p.y), 0, 1);
    out.uv = o.uvOrigin + float2(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5) * o.uvSize;
    out.alpha = o.alpha;
    return out;
}

fragment float4 flyingObjectsFragment(FOVertexOut in [[stage_in]],
                                      texture2d<float> atlas [[texture(0)]],
                                      sampler smp [[sampler(0)]]) {
    // The atlas is premultiplied, so fading is a plain multiply.
    return atlas.sample(smp, in.uv) * in.alpha;
}
