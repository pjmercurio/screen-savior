#include <metal_stdlib>
using namespace metal;

/// Must match `LotsaGlassUniforms` in LotsaGlassRenderer.swift.
struct LGUniforms {
    float4x4 modelView;
    float4x4 projection;
    float4 camera;        // xyz: the eye position in object space
    float4 phases0;       // fmod(4t, 2π), psin(0.3t), fmod(16t, 2π), fmod(t, 2π)
    float4 phases1;       // pottery: fmod(v1·t, 2π), fmod(v2·t, 2π); sin5: fmod(vx·t, 2π), fmod(vy·t, 2π)
    float4 phases2;       // sin5: fmod(vz·t, 2π)
    int firstMode;
    int secondMode;
    float fade;
    float pad;
};

struct LGVertexIn {
    float3 grid [[attribute(0)]];   // polar angle a, azimuth b, pole (+1 north, −1 south, 0 neither)
};

struct LGVertexOut {
    float4 position [[position]];
    float3 refraction;   // cube map coordinate (texture unit 0)
    float2 sphereUV;     // GL_SPHERE_MAP texgen (texture unit 1)
    float transmit;      // vertex colour: 1 − Fresnel reflectance
};

/// The original's fast sine: a polynomial in f ∈ [−2, 2) that matches
/// sin(x) at every multiple of π/2. Every distortion is built from it.
static float psin(float x) {
    float u = x * 0.15915494f;
    float f = (u - floor(u) - 0.5f) * 4.0f;
    float f2 = f * f;
    return f * (((abs(f) - 6.0f) * f2 + 40.0f) * f2 - 96.0f) / 61.0f;
}

/// Radius of the glass at polar angle `a`, azimuth `b` (unit direction
/// `p`) for one of the original's eight shapes, in its own order:
/// Spherical, Swallow, Freakazoid, GlassNib, Pottery, Turbine, Cubes, Sin5.
static float lgRadius(int mode, float a, float b, float3 p, constant LGUniforms &u) {
    switch (mode) {
    case 1: // Swallow
        return 1.0f + 0.3f * psin(4.0f * a + u.phases0.x);
    case 2: // Freakazoid
        return 1.0f + 0.1f * (psin(a) * psin(6.0f * b + 8.0f * a) + psin(8.0f * a + u.phases0.x));
    case 3: // GlassNib
        return 1.5f + 0.05f * psin(10.0f * a + u.phases0.x)
             + psin(a) * (0.1f * psin(4.0f * a * u.phases0.y + 10.0f * b) - 1.0f);
    case 4: { // Pottery
        float s1 = psin(4.0f * a + u.phases1.x);
        float s2 = psin(6.0f * a + u.phases1.y);
        return 1.0f + 0.3f * s1 * s1 * s2 * s2;
    }
    case 5: { // Turbine: a superellipse spun with a six-bladed ripple
        float c = 4.0f * psin(a + 1.5707964f);
        float d = 0.8f * psin(a);
        float c2 = c * c, c4 = c2 * c2, d2 = d * d, d4 = d2 * d2;
        float body = pow(c4 * c4 + d4 * d4, -0.125f);
        float s2a = psin(2.0f * a);
        float blade = psin(6.0f * b + u.phases0.z) * s2a * s2a;
        return body + 0.3f * blade * blade;
    }
    case 6: { // Cubes
        float A = 4.0f * a + u.phases0.w;
        float rows = psin(A) + 0.16f * psin(3.0f * A);
        float cols = psin(4.0f * b) + 0.16f * psin(12.0f * b);
        return 0.7f + 0.3f * sqrt(sqrt(max(psin(a), 0.0f))) * (1.0f + rows * cols);
    }
    case 7: // Sin5
        return 1.0f + 0.2f * (psin(7.853982f * p.x + u.phases1.z)
                            + psin(7.853982f * p.y + u.phases1.w)
                            + psin(7.853982f * p.z + u.phases2.x));
    default: // Spherical
        return 1.0f;
    }
}

static float3 lgPoint(float a, float b, constant LGUniforms &u) {
    float sa = sin(a);
    float3 p = float3(sa * cos(b), sa * sin(b), cos(a));
    float r1 = lgRadius(u.firstMode, a, b, p, u);
    float r2 = lgRadius(u.secondMode, a, b, p, u);
    return p * ((1.0f - u.fade) * r1 + u.fade * r2);
}

vertex LGVertexOut lotsaGlassVertex(LGVertexIn in [[stage_in]],
                                     constant LGUniforms &u [[buffer(1)]])
{
    const float delta = 0.0003f;
    float a = in.grid.x, b = in.grid.y, pole = in.grid.z;

    float3 p0 = lgPoint(a, b, u);
    float3 normal;
    if (pole != 0.0f) {
        normal = float3(0.0f, 0.0f, pole);
    } else {
        // The original takes the normal from two neighbours a hair's
        // breadth away on the deformed surface — exact for every shape.
        float3 p1 = lgPoint(a + delta, b, u);
        float3 p2 = lgPoint(a + delta, b + delta, u);
        normal = normalize(cross(p1 - p0, p2 - p0));
    }

    // Refraction into glass of index 2.5, and the Fresnel term (the
    // average of the s and p reflectances) that dims what's let through.
    float3 eye = normalize(p0 - u.camera.xyz);
    float cosI = abs(dot(eye, normal));
    float cosT = sqrt(1.0f + 0.16f * (cosI * cosI - 1.0f));
    float3 refraction = normalize(eye - (2.5f * cosT - cosI) * normal);
    float rs = (2.5f * cosI - cosT) / (2.5f * cosI + cosT);
    float rp = (cosI - 2.5f * cosT) / (cosI + 2.5f * cosT);
    float reflectance = floor(127.5f * (rs * rs + rp * rp));

    // GL_SPHERE_MAP texture generation, from eye-space position and normal.
    float4 eyePosition = u.modelView * float4(p0, 1.0f);
    float3 eyeNormal = (u.modelView * float4(normal, 0.0f)).xyz;
    float3 v = normalize(eyePosition.xyz);
    float3 r = v - 2.0f * dot(eyeNormal, v) * eyeNormal;
    float m = 2.0f * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0f) * (r.z + 1.0f));

    LGVertexOut out;
    out.position = u.projection * eyePosition;
    out.refraction = refraction;
    out.sphereUV = r.xy / m + 0.5f;
    out.transmit = (255.0f - reflectance) / 255.0f;
    return out;
}

/// Unit 0 (GL_MODULATE): the refracted environment cube times the vertex
/// colour. Unit 1 (GL_ADD): plus the sphere-mapped highlights.
fragment float4 lotsaGlassFragment(LGVertexOut in [[stage_in]],
                                    texturecube<float> environment [[texture(0)]],
                                    texture2d<float> highlights [[texture(1)]],
                                    sampler textureSampler [[sampler(0)]])
{
    float3 refracted = environment.sample(textureSampler, in.refraction).rgb * in.transmit;
    float3 reflected = highlights.sample(textureSampler, in.sphereUV).rgb;
    return float4(saturate(refracted + reflected), 1.0f);
}
