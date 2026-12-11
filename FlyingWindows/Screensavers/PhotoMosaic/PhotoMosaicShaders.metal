#include <metal_stdlib>
using namespace metal;

// Photo Mosaic. Grid coordinates: cells are 1×1, row 0 at the top; the
// camera shows `2·halfWidth` cells across (and down — cells have the
// screen's shape).

struct PMTileUniforms {
    float2 center;
    float halfWidth;
    uint columns;
    float2 uvMin;     // the thumbnails' centre crop to the screen's shape
    float2 uvMax;
    float tint;
    float dissolve;   // 0…1 while dissolving, < 0 otherwise
};

struct PMInstance {
    uint layer;
    uint hidden;
    float delay;
    float padding;
    float4 tintOffset;
};

struct PMTileOut {
    float4 position [[position]];
    float2 uv;
    uint layer [[flat]];
    float3 tint;
    float alpha;
};

// Triangle-strip corners, (0,0) top left.
constant float2 pmCorners[4] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 1) };

static float pmCellAlpha(float delay, float progress) {
    if (progress < 0) return 1;
    return 1 - smoothstep(0.0, 1.0, (progress - delay * 0.6) / 0.4);
}

vertex PMTileOut photoMosaicTileVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                       constant PMTileUniforms &u [[buffer(0)]],
                                       const device PMInstance *instances [[buffer(1)]]) {
    PMInstance cell = instances[iid];
    float2 corner = pmCorners[vid];
    float2 grid = float2(iid % u.columns, iid / u.columns) + corner;
    PMTileOut out;
    float2 ndc = (grid - u.center) / u.halfWidth;
    out.position = cell.hidden != 0 ? float4(0, 0, 0, 1) : float4(ndc.x, -ndc.y, 0, 1);
    out.uv = mix(u.uvMin, u.uvMax, corner);
    out.layer = cell.layer;
    out.tint = cell.tintOffset.xyz * u.tint;
    out.alpha = pmCellAlpha(cell.delay, u.dissolve);
    return out;
}

fragment float4 photoMosaicTileFragment(PMTileOut in [[stage_in]],
                                        texture2d_array<float> atlas0 [[texture(0)]],
                                        texture2d_array<float> atlas1 [[texture(1)]],
                                        texture2d_array<float> atlas2 [[texture(2)]],
                                        texture2d_array<float> atlas3 [[texture(3)]],
                                        sampler s [[sampler(0)]]) {
    // 2,048 layers per array.
    uint slice = in.layer & 2047;
    float3 c;
    switch (in.layer >> 11) {
        case 0: c = atlas0.sample(s, in.uv, slice).rgb; break;
        case 1: c = atlas1.sample(s, in.uv, slice).rgb; break;
        case 2: c = atlas2.sample(s, in.uv, slice).rgb; break;
        default: c = atlas3.sample(s, in.uv, slice).rgb; break;
    }
    c += in.tint;
    return float4(saturate(c), in.alpha);
}

struct PMQuadUniforms {
    float4 rect;        // NDC: left, top, right, bottom
    float4 uvRect;      // u0, v0, u1, v1
    float4 tintOffset;  // already scaled by the tint amount
    float alpha;
    float padding0;
    float2 padding1;
};

struct PMQuadOut {
    float4 position [[position]];
    float2 uv;
};

vertex PMQuadOut photoMosaicQuadVertex(uint vid [[vertex_id]], constant PMQuadUniforms &u [[buffer(0)]]) {
    float2 corner = pmCorners[vid];
    PMQuadOut out;
    out.position = float4(mix(u.rect.x, u.rect.z, corner.x), mix(u.rect.y, u.rect.w, corner.y), 0, 1);
    out.uv = mix(u.uvRect.xy, u.uvRect.zw, corner);
    return out;
}

fragment float4 photoMosaicQuadFragment(PMQuadOut in [[stage_in]], constant PMQuadUniforms &u [[buffer(0)]],
                                        texture2d<float> photo [[texture(0)]], sampler s [[sampler(0)]]) {
    float3 c = photo.sample(s, in.uv).rgb + u.tintOffset.xyz;
    return float4(saturate(c), u.alpha);
}
