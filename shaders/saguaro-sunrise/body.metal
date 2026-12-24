// Saguaro Sunrise — original Holodeck landscape illustration and animation.
// Analytic 2D shapes, value noise and hashed instances; no external assets.
// A Sonoran Desert dawn: stars and a crescent moon fade over layered ranges,
// high cloud catches the light from below, and the sun climbs out of a saddle
// behind backlit saguaros, an ocotillo and a prickly pear.
// Players that supply the local sun show the real sky: the sun's limb meets
// the ridge at local sunrise, the disc climbs through the day and sinks back
// into the saddle at sunset, and the desert goes dark under the stars.
// Elsewhere one dawn lasts 240 seconds and dissolves into the next, and
// playback opens on the sun's first edge.
// Saguaros wear knitted mittens and tan cowboy hats, drawn analytically.
// Colours are authored display-referred and converted to linear at the end.

constant float ssLoop = 240.0;     // seconds from one dawn to the next
constant float ssFade = 24.0;      // dissolve from full morning back to twilight
constant float ssStart = 100.0;    // scene time shown at time 0: the sun's limb on the ridge
constant float ssSunR = 0.034;
constant float ssSaddle = 0.21;    // bearing of the gap the sun rises through
constant float ssCrest = -0.028;   // height of the skyline in that gap: the ranges, sampled at ssSaddle
constant float ssPeaks = 0.19;     // no range reaches this high
constant float ssNoon = 0.43;      // the real sun's height above the crest levels off here

struct ShaderEnvironmentUniforms {
    float daySeconds;
    float yearFraction;
    float sunAltitude;
    float sunAzimuth;
};

struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

// Prickly pear pads in units of the clump's height: xy centre, zw radii.
constant float4 ssPads[10] = {
    float4(0.00, 0.20, 0.17, 0.22), float4(-0.30, 0.17, 0.15, 0.20), float4(0.33, 0.15, 0.16, 0.19),
    float4(-0.14, 0.52, 0.14, 0.19), float4(0.20, 0.50, 0.15, 0.20), float4(-0.47, 0.44, 0.12, 0.16),
    float4(0.52, 0.40, 0.12, 0.15), float4(0.05, 0.82, 0.12, 0.16), float4(0.36, 0.78, 0.10, 0.13),
    float4(-0.30, 0.80, 0.10, 0.13)
};
constant float ssPadTilt[10] = {0.0, 0.44, -0.35, 0.26, -0.44, 0.70, -0.79, -0.09, -0.52, 0.44};

struct SsDawn {
    float2 sun;     // centre of the sun's disc
    float first;    // twilight: 0 with the sun far below the ridge, 1 as its limb appears
    float up;       // share of the disc that has cleared the ridge
    float day;      // 0 at sunrise, 1 in full morning light
    float night;    // 0 through twilight and day, 1 once the sky is fully dark
    float2 wheel;   // how far the clock has carried the star field
};

// Coverage of a shape from its signed distance (negative inside).
static float ssFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

// Offset of p from the nearest point of segment ab.
static float2 ssSegOff(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
}

// Direction of v, safe where v vanishes.
static float2 ssDir(float2 v) { return v / max(length(v), 1e-5); }

static float2 ssTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Adds display-referred light without clipping.
static float3 ssScreen(float3 base, float3 glow) {
    return 1.0 - (1.0 - base) * (1.0 - clamp(glow, 0.0, 1.0));
}

// Backlight colour by strength: faint light stays a deep orange instead of
// thinning to khaki, and only the brightest edges reach the full glow.
static float3 ssEmber(float3 glow, float amount) {
    return mix(glow * float3(1.0, 0.52, 0.22), glow, clamp(amount, 0.0, 1.0));
}

// A colour as it looks after dark: its lightness kept, with the highlights
// compressed, and its hue gone to moonlit blue. amount is 0 for the colour as
// given and 1 for full night.
static float3 ssNightfall(float3 c, float amount) {
    float light = dot(c, float3(0.30, 0.50, 0.20));
    return mix(c, float3(0.36, 0.50, 0.95) * (0.04 + 1.25 * light / (1.0 + 0.9 * light)), amount);
}

// Wool and felt after dark: dimmer than the sky, with a trace of their dye.
static float3 ssWorn(float3 c, float night) {
    return ssNightfall(c, 0.85 * night) * (1.0 - 0.45 * night);
}

// Blends a colour through twilight, sunrise and full morning. Twilight
// colours sink into night with the sun far below the horizon.
static float3 ssKey(SsDawn dawn, float3 twilight, float3 sunrise, float3 morning) {
    return mix(mix(ssNightfall(twilight, dawn.night), sunrise, dawn.first), morning, dawn.day);
}

// Ridged profile in 0..1: sharp crests of uneven height over rounded passes.
static float ssCrags(float x, float seed) {
    float swell = noise2(float2(x * 0.5 + 1.7, seed + 2.2));
    float a = 1.0 - abs(2.0 * noise2(float2(x * 1.9, seed)) - 1.0);
    float b = 1.0 - abs(2.0 * noise2(float2(x * 5.3 + 3.1, seed + 4.3)) - 1.0);
    float c = 1.0 - abs(2.0 * noise2(float2(x * 13.7, seed + 8.9)) - 1.0);
    float d = noise2(float2(x * 37.0, seed + 12.1));
    return (0.30 + 0.70 * swell) * (0.52 * a + 0.26 * b * (0.4 + 0.6 * a) + 0.13 * c + 0.05 * d);
}

// A pale range on the horizon, low enough to leave the saddle open.
static float ssHorizonRidge(float x) {
    float gap = exp(-(x - ssSaddle) * (x - ssSaddle) / 0.060);
    return -0.050 + 0.17 * ssCrags(x * 0.8 + 5.0, 41.0) * (1.0 - 0.8 * gap);
}

static float ssFarRidge(float x) {
    float gap = exp(-(x - ssSaddle) * (x - ssSaddle) / 0.020);
    return -0.060 + 0.25 * ssCrags(x * 1.15 + 2.0, 11.0) * (1.0 - 0.65 * gap);
}

// The nearer range is cut off into mesas where it would climb highest.
static float ssMidRidge(float x) {
    float gap = exp(-(x - ssSaddle) * (x - ssSaddle) / 0.050);
    float h = ssCrags(x * 1.9 + 7.0, 23.0);
    h = min(h, 0.44) + 0.15 * max(h - 0.44, 0.0);
    return -0.125 + 0.19 * h * (1.0 - 0.6 * gap);
}

static float ssNearRidge(float x) {
    return -0.185 + 0.040 * noise2(float2(x * 2.2 + 3.0, 31.0)) + 0.012 * noise2(float2(x * 7.0, 37.0));
}

// Top of the foreground rise, with brittlebush mounds and tufts of grass.
static float ssFrontGround(float x) {
    float y = -0.440 + 0.020 * noise2(float2(x * 2.1 + 4.0, 51.0)) + 0.006 * noise2(float2(x * 9.0, 57.0));
    float cell = x / 0.13, id = floor(cell), f = fract(cell) - 0.5;
    float h = hash21(float2(id, 61.0));
    float c = f - 0.25 * (fract(h * 5.1) - 0.5), w = 0.16 + 0.18 * fract(h * 3.3);
    float dome = sqrt(max(1.0 - c * c / (w * w), 0.0));
    float bush = step(0.30, h) * (0.014 + 0.026 * fract(h * 7.7)) * dome * (0.75 + 0.5 * noise2(float2(x * 55.0, 63.0)));
    float grass = noise2(float2(x * 90.0, 67.0));
    return y + bush + 0.004 * grass * grass;
}

// Creosote dotted over the flat, one bush to a cell. flat is the distance
// below the far edge of the flat. Rows are evenly spaced in log depth and
// each row's columns scale with its depth, so bushes shrink into the distance
// yet stay upright and round. Returns coverage in x and the lit crown in y.
static float2 ssScrub(float2 p, float flat) {
    float v = 6.0 * log(flat + 0.035);
    float row = floor(v);
    float u = 4.0 * p.x * exp(-(row + 0.5) / 6.0) + 3.7 * hash21(float2(row, 5.0));
    float2 l = float2(fract(u), fract(v)) - 0.5;
    float h = hash21(float2(floor(u), row) + 71.0), k = fract(h * 13.7);
    float2 rad = float2(0.20, 0.30) * (0.50 + 0.65 * k);
    float2 e = (l - (0.5 - rad) * (2.0 * float2(fract(h * 5.3), fract(h * 9.1)) - 1.0)) / rad;
    e.y = e.y > 0.0 ? -1.8 * e.y : -e.y;         // up is positive; the base is squashed flat
    float d = length(e);
    float bush = step(0.38, h) * (1.0 - smoothstep(0.72, 1.0, d));
    return float2(bush, bush * smoothstep(0.30, 0.90, d) * smoothstep(-0.1, 0.7, e.y / max(d, 1e-4)));
}

// Fading stars as additive RGB light. Adapted from the library's
// layered-stars recipe: one fixed layer, varied sizes and a slow twinkle.
static float3 ssStars(float2 p, float tau) {
    float2 g = p * 30.0;
    float2 cell = floor(g), local = fract(g) - 0.5;
    float seed = hash21(cell + 19.0);
    float2 offset = float2(hash21(cell + 8.3), hash21(cell + 3.1)) * 0.6 - 0.3;
    float dist = length(local - offset);
    float star = exp(-dist * dist * mix(500.0, 1600.0, fract(seed * 13.3))) * step(0.66, seed);
    float twinkle = 0.65 + 0.35 * sin(tau * (0.9 + 2.0 * fract(seed * 31.7)) + seed * 50.0);
    return mix(float3(0.62, 0.76, 1.0), float3(1.0, 0.88, 0.66), fract(seed * 7.3)) * star * twinkle;
}

// Density of the high cloud deck. The deck is a plane seen from below, so
// its streaks run along the wind and bunch up toward the horizon.
static float ssCloud(float2 p, float tau) {
    float lift = max(p.y + 0.17, 0.02);
    float2 q = float2(0.52 * p.x / lift + 0.010 * tau, 1.35 / lift);
    q.x += 0.35 * q.y;
    q += 0.55 * float2(noise2(q * 0.7 + 11.0), noise2(q * 0.7 + 27.0));
    return fbm(q) * (0.72 + 0.56 * noise2(q * 0.23 + 40.0));
}

// Shafts of light fanning out from the sun; returns a mask in 0..1. Adapted
// from the library's god-rays recipe for a source inside the frame: the
// pattern is noise over the bearing from the sun, with its seam pointing down.
static float ssRays(float2 s, float tau) {
    if (dot(s, s) < 1e-10) return 0.0;     // the centre of the disc has no bearing
    float bearing = atan2(s.x, s.y);
    float n = 0.6 * noise2(float2(bearing * 2.6 + 0.010 * tau, 3.7))
            + 0.4 * noise2(float2(bearing * 6.5 - 0.016 * tau, 9.1));
    float shafts = smoothstep(0.38, 0.80, n);
    return shafts * shafts * exp(-length(s) * 2.6);
}

// A loose skein of birds crossing the sky; returns coverage.
static float ssBirds(float2 p, float tau, float aa) {
    float2 lead = float2(-1.35 + 2.7 * fract(tau / 130.0 + 0.30), 0.255 + 0.025 * sin(tau * 0.09));
    if (abs(p.x - lead.x + 0.035) > 0.065 || abs(p.y - lead.y) > 0.05) return 0.0;
    float cover = 0.0;
    for (int i = 0; i < 5; ++i) {
        float fi = float(i), rank = ceil(fi * 0.5), flank = (i & 1) == 0 ? 1.0 : -1.0;
        float h = hash21(float2(fi, 97.0));
        float2 b = p - lead - float2(-0.030 * rank + 0.006 * (h - 0.5), flank * 0.014 * rank + 0.004 * sin(tau * 0.7 + fi * 2.1));
        float flap = sin(tau * (5.5 + 1.5 * h) + fi * 1.9);
        float2 elbow = float2(0.0055, 0.0030 * flap + 0.0022), tip = float2(0.0110, 0.0045 * flap + 0.0010);
        b.x = abs(b.x);
        float d = min(length(ssSegOff(b, float2(0.0), elbow)), length(ssSegOff(b, elbow, tip))) - 0.0011;
        cover = max(cover, ssFill(d, aa));
    }
    return cover;
}

// Folds one round limb into the nearest-limb record: x is the signed distance
// to the skin, y the position across the limb (-1..1, squeezed toward a
// rounded tip the way the pleats are) and zw the outward direction. off is
// the offset from the limb's centre line and axis its direction there.
static float4 ssLimb(float4 best, float2 off, float2 axis, float r) {
    float len = length(off), d = len - r;
    if (d < best.x) {
        float along = dot(off, axis);
        float across = off.x * axis.y - off.y * axis.x;
        best = float4(d, across / sqrt(max(r * r - along * along, 1e-6)), off / max(len, 1e-6));
    }
    return best;
}

// A saguaro arm: out from the trunk at height ya, round an elbow and up to top.
static float4 ssArm(float4 best, float2 q, float side, float ya, float reach, float top, float r) {
    float2 m = float2(side * q.x, q.y - ya);
    float bend = min(0.5 * reach, 0.09);
    float2 off = ssSegOff(m, float2(0.0), float2(reach - bend, 0.0));
    best = ssLimb(best, float2(side * off.x, off.y), float2(1.0, 0.0), r);
    off = ssSegOff(m, float2(reach, bend), float2(reach, max(top - ya - r, bend)));
    best = ssLimb(best, float2(side * off.x, off.y), float2(0.0, 1.0), r);
    float2 c = m - float2(reach - bend, bend);
    if (c.x > 0.0 && c.y < 0.0) {
        float len = max(length(c), 1e-5);
        off = c * (1.0 - bend / len);
        best = ssLimb(best, float2(side * off.x, off.y), float2(-side * c.y, c.x) / len, r);
    }
    return best;
}

static float4 ssTrunk(float2 q) {
    float girth = 0.046 * mix(0.80, 1.0, smoothstep(0.0, 0.28, q.y));
    return ssLimb(float4(1e3, 0.0, 0.0, 1.0), ssSegOff(q, float2(0.0, -0.3), float2(0.0, 0.954)), float2(0.0, 1.0), girth);
}

// A hashed saguaro one unit tall, rooted at the origin. arms is the chance of
// each of its four arm slots being grown: a low pair and a shorter high pair.
static float4 ssSaguaro(float2 q, float seed, float arms) {
    float4 best = ssTrunk(q);
    for (int i = 0; i < 4; ++i) {
        float h = hash21(float2(seed, float(i) * 7.0 + 3.0));
        if (h >= arms) continue;
        float u = h / arms, a = fract(u * 17.31), b = fract(u * 53.7);
        bool high = i >= 2;
        float side = (i == 0 || i == 3) ? 1.0 : -1.0;
        float ya = high ? mix(0.50, 0.66, a) : mix(0.27, 0.45, a);
        float reach = high ? mix(0.100, 0.118, b) : mix(0.20, 0.27, b);
        best = ssArm(best, q, side, ya, reach, min(ya + mix(0.10, 0.40, u), 0.90), 0.034);
    }
    return best;
}

// Composites a backlit plant from its nearest-limb record: a dark pleated
// body, lit skin on the edges that face the sun and a halo of glowing spines
// just outside the outline. Distances and aa are in plant units.
static float3 ssBacklit(float3 col, float4 f, float aa, float3 body, float3 glow, float2 toSun, float pleats) {
    float skin = 0.0065;
    float facing = 0.10 + 0.90 * smoothstep(-0.15, 0.90, dot(f.zw, toSun));
    float cover = ssFill(f.x, aa);
    float pleat = cos(asin(clamp(f.y, -1.0, 1.0)) * 13.0);
    float3 c = body * (1.0 + 0.5 * pleats * pleat);
    float lit = facing * exp(min(f.x, 0.0) / skin);
    c = ssScreen(c, ssEmber(glow, lit) * lit);
    col = mix(col, c, cover);
    lit = 0.32 * facing * exp(-max(f.x, 0.0) / skin) * (1.0 - cover);
    return ssScreen(col, ssEmber(glow, lit) * lit);
}

// Original procedural wardrobe: rounded wool mittens with inward thumbs,
// ribbed cuffs, and felt cowboy hats with pinched crowns and curled brims.
static float ssWardrobeEllipse(float2 p, float2 radii) {
    return (length(p / radii) - 1.0) * min(radii.x, radii.y);
}

static float3 ssMitten(float3 col, float2 q, float2 tip, float side, float aa,
                       float3 wool, float3 glow, float night) {
    float2 m = q - tip;
    m.x *= side; // thumbs point toward the trunk
    if (abs(m.x) > 0.10 || abs(m.y) > 0.11) return col;
    float palm = ssWardrobeEllipse(m - float2(0.0, -0.005), float2(0.050, 0.069));
    float thumb = length(ssSegOff(m, float2(-0.031, -0.037), float2(-0.065, -0.012))) - 0.023;
    float d = min(palm, thumb);
    float knit = 0.94 + 0.06 * cos(m.x * 650.0 + 1.7 * sin(m.y * 460.0));
    float edge = exp(-abs(d) / 0.008);
    float3 fabric = wool * knit * (0.78 + 0.22 * smoothstep(-0.05, 0.04, m.x));
    fabric = ssScreen(fabric, glow * edge * 0.28);
    col = mix(col, ssWorn(fabric, night), ssFill(d, aa));
    float cuff = max(abs(m.x) - 0.052, abs(m.y + 0.058) - 0.017);
    float ribs = 0.80 + 0.20 * cos(m.x * 570.0);
    return mix(col, ssWorn(mix(wool, float3(0.92, 0.81, 0.62), 0.72) * ribs, night), ssFill(cuff, aa));
}

static float3 ssCowboyHat(float3 col, float2 q, float aa, float tilt, float3 glow, float night) {
    float2 h = ssTurn(q - float2(0.0, 0.986), tilt);
    if (abs(h.x) > 0.19 || h.y < -0.055 || h.y > 0.16) return col;
    // Crown narrows upward; the low centre makes a classic cattleman crease.
    float top = 0.126 - 0.024 * exp(-h.x * h.x / 0.0007);
    float crown = max(abs(h.x) - (0.079 - 0.16 * max(h.y, 0.0)), max(-0.007 - h.y, h.y - top));
    float brimY = 0.006 + 0.031 * pow(abs(h.x) / 0.17, 2.0);
    float brim = ssWardrobeEllipse(float2(h.x, h.y - brimY), float2(0.175, 0.019));
    float3 felt = float3(0.57, 0.33, 0.15) * (0.85 + 0.15 * cos(h.x * 22.0));
    float creaseX = (abs(h.x) - 0.037) / 0.008;
    float crease = exp(-creaseX * creaseX) * smoothstep(0.035, 0.10, h.y);
    felt *= 1.0 - 0.22 * crease;
    float band = ssFill(abs(h.y - 0.025) - 0.010, aa);
    felt = mix(felt, float3(0.20, 0.085, 0.037), band);
    felt = ssScreen(felt, glow * 0.28 * exp(-abs(crown) / 0.006));
    col = mix(col, ssWorn(felt, night), ssFill(crown, aa));
    float3 brimColor = ssScreen(float3(0.66, 0.42, 0.21), glow * 0.30 * exp(-abs(brim) / 0.005));
    return mix(col, ssWorn(brimColor, night), ssFill(brim, aa));
}

// Use the same seeds and arm slots as ssSaguaro, keeping each mitten attached.
static float3 ssDressSaguaro(float3 col, float2 q, float seed, float arms, float aa, float3 glow, float night) {
    for (int i = 0; i < 4; ++i) {
        float h = hash21(float2(seed, float(i) * 7.0 + 3.0));
        if (h >= arms) continue;
        float u = h / arms, a = fract(u * 17.31), b = fract(u * 53.7);
        bool high = i >= 2;
        float side = (i == 0 || i == 3) ? 1.0 : -1.0;
        float ya = high ? mix(0.50, 0.66, a) : mix(0.27, 0.45, a);
        float reach = high ? mix(0.100, 0.118, b) : mix(0.20, 0.27, b);
        float top = min(ya + mix(0.10, 0.40, u), 0.90);
        col = ssMitten(col, q, float2(side * reach, top), side, aa, float3(0.66, 0.16, 0.12), glow, night);
    }
    return ssCowboyHat(col, q, aa, 0.08 * sin(seed), glow, night);
}

// One row of hashed saguaros, composited over col. Plants stand between base
// and base + band and shrink with distance.
static float3 ssRow(float3 col, float2 p, float aa, float base, float band, float spacing, float2 tall, float row,
                    float3 body, float3 glow, float2 toSun, float pleats, float night) {
    if (p.y < base - 0.3 * tall.y || p.y > base + band + 1.18 * tall.y) return col;
    float id = floor(p.x / spacing);
    float h1 = hash21(float2(id, row * 17.0 + 1.0)), h2 = hash21(float2(id + 57.0, row * 17.0 + 2.0));
    float h3 = hash21(float2(id + 91.0, row * 17.0 + 3.0));
    float back = fract(h3 * 9.3);
    float size = mix(tall.x, tall.y, h2 * h2) * (1.0 - 0.3 * back);
    float cx = (id + 0.5) * spacing + (2.0 * h1 - 1.0) * max(0.5 * spacing - 0.32 * size, 0.0);
    float2 q = float2(p.x - cx, p.y - base - band * back) / size;
    q.y /= mix(0.45, 1.0, smoothstep(0.0, 0.45, h2));     // young plants are stout, armless spears
    if (h3 < 0.22 || q.y > 1.18 || abs(q.x) > 0.38) return col;
    float4 f = ssSaguaro(q, id + row * 100.0, 0.85 * smoothstep(0.15, 0.60, h2));
    col = ssBacklit(col, f, aa / size, body, glow, toSun, pleats);
    return ssDressSaguaro(col, q, id + row * 100.0, 0.85 * smoothstep(0.15, 0.60, h2), aa / size, glow, night);
}

// A clump of prickly pear about one unit tall, rooted at the origin.
static float3 ssPear(float3 col, float2 q, float aa, float3 body, float3 glow, float2 toSun) {
    if (abs(q.x) > 0.78 || q.y < -0.1 || q.y > 1.12) return col;
    for (int i = 0; i < 10; ++i) {
        float4 pad = ssPads[i];
        float2 r = ssTurn(q - pad.xy, -ssPadTilt[i]);
        float d = (length(r / pad.zw) - 1.0) * min(pad.z, pad.w);
        float facing = 0.10 + 0.90 * smoothstep(-0.15, 0.90, dot(ssDir(q - pad.xy), toSun));
        float cover = ssFill(d, aa);
        float lit = facing * exp(min(d, 0.0) / 0.016);
        col = mix(col, ssScreen(body, ssEmber(glow, lit) * lit), cover);
        lit = 0.30 * facing * exp(-max(d, 0.0) / 0.016) * (1.0 - cover);
        col = ssScreen(col, ssEmber(glow, lit) * lit);
    }
    return col;
}

// An ocotillo about one unit tall: a fan of thin canes bowing outward and
// swaying, each tipped with a spray of red flowers once the light arrives.
static float3 ssOcotillo(float3 col, float2 q, float aa, float tau, float3 body, float3 bloom) {
    if (abs(q.x) > 0.8 || q.y < -0.05 || q.y > 1.12) return col;
    float cane = 1e3, tip = 1e3;
    for (int i = 0; i < 9; ++i) {
        float fi = float(i), h = hash21(float2(fi, 71.0));
        float lean = (fi - 4.0) * 0.105 + (h - 0.5) * 0.07;
        float len = mix(0.74, 1.0, hash21(float2(fi, 83.0)));
        float2 dir = float2(sin(lean), cos(lean));
        float along = dot(q, dir), across = q.x * dir.y - q.y * dir.x;
        float t = clamp(along / len, 0.0, 1.0);
        float bow = across - (0.22 * lean + 0.020 * sin(tau * (0.55 + 0.25 * h) + fi * 1.7)) * t * t
                  - 0.006 * sin(along * 17.0 + fi * 2.3) * t;
        float rest = along - clamp(along, 0.0, len);
        cane = min(cane, length(float2(bow, rest)) - mix(0.010, 0.004, t));
        tip = min(tip, length(float2(bow, 0.28 * (along - len + 0.035))) - 0.0105);
    }
    col = mix(col, bloom, ssFill(tip, aa));
    return mix(col, body, ssFill(cane, aa));
}

// Sky at p: gradient, stars, moon, sun, high cloud and birds.
static float3 ssSky(float2 p, SsDawn dawn, float tau, float px, float wide, float3 glow) {
    float aa = 1.5 * px;
    float h = clamp((p.y + 0.07) / 0.57, 0.0, 1.0);
    float2 s = p - dawn.sun;
    float bearing = exp(-s.x * s.x / mix(0.16, 0.60, dawn.up));

    float3 top = ssKey(dawn, float3(0.032, 0.048, 0.165), float3(0.085, 0.185, 0.500), float3(0.130, 0.345, 0.730));
    float3 mid = ssKey(dawn, float3(0.165, 0.105, 0.350), float3(0.470, 0.310, 0.580), float3(0.430, 0.570, 0.850));
    float3 low = ssKey(dawn, float3(0.540, 0.190, 0.370), float3(0.980, 0.480, 0.390), float3(0.985, 0.760, 0.560));
    float3 rim = ssKey(dawn, float3(0.960, 0.410, 0.190), float3(1.000, 0.730, 0.300), float3(1.000, 0.880, 0.600));
    float3 c = mix(mix(low, rim, 0.25 + 0.75 * bearing), low, smoothstep(0.0, 0.17, h));
    c = mix(c, mid, smoothstep(0.08, 0.50, h));
    c = mix(c, top, smoothstep(0.38, 1.0, h));

    // Stars and a waning crescent, which rises just ahead of the sun.
    // After dark they brighten, reach down toward the horizon and turn with the clock.
    float night = (1.0 - smoothstep(0.05, 0.75, dawn.first))
                * smoothstep(0.12 - 0.08 * dawn.night, 0.60 - 0.25 * dawn.night, h);
    if (night > 0.001) c += ssStars(p + dawn.wheel, tau) * night * (1.0 + 0.6 * dawn.night);
    float2 m = p - float2(-0.40 * wide, 0.335);
    float moonR = 0.019;
    float dark = length(m - moonR * float2(-0.36, 0.30)) - 1.04 * moonR;
    float moon = mix(0.95, 0.30, dawn.day);
    c = mix(c, float3(1.0, 0.95, 0.86), moon * ssFill(max(length(m) - moonR, -dark), aa));
    c += float3(0.30, 0.34, 0.50) * (1.0 - dawn.first) * (0.10 * ssFill(length(m) - moonR, aa) + 0.10 * exp(-length(m) * 26.0));

    // The sun's glow and the shafts of light it throws through the saddle.
    float r = length(s * float2(0.6, 1.0));
    float halo = mix(0.35, 1.0, dawn.first) * ((0.22 + 0.38 * dawn.up) * exp(-r * 5.0) + 0.42 * dawn.up * exp(-r * 15.0));
    c = ssScreen(c, glow * halo);
    c = ssScreen(c, glow * 0.40 * dawn.up * (1.0 - 0.8 * dawn.day) * ssRays(s, tau));

    // High cloud, lit from below and brightest toward the sun.
    float veil = smoothstep(-0.03, 0.07, p.y);
    if (veil > 0.0) {
        float dens = ssCloud(p, tau);
        float toward = ssCloud(p - 0.022 * ssDir(s), tau);
        float cover = veil * smoothstep(0.42, 0.62, dens);
        float reach = smoothstep(1.0, 0.0, length(s * float2(0.7, 1.3)));
        float lit = clamp(0.18 + 0.55 * reach + 3.0 * (dens - toward), 0.0, 1.0);
        float3 dusk = ssKey(dawn, float3(0.080, 0.065, 0.190), float3(0.330, 0.215, 0.450), float3(0.640, 0.660, 0.840));
        float3 fire = ssKey(dawn, float3(0.800, 0.220, 0.360), float3(1.000, 0.520, 0.360), float3(1.000, 0.930, 0.800));
        fire = mix(fire, glow, 0.45 * bearing * reach);
        c = mix(c, mix(dusk, fire, lit), 0.90 * cover);
    }

    // The disc, kept a step brighter than the glow around it.
    float limb = length(s) - ssSunR;
    c = ssScreen(c, glow * 0.55 * dawn.up * exp(-max(limb, 0.0) * 30.0));
    c = mix(c, mix(float3(1.0, 0.93, 0.66), float3(1.0, 0.99, 0.93), dawn.day), ssFill(limb, 1.5 * px));

    float3 wing = ssKey(dawn, float3(0.030, 0.022, 0.060), float3(0.080, 0.045, 0.090), float3(0.160, 0.130, 0.160));
    return mix(c, wing, ssBirds(p, tau, aa));
}

// The light with the sun's centre standing `above` the crest of the saddle
// and `drift` along the skyline from the middle of it.
static SsDawn ssDawnAt(float above, float drift) {
    SsDawn dawn;
    dawn.sun = float2(ssSaddle + drift, ssCrest + above);
    dawn.first = smoothstep(-0.110, -0.030, above);
    dawn.up = smoothstep(-ssSunR, ssSunR, above);
    dawn.day = smoothstep(0.0, 0.14, above);
    dawn.night = 0.0;
    dawn.wheel = float2(0.0);
    return dawn;
}

// The light under the real sun. Its limb meets the ridge when the centre is
// 0.0145 rad below the horizon, the usual definition of sunrise and sunset;
// near the horizon it climbs at its true rate and higher up its height is
// compressed to keep the disc in frame. Morning and evening both pass through
// the saddle, and the azimuth slides the sun along the skyline: with the
// season at sunrise, and toward the equator as it climbs.
static SsDawn ssSolarDawn(ShaderEnvironmentUniforms env) {
    float above = ssNoon * tanh((env.sunAltitude + 0.0145) / ssNoon) - ssSunR;
    SsDawn dawn = ssDawnAt(above, -0.06 * cos(env.sunAzimuth));
    // Dark is complete at astronomical twilight and gone by civil twilight.
    dawn.night = 1.0 - smoothstep(-0.31, -0.08, env.sunAltitude);
    // daySeconds wraps at midnight, so the stars ride a circle and not a line.
    float clock = env.daySeconds * (6.283185 / 86400.0);
    dawn.wheel = 0.5 * float2(sin(clock), cos(clock));
    return dawn;
}

// The whole landscape under the given light, display-referred. tau drives the
// drifting cloud, mist, birds and twinkle, halfWidth is half the display
// width in p units and px is one pixel in p units.
static float3 ssScene(float2 p, SsDawn dawn, float tau, float halfWidth, float px) {
    float aa = 1.5 * px;
    float wide = halfWidth / 0.889;    // spreads the foreground plants on wider displays
    float fit = clamp(halfWidth / 0.667, 0.5, 1.0);    // and shrinks them on ones narrower than 4:3

    float2 s = p - dawn.sun;
    float bearing = exp(-s.x * s.x / 0.22);
    float shine = 0.10 * dawn.first + 0.90 * dawn.up;      // strength of the direct backlight
    float3 glow = ssKey(dawn, float3(1.000, 0.420, 0.200), float3(1.000, 0.700, 0.320), float3(1.000, 0.900, 0.660));
    float3 haze = ssKey(dawn, float3(0.480, 0.180, 0.350), float3(0.950, 0.490, 0.400), float3(0.975, 0.780, 0.600));
    float2 toSun = ssDir(-s);

    // Only the band between the peaks and the low hills needs the ranges:
    // above it is open sky and below it the desert floor covers them.
    float3 col = float3(0.0);
    float3 hill = ssKey(dawn, float3(0.070, 0.042, 0.135), float3(0.170, 0.082, 0.180), float3(0.350, 0.215, 0.215));
    float yNear = ssNearRidge(p.x);
    if (p.y > ssPeaks) {
        col = ssSky(p, dawn, tau, px, wide, glow);
    } else if (p.y > yNear - aa) {
        float yHorizon = ssHorizonRidge(p.x), yFar = ssFarRidge(p.x), yMid = ssMidRidge(p.x);
        if (p.y > max(yHorizon, yFar) - aa) col = ssSky(p, dawn, tau, px, wide, glow);

        // Palest range, half lost in the glow along the horizon.
        float drop = max(yHorizon - p.y, 0.0);
        float3 range = ssKey(dawn, float3(0.290, 0.140, 0.360), float3(0.600, 0.340, 0.500), float3(0.700, 0.620, 0.740));
        range = mix(range, haze, (0.30 + 0.45 * bearing) * (1.0 - exp(-drop * 12.0)));
        col = mix(col, range, ssFill(p.y - yHorizon, aa));

        // Far range, bright along the crest where the sun stands behind it.
        drop = max(yFar - p.y, 0.0);
        float gully = noise2(float2(p.x * 15.0 + p.y * 12.0, p.y * 10.0 + 2.0));   // faint slopes and gullies
        range = ssKey(dawn, float3(0.175, 0.110, 0.310), float3(0.400, 0.240, 0.480), float3(0.520, 0.460, 0.700));
        range *= 0.96 + 0.08 * gully;
        range = mix(range, haze, (0.18 + 0.42 * bearing) * (1.0 - exp(-drop * 10.0)));
        range = ssScreen(range, glow * shine * exp(-s.x * s.x / 0.03) * (0.60 * exp(-drop / 0.006) + 0.25 * exp(-drop / 0.05)));
        col = mix(col, range, ssFill(p.y - yFar, aa));

        // Mist lying in the valleys in front of each range, drifting slowly.
        float clear = p.y - yMid;
        if (clear < 0.11) {
            float mist = fbm(float2(p.x * 2.2 - 0.008 * tau, p.y * 9.0 + 3.0));
            col = mix(col, haze, 0.50 * smoothstep(0.11, 0.0, clear) * smoothstep(0.25, 0.65, mist));
        }

        // Middle range and its mesas.
        drop = max(yMid - p.y, 0.0);
        range = ssKey(dawn, float3(0.105, 0.068, 0.215), float3(0.265, 0.140, 0.335), float3(0.400, 0.290, 0.470));
        range *= 0.95 + 0.10 * gully;
        range = mix(range, haze, (0.14 + 0.36 * bearing) * (1.0 - exp(-drop * 12.0)));
        range = ssScreen(range, glow * shine * exp(-s.x * s.x / 0.04) * (0.30 * exp(-drop / 0.005) + 0.14 * exp(-drop / 0.05)));
        col = mix(col, range, ssFill(p.y - yMid, aa));
        clear = p.y - yNear;
        if (clear < 0.07) {
            float mist = noise2(float2(p.x * 3.1 + 0.011 * tau, p.y * 14.0 + 8.0));
            col = mix(col, haze, 0.38 * smoothstep(0.07, 0.0, clear) * smoothstep(0.30, 0.75, mist));
        }

        // A scatter of distant saguaros on the crest of the low hills.
        col = ssRow(col, float2(p.x, p.y - yNear), aa, -0.006, 0.0, 0.062, float2(0.022, 0.044), 1.0, hill, glow * shine * 0.5, toSun, 0.0, dawn.night);
    }

    // Low hills and the desert floor running back to them, dotted with
    // creosote whose crowns catch the light.
    if (p.y < yNear + aa) {
        float flat = max(yNear - p.y, 0.0);
        float3 ground = mix(hill, ssKey(dawn, float3(0.036, 0.022, 0.062), float3(0.090, 0.045, 0.078), float3(0.250, 0.140, 0.095)),
                            smoothstep(0.0, 0.24, flat));
        ground = mix(ground, haze, (0.10 + 0.24 * bearing) * exp(-flat * 26.0));
        float near = smoothstep(0.012, 0.07, flat);           // fades the detail out before it aliases
        float z = 1.0 / (flat + 0.035);
        ground *= 0.84 + 0.32 * noise2(float2(p.x * z * 1.2, z * 0.9));
        float2 scrub = ssScrub(p, flat);
        ground *= 1.0 - 0.50 * near * scrub.x;
        ground = ssScreen(ground, glow * shine * near * (0.12 + 0.36 * bearing) * scrub.y);
        ground = ssScreen(ground, glow * shine * 0.12 * exp(-s.x * s.x / 0.06) * exp(-flat * 7.0));
        col = mix(col, ground, ssFill(p.y - yNear, aa));
    }

    // Saguaros standing out on the flat, nearer and darker row by row.
    float3 body = ssKey(dawn, float3(0.046, 0.028, 0.086), float3(0.105, 0.052, 0.112), float3(0.190, 0.150, 0.125));
    col = ssRow(col, p, aa, -0.262, 0.030, 0.21, float2(0.060, 0.105), 2.0, body, glow * shine * 0.6, toSun, 0.25, dawn.night);
    body = ssKey(dawn, float3(0.038, 0.024, 0.070), float3(0.086, 0.045, 0.092), float3(0.160, 0.142, 0.105));
    col = ssRow(col, p, aa, -0.306, 0.030, 0.31, float2(0.085, 0.140), 4.0, body, glow * shine * 0.7, toSun, 0.3, dawn.night);
    body = ssKey(dawn, float3(0.030, 0.020, 0.056), float3(0.070, 0.038, 0.074), float3(0.130, 0.135, 0.085));
    col = ssRow(col, p, aa, -0.350, 0.040, 0.43, float2(0.130, 0.210), 3.0, body, glow * shine * 0.75, toSun, 0.4, dawn.night);

    // Foreground: two old saguaros, an ocotillo and a clump of prickly pear.
    float3 ink = ssKey(dawn, float3(0.016, 0.012, 0.030), float3(0.040, 0.026, 0.044), float3(0.080, 0.062, 0.044));
    body = ssKey(dawn, float3(0.018, 0.014, 0.033), float3(0.046, 0.032, 0.048), float3(0.090, 0.135, 0.075));
    float3 rimLight = glow * shine * 0.95;

    float size = 0.68 * fit;
    float2 q = (p - float2(-0.60 * wide, -0.455)) / size;
    if (abs(q.x) < 0.38 && q.y < 1.18) {
        float4 f = ssTrunk(q);
        f = ssArm(f, q, -1.0, 0.43, 0.215, 0.80, 0.036);
        f = ssArm(f, q, 1.0, 0.54, 0.175, 0.76, 0.036);
        f = ssArm(f, q, 1.0, 0.27, 0.135, 0.455, 0.034);
        col = ssBacklit(col, f, aa / size, body, rimLight, toSun, 0.6);
        col = ssMitten(col, q, float2(-0.215, 0.80), -1.0, aa / size, float3(0.76, 0.17, 0.13), rimLight, dawn.night);
        col = ssMitten(col, q, float2(0.175, 0.76), 1.0, aa / size, float3(0.76, 0.17, 0.13), rimLight, dawn.night);
        col = ssMitten(col, q, float2(0.135, 0.455), 1.0, aa / size, float3(0.76, 0.17, 0.13), rimLight, dawn.night);
        col = ssCowboyHat(col, q, aa / size, -0.10, rimLight, dawn.night);
    }
    size = 0.54 * fit;
    q = (p - float2(0.68 * wide, -0.465)) / size;
    if (abs(q.x) < 0.38 && q.y < 1.18) {
        float4 f = ssTrunk(q);
        f = ssArm(f, q, 1.0, 0.37, 0.205, 0.70, 0.036);
        f = ssArm(f, q, -1.0, 0.50, 0.165, 0.83, 0.036);
        col = ssBacklit(col, f, aa / size, body, rimLight, toSun, 0.6);
        col = ssMitten(col, q, float2(0.205, 0.70), 1.0, aa / size, float3(0.12, 0.48, 0.48), rimLight, dawn.night);
        col = ssMitten(col, q, float2(-0.165, 0.83), -1.0, aa / size, float3(0.12, 0.48, 0.48), rimLight, dawn.night);
        col = ssCowboyHat(col, q, aa / size, 0.12, rimLight, dawn.night);
    }
    size = 0.42 * fit;
    float3 bloom = mix(ink, float3(0.930, 0.230, 0.130), 0.15 + 0.75 * shine);
    col = ssOcotillo(col, (p - float2(-0.27 * wide, -0.445)) / size, aa / size, tau, ink * 1.15, bloom);
    size = 0.17 * fit;
    col = ssPear(col, (p - float2(0.30 * wide, -0.452)) / size, aa / size, body, rimLight, toSun);

    // The rise they stand on, with light catching the top of the brush.
    if (p.y < -0.35) {
        float front = ssFrontGround(p.x) - p.y;
        float3 rise = ssScreen(ink, glow * shine * (0.08 + 0.50 * bearing) * exp(-max(front, 0.0) / 0.0028));
        col = mix(col, rise, ssFill(-front, aa));
    }

    // Glare from the sun spills over everything in front of it.
    float glare = length(s * float2(0.7, 1.0));
    col = ssScreen(col, glow * dawn.up * (1.0 - 0.4 * dawn.day) * (0.18 * exp(-glare * 3.2) + 0.14 * exp(-glare * 11.0)));
    return col * (1.0 - 0.24 * smoothstep(0.55, 1.40, length(p / float2(halfWidth, 0.5))));
}

// The timed dawn at scene time tau, for players without the local sun.
static float3 ssLoopScene(float2 p, float tau, float halfWidth, float px) {
    return ssScene(p, ssDawnAt(-0.110 + 0.00095 * tau, -0.012 + 0.00014 * tau), tau, halfWidth, px);
}

// Breaks up banding in the sky's gradients, then converts to linear.
static float3 ssFinish(float3 col, float2 pixel) {
    col += (hash21(pixel) - 0.5) / 255.0;
    return pow(max(col, 0.0), float3(2.2));
}

float3 shade(float2 p, float time, float2 pixel) {
    float px = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * px - p.x, 0.1);
    float tau = fmod(max(time, 0.0) + ssStart, ssLoop);
    float3 col = ssLoopScene(p, tau, halfWidth, px);
    // The end of the morning runs on under the new twilight while it fades.
    if (tau < ssFade) col = mix(ssLoopScene(p, tau + ssLoop, halfWidth, px), col, smoothstep(0.0, ssFade, tau));
    return ssFinish(col, pixel);
}

// Follows the local sun and clock where the player supplies them. Play/Pause
// arrives in buffer 1 and is not used.
fragment float4 fragmentShaderWithEnvironment(RasterData in [[stage_in]],
                                             constant ShaderUniforms &u [[buffer(0)]],
                                             constant ShaderInteractionUniforms &input [[buffer(1)]],
                                             constant ShaderEnvironmentUniforms &env [[buffer(2)]]) {
    float height = max(u.resolution.y, 1.0);
    float2 p = (in.position.xy - u.resolution * 0.5) / height;
    p.y = -p.y;
    float halfWidth = max(0.5 * u.resolution.x / height, 0.1);
    float3 col = ssScene(p, ssSolarDawn(env), max(u.time, 0.0), halfWidth, 1.0 / height);
    return float4(saturate(ssFinish(col, in.position.xy)), 1.0);
}
