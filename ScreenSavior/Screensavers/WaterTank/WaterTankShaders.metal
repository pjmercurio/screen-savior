#include <metal_stdlib>
using namespace metal;

/// Must match `WaterTankUniforms` in WaterTankRenderer.swift.
/// Pixel coordinates are top-left origin, y down, throughout.
struct WaterTankUniforms {
    float2 size;          // drawable size in pixels
    float pt;             // pixels per point, so sizes look the same on any display
    float time;
    float surfaceY;       // resting water level, pixels from the top
    float agitation;      // 0 (calm) … 1 (stream pouring in): wave height
    float streamX;        // where the stream falls
    float streamTop;      // the stream's upper end (rises past 0 while pouring; falls away when it stops)
    float streamBottom;   // the stream's lower end (its falling head, or the surface)
    float streamWidth;    // pixels; 0 = no stream
    float impact;         // 0…1: how hard the stream is hitting the surface
    float tint;           // 0 = perfectly clear, 1 = noticeably blue-green
    float caustics;       // caustic light strength
    float spoutWidth;     // pixels: how wide the water leaves the notch (0 = no notch)
    float spoutY;         // pixels: the notch's bottom edge
    float pad2;
};

/// One bubble: xy center (pixels), z radius (pixels), w opacity.
struct WaterTankBubble {
    float4 shape;
};

/// The water surface's height at `x`: the resting level plus a few
/// travelling swells and the rings spreading from where the stream lands.
static float surfaceAt(float x, constant WaterTankUniforms &u) {
    float X = x / u.pt;
    float t = u.time;
    float swell = sin(X * 0.011 + t * 1.7) * 1.0 + sin(X * 0.023 - t * 2.3) * 0.6 + sin(X * 0.0047 + t * 0.9) * 1.6;
    float y = u.surfaceY + swell * (0.6 + 2.4 * u.agitation) * u.pt;
    float d = abs(x - u.streamX) / u.pt;
    y += u.impact * 5.0 * u.pt * sin(d * 0.09 - t * 9.0) * exp(-d / 160.0);
    return y;
}

/// Tileable caustic light pattern (after Dave Hoskins / joltz0r's "water caustics").
static float causticAt(float2 uv, float time) {
    float2 p = fmod(uv * 6.28318, 6.28318) - 250.0;
    float2 i = p;
    float c = 1.0;
    const float intensity = 0.005;
    for (int n = 0; n < 4; n++) {
        float t = time * (1.0 - (3.5 / float(n + 1)));
        i = p + float2(cos(t - i.x) + sin(t + i.y), sin(t - i.y) + cos(t + i.x));
        c += 1.0 / length(float2(p.x / (sin(i.x + t) / intensity), p.y / (cos(i.y + t) / intensity)));
    }
    c /= 4.0;
    c = 1.17 - pow(c, 1.4);
    return pow(abs(c), 8.0);
}

static float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), w.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), w.x), w.y);
}

struct FullScreenOut {
    float4 position [[position]];
};

vertex FullScreenOut waterTankFullScreenVertex(uint vid [[vertex_id]]) {
    float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    FullScreenOut out;
    out.position = float4(corners[vid], 0, 1);
    return out;
}

fragment float4 waterTankFragment(FullScreenOut in [[stage_in]],
                                  constant WaterTankUniforms &u [[buffer(0)]],
                                  texture2d<float> screenshot [[texture(0)]],
                                  texture2d<float> fishLayer [[texture(1)]],
                                  sampler linearSampler [[sampler(0)]])
{
    float2 p = in.position.xy;
    float pt = u.pt;
    float t = u.time;
    float surface = surfaceAt(p.x, u);
    float3 color;

    if (p.y >= surface) {
        // Underwater: the screen seen through clear, gently moving water.
        float depth = (p.y - surface) / pt;
        float2 P = p / pt;
        float2 wobble = float2(sin(P.y * 0.031 + t * 1.1 + P.x * 0.004) * 2.2 + sin(P.y * 0.012 - t * 0.7 + P.x * 0.009) * 1.6,
                               cos(P.x * 0.027 - t * 0.9 + P.y * 0.006) * 1.4);
        wobble *= 0.7 + 0.6 * u.agitation;
        // Just under the surface the waves bend the view more.
        float slope = (surfaceAt(p.x + pt, u) - surfaceAt(p.x - pt, u)) / (2.0 * pt);
        wobble += float2(slope * 18.0, 0) * exp(-depth / 40.0);
        float2 seenAt = (p + wobble * pt) / u.size;
        color = screenshot.sample(linearSampler, seenAt).rgb;
        // The fish swim between the glass and the screen behind.
        float4 fish = fishLayer.sample(linearSampler, seenAt);
        color = color * (1.0 - fish.a) + fish.rgb;

        // Clear water with a faint blue-green cast that deepens with depth.
        float3 waterColor = mix(float3(1.0), float3(0.74, 0.91, 0.96), u.tint);
        color *= pow(waterColor, float3(0.6 + depth / 500.0));
        color = mix(color, float3(0.70, 0.86, 0.92), u.tint * 0.06 * saturate(depth / 300.0));

        // Caustics dancing over everything, strongest near the surface.
        // Two layers at unrelated scales and angles, so the tile never shows:
        // light only gathers where both agree, in patches that drift about.
        float2 cp = (p + wobble * pt * 4.0) / pt;
        float2 rotated = float2(cp.x * 0.809 - cp.y * 0.588, cp.x * 0.588 + cp.y * 0.809);
        float c1 = causticAt(cp / 283.0, t * 0.41);
        float c2 = causticAt(rotated / 367.0 + float2(0.37, 0.71), t * 0.33 + 17.0);
        float patches = smoothstep(0.25, 0.85, noise(cp / 540.0 + float2(t * 0.031, -t * 0.023)));
        float caustic = sqrt(c1 * c2) * 1.6 * (0.25 + 0.75 * patches);
        color += float3(0.9, 0.97, 1.0) * caustic * 0.11 * u.caustics * (0.35 + 0.65 * exp(-depth / 500.0));

        // The underside of the surface: a silvery band of reflected light.
        color = mix(color, color * 0.6 + float3(0.85, 0.95, 1.0) * 0.45, exp(-depth / 3.5) * 0.6);
        color *= 1.0 - 0.18 * exp(-pow((depth - 5.0) / 2.5, 2.0));

        // Churned-up froth where the stream plunges in.
        float dx = abs(p.x - u.streamX) / pt;
        float churn = u.impact * exp(-pow(dx / (30.0 + depth * 0.35), 2.0)) * exp(-depth / 70.0);
        float froth = smoothstep(0.55, 0.85, noise(P * 0.18 + float2(0, t * 6.0)) * 0.6 + noise(P * 0.45 - float2(t * 2.0, t * 9.0)) * 0.5);
        color = mix(color, float3(0.95, 0.98, 1.0), saturate(churn * (0.3 + 0.9 * froth)) * 0.8);
    } else {
        color = screenshot.sample(linearSampler, p / u.size).rgb;
    }

    // The waterline itself: a bright meniscus.
    if (u.surfaceY < u.size.y + 4.0 * pt) {
        float line = exp(-pow((p.y - surface) / (1.1 * pt), 2.0));
        color = mix(color, float3(1.0), line * 0.55);
    }

    // The falling stream: a clear, wobbling column that bends what's behind it.
    if (u.streamWidth > 0.0 && p.y >= u.streamTop && p.y <= min(u.streamBottom, surface + 2.0 * pt)) {
        float Y = p.y / pt;
        float center = u.streamX + sin(Y * 0.021 + t * 7.0) * 1.2 * pt + sin(Y * 0.0063 - t * 3.0) * 1.8 * pt;
        float halfWidth = 0.5 * u.streamWidth * (0.88 + 0.12 * sin(Y * 0.09 - t * 28.0));
        // Thinner as it falls and speeds up; frayed at the very ends.
        float along = saturate((p.y - u.streamTop) / max(u.streamBottom - u.streamTop, 1.0));
        halfWidth *= 1.0 - 0.25 * along;
        // Out of the notch: the water leaves its whole lip and pinches in to a column.
        if (u.spoutWidth > 0.0) {
            float below = max(p.y - u.spoutY, 0.0) / pt;
            halfWidth = max(halfWidth, 0.5 * u.spoutWidth * exp(-below / 14.0) * (0.96 + 0.04 * sin(t * 23.0 + p.x * 0.3 / pt)));
        }
        float across = (p.x - center) / halfWidth;
        if (abs(across) < 1.0) {
            float n = across;
            float edgeSoftness = smoothstep(1.0, 0.8, abs(across));
            float3 seen = screenshot.sample(linearSampler, float2(center - n * halfWidth * 2.2, p.y + sin(Y * 0.05 - t * 30.0) * 2.0 * pt) / u.size).rgb;
            seen *= mix(float3(1.0), float3(0.82, 0.93, 0.98), 0.5);
            seen *= 1.0 - 0.6 * pow(abs(n), 3.0);
            float streak = exp(-pow((n + 0.4) / 0.13, 2.0)) * (0.45 + 0.3 * sin(Y * 0.12 - t * 35.0));
            float glint = exp(-pow((n - 0.55) / 0.09, 2.0)) * 0.3;
            float3 stream = seen + float3(1.0) * (streak + glint);
            color = mix(color, stream, edgeSoftness);
        }
    }

    return float4(saturate(color), 1);
}

struct BubbleOut {
    float4 position [[position]];
    float2 local;   // -1…1 across the bubble's quad
    float opacity;
};

vertex BubbleOut waterTankBubbleVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                       constant WaterTankUniforms &u [[buffer(0)]],
                                       constant WaterTankBubble *bubbles [[buffer(1)]])
{
    float2 corners[6] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(-1, 1), float2(1, -1), float2(1, 1) };
    float4 b = bubbles[iid].shape;
    float2 local = corners[vid];
    float2 p = b.xy + local * b.z * 1.15;
    BubbleOut out;
    out.position = float4(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2, 0, 1);
    out.local = local * 1.15;
    out.opacity = b.w;
    return out;
}

/// An air bubble: a bright rim, a nearly clear middle and a small glint.
/// Opacity above 1 marks a drop of water instead: a teardrop bead, darker
/// at the edge like a little lens, with a bright glint and a glow below.
fragment float4 waterTankBubbleFragment(BubbleOut in [[stage_in]])
{
    if (in.opacity > 1.5) {
        float2 q = in.local;
        // Narrower toward the top (y is down), so it reads as a drop.
        q.x *= 1.0 + 0.45 * max(-q.y, 0.0);
        float r = length(q);
        float aa = max(fwidth(r), 1e-3);
        float body = smoothstep(1.0 + aa, 1.0 - aa, r);
        float edge = smoothstep(0.45, 1.0, r) * body;
        float glint = exp(-dot(q - float2(-0.3, -0.25), q - float2(-0.3, -0.25)) / 0.035);
        float caustic = exp(-dot(q - float2(0.1, 0.55), q - float2(0.1, 0.55)) / 0.06);
        float3 rgb = float3(0.05, 0.10, 0.14) * edge * 0.5 + float3(1.0) * glint * 0.95
                   + float3(0.85, 0.95, 1.0) * caustic * 0.5 * body + float3(0.75, 0.88, 0.95) * body * 0.10;
        float alpha = saturate(body * 0.22 + edge * 0.35 + glint * 0.9);
        return float4(rgb, alpha);
    }
    float r = length(in.local);
    float aa = max(fwidth(r), 1e-3);
    float disc = smoothstep(1.0 + aa, 1.0 - aa, r);
    float rim = smoothstep(0.55, 1.0, r) * disc;
    float glint = exp(-dot(in.local - float2(-0.35, -0.4), in.local - float2(-0.35, -0.4)) / 0.04);
    float underGlow = exp(-dot(in.local - float2(0.25, 0.45), in.local - float2(0.25, 0.45)) / 0.08) * 0.35;
    float light = rim * 0.55 + glint * 0.9 + underGlow * disc;
    float alpha = saturate(rim * 0.45 + glint * 0.8 + disc * 0.06) * in.opacity;
    return float4(float3(0.92, 0.98, 1.0) * light * in.opacity, alpha);
}

// MARK: - Fish

/// Must match `WaterTankFishFrame` in WaterTankMeshFish.swift.
struct WaterTankFishFrame {
    float4x4 viewProjection;
    float4 lightDirection;   // xyz, toward the light
    float4 eye;              // xyz, w: time in seconds (for the caustics)
};

/// Must match `WaterTankFishObject` in WaterTankMeshFish.swift.
struct WaterTankFishObject {
    float4x4 model;
    float4 swim;             // tail sway (model units), wave phase, waves per body length, turn curl
    float4 color;            // multiplies the skin texture
    float4 fins;             // x: paired-fin flap (model units at the tip; only on parts that flap),
                             // y: gloss, z: how much median fins ripple (0: not at all),
                             // w: 1 for a solid fin sheet lit through from either side
};

struct WaterTankFishVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
    float2 uv       [[attribute(2)]];
};

struct WaterTankFishVertexOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float3 tangent;      // the model's +x and +y in world space, for the relief map
    float3 bitangent;
    float2 uv;
};

/// Sideways (model z) offset of the body at model x. Fish models face +x,
/// nose at x = 0.5, tail at −0.5: the head barely moves, the wave grows
/// toward the tail, and a turn curls the whole body toward it.
static float waterTankSway(float x, float4 swim) {
    float back = saturate((0.35 - x) / 0.85);
    float weight = pow(back, 1.6);
    float along = 0.5 - x;
    return swim.x * weight * sin(swim.y - swim.z * 6.28318 * along) + swim.w * along * along;
}

vertex WaterTankFishVertexOut waterTankFishVertex(WaterTankFishVertexIn in [[stage_in]],
                                                  constant WaterTankFishFrame &frame [[buffer(1)]],
                                                  constant WaterTankFishObject &object [[buffer(2)]]) {
    float3 p = in.position;
    float3 n = in.normal;
    // Paired fins swing out from the body and back, more toward their tips.
    if (object.fins.x != 0.0) {
        float reach = in.uv.x * in.uv.x;
        p.z += (p.z >= 0.0 ? 1.0 : -1.0) * object.fins.x * reach;
        p.x -= object.fins.x * 0.3 * reach;
    }
    // Median fins ripple along their outer edges, a wave running tailward.
    if (object.fins.z != 0.0) {
        float edge = saturate((abs(p.y) - 0.1) / 0.25) + saturate((-0.32 - p.x) / 0.15);
        p.z += 0.012 * object.fins.z * saturate(edge) * sin(object.swim.y * 0.8 + p.x * 24.0 + abs(p.y) * 15.0);
    }
    float sway = waterTankSway(p.x, object.swim);
    float slope = (waterTankSway(p.x + 0.01, object.swim) - waterTankSway(p.x - 0.01, object.swim)) / 0.02;
    p.z += sway;
    // Tilt the normal with the bend: the surface along x now runs (1, 0, slope).
    n = float3(n.x - slope * n.z, n.y, n.z + slope * n.x);

    WaterTankFishVertexOut out;
    float4 world = object.model * float4(p, 1.0);
    out.position = frame.viewProjection * world;
    out.world = world.xyz;
    out.normal = (object.model * float4(n, 0.0)).xyz;
    out.tangent = (object.model * float4(1.0, 0.0, slope, 0.0)).xyz;
    out.bitangent = (object.model * float4(0.0, 1.0, 0.0, 0.0)).xyz;
    out.uv = in.uv;
    return out;
}

fragment float4 waterTankFishFragment(WaterTankFishVertexOut in [[stage_in]],
                                      constant WaterTankFishFrame &frame [[buffer(1)]],
                                      constant WaterTankFishObject &object [[buffer(2)]],
                                      texture2d<float> skin [[texture(0)]],
                                      texture2d<float> relief [[texture(1)]],
                                      sampler skinSampler [[sampler(0)]]) {
    // Skins are premultiplied; so is the result (the pipeline blends with "one").
    float4 base = skin.sample(skinSampler, in.uv) * object.color;
    if (base.a < 0.02) discard_fragment();
    float3 albedo = base.rgb / base.a;
    float3 toEye = normalize(frame.eye.xyz - in.world);
    float3 n = normalize(in.normal);
    // Lit from whichever side faces the camera, so thin fins look right both ways.
    float3 l = frame.lightDirection.xyz;
    float facingLight = dot(n, l);
    if (dot(n, toEye) < 0.0) { n = -n; facingLight = -facingLight; }
    // A solid fin sheet is a thin membrane: light comes through it from
    // either side, so it never falls into the dark of an unlit back.
    if (object.fins.w > 0.0) facingLight = max(abs(facingLight), 0.55);
    // Surface relief (scales, rays): tilt the normal along the skin's x and y.
    float3 bump = relief.sample(skinSampler, in.uv).xyz * 2.0 - 1.0;
    float3 t = normalize(in.tangent - n * dot(n, in.tangent));
    float3 b = normalize(in.bitangent - n * dot(n, in.bitangent));
    n = normalize(n * max(bump.z, 0.2) + t * bump.x + b * bump.y);
    // Light from above through water: a soft wrapped key light, a brighter
    // sky above than the depths below, and a wet glossy sheen.
    float diffuse = saturate(facingLight * 0.65 + 0.35);
    float sky = mix(0.45, 1.0, n.y * 0.5 + 0.5);
    float3 h = normalize(l + toEye);
    float nh = max(dot(n, h), 0.0);
    float facing = saturate(dot(n, toEye));
    float fresnel = pow(1.0 - facing, 4.0);
    bool fin = base.a < 0.97;
    float gloss = fin ? 0.12 : object.fins.y;
    float3 c = albedo * (0.4 * sky + 0.78 * diffuse);
    // Fins glow a little with light coming through them from behind.
    if (fin) c += albedo * 0.35 * saturate(-facingLight);
    // Caustics: light focused by the rippling surface above, dancing over
    // whatever faces up.
    float time = frame.eye.w;
    float2 q = in.world.xz * 2.3;
    q += float2(sin(q.y * 1.3 + time * 0.7), cos(q.x * 1.1 - time * 0.6)) * 0.7;
    float wave = sin(q.x + time * 0.9) * sin(q.y - time * 0.7) + 0.6 * sin(q.x * 1.9 - time * 1.1) * sin(q.y * 2.2 + time * 0.8);
    float caustic = pow(saturate(wave * 0.5 + 0.35), 5.0) * 1.6;
    c += albedo * caustic * saturate(n.y * 0.8 + 0.25) * 0.55;
    // Wet highlights: a tight one, a soft broad one, scaled by gloss (the
    // eyes' corneas get the sharpest).
    float sharp = mix(110.0, 400.0, saturate(gloss - 1.0));
    c += min(gloss, 1.6) * (pow(nh, sharp) * 0.45 + pow(nh, 16.0) * 0.05) * float3(1.0, 1.0, 0.97);
    // A faint oil-on-water iridescence at grazing angles.
    float3 sheen = 0.5 + 0.5 * cos(6.28318 * (facing * 1.3 + float3(0.0, 0.33, 0.67)));
    c += min(gloss, 1.0) * fresnel * (0.16 * float3(0.75, 0.88, 1.0) + 0.1 * sheen);
    return float4(c * base.a, base.a);
}
