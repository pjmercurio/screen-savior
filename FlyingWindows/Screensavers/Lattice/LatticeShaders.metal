#include <metal_stdlib>
using namespace metal;

struct LatticeUniforms {
    float4x4 modelViewMatrix;
    float4x4 projectionMatrix;
    float3x3 normalMatrix;
    float4 fogColor;
    float fogStart;
    float fogEnd;
    int fogEnabled;
    int textureMode;      // 0 = solid color, 1 = uv texture array, 2 = sphere-mapped reflection
    int lightingEnabled;
    int alphaOnly;        // true for ghostly/circuit: texture supplies alpha only, tinted by vertex color
};

struct LatticeVertexIn {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv [[attribute(2)]];
    float3 color [[attribute(3)]];
    float texLayer [[attribute(4)]];
};

struct LatticeVertexOut {
    float4 position [[position]];
    float3 color;
    float2 uv;
    float texLayer;
    float3 eyeNormal;
    float3 eyePosition;
    float fogFactor;
};

vertex LatticeVertexOut latticeVertex(LatticeVertexIn in [[stage_in]],
                                       constant LatticeUniforms &uniforms [[buffer(1)]])
{
    LatticeVertexOut out;

    float4 eyePosition4 = uniforms.modelViewMatrix * float4(in.position, 1.0);
    out.position = uniforms.projectionMatrix * eyePosition4;
    out.eyePosition = eyePosition4.xyz;
    out.eyeNormal = normalize(uniforms.normalMatrix * in.normal);
    out.color = in.color;
    out.uv = in.uv;
    out.texLayer = in.texLayer;

    float dist = length(eyePosition4.xyz);
    if (uniforms.fogEnabled != 0) {
        out.fogFactor = saturate((uniforms.fogEnd - dist) / max(uniforms.fogEnd - uniforms.fogStart, 0.0001));
    } else {
        out.fogFactor = 1.0;
    }

    return out;
}

fragment float4 latticeFragment(LatticeVertexOut in [[stage_in]],
                                 constant LatticeUniforms &uniforms [[buffer(1)]],
                                 texture2d_array<float> arrayTexture [[texture(0)]],
                                 texture2d<float> singleTexture [[texture(1)]],
                                 sampler textureSampler [[sampler(0)]])
{
    float3 normal = normalize(in.eyeNormal);

    // Base surface color/alpha, before lighting.
    float3 baseColor = in.color;
    float alpha = 1.0;

    if (uniforms.textureMode == 1) {
        // UV texture array — two layers, per-torus baked layer index
        // (matches the original's random texture_id[0]/[1] per torus).
        float4 sampled = arrayTexture.sample(textureSampler, in.uv, uint(round(in.texLayer)));
        if (uniforms.alphaOnly != 0) {
            alpha = sampled.r; // single-channel textures land in .r
        } else {
            baseColor = sampled.rgb;
        }
    } else if (uniforms.textureMode == 3) {
        // Single UV texture, no array (circuit/dough).
        float4 sampled = singleTexture.sample(textureSampler, in.uv);
        if (uniforms.alphaOnly != 0) {
            alpha = sampled.r;
        } else {
            baseColor = mix(in.color, sampled.rgb, sampled.a);
        }
    } else if (uniforms.textureMode == 2) {
        // Sphere-mapped reflection — classic GL_SPHERE_MAP formula,
        // computed here per-fragment (the original did this per-vertex
        // via texgen; per-fragment is strictly smoother, not different).
        float3 eyeDir = normalize(in.eyePosition);
        float3 r = reflect(eyeDir, normal);
        float m = 2.0 * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0) * (r.z + 1.0));
        float2 sphereUV = float2(r.x / m + 0.5, r.y / m + 0.5);
        float4 sampled = singleTexture.sample(textureSampler, sphereUV);
        if (uniforms.alphaOnly != 0) {
            alpha = sampled.r;
        } else {
            // Blend the reflection with this torus's own color
            const float reflectionStrength = 0.20;
            baseColor = mix(in.color, sampled.rgb, reflectionStrength);
            alpha = sampled.a;
        }
    }
    
    
    const float saturationBoost = 1.2;
    float luma = dot(baseColor, float3(0.2126, 0.7152, 0.0722));
    baseColor = mix(float3(luma), baseColor, saturationBoost);
    float3 lit = baseColor;
    if (uniforms.lightingEnabled != 0) {
        // Directional light, matching the original's GL_LIGHT0 with
        // position w=0 (directional) at (400, 300, 500), diffuse/specular
        // both full white, ambient off.
        float3 lightDir = normalize(float3(400.0, 300.0, 500.0));
        float3 viewDir = normalize(-in.eyePosition);
        float3 halfVec = normalize(lightDir + viewDir);

        float diffuseTerm = max(dot(normal, lightDir), 0.0);

        // Tight, bright highlight — reads as "shiny/metallic" on its own,
        // independent of how much environment reflection is mixed in above.
        // Higher exponent = smaller/sharper glint; intensity can exceed 1.0
        // for a "hot" highlight.
        float specularTerm = pow(max(dot(normal, halfVec), 0.0), 90.0) * 1.4;

        // Soft rim brightening — edges catching the light, another hallmark
        // of polished metal, also independent of reflectionStrength.
        float fresnel = pow(1.0 - max(dot(normal, viewDir), 0.0), 3.0) * 0.5;

        lit = baseColor * diffuseTerm + float3(1.0, 1.0, 1.0) * (specularTerm + fresnel);
    }

    float3 finalColor = mix(uniforms.fogColor.rgb, lit, in.fogFactor);
    return float4(finalColor, alpha);
}
