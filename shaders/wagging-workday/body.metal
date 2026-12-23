// Wagging Workday — original Holodeck vector illustration and animation.
// Analytic 2D shapes, value noise and hashed details; no external assets.
// Four happy dogs at their jobs: a builder hammering a doghouse roof, a
// gardener watering a flower bed, a cook flipping pancakes and a courier
// trotting past with a letter. Every animation is periodic over 240 seconds,
// so the loop has no seam.

constant float wwTau = 6.2831853;
constant float wwPi = 3.1415927;
constant float wwDogSize = 0.37;   // scene height of one unit of an upright dog
constant float wwLawnY = -0.215;   // ground line under the upright dogs
constant float3 wwPetals[6] = {
    float3(1.0, 0.30, 0.52), float3(1.0, 0.70, 0.06), float3(0.52, 0.28, 0.90),
    float3(1.0, 0.40, 0.07), float3(1.0, 0.96, 0.90), float3(0.90, 0.12, 0.15)
};

// One upright dog. Paw targets are in dog units: origin between the feet,
// about one unit from the ground to the top of the head.
struct WwDog {
    float3 fur;         // main coat
    float3 trim;        // muzzle, paws and tail tip
    float3 outfit;      // bib and straps
    float2 handL;
    float2 handR;
    float pointedEars;  // 0 floppy, 1 pointed
    float hat;          // 0 hard hat, 1 straw hat, 2 toque
    float patch;        // 1 adds a dark eye patch and dark ears
    float tailSide;     // -1 left, 1 right
    float seed;
};

// Coverage of a shape from its signed distance (negative inside).
static float wwFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

static float wwBoxD(float2 p, float2 center, float2 extent, float radius) {
    float2 d = abs(p - center) - extent + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

static float wwSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Capsule whose radius runs from ra at a to rb at b.
static float wwTaperD(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 v = b - a, w = p - a;
    float t = clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
    return length(w - v * t) - mix(ra, rb, t);
}

// First-order distance to an ellipse: its implicit value over the gradient.
static float wwEllD(float2 p, float2 center, float2 radii) {
    float2 e = (p - center) / radii;
    float k = length(e);
    float g = length(e / radii);
    return g > 1e-4 ? (k - 1.0) * k / g : -min(radii.x, radii.y);
}

// Rounded union of two distances; k is the width of the fillet.
static float wwBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 wwTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Lays a flat colour over col with a soft darker rim just inside its edge.
static float3 wwPaint(float3 col, float3 c, float d, float aa) {
    return mix(col, c * (0.74 + 0.26 * smoothstep(0.0, 0.04, -d)), wwFill(d, aa));
}

// Coverage of the heart curve (x² + y² − 1)³ = x² y³, about 2.3 units across.
static float wwHeart(float2 h, float aa) {
    float s = dot(h, h) - 1.0;
    float y3 = h.y * h.y * h.y;
    float f = s * s * s - h.x * h.x * y3;
    float2 g = float2(6.0 * h.x * s * s - 2.0 * h.x * y3,
                      6.0 * h.y * s * s - 3.0 * h.x * h.x * h.y * h.y);
    return wwFill(f / max(length(g), 1e-3), aa);
}

static float3 wwShadow(float3 col, float2 g, float2 radii) {
    return mix(col, col * float3(0.40, 0.55, 0.42), 0.55 * (1.0 - smoothstep(0.5, 1.0, length(g / radii))));
}

// Distance to a puffy cloud about two units wide.
static float wwCloudD(float2 c) {
    float d = min(min(length(c - float2(-0.52, 0.04)) - 0.30, length(c - float2(-0.08, 0.22)) - 0.40),
                  length(c - float2(0.44, 0.08)) - 0.33);
    return min(d, wwBoxD(c, float2(0.0, -0.12), float2(0.82, 0.15), 0.15));
}

static float wwFarY(float x) { return -0.012 + 0.045 * sin(x * 2.3 + 0.4) + 0.018 * sin(x * 5.7 + 2.0); }

// Morning sky, sun, clouds, hills, lawn and the sandy path; a complete colour.
static float3 wwBackdrop(float2 q, float ph, float aa, float sceneHalfWidth) {
    float3 col = mix(float3(1.0, 0.76, 0.46), float3(0.20, 0.58, 0.74), smoothstep(-0.10, 0.50, q.y));

    // Sun with slowly turning rays.
    float2 s = q - float2(0.26, 0.33);
    float sr = length(s);
    float rays = smoothstep(0.15, 0.85, 0.5 + 0.5 * cos(atan2(s.y, s.x) * 14.0 + wwTau * ph * 8.0));
    col += float3(1.0, 0.82, 0.40) * (0.14 * rays * exp(-sr * 4.5) + 0.28 * exp(-sr * 11.0));
    col = mix(col, float3(1.0, 0.72, 0.16), wwFill(sr - 0.066, aa));
    col = mix(col, float3(1.0, 0.86, 0.38), wwFill(sr - 0.052, aa));

    // Clouds drift a whole number of laps per loop.
    float span = 2.0 * sceneHalfWidth + 0.9;
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float size = 0.085 + 0.035 * hash21(float2(fi, 4.0));
        float laps = 1.0 + fmod(fi, 2.0);
        float2 centre = float2((fract(0.14 + 0.29 * fi + ph * laps) - 0.5) * span, 0.17 + 0.075 * fi);
        float2 c = (q - centre) / size;
        if (abs(c.x) > 1.2 || abs(c.y) > 0.9) continue;
        float3 cloud = mix(float3(1.0, 0.84, 0.70), float3(1.0), smoothstep(-0.30, 0.25, c.y));
        col = mix(col, cloud, 0.94 * wwFill(wwCloudD(c) * size, aa));
    }

    // Far ridge with lollipop trees.
    col = mix(col, float3(0.40, 0.70, 0.50), wwFill(q.y - wwFarY(q.x), aa));
    float spacing = 0.19;
    float id = floor(q.x / spacing);
    float h1 = hash21(float2(id, 2.0)), h2 = hash21(float2(id, 7.0));
    float tx = (id + 0.5 + (h1 - 0.5) * 0.4) * spacing;
    float ty = wwFarY(tx) - 0.01;
    float tall = 0.045 + 0.04 * h2, canopyR = 0.030 + 0.02 * h2;
    float grows = step(0.22, h1);
    col = mix(col, float3(0.36, 0.20, 0.10), grows * wwFill(wwBoxD(q, float2(tx, ty + tall * 0.5), float2(0.006, tall * 0.5), 0.0), aa));
    float3 leaf = h2 > 0.72 ? float3(0.96, 0.46, 0.55) : mix(float3(0.12, 0.44, 0.26), float3(0.22, 0.56, 0.22), h1);
    float canopy = length(q - float2(tx, ty + tall + canopyR * 0.6)) - canopyR;
    col = mix(col, leaf * (0.82 + 0.18 * smoothstep(0.0, 0.02, -canopy)), grows * wwFill(canopy, aa));

    // Lawn with soft mottling, tufts and daisies.
    float lawnY = -0.095 + 0.022 * sin(q.x * 1.7 + 2.2) + 0.008 * sin(q.x * 4.6);
    float pathY = -0.335 + 0.012 * sin(q.x * 3.1 + 1.0) + 0.005 * sin(q.x * 8.7);
    float3 grass = mix(float3(0.19, 0.48, 0.09), float3(0.36, 0.66, 0.17), smoothstep(-0.42, -0.08, q.y));
    grass *= 0.92 + 0.14 * noise2(q * float2(9.0, 26.0));
    float2 tg = q * float2(18.0, 30.0);
    float2 tid = floor(tg);
    float th = hash21(tid + 3.0);
    float2 tj = (fract(tg) - 0.5 - 0.5 * (float2(hash21(tid + 11.0), hash21(tid + 23.0)) - 0.5)) / float2(18.0, 30.0);
    float inLawn = smoothstep(0.0, 0.012, lawnY - 0.012 - q.y) * smoothstep(0.0, 0.012, q.y - pathY - 0.014);
    float blades = min(wwSegD(tj, float2(0.0, -0.006), float2(-0.006, 0.007)), wwSegD(tj, float2(0.0, -0.006), float2(0.005, 0.008))) - 0.0016;
    grass = mix(grass, float3(0.11, 0.36, 0.07), inLawn * step(th, 0.30) * wwFill(blades, aa));
    float daisy = length(tj);
    grass = mix(grass, float3(1.0, 0.98, 0.94), inLawn * step(0.90, th) * wwFill(daisy - 0.0068, aa));
    grass = mix(grass, float3(1.0, 0.70, 0.08), inLawn * step(0.90, th) * wwFill(daisy - 0.0028, aa));
    col = mix(col, grass, wwFill(q.y - lawnY, aa));

    // Sandy path along the bottom, with pebbles and a shaded verge.
    float3 sand = float3(0.84, 0.62, 0.36) * (0.93 + 0.10 * noise2(q * 38.0));
    float2 pg = q * float2(34.0, 46.0);
    float2 pid = floor(pg);
    float pebble = length((fract(pg) - 0.5 - 0.5 * (float2(hash21(pid + 5.0), hash21(pid + 17.0)) - 0.5)) / float2(34.0, 46.0));
    sand = mix(sand, float3(0.62, 0.43, 0.24), step(0.72, hash21(pid + 29.0)) * wwFill(pebble - 0.0035, aa));
    sand *= 1.0 - 0.22 * exp(-max(pathY - q.y, 0.0) * 60.0);
    return mix(col, sand, wwFill(q.y - pathY, aa));
}

// Doghouse under construction; g is in dog units from the middle of its base.
static float3 wwDoghouse(float3 col, float2 g, float aa) {
    if (abs(g.x) > 0.62 || g.y < -0.05 || g.y > 1.0) return col;
    float2 s = float2(abs(g.x), g.y);
    float3 wood = float3(0.74, 0.47, 0.20);

    // Plank wall and gable.
    float facade = min(wwBoxD(g, float2(0.0, 0.21), float2(0.36, 0.21), 0.0), max((s.x + s.y - 0.80) * 0.7071, 0.40 - s.y));
    float row = g.y / 0.105;
    float3 planks = wood * (0.90 + 0.16 * hash21(float2(floor(row), 13.0)));
    planks = mix(planks, wood * 0.60, wwFill((0.5 - abs(fract(row) - 0.5)) * 0.105 - 0.004, aa));
    col = wwPaint(col, planks, facade, aa);

    // Arched doorway and a bone nameplate.
    float door = min(wwBoxD(g, float2(0.0, 0.12), float2(0.125, 0.12), 0.0), length(g - float2(0.0, 0.24)) - 0.125);
    col = mix(col, float3(0.90, 0.68, 0.38), wwFill(max(door - 0.022, -g.y), aa));
    col = mix(col, float3(0.13, 0.06, 0.05) * (1.0 + 1.6 * smoothstep(0.26, 0.0, g.y)), wwFill(max(door, -g.y), aa));
    float2 bn = g - float2(0.0, 0.51);
    float bone = min(wwSegD(bn, float2(-0.075, 0.0), float2(0.075, 0.0)) - 0.024, length(float2(abs(bn.x) - 0.085, abs(bn.y) - 0.026)) - 0.032);
    col = wwPaint(col, float3(1.0, 0.93, 0.80), bone, aa);

    // Shingled roof: two slabs meeting at the ridge.
    float2 rw = s - float2(0.0, 0.86);
    float ru = (rw.x - rw.y) * 0.7071, rv = (rw.x + rw.y) * 0.7071;
    float slab = max(abs(rv) - 0.05, ru - 0.66);
    float3 roof = float3(0.84, 0.20, 0.12) * (0.88 + 0.20 * hash21(float2(floor(ru / 0.11), g.x > 0.0 ? 3.0 : 8.0)));
    roof = mix(roof, float3(0.48, 0.08, 0.06), wwFill((0.5 - abs(fract(ru / 0.11) - 0.5)) * 0.11 - 0.005, aa));
    col = wwPaint(col, roof, slab, aa);
    return col;
}

// Claw hammer swung from the paw at hand; angle is the direction of its handle.
static float3 wwHammer(float3 col, float2 g, float2 hand, float angle, float aa) {
    float2 dir = float2(cos(angle), sin(angle));
    float2 hp = g - hand;
    float2 k = float2(dot(hp, dir), dir.x * hp.y - dir.y * hp.x);
    if (k.x < -0.12 || k.x > 0.34 || abs(k.y) > 0.14) return col;
    col = wwPaint(col, float3(0.60, 0.36, 0.14), wwBoxD(k, float2(0.09, 0.0), float2(0.15, 0.018), 0.014), aa);
    float head = wwBoxD(k, float2(0.24, 0.0), float2(0.045, 0.085), 0.012);
    col = wwPaint(col, float3(0.36, 0.40, 0.48), head, aa);
    return mix(col, float3(0.72, 0.76, 0.84), wwFill(max(head + 0.012, abs(k.y - 0.058) - 0.012), aa));
}

// Watering can; k is relative to the grip with the spout along +x.
static float3 wwCan(float3 col, float2 k, float aa) {
    if (k.x < -0.16 || k.x > 0.48 || k.y < -0.32 || k.y > 0.08) return col;
    float3 tin = float3(0.04, 0.44, 0.52);
    col = wwPaint(col, tin * 0.75, abs(length(k - float2(0.0, -0.10)) - 0.10) - 0.017, aa);
    col = wwPaint(col, tin, wwTaperD(k, float2(0.17, -0.20), float2(0.37, -0.03), 0.032, 0.018), aa);
    float rose = wwEllD(wwTurn(k - float2(0.385, -0.018), -0.705), float2(0.0), float2(0.022, 0.052));
    col = wwPaint(col, float3(0.72, 0.78, 0.82), rose, aa);
    float body = wwBoxD(k, float2(0.09, -0.16), float2(0.105, 0.10), 0.03);
    col = wwPaint(col, tin, body, aa);
    return mix(col, float3(0.20, 0.70, 0.74), wwFill(max(body + 0.012, abs(k.y + 0.105) - 0.012), aa));
}

// Soil mound and six swaying flowers; g is in the gardener's dog units.
static float3 wwFlowerBed(float3 col, float2 g, float aa, float ph) {
    if (g.x < 0.44 || g.x > 1.24 || g.y < -0.06 || g.y > 0.48) return col;
    col = wwPaint(col, float3(0.26, 0.13, 0.07), max(wwEllD(g, float2(0.84, 0.0), float2(0.34, 0.065)), -g.y - 0.03), aa);
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float hh = hash21(float2(fi, 41.0));
        float2 root = float2(0.60 + 0.096 * fi, 0.035);
        float2 top = root + float2(0.03 * sin(wwTau * (ph * 96.0 + hh)), 0.17 + 0.13 * hh);
        if (abs(g.x - top.x) > 0.12) continue;
        float3 green = float3(0.08, 0.40, 0.11);
        col = wwPaint(col, green, wwSegD(g, root, top) - 0.011, aa);
        float side = hh > 0.5 ? 1.0 : -1.0;
        float2 lf = wwTurn(g - mix(root, top, 0.42) - float2(0.03 * side, 0.012), -0.55 * side);
        col = wwPaint(col, float3(0.14, 0.52, 0.14), wwEllD(lf, float2(0.0), float2(0.036, 0.015)), aa);
        float2 fl = g - top;
        float fr = length(fl);
        float petals = fr - 0.056 * (0.72 + 0.28 * cos(5.0 * atan2(fl.y, fl.x) + hh * 6.0 + wwTau * ph * 12.0));
        col = wwPaint(col, wwPetals[i], petals, aa);
        col = wwPaint(col, i == 1 ? float3(0.42, 0.20, 0.05) : float3(1.0, 0.74, 0.10), fr - 0.021, aa);
    }
    return col;
}

// Side table with a syrupy pancake stack and rising steam; g in the cook's units.
static float3 wwPancakeTable(float3 col, float2 g, float aa, float ph) {
    float2 k = g - float2(0.52, 0.0);
    if (abs(k.x) > 0.24 || k.y < -0.03 || k.y > 0.95) return col;
    float3 wood = float3(0.62, 0.36, 0.15);
    float stand = min(wwBoxD(k, float2(0.0, 0.18), float2(0.028, 0.17), 0.0), wwBoxD(k, float2(0.0, 0.02), float2(0.11, 0.02), 0.015));
    col = wwPaint(col, wood * 0.78, stand, aa);
    col = wwPaint(col, wood, wwBoxD(k, float2(0.0, 0.36), float2(0.18, 0.024), 0.012), aa);
    col = wwPaint(col, float3(0.96, 0.97, 1.0), wwBoxD(k, float2(0.0, 0.395), float2(0.14, 0.012), 0.012), aa);
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float2 centre = float2(0.012 * sin(fi * 2.3 + 0.5), 0.428 + 0.042 * fi);
        col = wwPaint(col, float3(0.88, 0.54, 0.15), wwBoxD(k, centre, float2(0.105, 0.021), 0.021), aa);
    }
    float syrup = wwBoxD(k, float2(0.0, 0.574), float2(0.085, 0.012), 0.012);
    syrup = min(syrup, wwTaperD(k, float2(-0.07, 0.572), float2(-0.088, 0.49), 0.016, 0.013));
    syrup = min(syrup, wwTaperD(k, float2(0.062, 0.572), float2(0.082, 0.525), 0.015, 0.012));
    col = wwPaint(col, float3(0.50, 0.17, 0.02), syrup, aa);
    col = wwPaint(col, float3(1.0, 0.82, 0.28), wwBoxD(k, float2(0.005, 0.596), float2(0.03, 0.014), 0.005), aa);
    float rise = k.y - 0.64;
    float fade = smoothstep(0.0, 0.05, rise) * (1.0 - smoothstep(0.12, 0.27, rise));
    for (int j = 0; j < 2; ++j) {
        float fj = float(j);
        float wisp = abs(k.x + 0.045 - 0.09 * fj - 0.022 * sin(rise * 24.0 - wwTau * ph * 120.0 + fj * 2.0)) - 0.009;
        col = mix(col, float3(1.0), 0.55 * fade * wwFill(wisp, aa * 2.0));
    }
    return col;
}

// Frying pan held at hand, and the pancake it tosses. air runs 0…1 over one
// flight; flips counts the tosses so far so the browned side alternates.
static float3 wwPan(float3 col, float2 g, float2 hand, float air, float flips, float aa) {
    float2 k = g - hand;
    if (k.x < -0.52 || k.x > 0.06 || k.y < -0.10 || k.y > 0.90) return col;
    col = wwPaint(col, float3(0.50, 0.12, 0.06), wwSegD(k, float2(0.0), float2(-0.13, 0.0)) - 0.02, aa);
    float pan = wwBoxD(k, float2(-0.25, -0.005), float2(0.13, 0.022), 0.02);
    pan = min(pan, wwBoxD(float2(abs(k.x + 0.25), k.y), float2(0.122, 0.015), float2(0.012, 0.036), 0.008));
    col = wwPaint(col, float3(0.05, 0.055, 0.075), pan, aa);
    float spin = wwPi * (flips + 3.0 * air * air * (3.0 - 2.0 * air));
    float2 c = wwTurn(k - float2(-0.25, 0.04 + 2.64 * air * (1.0 - air)), -spin);
    float3 cake = mix(float3(0.97, 0.76, 0.38), float3(0.72, 0.37, 0.07), smoothstep(-0.005, 0.005, c.y));
    return wwPaint(col, cake, wwBoxD(c, float2(0.0), float2(0.10, 0.021), 0.021), aa);
}

static float3 wwSpatula(float3 col, float2 g, float2 hand, float lean, float aa) {
    float2 k = wwTurn(g - hand, lean);
    if (abs(k.x) > 0.12 || k.y < -0.06 || k.y > 0.42) return col;
    col = wwPaint(col, float3(0.62, 0.66, 0.72), wwBoxD(k, float2(0.0, 0.19), float2(0.009, 0.05), 0.0), aa);
    col = wwPaint(col, float3(0.50, 0.12, 0.06), wwBoxD(k, float2(0.0, 0.07), float2(0.017, 0.10), 0.014), aa);
    float blade = wwBoxD(k, float2(0.0, 0.29), float2(0.055, 0.065), 0.014);
    col = wwPaint(col, float3(0.66, 0.70, 0.76), blade, aa);
    return mix(col, float3(0.28, 0.31, 0.36), wwFill(max(abs(abs(k.x) - 0.022) - 0.0065, abs(k.y - 0.29) - 0.04), aa));
}

// Upright dog, front view; m is in dog units with its origin between the feet.
static float3 wwDog(float3 col, float2 m, float aa, float ph, WwDog dog) {
    if (abs(m.x) > 0.8 || m.y < -0.06 || m.y > 1.5) return col;
    float3 ink = float3(0.085, 0.04, 0.035);
    float3 spot = float3(0.16, 0.095, 0.075);
    float beat = sin(wwTau * (ph * 240.0 + dog.seed));
    float lift = 0.012 * beat;
    float2 b = m - float2(0.0, lift);
    float2 sm = float2(abs(m.x), m.y);

    // Wagging tail, behind everything else.
    float wag = sin(wwTau * (ph * 780.0 + dog.seed * 3.0));
    float2 t0 = float2(0.12 * dog.tailSide, 0.27 + lift);
    float a1 = 0.70 + 0.35 * wag, a2 = 1.00 + 0.80 * wag;
    float2 t1 = t0 + 0.15 * float2(dog.tailSide * cos(a1), sin(a1));
    float2 t2 = t1 + 0.15 * float2(dog.tailSide * cos(a2), sin(a2));
    float tail = wwBlend(wwTaperD(m, t0, t1, 0.055, 0.048), wwTaperD(m, t1, t2, 0.048, 0.036), 0.03);
    col = wwPaint(col, mix(dog.trim, dog.fur, smoothstep(0.05, 0.11, length(m - t2))), tail, aa);

    // Legs and paws; the feet stay planted while the body bobs.
    col = wwPaint(col, dog.fur, wwTaperD(sm, float2(0.095, 0.30 + lift), float2(0.115, 0.07), 0.085, 0.07), aa);
    col = wwPaint(col, dog.trim, wwEllD(sm, float2(0.13, 0.045), float2(0.095, 0.05)), aa);

    // Torso in a bib with two straps, a pocket and buttons.
    float torso = wwSegD(b, float2(0.0, 0.34), float2(0.0, 0.52)) - 0.165;
    col = wwPaint(col, dog.fur, torso, aa);
    float straps = max(abs(abs(b.x) - 0.088) - 0.025, 0.50 - b.y);
    col = wwPaint(col, dog.outfit, max(torso, min(b.y - 0.56, straps)), aa);
    float pocket = abs(wwBoxD(b, float2(0.0, 0.40), float2(0.058, 0.046), 0.016)) - 0.006;
    col = mix(col, dog.outfit * 0.55, wwFill(max(pocket, torso), aa));
    col = mix(col, float3(1.0, 0.86, 0.40), wwFill(length(float2(abs(b.x) - 0.088, b.y - 0.545)) - 0.017, aa));

    // Arms reach for whatever the paws hold.
    float arms = min(wwSegD(m, float2(-0.135, 0.60 + lift), dog.handL), wwSegD(m, float2(0.135, 0.60 + lift), dog.handR)) - 0.058;
    col = wwPaint(col, dog.fur, arms, aa);
    col = wwPaint(col, dog.trim, min(length(m - dog.handL), length(m - dog.handR)) - 0.066, aa);

    // Head, nodding about the neck; f is relative to its centre.
    float2 f = wwTurn(b - float2(0.0, 0.66), 0.07 * sin(wwTau * (ph * 120.0 + dog.seed * 1.7))) - float2(0.0, 0.19);
    float2 sf = float2(abs(f.x), f.y);
    if (dog.pointedEars > 0.5) {
        col = wwPaint(col, dog.fur * 0.85, wwTaperD(sf, float2(0.14, 0.08), float2(0.275, 0.275), 0.085, 0.022), aa);
        col = mix(col, float3(0.94, 0.48, 0.48), wwFill(wwTaperD(sf, float2(0.16, 0.11), float2(0.255, 0.245), 0.042, 0.008), aa));
    }
    float head = wwEllD(f, float2(0.0), float2(0.215, 0.195));
    col = wwPaint(col, dog.fur, head, aa);
    col = mix(col, spot, dog.patch * wwFill(max(wwEllD(f, float2(-0.098, 0.055), float2(0.088, 0.10)), head + 0.012), aa));
    col = wwPaint(col, dog.trim, wwEllD(f, float2(0.0, -0.07), float2(0.125, 0.095)), aa);

    // Open smile with a panting tongue, nose, blinking eyes and rosy cheeks.
    float pant = sin(wwTau * (ph * 600.0 + dog.seed * 2.0));
    col = mix(col, ink, wwFill(wwSegD(f, float2(0.0, -0.04), float2(0.0, -0.095)) - 0.007, aa));
    col = mix(col, float3(0.32, 0.03, 0.05), wwFill(max(length(f - float2(0.0, -0.095)) - 0.064, f.y + 0.095), aa));
    float tongue = max(wwEllD(f, float2(0.0, -0.137 - 0.007 * pant), float2(0.034, 0.040 + 0.007 * pant)), f.y + 0.10);
    col = mix(col, float3(1.0, 0.34, 0.42), wwFill(tongue, aa));
    col = mix(col, float3(0.80, 0.16, 0.26), wwFill(max(abs(f.x) - 0.0045, tongue + 0.012), aa));
    col = mix(col, ink, wwFill(wwEllD(f, float2(0.0, -0.03), float2(0.046, 0.033)), aa));
    col = mix(col, float3(1.0), 0.7 * wwFill(wwEllD(f, float2(-0.012, -0.018), float2(0.016, 0.008)), aa));
    float open = 1.0 - 0.88 * smoothstep(0.985, 1.0, sin(wwTau * (ph * 53.0 + dog.seed)));
    col = mix(col, ink, wwFill(length(float2(sf.x - 0.092, (f.y - 0.052) / open)) - 0.031, aa));
    float shine = min(length(f - float2(0.082, 0.064)), length(f - float2(-0.102, 0.064))) - 0.011;
    col = mix(col, float3(1.0), wwFill(shine, aa) * step(0.5, open));
    col = mix(col, float3(1.0, 0.36, 0.40), 0.42 * wwFill(length(float2(sf.x - 0.152, f.y + 0.045)) - 0.034, aa * 3.0));

    // Floppy ears hang in front of the cheeks and swing with the bob.
    if (dog.pointedEars < 0.5) {
        float2 e = wwTurn(sf - float2(0.17, 0.13), -0.30 - 0.10 * beat);
        col = wwPaint(col, mix(dog.fur * 0.62, spot, dog.patch), wwEllD(e, float2(0.035, -0.13), float2(0.07, 0.15)), aa);
    }

    if (dog.hat < 0.5) {
        // Hard hat: dome, brim and a raised ridge.
        float3 yellow = float3(1.0, 0.60, 0.03);
        float dome = max(wwEllD(f, float2(0.0, 0.11), float2(0.20, 0.17)), 0.11 - f.y);
        col = wwPaint(col, yellow, min(dome, wwBoxD(f, float2(0.0, 0.115), float2(0.245, 0.022), 0.022)), aa);
        col = mix(col, float3(1.0, 0.82, 0.30), 0.85 * wwFill(max(abs(f.x) - 0.028, dome + 0.014), aa));
    } else if (dog.hat < 1.5) {
        // Straw hat: wide brim, woven crown and a ribbon.
        float3 straw = float3(0.90, 0.62, 0.20) * (0.90 + 0.10 * sin(f.x * 140.0) * sin(f.y * 140.0));
        col = wwPaint(col, straw, wwEllD(f, float2(0.0, 0.125), float2(0.34, 0.048)), aa);
        float crown = max(wwEllD(f, float2(0.0, 0.13), float2(0.165, 0.17)), 0.13 - f.y);
        col = wwPaint(col, straw, crown, aa);
        col = mix(col, float3(0.86, 0.16, 0.20), wwFill(max(crown, abs(f.y - 0.168) - 0.022), aa));
    } else {
        // Toque: three puffs over a pleated band.
        float3 linen = float3(0.98, 0.97, 0.94);
        float puff = min(length(f - float2(0.0, 0.36)) - 0.115, length(sf - float2(0.09, 0.32)) - 0.09);
        col = wwPaint(col, linen, puff, aa);
        float band = wwBoxD(f, float2(0.0, 0.20), float2(0.115, 0.048), 0.012);
        col = wwPaint(col, linen * (0.93 + 0.07 * smoothstep(0.2, 0.3, abs(fract(f.x * 22.0) - 0.5))), band, aa);
    }
    return col;
}

// Small hearts drifting up from origin (dog units).
static float3 wwHearts(float3 col, float2 g, float2 origin, float ph, float seed, float aa) {
    if (abs(g.x - origin.x) > 0.3 || g.y < origin.y - 0.12 || g.y > origin.y + 0.68) return col;
    for (int i = 0; i < 2; ++i) {
        float fi = float(i);
        float life = fract(ph * 80.0 + seed + 0.5 * fi);
        float2 centre = origin + float2(0.10 * sin(wwTau * (life * 1.5 + seed + 0.3 * fi)), 0.50 * life);
        float size = 0.036 + 0.018 * life;
        float alpha = smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.62, 1.0, life));
        col = mix(col, float3(1.0, 0.20, 0.32), alpha * wwHeart((g - centre) / size + float2(0.0, 0.12), aa / size));
    }
    return col;
}

static float3 wwButterfly(float3 col, float2 q, float2 centre, float size, float flap, float3 tint, float aa) {
    float2 w = (q - centre) / size;
    if (dot(w, w) > 2.2) return col;
    float2 sw = float2(abs(w.x) / max(flap, 0.2), w.y);
    float wings = min(wwEllD(sw, float2(0.52, 0.24), float2(0.48, 0.42)), wwEllD(sw, float2(0.40, -0.30), float2(0.34, 0.30)));
    col = mix(col, tint * (0.80 + 0.20 * smoothstep(0.0, 0.2, -wings)), wwFill(wings, 1.5 * aa / size));
    return mix(col, float3(0.10, 0.05, 0.05), wwFill(wwSegD(w, float2(0.0, -0.42), float2(0.0, 0.42)) - 0.085, aa / size));
}

// (leg, paw) distances of one trotting leg in the courier's units.
static float2 wwTrotLeg(float2 c, float2 hip, float phase) {
    float2 foot = float2(hip.x + 0.17 * sin(phase), 0.07 + 0.08 * max(cos(phase), 0.0));
    return float2(wwTaperD(c, hip, foot, 0.085, 0.066), wwEllD(c, foot + float2(0.03, -0.012), float2(0.088, 0.056)));
}

// Courier in profile, trotting toward +x with a letter. c has its origin on
// the ground under the body, about one unit to the top of the head; stride is
// the gait angle, advanced by the distance covered so the paws do not slide.
static float3 wwCourier(float3 col, float2 c, float aa, float ph, float stride) {
    if (abs(c.x) > 1.3 || c.y < -0.1 || c.y > 1.5) return col;
    float3 fur = float3(0.82, 0.36, 0.06), cream = float3(1.0, 0.91, 0.76), ink = float3(0.085, 0.04, 0.035);
    float3 cap = float3(0.05, 0.30, 0.44), leather = float3(0.92, 0.56, 0.06);
    float lift = 0.025 * sin(2.0 * stride);
    float2 b = c - float2(0.0, lift);
    float2 f = wwTurn(b - float2(0.58, 0.95), 0.05 * sin(2.0 * stride + 1.0));

    // Far ear, wagging tail and the far pair of legs.
    col = wwPaint(col, fur * 0.68, wwTaperD(f, float2(0.07, 0.12), float2(0.13, 0.37), 0.075, 0.02), aa);
    float wag = 0.55 + 0.45 * sin(wwTau * ph * 840.0);
    float2 tb = float2(-0.50, 0.66);
    float2 tt = tb + 0.34 * float2(-sin(wag), cos(wag));
    col = wwPaint(col, mix(fur, cream, smoothstep(0.16, 0.30, length(b - tb))), wwTaperD(b, tb, tt, 0.075, 0.058), aa);
    float2 farLegs = min(wwTrotLeg(c, float2(-0.27, 0.44 + lift), stride), wwTrotLeg(c, float2(0.36, 0.44 + lift), stride + wwPi));
    col = wwPaint(col, fur * 0.66, farLegs.x, aa);
    col = wwPaint(col, cream * 0.72, farLegs.y, aa);
    float2 legs = min(wwTrotLeg(c, float2(-0.36, 0.44 + lift), stride + wwPi), wwTrotLeg(c, float2(0.27, 0.44 + lift), stride));
    col = wwPaint(col, fur, legs.x, aa);
    col = wwPaint(col, cream, legs.y, aa);

    // Body and neck with a cream chest and belly.
    float torso = wwBlend(wwSegD(b, float2(-0.32, 0.56), float2(0.28, 0.58)) - 0.20,
                          wwTaperD(b, float2(0.32, 0.64), float2(0.52, 0.90), 0.17, 0.14), 0.06);
    float chest = 1.0 - smoothstep(-0.03, 0.03, wwEllD(b, float2(0.46, 0.50), float2(0.17, 0.24)));
    col = wwPaint(col, mix(fur, cream, max(chest, smoothstep(0.445, 0.405, b.y))), torso, aa);

    // Satchel: strap, a letter peeking out, bag, flap and clasp.
    float strap = wwBoxD(wwTurn(b - float2(-0.02, 0.66), 0.25), float2(0.0), float2(0.032, 0.17), 0.0);
    col = mix(col, float3(0.52, 0.27, 0.04), wwFill(max(strap, torso + 0.006), aa));
    col = wwPaint(col, float3(1.0, 0.98, 0.94), wwBoxD(wwTurn(b - float2(0.01, 0.60), 0.22), float2(0.0), float2(0.085, 0.065), 0.008), aa);
    float bag = wwBoxD(b, float2(-0.04, 0.47), float2(0.17, 0.125), 0.045);
    col = wwPaint(col, leather, bag, aa);
    col = mix(col, float3(0.66, 0.34, 0.03), wwFill(max(bag + 0.004, 0.50 - 0.035 * cos((b.x + 0.04) * 9.0) - b.y), aa));
    col = mix(col, cream, wwFill(length(b - float2(-0.04, 0.47)) - 0.022, aa));

    // Head and muzzle, with the letter held in the mouth.
    col = wwPaint(col, fur, length(f) - 0.20, aa);
    col = wwPaint(col, cream, wwEllD(f, float2(0.19, -0.055), float2(0.16, 0.105)), aa);
    float2 l = wwTurn(f - float2(0.33, -0.165), -0.20);
    float letter = wwBoxD(l, float2(0.0), float2(0.12, 0.08), 0.01);
    col = wwPaint(col, float3(1.0, 0.98, 0.94), letter, aa);
    float fold = abs(l.y - 0.08 + (0.12 - abs(l.x)) * 0.62) * 0.85 - 0.005;
    col = mix(col, float3(0.62, 0.58, 0.56), wwFill(max(fold, letter + 0.008), aa));
    col = mix(col, float3(0.92, 0.12, 0.20), wwHeart((l - float2(0.0, -0.012)) / 0.026 + float2(0.0, 0.12), aa / 0.026));
    col = mix(col, ink, wwFill(wwEllD(f, float2(0.345, -0.02), float2(0.044, 0.037)), aa));
    col = mix(col, float3(1.0), 0.7 * wwFill(wwEllD(f, float2(0.335, -0.008), float2(0.014, 0.008)), aa));
    float open = 1.0 - 0.88 * smoothstep(0.985, 1.0, sin(wwTau * (ph * 53.0 + 0.6)));
    col = mix(col, ink, wwFill(length(float2(f.x - 0.075, (f.y - 0.045) / open)) - 0.033, aa));
    col = mix(col, float3(1.0), wwFill(length(f - float2(0.085, 0.058)) - 0.011, aa) * step(0.5, open));
    col = mix(col, float3(1.0, 0.36, 0.40), 0.42 * wwFill(length(f - float2(0.10, -0.075)) - 0.034, aa * 3.0));

    // Peaked cap, then the near ear over it.
    float dome = max(wwEllD(f, float2(0.01, 0.125), float2(0.168, 0.13)), 0.125 - f.y);
    col = wwPaint(col, cap, min(dome, wwBoxD(f, float2(0.20, 0.138), float2(0.10, 0.02), 0.02)), aa);
    col = mix(col, float3(1.0, 0.80, 0.22), wwFill(max(dome, abs(f.y - 0.152) - 0.013), aa));
    col = wwPaint(col, fur, wwTaperD(f, float2(-0.08, 0.12), float2(-0.15, 0.38), 0.085, 0.022), aa);
    return mix(col, float3(0.94, 0.48, 0.48), wwFill(wwTaperD(f, float2(-0.085, 0.15), float2(-0.14, 0.33), 0.042, 0.008), aa));
}

// p: centred, height-normalized, Y up. halfWidth is half the aspect ratio and
// pixelSize one pixel in p units.
static float3 wwScene(float2 p, float time, float halfWidth, float pixelSize) {
    float ph = fmod(max(time, 0.0), 240.0) / 240.0;
    // Narrow displays shrink the scene so all four dogs stay in view, and
    // lower it so the spare height goes to sky rather than sand.
    float fit = clamp(halfWidth / 0.889, 0.3, 1.0);
    float2 q = p / fit + float2(0.0, 0.15 * (1.0 / fit - 1.0));
    float aa = 1.5 * pixelSize / fit;
    float sceneHalfWidth = halfWidth / fit;
    float ga = aa / wwDogSize;
    float3 col = wwBackdrop(q, ph, aa, sceneHalfWidth);

    // Builder: one hammer blow every 0.8 seconds on the doghouse roof.
    float2 gb = (q - float2(-0.36, wwLawnY)) / wwDogSize;
    float swing = fract(ph * 300.0);
    float raise = smoothstep(0.08, 0.62, swing);
    float drop = clamp((swing - 0.80) / 0.20, 0.0, 1.0);
    raise *= 1.0 - drop * drop;
    float2 nail = float2(-0.572, 0.612);
    col = wwShadow(col, gb - float2(-0.89, 0.0), float2(0.50, 0.06));
    col = wwDoghouse(col, gb - float2(-0.89, 0.0), ga);
    col = wwPaint(col, float3(0.80, 0.54, 0.26), wwBoxD(gb, float2(0.44, 0.032), float2(0.16, 0.03), 0.008), ga);
    col = wwPaint(col, float3(0.72, 0.46, 0.20), wwBoxD(gb, float2(0.42, 0.092), float2(0.13, 0.03), 0.008), ga);
    col = wwShadow(col, gb, float2(0.30, 0.05));
    WwDog builder;
    builder.fur = float3(0.60, 0.27, 0.07);
    builder.trim = float3(0.98, 0.80, 0.56);
    builder.outfit = float3(0.07, 0.26, 0.50);
    builder.handL = mix(float2(-0.342, 0.502), float2(-0.36, 0.70), raise);
    builder.handR = float2(0.25, 0.42);
    builder.pointedEars = 0.0;
    builder.hat = 0.0;
    builder.patch = 0.0;
    builder.tailSide = -1.0;
    builder.seed = 0.0;
    col = wwDog(col, gb, ga, ph, builder);
    col = wwHammer(col, gb, builder.handL, wwPi * mix(0.75, 0.47, raise), ga);
    col = wwPaint(col, builder.trim, length(gb - builder.handL) - 0.062, ga);
    float2 sp = gb - nail;
    float sd = length(sp);
    if (swing < 0.2 && sd < 0.32) {
        float burst = swing / 0.2;
        float spikes = smoothstep(0.45, 0.95, cos(atan2(sp.y, sp.x) * 7.0 + 1.0));
        float ring = (sd - 0.07 - 0.15 * burst) / 0.04;
        col = mix(col, float3(1.0, 0.94, 0.55), spikes * exp(-ring * ring) * (1.0 - burst));
    }
    col = wwHearts(col, gb, float2(0.20, 1.22), ph, 0.0, ga);

    // Gardener: waters the flower bed and waves now and then.
    float2 gg = (q - float2(-0.07, wwLawnY)) / wwDogSize;
    float pour = sin(wwTau * ph * 60.0);
    float2 canHand = float2(0.33, 0.58 + 0.015 * pour);
    float canTilt = 0.45 + 0.07 * pour;
    float hello = fract(ph * 20.0 + 0.9);
    float wave = smoothstep(0.04, 0.10, hello) * (1.0 - smoothstep(0.30, 0.36, hello));
    col = wwFlowerBed(col, gg, ga, ph);
    col = wwShadow(col, gg, float2(0.30, 0.05));
    WwDog gardener;
    gardener.fur = float3(0.94, 0.91, 0.85);
    gardener.trim = float3(1.0);
    gardener.outfit = float3(0.09, 0.42, 0.13);
    gardener.handL = mix(float2(-0.25, 0.41), float2(-0.33 + 0.045 * sin(wwTau * ph * 600.0), 0.83), wave);
    gardener.handR = canHand;
    gardener.pointedEars = 0.0;
    gardener.hat = 1.0;
    gardener.patch = 1.0;
    gardener.tailSide = -1.0;
    gardener.seed = 0.37;
    col = wwDog(col, gg, ga, ph, gardener);
    col = wwCan(col, wwTurn(gg - canHand, canTilt), ga);
    col = wwPaint(col, gardener.trim, length(gg - canHand) - 0.062, ga);
    float2 rose = canHand + wwTurn(float2(0.405, -0.005), -canTilt);
    if (gg.x > rose.x - 0.05 && gg.x < rose.x + 0.50 && gg.y > -0.02 && gg.y < rose.y + 0.05) {
        for (int i = 0; i < 8; ++i) {
            float fi = float(i);
            float reach = 0.10 + 0.24 * hash21(float2(fi, 57.0));
            float life = fract(ph * 240.0 + fi / 8.0 + 0.31 * reach);
            float2 at = rose + float2(0.02 + reach * life, -0.03 * life - (rose.y - 0.05) * life * life);
            float2 back = at - 0.07 * float2(reach, -0.03 - 2.0 * (rose.y - 0.05) * life);
            float fade = smoothstep(0.0, 0.08, life) * (1.0 - smoothstep(0.88, 1.0, life));
            col = mix(col, float3(0.62, 0.90, 1.0), fade * wwFill(wwTaperD(gg, at, back, 0.017, 0.006), ga));
        }
    }
    col = wwHearts(col, gg, float2(-0.02, 1.26), ph, 0.41, ga);

    // Cook: tosses a pancake every 2.5 seconds beside a finished stack.
    float2 gc = (q - float2(0.595, wwLawnY)) / wwDogSize;
    float tossTime = ph * 96.0 + 0.37;
    float toss = fract(tossTime);
    float air = clamp(toss / 0.46, 0.0, 1.0);
    float2 panHand = float2(-0.30, 0.52 + 0.05 * sin(wwPi * clamp(toss / 0.16, 0.0, 1.0))
                                         - 0.03 * sin(wwPi * clamp((toss - 0.86) / 0.14, 0.0, 1.0)));
    col = wwPancakeTable(col, gc, ga, ph);
    col = wwShadow(col, gc, float2(0.30, 0.05));
    WwDog cook;
    cook.fur = float3(0.21, 0.095, 0.045);
    cook.trim = float3(0.82, 0.52, 0.25);
    cook.outfit = float3(0.80, 0.11, 0.08);
    cook.handL = panHand;
    cook.handR = float2(0.30, 0.64);
    cook.pointedEars = 1.0;
    cook.hat = 2.0;
    cook.patch = 0.0;
    cook.tailSide = 1.0;
    cook.seed = 0.71;
    col = wwDog(col, gc, ga, ph, cook);
    col = wwPan(col, gc, panHand, air, floor(tossTime), ga);
    col = wwPaint(col, cook.trim, length(gc - panHand) - 0.062, ga);
    col = wwSpatula(col, gc, cook.handR, 0.15 + 0.12 * sin(wwTau * ph * 120.0), ga);
    col = wwPaint(col, cook.trim, length(gc - cook.handR) - 0.062, ga);
    col = wwHearts(col, gc, float2(0.08, 1.42), ph, 0.77, ga);

    // Butterflies over the flowers and the lawn.
    float flap = abs(sin(wwTau * ph * 1320.0));
    float2 flutterA = float2(0.22 + 0.09 * sin(wwTau * (ph * 20.0 + 0.1)), -0.055 + 0.045 * sin(wwTau * (ph * 52.0 + 0.4)));
    float2 flutterB = float2(-0.66 + 0.11 * sin(wwTau * (ph * 14.0 + 0.6)), 0.21 + 0.05 * sin(wwTau * (ph * 38.0 + 0.2)));
    col = wwButterfly(col, q, flutterA, 0.028, flap, float3(1.0, 0.50, 0.04), aa);
    col = wwButterfly(col, q, flutterB, 0.024, abs(sin(wwTau * ph * 1320.0 + 1.3)), float3(0.56, 0.32, 0.95), aa);

    // Courier crosses the path sixteen times per loop.
    float courierSize = 0.22;
    float travel = sceneHalfWidth + 0.38;
    float cx = mix(-travel, travel, fract(ph * 16.0 + 0.18));
    float2 cc = (q - float2(cx, -0.462)) / courierSize;
    col = wwShadow(col, cc, float2(0.72, 0.07));
    col = wwCourier(col, cc, aa / courierSize, ph, wwTau * cx / (0.68 * courierSize));

    // Soft vignette and a little paper grain.
    col *= 1.0 - 0.16 * smoothstep(0.6, 1.4, length(p / float2(halfWidth, 0.5)));
    return col * (0.97 + 0.05 * noise2(q * 150.0));
}

float3 shade(float2 p, float time, float2 pixel) {
    float pixelSize = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * pixelSize - p.x, 0.1);
    return wwScene(p, time, halfWidth, pixelSize);
}
