// Too Many Teddies — original Holodeck scene, characters and animation.
// A toddler on a picnic blanket watches a teddy bear divide like a cell:
// 1, 2, 4 ... 64 bears fill the meadow, cheer, then pop back to one.
// Original signed-distance characters; no external geometry, images or
// character assets. Uses the canonical common.metal hash and value noise
// (their Hoskins MIT notice stays in the assembled source).
// World units are metres, +Y is up and the camera looks toward -Z. Colours
// are authored in sRGB and lit in linear light. The story loops every 36
// seconds; idle motions use a whole number of cycles per loop, so the loop
// has no seam.

constant float ttTau = 6.28318530718;
constant float ttLoop = 36.0;
constant float ttPitch = 0.94;          // spacing between settled bears
constant float ttSplitTime = 1.5;       // seconds one division lasts
constant float ttSplits[6] = {3.5, 8.0, 12.0, 15.5, 18.5, 21.0};
constant float ttPopStart = 28.7;       // the pop wave runs from the far corner inward
constant float ttPopSpan = 2.8;
constant float ttReset = 32.0;          // one bear again
constant float3 ttBearHome = float3(0.30, 0.0, 0.0);
constant float3 ttKidHome = float3(-0.92, 0.0, 0.12);
constant float3 ttBall = float3(-1.72, 0.16, 0.58);
constant float3 ttSun = float3(-0.5144, 0.7716, 0.3741);

static float3 ttLin(float3 c) { return c * (c * (c * 0.305306 + 0.682171) + 0.012523); }
static float ttEll(float3 p, float3 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k1 > 1e-5 ? k0 * (k0 - 1.0) / k1 : -min(r.x, min(r.y, r.z));
}
static float ttCapsule(float3 p, float3 a, float3 b, float r) {
    float3 v = b - a;
    return length(p - a - v * clamp(dot(p - a, v) / dot(v, v), 0.0, 1.0)) - r;
}
// Smooth union; k must be positive.
static float ttBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
static float2 ttNear(float2 a, float d, float material) { return d < a.x ? float2(d, material) : a; }
// Rotates a world offset into the frame of a body turned by the angle whose
// (sin, cos) is given; the body's +Z then points along (sin, cos) in XZ.
static float2 ttSpin(float2 v, float2 sc) { return float2(sc.y * v.x - sc.x * v.y, sc.x * v.x + sc.y * v.y); }

// Everything that depends on time alone, prepared once per pixel.
struct TTScene {
    float t;            // story time within the loop
    // Bear lattice: cells run along +X and away from the camera (-Z).
    float2 count;       // cells per axis; a dividing pair shares one cell
    float2 pitch;       // cell spacing per axis
    float2 axis;        // axis of the current or next division
    float split;        // half the distance between two daughters
    float goo;          // smooth-union radius of the bridge between them
    float size;         // bear scale
    float squash;       // vertical squash; 1 at rest
    float bulge;        // matching sideways factor applied to model space
    float lip;          // conservative distance scale for the squash
    float shake;        // synchronized wobble before a division, radians
    float idle;         // amplitude of each bear's own rocking
    float tada;         // arms-up flourish after a division
    float cheer;        // final celebration
    float top;          // no bear reaches above this height
    // Toddler.
    float3 kidPos;
    float2 kidYaw, headYaw;
    float headRoll, kidSquash;
    float3 kidHand;     // hand position in mirrored body space
    float mouth, blink, brow;
    float2 gaze;
    // Camera: extent of the bear block it has to frame, along X and depth.
    float2 cam;
};

static TTScene ttPrepare(float t) {
    TTScene sc;
    sc.t = t;
    float gen = 0.0, u = 0.0, since = 20.0, ready = 0.0, quiet = 0.0, wow = 0.0, clap = 0.0;
    float2 cam = float2(0.0);
    for (int i = 0; i < 6; ++i) {
        float s = ttSplits[i], e = s + ttSplitTime;
        if (t >= e) { gen = float(i + 1); since = t - e; }
        else if (t >= s) { float x = (t - s) / ttSplitTime; u = x * x * (3.0 - 2.0 * x); }
        ready = max(ready, smoothstep(s - 0.9, s, t) * (1.0 - smoothstep(s, s + 0.4, t)));
        quiet = max(quiet, smoothstep(s - 1.2, s - 0.9, t) * step(t, e));
        wow = max(wow, smoothstep(s - 0.15, s + 0.25, t) * (1.0 - smoothstep(e - 0.1, e + 0.4, t)));
        clap = max(clap, smoothstep(e + 0.1, e + 0.4, t) * (1.0 - smoothstep(e + 1.0, e + 1.4, t)));
        float grow = ttPitch * exp2(floor(float(i) * 0.5)) * smoothstep(s - 0.4, e + 0.8, t);
        if ((i & 1) == 0) cam.x += grow; else cam.y += grow;
    }
    if (t >= ttReset) { gen = 0.0; u = 0.0; since = 20.0; }
    sc.axis = fmod(gen, 2.0) < 0.5 ? float2(1.0, 0.0) : float2(0.0, 1.0);
    sc.count = float2(exp2(ceil(gen * 0.5)), exp2(floor(gen * 0.5)));
    sc.pitch = ttPitch * (1.0 + u * sc.axis);
    sc.split = 0.5 * ttPitch * u;
    sc.goo = 0.9 * u * (1.0 - u);
    sc.size = u > 0.0 ? mix(1.0, 0.84, u) : mix(0.84, 1.0, smoothstep(0.0, 1.0, since));
    float settle = since < 2.0 ? 0.10 * exp(-5.0 * since) * sin(16.0 * since) : 0.0;
    sc.squash = 1.0 - 0.14 * ready + settle;
    sc.bulge = sqrt(sc.squash);
    sc.lip = 0.95 * min(sc.squash, 1.0 / sc.bulge);
    sc.shake = 0.09 * ready * sin(ttTau * 5.0 * t);
    sc.idle = (1.0 - quiet) * smoothstep(0.2, 0.9, since);
    sc.tada = u > 0.0 ? smoothstep(0.7, 1.0, u) : 1.0 - smoothstep(0.25, 0.85, since);
    sc.cheer = smoothstep(22.8, 23.5, t) * (1.0 - smoothstep(28.0, 28.6, t));
    sc.top = 1.08 * sc.size + 0.2 * sc.cheer + 0.04;

    float beat = ttTau / ttLoop;
    float pop = smoothstep(ttPopStart - 0.2, ttPopStart + 0.2, t) * (1.0 - smoothstep(ttReset - 0.5, ttReset + 0.2, t));
    float giggle = smoothstep(ttReset + 0.1, ttReset + 0.5, t) * (1.0 - smoothstep(ttReset + 1.7, ttReset + 2.2, t));
    float camera = smoothstep(33.0, 33.6, t) * (1.0 - smoothstep(35.1, 35.7, t));   // glance at the viewer
    wow = max(wow, pop);
    clap = max(clap, giggle);
    float joy = sc.cheer;
    float jump = joy * 0.13 * abs(sin(ttTau * 1.5 * t));
    sc.kidPos = ttKidHome + float3(0.0, jump, 0.0);
    sc.kidSquash = 1.0 + 0.018 * sin(beat * 18.0 * t);
    float yaw = 0.38 - 0.20 * camera;
    sc.kidYaw = float2(sin(yaw), cos(yaw));
    float turn = mix(0.24, -0.20, camera) + 0.05 * sin(beat * 8.0 * t);
    sc.headYaw = float2(sin(turn), cos(turn));
    sc.headRoll = 0.07 * sin(beat * 12.0 * t);
    float3 rest = float3(0.27, 0.50 + 0.012 * sin(beat * 18.0 * t), 0.04);
    float3 gasp = float3(0.40, 0.96 + 0.025 * sin(ttTau * 3.0 * t), 0.14);
    float3 pat = float3(0.045 + 0.12 * (0.5 + 0.5 * cos(ttTau * 3.5 * t)), 0.72, 0.25);
    float3 hooray = float3(0.43 + 0.04 * sin(ttTau * 1.5 * t), 1.00 + 0.04 * cos(ttTau * 1.5 * t), 0.10);
    sc.kidHand = mix(mix(mix(rest, pat, clap), gasp, wow), hooray, joy);
    sc.mouth = mix(0.5 + 0.12 * sin(beat * 36.0 * t), 1.0, max(wow, joy));
    float lid = fract(t / 3.0 + 0.3);
    sc.blink = smoothstep(0.0, 0.025, lid) * (1.0 - smoothstep(0.045, 0.08, lid));
    sc.brow = 0.02 * max(wow, joy);
    sc.gaze = float2(mix(0.45, -0.10, camera), 0.03 - 0.06 * (1.0 - camera));
    sc.cam = cam * (1.0 - smoothstep(30.4, 33.2, t));
    return sc;
}

// Sitting plush bear facing +Z with its base at the origin, 0.93 tall.
// IDs: 1 fur, 2 bead eyes, 3 nose, 4 bow.
static float2 ttBear(float3 q, float raise) {
    float3 m = float3(abs(q.x), q.y, q.z);
    float fur = ttEll(m - float3(0.0, 0.30, 0.0), float3(0.25, 0.27, 0.22));
    fur = ttBlend(fur, ttEll(m - float3(0.0, 0.665, 0.02), float3(0.235, 0.205, 0.21)), 0.05);
    fur = ttBlend(fur, ttEll(m - float3(0.165, 0.845, 0.0), float3(0.085, 0.085, 0.05)), 0.03);
    fur = ttBlend(fur, ttEll(m - float3(0.0, 0.615, 0.19), float3(0.10, 0.078, 0.08)), 0.03);
    float3 paw = mix(float3(0.315, 0.31, 0.12), float3(0.30, 0.76, 0.08), raise);
    fur = ttBlend(fur, ttCapsule(m, float3(0.20, 0.45, 0.03), paw, 0.076), 0.04);
    fur = ttBlend(fur, ttCapsule(m, float3(0.13, 0.115, 0.08), float3(0.215, 0.105, 0.34), 0.092), 0.04);
    float2 r = float2(fur, 1.0);
    r = ttNear(r, length(m - float3(0.088, 0.705, 0.192)) - 0.03, 2.0);
    r = ttNear(r, ttEll(m - float3(0.0, 0.655, 0.268), float3(0.042, 0.03, 0.024)), 3.0);
    float bow = min(ttEll(m - float3(0.078, 0.492, 0.19), float3(0.072, 0.048, 0.03)),
                    length(m - float3(0.0, 0.492, 0.205)) - 0.03);
    return ttNear(r, bow, 4.0);
}

// One lattice cell and the state of the bear (or dividing pair) inside it.
struct TTCell {
    float2 c;        // offset from the cell centre: x right, y away from the camera
    float2 id;
    float bound;     // lower bound on the distance to the bears of all other cells
    float scale;     // metres per model unit
    float hop, raise, rock, alive;
};

// Which cell a point falls in, and how far away every other cell's bear is.
static TTCell ttCellAt(float2 xz, thread const TTScene &sc) {
    TTCell cell;
    float2 g = float2(xz.x - ttBearHome.x, ttBearHome.z - xz.y) - sc.split * sc.axis;
    float2 id = clamp(floor(g / sc.pitch + 0.5), float2(0.0), sc.count - 1.0);
    float2 c = g - id * sc.pitch;
    cell.c = c;
    cell.id = id;
    // Each neighbouring bear stays inside its own cell shrunk by a margin.
    const float margin = 0.04;
    float2 a = abs(c);
    float2 gap = 0.5 * sc.pitch - a + margin;
    float2 over = max(a - 0.5 * sc.pitch + margin, 0.0);
    float2 next = id + float2(c.x < 0.0 ? -1.0 : 1.0, c.y < 0.0 ? -1.0 : 1.0);
    float bx = (next.x >= 0.0 && next.x <= sc.count.x - 1.0) ? length(float2(gap.x, over.y)) : 1e9;
    float bz = (next.y >= 0.0 && next.y <= sc.count.y - 1.0) ? length(float2(gap.y, over.x)) : 1e9;
    cell.bound = min(bx, bz);
    return cell;
}

// The pose of the bear in a cell: celebration hop, rocking and popping.
static void ttCellPose(thread TTCell &cell, thread const TTScene &sc) {
    float2 id = cell.id;
    float wave = id.x + id.y;
    float swing = sin(ttTau * 1.5 * sc.t - 0.55 * wave);
    cell.hop = sc.cheer * 0.15 * max(swing, 0.0);
    cell.raise = max(sc.tada, sc.cheer * smoothstep(-0.3, 0.4, swing));
    cell.rock = sc.shake + sc.idle * 0.075 * sin(ttTau / ttLoop * 15.0 * sc.t + ttTau * hash21(id * 1.37 + 11.0));
    float alive = 1.0, inflate = 1.0;
    if (sc.t > ttPopStart - 0.5 && sc.t < ttReset && wave > 0.5) {
        float w = (sc.t - (ttPopStart + ttPopSpan * (1.0 - wave / 14.0))) / 0.18;
        if (w >= 1.0) alive = 0.0; else inflate = 1.0 + 0.12 * clamp(w, 0.0, 1.0);
    }
    cell.alive = alive;
    cell.scale = sc.size * inflate;
}

static TTCell ttCell(float2 xz, thread const TTScene &sc) {
    TTCell cell = ttCellAt(xz, sc);
    ttCellPose(cell, sc);
    return cell;
}

// Model-space position for the daughter on one side of a cell.
static float3 ttBearPoint(float3 p, float side, thread const TTCell &cell, thread const TTScene &sc) {
    float2 d = cell.c - side * sc.split * sc.axis;
    float3 q = float3(d.x, p.y - cell.hop, -d.y) / cell.scale;
    q.xy = float2(q.x + cell.rock * q.y, q.y - cell.rock * q.x);
    q.y /= sc.squash;
    q.xz *= sc.bulge;
    q.z += 0.105;    // centre the seated bear, feet included, in its cell
    return q;
}

static float2 ttBears(float3 p, thread const TTScene &sc) {
    TTCell cell = ttCellAt(p.xz, sc);
    float others = max(cell.bound, p.y - sc.top);
    float side = dot(cell.c, sc.axis) < 0.0 ? -1.0 : 1.0;
    // Cheap reject: however a bear hops, leans, swells or bridges to its
    // twin, it stays inside this capsule, so distant samples skip its pose.
    float3 away = float3(cell.c - side * sc.split * sc.axis,
                         p.y - clamp(p.y, 0.47 * sc.size, 0.53 * sc.size + 0.15 * sc.cheer));
    float far = length(away) - 0.70 * sc.size - 0.11;
    if (far > 0.3) return float2(min(far, others), 1.0);
    ttCellPose(cell, sc);
    float2 r = float2(1e3, 1.0);
    if (cell.alive > 0.5) {
        float k = cell.scale * sc.lip / (1.0 + abs(cell.rock));
        float3 q = ttBearPoint(p, side, cell, sc);
        float ball = (length(q - float3(0.0, 0.47, 0.10)) - 0.60) * k;
        if (ball > 0.2) r.x = ball;
        else { r = ttBear(q, cell.raise); r.x *= k; }
        if (sc.goo > 0.0) {
            float3 q2 = ttBearPoint(p, -side, cell, sc);
            float ball2 = (length(q2 - float3(0.0, 0.47, 0.10)) - 0.60) * k;
            if (ball2 < r.x + sc.goo) {
                float2 other = ttBear(q2, cell.raise);
                r.x = ttBlend(r.x, other.x * k, sc.goo);
            }
        }
    }
    r.x = min(r.x, others);
    return r;
}

static float3 ttKidPoint(float3 p, thread const TTScene &sc) {
    float3 q = p - sc.kidPos;
    q.xz = ttSpin(q.xz, sc.kidYaw);
    q.y /= sc.kidSquash;
    return q;
}
static float3 ttHeadPoint(float3 q, thread const TTScene &sc) {
    float3 h = q - float3(0.0, 0.84, 0.0);
    h.xz = ttSpin(h.xz, sc.headYaw);
    h.xy = float2(h.x + sc.headRoll * h.y, h.y - sc.headRoll * h.x);
    return h;
}

// Standing toddler facing +Z with feet at the origin, about 1.5 tall.
// IDs: 10 clothes, 11 arms, 12 shoes, 13 skin, 14 eyes, 15 hair.
static float2 ttKid(float3 p, thread const TTScene &sc) {
    float ball = length(p - sc.kidPos - float3(0.0, 0.80, 0.0)) - 0.90;
    if (ball > 0.2) return float2(ball, 10.0);
    float3 q = ttKidPoint(p, sc);
    float3 m = float3(abs(q.x), q.y, q.z);
    float cloth = ttCapsule(m, float3(0.095, 0.37, 0.0), float3(0.105, 0.10, 0.01), 0.078);
    cloth = ttBlend(cloth, ttEll(m - float3(0.0, 0.60, 0.0), float3(0.20, 0.25, 0.17)), 0.05);
    float2 r = float2(cloth, 10.0);
    float arm = ttCapsule(m, float3(0.185, 0.74, 0.0), sc.kidHand, 0.056);
    arm = ttBlend(arm, length(m - sc.kidHand) - 0.066, 0.03);
    r = ttNear(r, arm, 11.0);
    r = ttNear(r, ttEll(m - float3(0.105, 0.058, 0.06), float3(0.082, 0.058, 0.125)), 12.0);
    float3 h = ttHeadPoint(q, sc);
    h.x = abs(h.x);
    float skin = ttEll(h - float3(0.0, 0.26, 0.0), float3(0.30, 0.285, 0.28));
    skin = ttBlend(skin, ttEll(h - float3(0.0, 0.19, 0.035), float3(0.305, 0.21, 0.255)), 0.08);
    skin = ttBlend(skin, length(h - float3(0.0, 0.185, 0.288)) - 0.030, 0.03);
    skin = ttBlend(skin, ttEll(h - float3(0.30, 0.22, -0.02), float3(0.045, 0.07, 0.05)), 0.02);
    r = ttNear(r, skin, 13.0);
    r = ttNear(r, length(h - float3(0.122, 0.27, 0.20)) - 0.10, 14.0);
    float hair = ttEll(h - float3(0.0, 0.33, -0.07), float3(0.305, 0.26, 0.26));
    hair = ttBlend(hair, length(h - float3(0.0, 0.56, 0.03)) - 0.13, 0.04);
    hair = ttBlend(hair, length(h - float3(0.15, 0.52, 0.0)) - 0.125, 0.04);
    hair = ttBlend(hair, length(h - float3(0.25, 0.42, -0.05)) - 0.115, 0.04);
    hair = ttBlend(hair, length(h - float3(0.10, 0.50, 0.14)) - 0.10, 0.04);
    r = ttNear(r, hair, 15.0);
    r.x *= 0.95;
    return r;
}

static float2 ttMap(float3 p, thread const TTScene &sc) {
    float2 r = ttBears(p, sc);
    float2 kid = ttKid(p, sc);
    if (kid.x < r.x) r = kid;
    return ttNear(r, length(p - ttBall) - 0.16, 20.0);
}

static float3 ttBearColor(float3 q, float material, float detail, thread float &gloss) {
    gloss = 0.0;
    float3 m = float3(abs(q.x), q.y, q.z);
    if (material > 3.5) {
        gloss = 0.25;
        return ttLin(float3(0.93, 0.17, 0.20)) * (0.72 + 0.28 * smoothstep(0.0, 0.07, m.x));
    }
    if (material > 2.5) { gloss = 1.0; return ttLin(float3(0.22, 0.12, 0.09)); }
    if (material > 1.5) { gloss = 1.6; return float3(0.012); }
    // Cream muzzle, belly, inner ears and foot pads painted onto the fur.
    float cream = 1.0 - smoothstep(-0.006, 0.006, ttEll(m - float3(0.0, 0.615, 0.195), float3(0.105, 0.083, 0.085)));
    cream = max(cream, 1.0 - smoothstep(-0.008, 0.008, ttEll(m - float3(0.0, 0.29, 0.21), float3(0.15, 0.17, 0.10))));
    cream = max(cream, 1.0 - smoothstep(-0.005, 0.005, ttEll(m - float3(0.165, 0.845, 0.05), float3(0.052, 0.052, 0.03))));
    cream = max(cream, 1.0 - smoothstep(-0.005, 0.005, ttEll(m - float3(0.215, 0.105, 0.43), float3(0.062, 0.062, 0.035))));
    float3 col = mix(ttLin(float3(0.80, 0.54, 0.26)), ttLin(float3(0.99, 0.90, 0.70)), cream);
    col *= 1.0 + 0.32 * detail * (noise2(float2(q.x + 0.6 * q.z, q.y - 0.4 * q.z) * 90.0) - 0.5);
    // Stitched smile under the nose.
    float2 s = float2(m.x - 0.03, q.y - 0.612);
    float smile = max(abs(length(s) - 0.03) - 0.006, s.y);
    smile = min(smile, max(m.x - 0.005, abs(q.y - 0.622) - 0.012));
    return mix(col, ttLin(float3(0.25, 0.13, 0.09)), (1.0 - smoothstep(0.0, 0.004, smile)) * step(0.2, q.z));
}

static float3 ttKidColor(float3 q, float material, thread const TTScene &sc, thread float &gloss) {
    gloss = 0.0;
    float3 m = float3(abs(q.x), q.y, q.z);
    float3 skin = ttLin(float3(0.80, 0.56, 0.40));
    float3 white = ttLin(float3(1.0, 0.97, 0.90));
    float3 yellow = ttLin(float3(1.0, 0.74, 0.12));
    float3 locks = ttLin(float3(0.20, 0.12, 0.08));
    if (material < 10.5) {
        // Striped shirt under blue dungarees with a bib, straps and a pocket.
        bool bib = m.x < 0.118 && q.z > 0.0 && q.y < 0.775;
        bool strap = abs(m.x - 0.098) < 0.03;
        if (q.y > 0.635 && !bib && !strap) return mix(white, yellow, step(0.5, fract(q.y * 11.0)));
        float3 col = ttLin(float3(0.20, 0.44, 0.86));
        if (q.y < 0.16) col *= 1.35;
        float2 pk = abs(float2(q.x, q.y - 0.685)) - float2(0.055, 0.04);
        if (q.z > 0.0 && abs(max(pk.x, pk.y)) < 0.004) col *= 0.7;
        if (q.z > 0.0 && length(float2(m.x - 0.098, q.y - 0.755)) < 0.02) { gloss = 0.6; col = yellow; }
        return col;
    }
    if (material < 11.5) {
        float3 shoulder = float3(0.185, 0.74, 0.0), v = sc.kidHand - shoulder;
        float h = clamp(dot(m - shoulder, v) / dot(v, v), 0.0, 1.0);
        return h < 0.45 ? mix(white, yellow, step(0.5, fract(h * 6.5))) : skin;
    }
    if (material < 12.5) {
        gloss = 0.35;
        return (q.y < 0.03 || q.z > 0.14) ? white : ttLin(float3(0.92, 0.20, 0.18));
    }
    float3 h = ttHeadPoint(q, sc);
    float ax = abs(h.x);
    if (material < 13.5) {
        float3 col = skin;
        float front = step(0.08, h.z);
        float2 bl = float2(ax - 0.20, h.y - 0.165);
        col = mix(col, ttLin(float3(0.93, 0.42, 0.40)), 0.5 * exp(-dot(bl, bl) / 0.0032) * front);
        // Open smile with two baby teeth and a tongue.
        float2 mp = float2(h.x, h.y - 0.118);
        float v = 1.6 * mp.x * mp.x - mp.y;
        float deep = mix(0.3, 1.0, sc.mouth), radius = mix(0.078, 0.068, sc.mouth);
        float mouth = max(-v, length(float2(mp.x, v / deep)) - radius);
        float3 inside = ttLin(float3(0.50, 0.08, 0.10));
        float tongue = length(float2(mp.x, (v - radius * deep * 1.05) / deep)) - radius * 0.7;
        inside = mix(inside, ttLin(float3(0.95, 0.45, 0.50)), 1.0 - smoothstep(-0.004, 0.004, tongue));
        if (abs(mp.x) < radius * 0.42 && v < 0.02 * sc.mouth + 0.004) inside = float3(0.92);
        col = mix(col, inside, (1.0 - smoothstep(-0.003, 0.003, mouth)) * front);
        float2 br = float2(ax - 0.122, h.y - 0.415 - sc.brow);
        float brow = max(abs(br.y + 2.4 * br.x * br.x) - 0.009, abs(br.x) - 0.065);
        return mix(col, locks, (1.0 - smoothstep(0.0, 0.004, brow)) * front);
    }
    if (material < 14.5) {
        float3 e = normalize(h - float3(h.x < 0.0 ? -0.122 : 0.122, 0.27, 0.20));
        float lid = mix(0.80, -1.1, sc.blink);
        if (e.y > lid) return e.y > lid + 0.035 ? skin * 0.92 : locks;
        float3 g = normalize(float3(sc.gaze, 1.0));
        float c = dot(e, g);
        gloss = 1.4;
        float3 iris = mix(ttLin(float3(0.56, 0.33, 0.13)), ttLin(float3(0.27, 0.14, 0.06)), smoothstep(-0.30, 0.25, e.y - g.y));
        float3 col = mix(float3(0.93), iris, smoothstep(0.775, 0.79, c));
        col = mix(col, float3(0.01), smoothstep(0.925, 0.94, c));
        col = mix(col, float3(1.0), smoothstep(0.980, 0.986, dot(e, normalize(g + float3(-0.32, 0.32, 0.0)))));
        return mix(col, float3(1.0), smoothstep(0.994, 0.997, dot(e, normalize(g + float3(0.24, -0.22, 0.0)))));
    }
    gloss = 0.12;
    return locks * (0.55 + 0.9 * noise2(float2(h.x + h.z, h.y - 0.5 * h.z) * 34.0));
}

// Sky dome drawn in (azimuth, elevation) degrees: 0 azimuth is straight ahead.
static float3 ttSky(float3 rd, float drift) {
    float az = atan2(rd.x, -rd.z) * 57.29578;
    float el = atan2(rd.y, length(rd.xz)) * 57.29578;
    const float aa = 0.05;
    float3 col = mix(ttLin(float3(0.78, 0.92, 1.0)), ttLin(float3(0.27, 0.58, 0.96)), smoothstep(0.0, 26.0, el));
    // Cartoon sun with slowly turning rays.
    float2 s = float2(az + 20.0, el - 9.5);
    float sr = length(s);
    float rays = 2.6 + 0.9 * abs(fract(atan2(s.y, s.x) * 12.0 / ttTau + drift / 60.0) - 0.5) * 2.0;
    col += ttLin(float3(1.0, 0.85, 0.45)) * 0.35 * exp(-sr * 0.22);
    col = mix(col, ttLin(float3(1.0, 0.78, 0.18)), 1.0 - smoothstep(-aa, aa, sr - rays));
    col = mix(col, ttLin(float3(1.0, 0.93, 0.40)), 1.0 - smoothstep(-aa, aa, sr - 2.2));
    // Rainbow rising behind the hills.
    float band = (length(float2(az - 12.0, el + 1.5)) - 6.4) / 0.7;
    if (band > -0.2 && band < 6.2) {
        float3 hue = band > 5.0 ? float3(0.96, 0.26, 0.26) : band > 4.0 ? float3(1.0, 0.60, 0.20)
            : band > 3.0 ? float3(1.0, 0.90, 0.25) : band > 2.0 ? float3(0.36, 0.80, 0.36)
            : band > 1.0 ? float3(0.25, 0.60, 0.95) : float3(0.56, 0.40, 0.86);
        float edge = smoothstep(0.0, 0.08, band) * (1.0 - smoothstep(5.92, 6.0, band));
        col = mix(col, ttLin(hue), 0.85 * edge);
    }
    // Puffy clouds drift once around a 120 degree span every 720 seconds.
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float2 centre = float2(fmod(fi * 31.0 + 14.0 + drift / 6.0, 120.0) - 60.0, 10.3 + 1.6 * sin(fi * 2.4));
        float size = 2.3 + 0.5 * sin(fi * 1.7 + 1.0);
        float2 c = (float2(az, el) - centre) / size;
        float d = min(min(length(c - float2(-0.80, 0.0)) - 0.60, length(c - float2(0.0, 0.26)) - 0.84),
                      length(c - float2(0.86, -0.02)) - 0.56);
        d = min(d, max(abs(c.x) - 0.85, abs(c.y + 0.32) - 0.26));
        float3 puff = mix(ttLin(float3(0.86, 0.92, 1.0)), float3(1.0), smoothstep(-0.5, 0.3, c.y));
        col = mix(col, puff, 1.0 - smoothstep(-aa / size, aa / size, d));
    }
    // Far hills, lollipop trees and the near ridge that meets the meadow.
    float far = 2.6 + 1.1 * sin(az * 0.050 + 0.5) + 0.45 * sin(az * 0.13 + 2.0);
    col = mix(col, ttLin(float3(0.62, 0.86, 0.55)), 1.0 - smoothstep(-aa, aa, el - far));
    float slot = floor(az / 8.0), jitter = hash21(float2(slot, 5.0));
    float treeAz = (slot + 0.3 + 0.4 * jitter) * 8.0;
    float ridge = 1.1 + 0.8 * sin(treeAz * 0.075 + 4.0) + 0.3 * sin(treeAz * 0.21 + 1.0);
    float2 tree = float2(az - treeAz, el - ridge);
    col = mix(col, ttLin(float3(0.50, 0.32, 0.18)), 1.0 - smoothstep(-aa, aa, max(abs(tree.x) - 0.17, tree.y - 1.4)));
    float crown = 1.1 + 0.4 * jitter;
    float2 leaf = tree - float2(0.0, 1.3 + crown);
    col = mix(col, ttLin(float3(0.20, 0.56, 0.27)), 1.0 - smoothstep(-aa, aa, length(leaf) - crown));
    col = mix(col, ttLin(float3(0.33, 0.68, 0.30)), 1.0 - smoothstep(-aa, aa, length(leaf - crown * float2(-0.25, 0.28)) - crown * 0.55));
    float near = 1.1 + 0.8 * sin(az * 0.075 + 4.0) + 0.3 * sin(az * 0.21 + 1.0);
    return mix(col, ttLin(float3(0.43, 0.76, 0.30)), 1.0 - smoothstep(-aa, aa, el - near));
}

// Meadow, flowers, gingham picnic blanket and soft contact shadows.
static float3 ttGround(float3 x, float dist, float footprint, thread const TTScene &sc) {
    float2 g = x.xz;
    float aa = footprint + 0.002;
    float detail = 1.0 - smoothstep(0.004, 0.03, footprint);
    float3 col = mix(ttLin(float3(0.34, 0.69, 0.22)), ttLin(float3(0.47, 0.80, 0.27)), noise2(g * 0.8 + 3.0));
    col *= 1.0 + 0.22 * (noise2(g * float2(46.0, 19.0)) - 0.5) * detail;
    float2 fid = floor(g / 0.55);
    float fh = hash21(fid + 7.0);
    if (fh > 0.5) {
        float2 d = g - (fid + 0.25 + 0.5 * float2(hash21(fid + 19.0), hash21(fid + 43.0))) * 0.55;
        float r = length(d);
        if (r < 0.07) {
            float petals = 0.042 * (1.0 + 0.28 * cos(5.0 * atan2(d.y, d.x) + fh * 30.0));
            float3 petal = fh > 0.83 ? ttLin(float3(1.0, 0.62, 0.78)) : fh > 0.66 ? ttLin(float3(1.0, 0.86, 0.30)) : float3(0.95);
            col = mix(col, petal, 1.0 - smoothstep(petals - aa, petals + aa, r));
            col = mix(col, ttLin(float3(0.98, 0.66, 0.10)), 1.0 - smoothstep(0.014 - aa, 0.014 + aa, r));
        }
    }
    float2 b = g - float2(-0.10, 0.12);
    b = float2(b.x + 0.05 * b.y, b.y - 0.05 * b.x);
    float2 e = abs(b) - float2(1.85, 0.72) + 0.10;
    float blanket = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - 0.10;
    col *= 1.0 - 0.25 * exp(-max(blanket, 0.0) / 0.04);
    float2 check = step(0.5, fract(b / 0.30));
    float3 cloth = mix(ttLin(float3(1.0, 0.97, 0.92)), ttLin(float3(0.92, 0.20, 0.22)), 0.5 * (check.x + check.y));
    cloth = mix(cloth, ttLin(float3(1.0, 0.97, 0.92)), smoothstep(-0.05, -0.04, blanket));
    cloth *= 0.93 + 0.07 * noise2(b * 70.0) * detail;
    col = mix(col, cloth, 1.0 - smoothstep(-aa, aa, blanket));
    // Blob shadows, shifted away from the sun.
    float shade = 1.0;
    TTCell cell = ttCell(g + float2(-0.20, 0.145), sc);
    if (cell.alive > 0.5) {
        float side = dot(cell.c, sc.axis) < 0.0 ? -1.0 : 1.0;
        float2 d = (cell.c - side * sc.split * sc.axis) / (cell.scale * float2(0.40, 0.33));
        shade *= 1.0 - 0.45 * (1.0 - smoothstep(0.45, 1.15, length(d))) / (1.0 + 5.0 * cell.hop);
    }
    float2 kd = (g - sc.kidPos.xz - float2(0.22, -0.16)) / float2(0.36, 0.27);
    shade *= 1.0 - 0.45 * (1.0 - smoothstep(0.45, 1.2, length(kd))) / (1.0 + 6.0 * sc.kidPos.y);
    shade *= 1.0 - 0.40 * (1.0 - smoothstep(0.5, 1.25, length((g - ttBall.xz - float2(0.10, -0.07)) / 0.17)));
    col *= mix(float3(0.40, 0.50, 0.66), float3(1.0), shade);
    return mix(col, ttLin(float3(0.43, 0.76, 0.30)), smoothstep(16.0, 55.0, dist));
}

float3 shade(float2 p, float time, float2 pixel) {
    float clock = max(time, 0.0);
    float t = fmod(clock, ttLoop), drift = fmod(clock, 720.0);
    TTScene sc = ttPrepare(t);
    float px = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * px - p.x, 0.1);

    // Crane shot: starts at the toddler's eye level and rises as the crowd
    // grows. The view direction is chosen, then the camera is placed so the
    // frustum just encloses the toddler and the bear block at any aspect.
    const float focal = 1.8;
    float deep = sc.cam.y / (7.0 * ttPitch);
    float tilt = 0.035 + 0.155 * smoothstep(0.0, 0.143, deep) + 0.02 * smoothstep(0.143, 0.43, deep)
               + 0.30 * smoothstep(0.43, 1.0, deep);
    float pan = -0.03 - 0.20 * smoothstep(0.0, 0.143, deep) + 0.09 * smoothstep(0.43, 1.0, deep)
              + 0.015 * sin(ttTau * 4.0 * t / ttLoop);
    float3 fw = -float3(sin(pan) * cos(tilt), sin(tilt), cos(pan) * cos(tilt));
    float3 rt = normalize(cross(fw, float3(0.0, 1.0, 0.0))), up = cross(rt, fw);
    float right = sc.cam.x + 0.80, back = -sc.cam.y - 0.40;
    float3 keys[8] = {
        float3(-1.98, 0.0, 0.80), float3(-1.40, 1.70, 0.12), float3(-0.45, 1.70, 0.12), float3(right, 0.0, 0.55),
        float3(right, 1.10, back), float3(-0.20, 1.10, back), float3(right, 1.10, 0.30), float3(-0.20, 0.0, 0.55)};
    float2 slope = float2(halfWidth - 0.06, 0.455) / focal;
    float2 lo = float2(-1e9), hi = float2(1e9);
    for (int i = 0; i < 8; ++i) {
        float2 a = float2(dot(keys[i], rt), dot(keys[i], up));
        float c = dot(keys[i], fw);
        lo = max(lo, a - slope * c);
        hi = min(hi, a + slope * c);
    }
    float2 reach = (hi - lo) / (2.0 * slope);
    float along = min(reach.x, reach.y);
    // Spare height goes mostly above the group, toward the hills.
    float2 centre = mix(lo + slope * along, hi - slope * along, float2(0.5, 0.7));
    float3 ro = centre.x * rt + centre.y * up + along * fw;
    float3 rd = normalize(fw * focal + rt * p.x + up * p.y);
    float footprint = px / focal;

    // March only through the box that holds the characters.
    float groundT = rd.y < -1e-4 ? -ro.y / rd.y : 1e9;
    float2 extent = (sc.count - 1.0) * sc.pitch + 2.0 * sc.split * sc.axis;
    float3 boxMin = float3(-2.0, 0.0, ttBearHome.z - extent.y - 0.55);
    float3 boxMax = float3(ttBearHome.x + extent.x + 0.55, max(sc.top, sc.kidPos.y + 1.66), 0.80);
    float3 inverse = 1.0 / (rd + float3(rd.x < 0.0 ? -1e-6 : 1e-6, rd.y < 0.0 ? -1e-6 : 1e-6, rd.z < 0.0 ? -1e-6 : 1e-6));
    float3 ta = (boxMin - ro) * inverse, tb = (boxMax - ro) * inverse;
    float3 tn = min(ta, tb), tf = max(ta, tb);
    float begin = max(max(tn.x, tn.y), max(tn.z, 0.0));
    float end = min(min(min(tf.x, tf.y), tf.z), groundT);
    bool empty = begin > end;
    float hit = -1.0, material = 0.0;
    if (!empty) {
        float dist = begin;
        for (int i = 0; i < 96; ++i) {
            if (dist > end) break;
            float2 d = ttMap(ro + rd * dist, sc);
            if (d.x < max(0.0012, 0.4 * dist * footprint)) { hit = dist; material = d.y; break; }
            dist += d.x * 0.9;
        }
    }

    float3 col;
    if (hit > 0.0) {
        float3 x = ro + rd * hit;
        float2 k = float2(1.0, -1.0) * max(0.0015, hit * footprint);
        float3 n = normalize(k.xyy * ttMap(x + k.xyy, sc).x + k.yyx * ttMap(x + k.yyx, sc).x
                           + k.yxy * ttMap(x + k.yxy, sc).x + k.xxx * ttMap(x + k.xxx, sc).x);
        float gloss = 0.0, fuzz = 0.0;
        float3 base;
        if (material < 9.5) {
            TTCell cell = ttCell(x.xz, sc);
            float3 q = ttBearPoint(x, dot(cell.c, sc.axis) < 0.0 ? -1.0 : 1.0, cell, sc);
            base = ttBearColor(q, material, 1.0 - smoothstep(0.003, 0.012, hit * footprint), gloss);
            fuzz = material < 1.5 ? 1.0 : 0.0;
        } else if (material < 19.5) {
            base = ttKidColor(ttKidPoint(x, sc), material, sc, gloss);
            fuzz = material > 14.5 ? 0.6 : 0.0;
        } else {
            // Beach ball: six panels around a tilted axis and a white cap.
            float3 b = x - ttBall;
            float panel = floor(fract(atan2(b.z + 0.3 * b.y, b.x - 0.2 * b.y) / ttTau + 0.5) * 6.0);
            base = panel < 0.5 ? ttLin(float3(0.93, 0.20, 0.22)) : panel < 2.5 && panel > 1.5 ? ttLin(float3(0.20, 0.50, 0.92))
                : panel > 3.5 && panel < 4.5 ? ttLin(float3(1.0, 0.80, 0.15)) : float3(0.93);
            if (b.y > 0.145) base = float3(0.93);
            gloss = 0.8;
        }
        float ao = 0.35 + 0.65 * clamp(ttMap(x + n * 0.09, sc).x / 0.09, 0.0, 1.0);
        float ndv = max(dot(n, -rd), 0.0);
        float lit = clamp((dot(n, ttSun) + 0.35) / 1.35, 0.0, 1.0);
        float3 ambient = mix(ttLin(float3(0.62, 0.68, 0.46)), ttLin(float3(0.72, 0.84, 1.0)), 0.5 + 0.5 * n.y);
        float grounded = 0.72 + 0.28 * smoothstep(0.0, 0.3, x.y);
        col = base * (float3(0.84, 0.80, 0.72) * lit * mix(1.0, ao, 0.6) + ambient * 0.52 * ao) * grounded;
        col += base * pow(1.0 - ndv, 3.0) * (0.22 + 0.5 * fuzz) * (0.4 + 0.6 * ao);
        col += gloss * 0.8 * pow(max(dot(n, normalize(ttSun - rd)), 0.0), 70.0);
    } else if (groundT < 1e8) {
        col = ttGround(ro + rd * groundT, groundT, groundT * footprint / max(-rd.y, 0.05), sc);
    } else {
        col = ttSky(rd, drift);
    }

    // Each popped bear leaves a camera-facing comic burst and flying stars.
    // The ray is sampled at four heights to find the cells it passes through.
    if (t > ttPopStart - 0.2 && t < ttReset + 0.7 && rd.y < -1e-3) {
        for (int i = 0; i < 4; ++i) {
            float3 x = ro + rd * ((0.15 + 0.25 * float(i) - ro.y) / rd.y);
            float2 id = floor(float2(x.x - ttBearHome.x, ttBearHome.z - x.z) / ttPitch + 0.5);
            float wave = id.x + id.y;
            if (min(id.x, id.y) < 0.0 || max(id.x, id.y) > 7.0 || wave < 0.5) continue;
            float w = (t - 0.18 - (ttPopStart + ttPopSpan * (1.0 - wave / 14.0))) / 0.55;
            if (w <= 0.0 || w >= 1.0) continue;
            float3 v = ttBearHome + float3(id.x * ttPitch, 0.5, -id.y * ttPitch) - ro;
            v -= rd * dot(v, rd);
            float2 c = -float2(dot(v, rt), dot(v, up));
            float radius = length(c), angle = atan2(c.y, c.x), seed = hash21(id + 2.0);
            float fade = 1.0 - w, size = 0.50 * (1.0 - fade * fade * fade);
            float spikes = size * (0.62 + 0.76 * abs(fract(angle * 9.0 / ttTau + seed) - 0.5));
            float3 burst = mix(float3(1.0), float3(1.0, 0.86, 0.25), smoothstep(0.35, 0.9, radius / spikes));
            col = mix(col, burst, (1.0 - smoothstep(-0.015, 0.015, radius - spikes)) * pow(fade, 1.2));
            float slot = floor((angle - ttTau * seed) / (ttTau / 6.0) + 0.5);
            float aim = slot * ttTau / 6.0 + ttTau * seed;
            float2 d = abs(c - (0.28 + 0.42 * w) * float2(cos(aim), sin(aim))) / (0.11 * (1.0 - 0.5 * w));
            float tint = fmod(slot + 12.0, 3.0);
            float3 spark = tint < 0.5 ? float3(1.0, 0.45, 0.70) : tint < 1.5 ? float3(0.45, 0.80, 1.0) : float3(1.0);
            col = mix(col, spark, (1.0 - smoothstep(0.75, 1.0, pow(d.x, 0.6) + pow(d.y, 0.6))) * (1.0 - w * w));
        }
    }
    col += (hash21(pixel) - 0.5) / 255.0;
    return max(col, 0.0);
}
