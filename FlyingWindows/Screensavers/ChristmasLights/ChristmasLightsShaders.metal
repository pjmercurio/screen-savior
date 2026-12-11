#include <metal_stdlib>
using namespace metal;

/// Must match `ChristmasLightsUniforms` in ChristmasLightsRenderer.swift.
struct ChristmasLightsUniforms {
    float2 size;          // drawable size in pixels
    float dim;            // how bright the screenshot stays (1 = undimmed)
    float glow;           // light strength multiplier
    float glowRadius;     // pixels
    float glassLength;    // pixels
    uint bulbCount;
    float visibility;     // cord + sockets + bulbs, 0…1 (fades in and out)
    uint style;           // 0: C9 glass, 1: tomato, 2: mini, 3: icicle (minis), 4: faceted globe
    uint clearGlass;      // soft white: clear glass, warm filaments
};

/// Must match `ChristmasLightsBulb` in ChristmasLightsRenderer.swift.
struct ChristmasLightsBulb {
    float4 light;   // xy: where the light comes from; zw: unit axis toward the tip
    float4 color;   // rgb; a: brightness 0…1
    float4 glass;   // xy: where the glass starts
};

// Pixel coordinates are top-left origin, y down, throughout.

/// Sum of every bulb's light falling on pixel `p`.
static float3 lightAt(float2 p, constant ChristmasLightsBulb *bulbs, constant ChristmasLightsUniforms &u) {
    float3 total = float3(0);
    float inverseRadius2 = 1.0 / (u.glowRadius * u.glowRadius);
    for (uint i = 0; i < u.bulbCount; i++) {
        float2 d = p - bulbs[i].light.xy;
        float d2 = dot(d, d) * inverseRadius2;
        if (d2 > 900.0) continue;  // under 1/900² of full strength: skip
        float q = 1.0 + d2;
        total += bulbs[i].color.rgb * (bulbs[i].color.a / (q * q));
    }
    return total * u.glow * 0.8;
}

struct FullScreenOut {
    float4 position [[position]];
};

vertex FullScreenOut christmasLightsFullScreenVertex(uint vid [[vertex_id]]) {
    float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    FullScreenOut out;
    out.position = float4(corners[vid], 0, 1);
    return out;
}

/// The screen at pixel `p` as it shows under the lights: the screenshot
/// dimmed, the bulbs' light multiplying what's there (like light falling on
/// a surface), plus a little added color so the glow still shows over black.
static float3 litBackground(float2 p, constant ChristmasLightsUniforms &u, constant ChristmasLightsBulb *bulbs,
                            texture2d<float> screenshot, sampler linearSampler) {
    float3 background = screenshot.sample(linearSampler, p / u.size).rgb;
    float3 light = lightAt(p, bulbs, u);
    return saturate(background * u.dim + background * light * 0.75 + light * 0.06);
}

fragment float4 christmasLightsBackgroundFragment(FullScreenOut in [[stage_in]],
                                                  constant ChristmasLightsUniforms &u [[buffer(0)]],
                                                  constant ChristmasLightsBulb *bulbs [[buffer(1)]],
                                                  texture2d<float> screenshot [[texture(0)]],
                                                  sampler linearSampler [[sampler(0)]])
{
    return float4(litBackground(in.position.xy, u, bulbs, screenshot, linearSampler), 1);
}

/// The cord and sockets (pre-drawn, premultiplied), also lit by the bulbs.
fragment float4 christmasLightsStringFragment(FullScreenOut in [[stage_in]],
                                              constant ChristmasLightsUniforms &u [[buffer(0)]],
                                              constant ChristmasLightsBulb *bulbs [[buffer(1)]],
                                              texture2d<float> string [[texture(0)]],
                                              sampler linearSampler [[sampler(0)]])
{
    float2 p = in.position.xy;
    float4 c = string.sample(linearSampler, p / u.size);
    float3 light = lightAt(p, bulbs, u);
    return float4(c.rgb * (0.45 + 1.1 * light), c.a) * u.visibility;
}

struct BulbOut {
    float4 position [[position]];
    float2 local;               // x: along the glass (0 = socket, 1 = tip), y: across; in glass lengths
    float4 color;
    float2 axis [[flat]];       // screen direction toward the tip (y down)
};

vertex BulbOut christmasLightsBulbVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                         constant ChristmasLightsUniforms &u [[buffer(0)]],
                                         constant ChristmasLightsBulb *bulbs [[buffer(1)]])
{
    float2 corners[6] = { float2(-0.6, -1.1), float2(1.6, -1.1), float2(-0.6, 1.1),
                          float2(-0.6, 1.1), float2(1.6, -1.1), float2(1.6, 1.1) };
    ChristmasLightsBulb bulb = bulbs[iid];
    float2 local = corners[vid];
    float2 axis = bulb.light.zw;
    float2 across = float2(-axis.y, axis.x);
    float2 p = bulb.glass.xy + (axis * local.x + across * local.y) * u.glassLength;

    BulbOut out;
    out.position = float4(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2, 0, 1);
    out.local = local;
    out.color = bulb.color;
    out.axis = axis;
    return out;
}

/// Distance from `p` to the segment `a`–`b`.
static float segmentDistance(float2 p, float2 a, float2 b) {
    float2 ab = b - a;
    float h = saturate(dot(p - a, ab) / dot(ab, ab));
    return length(p - a - ab * h);
}

static float2 hash2(float2 p) {
    p = float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)));
    return fract(sin(p) * 43758.5453);
}

/// Facets on a globe's surface: a Voronoi pattern over the sphere's
/// longitude/latitude. Returns the facet's random tilt (xy) and, in z, how
/// close this point is to a facet edge (0 on the edge, 1 well inside).
static float3 globeFacets(float longitude, float latitude) {
    float2 p = float2(longitude, latitude) * 3.0;
    float2 cell = floor(p);
    float f1 = 9.0, f2 = 9.0;
    float2 nearest = float2(0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            float2 c = cell + float2(i, j);
            float2 site = c + 0.15 + 0.7 * hash2(c);
            float d = length(p - site);
            if (d < f1) { f2 = f1; f1 = d; nearest = c; }
            else if (d < f2) { f2 = d; }
        }
    }
    float2 tilt = (hash2(nearest + 17.0) - 0.5) * 0.7;
    return float3(tilt, smoothstep(0.0, 0.18, f2 - f1));
}

/// The green calyx on top of a tomato bulb, seen from the side: five
/// pointed, slightly curling sepals splayed out from the stem over the
/// tomato's shoulders. Returns coverage (0…1); `shade` gets how much each
/// point faces the light.
static float tomatoCalyx(float2 p, float aa, thread float &shade) {
    const float2 stem = float2(0.075, 0.0);
    // Angle from the axis (0 points down the tomato), length, width.
    const float3 sepals[5] = { float3(-1.38, 0.50, 0.085), float3(1.32, 0.52, 0.085),
                               float3(-0.62, 0.34, 0.075), float3(0.70, 0.36, 0.075),
                               float3(0.05, 0.22, 0.07) };
    float coverage = 0.0;
    shade = 0.0;
    for (int i = 0; i < 5; i++) {
        float angle = sepals[i].x;
        float2 dir = float2(cos(angle), sin(angle));
        float2 d = p - stem;
        float along = dot(d, dir) / sepals[i].y;
        float across = dot(d, float2(-dir.y, dir.x));
        // Droop: the tips bend back toward the tomato's surface.
        across -= sign(angle) * 0.10 * along * along * sepals[i].y * step(0.3, abs(angle));
        float h = saturate(along);
        float width = sepals[i].z * pow(1.0 - h, 0.85) * smoothstep(-0.25, 0.15, along);
        float edge = width - abs(across);
        float m = smoothstep(-aa, aa, edge) * step(-0.1, along) * step(along, 1.0);
        if (m > coverage) {
            coverage = m;
            // A crease down the middle of each sepal, lighter at the tip.
            shade = 0.55 + 0.35 * (across / max(width, 1e-3)) * sign(angle + 1e-3) + 0.25 * h;
        }
    }
    // The stub of stem showing above the sepals.
    float stemEdge = 0.035 - segmentDistance(p, float2(-0.02, 0.0), stem + float2(0.02, 0.0));
    float stemMask = smoothstep(-aa, aa, stemEdge);
    if (stemMask > coverage) { coverage = stemMask; shade = 0.5; }
    return coverage;
}

/// A C9 incandescent bulb in clear colored glass: lit from within by a
/// white-hot zigzag filament (with its support wires and glass bead), the
/// glass a deep saturated color — brightest around the filament, darker
/// toward the tip and edges — see-through when off, with a long soft
/// reflection down one side, bright glass edges, and a sharp glint.
fragment float4 christmasLightsBulbFragment(BulbOut in [[stage_in]],
                                            constant ChristmasLightsUniforms &u [[buffer(0)]],
                                            constant ChristmasLightsBulb *bulbs [[buffer(1)]],
                                            texture2d<float> screenshot [[texture(0)]],
                                            sampler linearSampler [[sampler(0)]])
{
    float t = in.local.x, s = in.local.y;
    float brightness = in.color.a;
    float3 hue = in.color.rgb;
    bool tomato = u.style == 1;
    bool mini = u.style == 2 || u.style == 3;
    bool globe = u.style == 4;
    // Globes are LEDs behind faceted plastic: soft white just makes them warm white.
    bool clearGlass = u.clearGlass != 0 && !globe;

    // Shape: how far inside the glass (edge), its half-width here, and the
    // surface normal in bulb space (x along the axis, y across, z out).
    float edge, halfWidth, filamentT;
    float3 nLocal;
    float ribs = 0.0;
    float facetShade = 1.0;
    if (tomato) {
        // A squat, gently lobed globe, wider than it is long, dimpled
        // where the stem goes in.
        const float2 center = float2(0.47, 0.0);
        const float2 radii = float2(0.42, 0.55);
        float2 e = (float2(t, s) - center) / radii;
        float rho = length(e);
        float theta = atan2(e.y, e.x);
        float lobes = 1.0 + 0.016 * cos(6.0 * theta) + 0.012 * cos(4.0 * theta) - 0.11 * pow(max(0.0, -cos(theta)), 14.0);
        edge = (lobes - rho) * radii.x;
        float2 unit = e / lobes;
        float nz = sqrt(max(0.0, 1.0 - dot(unit, unit)));
        halfWidth = radii.y * lobes * sqrt(max(0.0, 1.0 - min(unit.x * unit.x, 1.0)));
        // Ribs running from the stem to the blossom end.
        float longitude = atan2(unit.y, nz);
        ribs = cos(5.0 * longitude) * sqrt(max(0.0, 1.0 - unit.x * unit.x));
        nLocal = normalize(float3(unit.x * radii.y / radii.x, unit.y + 0.12 * ribs * nz, nz));
        filamentT = 0.47;
    } else if (globe) {
        // A ball of faceted plastic, like a berry, with a short neck into the base.
        const float2 center = float2(0.5, 0.0);
        const float radius = 0.46;
        float2 e = (float2(t, s) - center) / radius;
        float rho = length(e);
        float neckEdge = 0.11 - abs(s);
        edge = max((1.0 - rho) * radius, t < 0.2 ? min(neckEdge, t) : -1.0);
        float nz = sqrt(max(0.0, 1.0 - min(dot(e, e), 1.0)));
        halfWidth = radius * sqrt(max(0.0, 1.0 - min(e.x * e.x, 1.0)));
        float3 facet = globeFacets(atan2(e.y, nz), asin(clamp(e.x, -1.0, 1.0)));
        ribs = facet.z * 2.0 - 1.0;
        facetShade = 0.82 + 0.36 * fract((facet.x + 0.35) * 7.3 + (facet.y + 0.35) * 3.1);
        nLocal = normalize(float3(e.x + facet.x * nz, e.y + facet.y * nz, nz + 0.05));
        filamentT = 0.5;
    } else if (mini) {
        // A slim glass cylinder with a domed end and a little sealing tip.
        const float radius = 0.14, domeStart = 0.78, domeLength = 0.13;
        const float tipRadius = 0.04, tipCenter = 0.955;
        float2 e = float2(max(t - domeStart, 0.0) / domeLength, s / radius);
        float bodyEdge = (1.0 - length(e)) * radius;
        float2 tipOffset = float2(max(t - tipCenter, 0.0), s);
        float tipEdge = (t > domeStart + 0.05) ? tipRadius - length(tipOffset) : -1.0;
        edge = max(bodyEdge, tipEdge);
        if (bodyEdge >= tipEdge) {
            halfWidth = radius * sqrt(max(0.0, 1.0 - min(e.x * e.x, 1.0)));
            float qn = clamp(s / max(halfWidth, 1e-4), -1.0, 1.0);
            float ex = e.x * radius / domeLength;
            nLocal = normalize(float3(ex * 1.4, qn * sqrt(max(0.0, 1.0 - e.x * e.x)), sqrt(max(0.0, 1.0 - qn * qn)) * sqrt(max(0.0, 1.0 - e.x * e.x)) + 1e-3));
        } else {
            halfWidth = tipRadius;
            float2 d = float2(tipOffset.x, s) / tipRadius;
            nLocal = normalize(float3(d.x, d.y, sqrt(max(0.0, 1.0 - min(dot(d, d), 1.0)))));
        }
        filamentT = 0.5;
    } else {
    // Profile: widest a third of the way along, a slightly narrower neck at
    // the socket, tapering almost straight to a rounded point.
    const float widest = 0.32;
    const float maxHalfWidth = 0.27;
    bool baseSide = t < widest;
    float span = baseSide ? 0.5 : 1.0 - widest;
    float k = (t - widest) / span;
    float power = baseSide ? 2.0 : 1.3;
    float inside = max(1e-4, 1.0 - pow(abs(k), power));
    float halfWidth = maxHalfWidth * sqrt(inside);
    float slope = -maxHalfWidth * 0.5 / sqrt(inside) * power * pow(max(abs(k), 1e-4), power - 1.0) * sign(k) / span;
    slope = clamp(slope, -3.0, 3.0);

    // Also bounded by the tip, so nothing leaks out past it along the axis.
    edge = min(halfWidth - abs(s), 1.0 - t);
    // Surface normal of the bulb (a surface of revolution).
    float qr = clamp(s / max(halfWidth, 1e-4), -1.0, 1.0);
    nLocal = normalize(float3(-slope, qr, sqrt(max(0.0, 1.0 - qr * qr))));
    filamentT = 0.4;
    }
    float aa = max(fwidth(edge), 1e-4);
    float mask = smoothstep(-aa, aa, edge) * smoothstep(-0.01, 0.01, t);

    float leafShade = 0.0;
    float leaf = tomato ? tomatoCalyx(float2(t, s), max(fwidth(t), 1e-4), leafShade) : 0.0;

    float2 fromFilament = float2(t - filamentT, s);
    float halo = exp(-dot(fromFilament, fromFilament) / (0.5 * 0.5)) * 0.22 * brightness * u.glow;
    if (mask <= 0.0 && leaf <= 0.0) {
        return float4(hue * halo, 0) * u.visibility;
    }

    float q = clamp(s / max(halfWidth, 1e-4), -1.0, 1.0);
    float2 axis = in.axis;
    float2 across = float2(-axis.y, axis.x);
    float3 n = normalize(float3(axis * nLocal.x + across * nLocal.y, nLocal.z));
    float3 view = float3(0, 0, 1);
    float facing = max(n.z, 0.0);
    float rim = 1.0 - facing;

    // Light from up and to the left (screen y is down); which side of the bulb faces it.
    float3 keyLight = normalize(float3(-0.45, -0.65, 0.62));
    float side = dot(across, keyLight.xy) > 0.0 ? 1.0 : -1.0;

    // See-through: the lit screen behind, shifted like a lens would, tinted
    // by clear colored glass — deeper toward the edges.
    float2 p = in.position.xy;
    float2 refracted = p - n.xy * halfWidth * u.glassLength * 0.9;
    float3 behind = litBackground(refracted, u, bulbs, screenshot, linearSampler);
    float thickness = 1.0 / max(facing, 0.3);
    float3 tint = pow(mix(hue, float3(1), 0.08), float3(1.0 + 0.8 * thickness));
    float3 transmitted = behind * tint * 0.9;

    // The filament: a zigzag across the middle of the bulb, held by two
    // support wires from a small glass bead at the base.
    float2 local = float2(t - (filamentT - 0.4), s);
    float2 zig[6] = { float2(0.36, -0.13), float2(0.46, -0.078), float2(0.36, -0.026),
                      float2(0.46, 0.026), float2(0.36, 0.078), float2(0.46, 0.13) };
    if (mini) {
        // A short tight coil across the middle of the slim bulb.
        for (int i = 0; i < 6; i++) {
            zig[i] = float2(0.4 + ((i & 1) ? 0.025 : -0.025), -0.05 + 0.02 * float(i));
        }
    }
    float filamentDistance = 1e3;
    for (int i = 0; i < 5; i++) {
        filamentDistance = min(filamentDistance, segmentDistance(local, zig[i], zig[i + 1]));
    }
    float wireBase = mini ? 0.03 - (filamentT - 0.4) : 0.05;
    float wireDistance = min(segmentDistance(local, float2(wireBase, -0.035), zig[0]),
                             segmentDistance(local, float2(wireBase, 0.035), zig[5]));
    float bead = exp(-dot(local - float2(0.06, 0.0), local - float2(0.06, 0.0)) / (0.045 * 0.045));
    if (tomato) {
        // Tomato glass is lightly frosted: the filament and its wires blur
        // into a soft hot spot instead of showing sharp.
        bead *= 0.3;
    }
    float pixel = max(fwidth(t), 1e-4);  // keep the thin wires visible at small sizes
    if (globe) {
        // LEDs: no filament or wires to see.
        filamentDistance = 1e3;
        wireDistance = 1e3;
        bead = 0.0;
    }
    float frost = tomato ? 3.5 : 1.0;
    float filamentCore = exp(-pow(filamentDistance / max(0.007 * frost, pixel * 0.8), 2.0)) / frost;
    float filamentGlow = exp(-pow(filamentDistance / (0.06 * frost), 2.0));
    float wire = exp(-pow(wireDistance / max(0.0045 * frost, pixel * 0.7), 2.0)) / frost;

    // Off: the filament and wires show as fine dark lines through the glass.
    transmitted *= 1.0 - (0.55 * filamentCore + 0.4 * wire) * (1.0 - brightness);
    transmitted = mix(transmitted, transmitted + 0.12, bead * 0.5);

    // On: the glass glows its own deep color, strongest around the filament
    // and fading toward the tip, with the filament white-hot in the middle.
    float2 fromCenter = float2((t - filamentT - 0.01) * 0.8, s);
    float nearFilament = exp(-dot(fromCenter, fromCenter) / (0.22 * 0.22));
    float bodyLight = (0.3 + 0.55 * pow(facing, 1.2)) * smoothstep(0.0, 0.12, t) + 0.9 * nearFilament + 0.15 * smoothstep(0.7, 0.97, t);
    float3 glow = hue * bodyLight
                + mix(hue, float3(1.0, 0.92, 0.75), 0.5) * filamentGlow * 1.1
                + float3(1.0, 0.95, 0.85) * filamentCore * 1.6
                + hue * wire * 0.5
                + mix(hue, float3(1), 0.4) * bead * 0.25;
    if (tomato) {
        // Frosted glass scatters the light: an even glow, darker in the
        // creases between the lobes.
        glow = mix(glow, hue * (0.75 + 0.5 * nearFilament), 0.35) * (0.88 + 0.12 * ribs);
        transmitted = mix(transmitted, hue * dot(behind, float3(0.33)) * 0.6, 0.5);
    }
    if (globe) {
        // The faceted plastic glows evenly, each facet a slightly different
        // brightness, edges between them catching more light, a hot core.
        float facetBrightness = facetShade;
        glow = hue * (0.8 + 0.5 * nearFilament) * facetBrightness * (0.8 + 0.3 * (1.0 - (ribs * 0.5 + 0.5)))
             + mix(hue, float3(1), 0.6) * nearFilament * 0.35;
        transmitted = mix(transmitted, hue * dot(behind, float3(0.33)) * 0.7, 0.6) * (0.75 + 0.25 * (ribs * 0.5 + 0.5));
    }
    if (clearGlass) {
        // Clear glass: the glass itself barely glows; the light is the
        // filament, its wires and the warm haze right around them.
        glow = hue * (0.18 * bodyLight + 0.9 * nearFilament)
             + float3(1.0, 0.93, 0.8) * (filamentGlow * 1.3 + filamentCore * 2.0)
             + hue * wire * 0.9 * brightness + float3(0.25, 0.4, 0.25) * bead * 0.4;
        transmitted = behind * mix(float3(1), hue, 0.12) * 0.95 * (1.0 - 0.6 * wire * (1.0 - brightness));
    }
    // Light caught in the glass edges.
    glow += mix(hue, float3(1), 0.35) * pow(rim, 3.0) * 0.45;
    float3 emitted = glow * brightness * 0.8;

    // Reflections of the room: Fresnel at the rim, a long soft window
    // reflection down the lit side, a sharp glint and a small one opposite.
    float fresnel = 0.04 + 0.96 * pow(rim, 5.0);
    float3 reflected = reflect(-view, n);
    float3 fillLight = normalize(float3(0.6, 0.55, 0.58));
    float key = max(dot(reflected, keyLight), 0.0);
    float environment = 0.08 + 0.45 * pow(key, 4.0);
    float3 color = mix(transmitted, float3(environment), fresnel) + emitted * (1.0 - 0.5 * fresnel);

    float band = exp(-pow((q - 0.58 * side) / 0.17, 2.0)) * smoothstep(0.06, 0.25, t) * smoothstep(0.92, 0.55, t);
    color += float3(1.0) * band * (tomato ? 0.18 : globe ? 0.08 : 0.32);
    color += float3(1.0) * (pow(key, 110.0) * 2.6 + pow(key, 20.0) * 0.3);
    color += float3(1.0) * pow(max(dot(reflected, fillLight), 0.0), 80.0) * 0.8;

    color = color * mask + hue * halo * (1.0 - mask);
    float alpha = mask;

    if (leaf > 0.0) {
        // The calyx: waxy green, lit by the room and, from underneath, by
        // the bulb shining through its thin edges.
        float3 green = float3(0.16, 0.40, 0.10);
        float3 lit = litBackground(p, u, bulbs, screenshot, linearSampler);
        float roomLight = 0.35 + 0.65 * dot(lit, float3(0.33));
        float3 leafColor = green * leafShade * roomLight
                         + mix(green, float3(0.6, 0.9, 0.3), 0.3) * brightness * 0.35 * (1.0 - leafShade * 0.6);
        color = mix(color, leafColor, leaf);
        alpha = max(alpha, leaf);
    }
    return float4(color, alpha) * u.visibility;
}
