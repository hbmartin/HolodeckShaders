// Black Parade — original Holodeck vector illustration and animation.
// Analytic 2D shapes, value noise and hashed details; no external assets.
// A sepia funeral march with crimson accents, in the mood of gothic
// marching-band album art; nothing was traced, sampled or copied.
// The camera tracks the column, so the marchers hold their places while the
// road, lamps and ruined skyline scroll past. Every animation is periodic over
// 240 seconds, so the loop has no seam.

constant float pdTau = 6.2831853;
constant float pdPi = 3.1415927;
constant float pdRoad = 57.6;      // road passing the front row in one loop: 0.24 per second
constant float pdGait = 192.0;     // gait cycles per loop: a footfall every 0.625 seconds
constant float pdHorizon = -0.10;
constant float pdDrop = 0.26;      // the front row stands this far below the horizon
constant float pdMan = 0.40;       // scene height of one body unit in the front row
constant float pdHorse = 0.34;     // scene height of one horse unit, its withers
constant float2 pdSun = float2(0.33, 0.20);

// One uniformed skeleton in profile, facing +x. Body units: origin on the
// ground under the hips, about one unit to the top of the skull.
struct PdMarcher {
    float gait;    // gait cycle in turns
    float stride;  // ground covered by one footfall
    float hat;     // height of the hat
    float role;    // 0 drum major, 1 bass drummer, 2 bugler, 3 standard bearer, 4 coachman
    float wave;    // cloth phase in turns
};

// Coverage of a shape from its signed distance (negative inside).
static float pdFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

// x modulo n, never negative.
static float pdWrap(float x, float n) { return x - n * floor(x / n); }

static float pdBoxD(float2 p, float2 center, float2 extent, float radius) {
    float2 d = abs(p - center) - extent + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

static float pdSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Capsule whose radius runs from ra at a to rb at b.
static float pdTaperD(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 v = b - a, w = p - a;
    float t = clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
    return length(w - v * t) - mix(ra, rb, t);
}

// First-order distance to an ellipse: its implicit value over the gradient.
static float pdEllD(float2 p, float2 center, float2 radii) {
    float2 e = (p - center) / radii;
    float k = length(e);
    float g = length(e / radii);
    return g > 1e-4 ? (k - 1.0) * k / g : -min(radii.x, radii.y);
}

// Rounded union of two distances; k is the width of the fillet.
static float pdBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 pdTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Middle joint of a two-bone limb from a to b; side picks which way it bends.
static float2 pdJoint(float2 a, float2 b, float la, float lb, float side) {
    float2 v = b - a;
    float reach = max(length(v), 1e-4);
    float d = min(reach, la + lb - 1e-4);
    float2 n = v / reach;
    float x = (la * la - lb * lb + d * d) / (2.0 * d);
    return a + n * x + side * sqrt(max(la * la - x * x, 0.0)) * float2(-n.y, n.x);
}

// A layer is (tone, red, cover), premultiplied by cover. Tone runs from ink at
// 0 to bare paper at 1; red is how much of it is crimson instead of sepia.
// pdPaint lays a shape over the layer with a darker rim just inside its edge.
static float3 pdPaint(float3 s, float tone, float red, float d, float aa) {
    float f = pdFill(d, aa);
    float rim = 0.5 + 0.5 * smoothstep(0.0, 0.016, -d);
    return float3(mix(s.xy, float2(tone * rim, red), f), s.z + f * (1.0 - s.z));
}

static float3 pdMark(float3 s, float tone, float red, float cover) {
    return float3(mix(s.xy, float2(tone, red), cover), s.z + cover * (1.0 - s.z));
}

// Lays a layer over the scene (tone, red), fading it into the haze with distance.
static float2 pdOver(float2 scene, float3 layer, float haze, float hazeTone) {
    return scene * (1.0 - layer.z) + float2(mix(layer.x, hazeTone * layer.z, haze), layer.y * (1.0 - 0.6 * haze));
}

// Ankle of a walking leg relative to its rest point; c is the gait cycle in
// turns. The foot stays planted for the first `stance` of the cycle and moves
// back at a constant rate, so it cannot slide on the scrolling road.
static float2 pdStep(float c, float stance, float stride, float lift) {
    c = fract(c);
    float swing = clamp((c - stance) / (1.0 - stance), 0.0, 1.0);
    float x = c < stance ? 0.5 - c / stance : swing * swing * (3.0 - 2.0 * swing) - 0.5;
    return float2(stride * x, lift * sin(pdPi * swing));
}

// Shade of a rose seen from above; r is in units of its radius.
static float pdRose(float2 r) {
    float l = length(r);
    float swirl = sin(2.0 * atan2(r.y, r.x) + 17.0 * sqrt(l));
    return (0.42 + 0.42 * smoothstep(-0.5, 0.6, swirl)) * (1.0 - 0.3 * l);
}

// Distance to a streamer flying back (toward -x) from anchor as a travelling wave.
static float pdRibbonD(float2 m, float2 anchor, float len, float amp, float waves, float phase, float droop, float width) {
    float u = anchor.x - m.x;
    float t = clamp(u / len, 0.0, 1.0);
    float arg = pdTau * (waves * t - phase);
    float y = anchor.y - droop * len * t * t + amp * t * sin(arg);
    float slope = -2.0 * droop * t + amp * (sin(arg) + pdTau * waves * t * cos(arg)) / len;
    float d = abs(m.y - y) / sqrt(1.0 + slope * slope) - width * (1.0 - 0.6 * t);
    return max(d, max(-u, u - len));
}

// Tattered standard streaming back from `top`, its upper corner on the pole.
static float3 pdBanner(float3 s, float2 m, float2 top, float drop, float len, float wave, float aa) {
    float u = top.x - m.x;
    float t = clamp(u / len, 0.0, 1.0);
    float arg = pdTau * (1.5 * t - wave);
    float cy = m.y - top.y + 0.5 * drop - 0.07 * t * sin(arg) + 0.12 * t * t;
    float halfHeight = 0.5 * drop * (1.0 - 0.2 * t);
    float tear = 0.13 * (1.0 - min(abs(cy) / halfHeight, 1.0)) + 0.035 * noise2(float2(cy * 38.0, 2.0));
    float cloth = max(abs(cy) - halfHeight, max(-u, u - len + tear));
    s = pdPaint(s, 0.085 + 0.05 * t * sin(arg + 1.2), 0.0, cloth, aa);
    s = pdMark(s, 0.58, 0.0, pdFill(max(abs(cloth + 0.03) - 0.006, u - len + 0.17), aa));
    float2 e = float2(u - 0.40 * len, cy);
    return pdPaint(s, pdRose(e / (0.3 * drop)), 1.0, max(length(e) - 0.3 * drop, cloth + 0.02), aa);
}

// Skull in profile; f is relative to the middle of the head, open the jaw angle.
static float3 pdSkull(float3 s, float2 f, float open, float aa) {
    float2 j = pdTurn(f - float2(-0.015, -0.03), open);
    float jaw = pdBlend(pdTaperD(j, float2(0.0, 0.004), float2(0.012, -0.046), 0.017, 0.014),
                        pdTaperD(j, float2(0.012, -0.046), float2(0.088, -0.052), 0.014, 0.013), 0.01);
    s = pdPaint(s, 0.76, 0.0, jaw, aa);
    float skull = pdBlend(length(f - float2(-0.012, 0.012)) - 0.074,
                          pdBoxD(f, float2(0.05, -0.032), float2(0.036, 0.03), 0.014), 0.022);
    s = pdPaint(s, 0.88, 0.0, skull, aa);
    float teeth = pdBoxD(f, float2(0.058, -0.069), float2(0.027, 0.008), 0.003);
    s = pdPaint(s, 0.95, 0.0, teeth, aa);
    s = pdMark(s, 0.1, 0.0, pdFill(max(abs(fract(f.x / 0.0108) - 0.5) * 0.0108 - 0.0014, teeth), aa));
    s = pdMark(s, 0.04, 0.0, pdFill(pdEllD(pdTurn(f - float2(0.043, 0.0), -0.5), float2(0.0), float2(0.019, 0.027)), aa));
    s = pdMark(s, 0.05, 0.0, pdFill(pdEllD(pdTurn(f - float2(0.079, -0.028), -0.4), float2(0.0), float2(0.008, 0.015)), aa));
    return pdMark(s, 0.45, 0.0, 0.6 * pdFill(pdEllD(f, float2(0.012, -0.047), float2(0.012, 0.02)), aa * 2.0));
}

// Shako with a peak, bands, badge, chin strap and plume; brim 1 makes it a
// top hat with a crimson band instead.
static float3 pdHat(float3 s, float2 f, float height, float brim, float plume, float red, float sway, float aa) {
    float y0 = 0.055;
    float top = y0 + height;
    float2 hq = float2((f.x + 0.012) / (1.0 + 0.16 * clamp((f.y - y0) / height, 0.0, 1.0)), f.y);
    float crown = pdBoxD(hq, float2(0.0, y0 + 0.5 * height), float2(0.064, 0.5 * height), 0.008);
    float peak = pdBoxD(f, float2(0.055 - 0.067 * brim, y0 + 0.004), float2(0.062 + 0.067 * brim, 0.009), 0.009);
    if (plume > 0.0) {
        float2 root = float2(0.012, top - 0.012);
        float2 end = root + float2(-0.05 - 0.05 * sway, plume);
        float2 mid = mix(root, end, 0.55) + float2(0.022, 0.0);
        float feather = pdBlend(pdTaperD(f, root, mid, 0.018, 0.22 * plume), pdTaperD(f, mid, end, 0.22 * plume, 0.012), 0.02);
        s = pdPaint(s, mix(0.7, 0.8, red), red, feather + 0.022 * (noise2(f * 70.0) - 0.5), aa);
    }
    s = pdPaint(s, 0.07, 0.0, min(crown, peak), aa);
    s = pdMark(s, mix(0.64, 0.8, brim), brim, pdFill(max(crown + 0.004, abs(f.y - y0 - 0.026) - 0.010), aa));
    s = pdMark(s, 0.45, 0.0, (1.0 - brim) * pdFill(max(crown + 0.004, abs(f.y - top + 0.016) - 0.006), aa));
    float badge = abs(f.x + 0.012) + 0.8 * abs(f.y - y0 - 0.58 * height) - 0.03;
    s = pdMark(s, 0.74, 0.0, (1.0 - brim) * pdFill(badge * 0.7, aa));
    return pdMark(s, 0.16, 0.0, (1.0 - brim) * pdFill(pdSegD(f, float2(0.04, y0), float2(0.062, -0.088)) - 0.0045, aa));
}

static float3 pdLeg(float3 s, float2 m, float2 hip, float2 ankle, float tone, float aa) {
    float2 knee = pdJoint(hip, ankle, 0.25, 0.24, 1.0);
    float leg = pdBlend(pdTaperD(m, hip, knee, 0.05, 0.036), pdTaperD(m, knee, ankle, 0.036, 0.027), 0.02);
    s = pdPaint(s, tone, 0.0, leg, aa);
    s = pdMark(s, 0.42, 0.0, 0.8 * pdFill(min(pdSegD(m, hip, knee), pdSegD(m, knee, ankle)) - 0.0045, aa));
    float boot = min(pdTaperD(m, mix(knee, ankle, 0.5), ankle, 0.036, 0.031),
                     pdBoxD(m, ankle + float2(0.032, -0.019), float2(0.058, 0.021), 0.018));
    return pdPaint(s, tone * 0.45, 0.0, boot, aa);
}

static float3 pdArm(float3 s, float2 m, float2 shoulder, float2 hand, float tone, float aa) {
    float2 elbow = pdJoint(shoulder, hand, 0.17, 0.16, -1.0);
    float sleeve = pdBlend(pdTaperD(m, shoulder, elbow, 0.046, 0.036), pdTaperD(m, elbow, hand, 0.036, 0.03), 0.015);
    s = pdPaint(s, tone, 0.0, sleeve, aa);
    s = pdPaint(s, 0.62, 0.0, pdTaperD(m, mix(elbow, hand, 0.66), mix(elbow, hand, 0.86), 0.035, 0.034), aa);
    return pdPaint(s, 0.86, 0.0, length(m - hand) - 0.027, aa);
}

static float3 pdMarcher(float2 m, float aa, PdMarcher who) {
    float3 s = float3(0.0);
    float role = who.role;
    bool major = role < 0.5, drummer = role > 0.5 && role < 1.5, bugler = role > 1.5 && role < 2.5;
    bool bearer = role > 2.5 && role < 3.5, seated = role > 3.5;
    if (abs(m.x) > (major ? 0.72 : 0.62) || m.y < -0.04 || m.y > (bearer ? 1.98 : 1.5)) return s;

    float c = who.gait;
    float turn = pdTau * c;
    float2 hip = float2(0.0, seated ? 0.47 : 0.485 - 0.012 * cos(2.0 * turn));
    float2 nearAnkle = seated ? float2(0.25, 0.16) : float2(0.0, 0.04) + pdStep(c, 0.5, who.stride, 0.10);
    float2 farAnkle = seated ? float2(0.21, 0.175) : float2(0.0, 0.04) + pdStep(c + 0.5, 0.5, who.stride, 0.10);
    float2 sh = hip + float2(0.035, 0.31);
    float2 arm = sh + float2(-0.012, -0.03);
    float2 head = sh + float2(0.04, 0.125);
    float beat = fract(2.0 * c);     // 0 at each footfall
    float pump = sin(2.0 * turn);

    // Each role's prop, then where its hands go.
    float lean = 0.38 + 0.10 * pump;
    float2 staffAxis = float2(sin(lean), cos(lean));
    float2 drum = hip + float2(0.215, 0.14);
    float raised = smoothstep(0.04, 0.55, beat) * (1.0 - pow(clamp((beat - 0.78) / 0.22, 0.0, 1.0), 2.0));
    float2 mallet = drum + mix(float2(0.02, 0.0), float2(0.12, 0.30), raised);
    float tilt = 0.14 + 0.03 * pump;
    float2 bore = float2(cos(tilt), sin(tilt));
    float2 mouth = head + float2(0.09, -0.06);
    float2 butt = hip + float2(0.12, -0.10), tip = float2(0.20, 1.86);

    float2 swing = float2(0.17 * cos(turn), -0.27 + 0.05 * abs(cos(turn)));
    float2 nearHand = arm + float2(-swing.x, swing.y);
    float2 farHand = arm + swing;
    float nod = 0.05 * sin(2.0 * turn + 0.8);
    float open = 0.03;
    if (major) {
        nearHand = arm + float2(0.25, 0.10 + 0.07 * pump);
        open = 0.13 + 0.10 * pump;
    } else if (drummer) {
        nearHand = drum + mix(float2(-0.04, 0.09), float2(0.0, 0.17), raised);
    } else if (bugler) {
        nearHand = mouth + 0.13 * bore - float2(0.0, 0.012);
        nod = -0.10;
    } else if (bearer) {
        nearHand = mix(butt, tip, (hip.y + 0.13 - butt.y) / (tip.y - butt.y));
        farHand = mix(butt, tip, (hip.y + 0.33 - butt.y) / (tip.y - butt.y));
    } else {
        nearHand = arm + float2(0.22, -0.11);
        farHand = arm + float2(0.20, -0.09);
        nod = 0.03 * sin(turn);
        open = 0.06;
    }

    // Far arm and leg, a shade lighter than the near side.
    if (!drummer) s = pdArm(s, m, arm + float2(0.02, 0.0), farHand, 0.17, aa);
    s = pdLeg(s, m, hip + float2(0.01, 0.0), farAnkle, 0.17, aa);
    if (major) {
        float sway = 0.04 * sin(2.0 * turn - 0.9);
        float tails = min(pdTaperD(m, hip + float2(-0.045, 0.02), hip + float2(-0.15 - sway, -0.29), 0.05, 0.016),
                          pdTaperD(m, hip + float2(-0.03, 0.02), hip + float2(-0.09 - 0.6 * sway, -0.31), 0.05, 0.016));
        s = pdPaint(s, 0.07, 0.0, tails, aa);
    }
    if (bearer) s = pdBanner(s, m, float2(0.196, 1.78), 0.50, 0.44, who.wave, aa);
    s = pdLeg(s, m, hip, nearAnkle, 0.09, aa);

    // Jacket with braid rows across the chest, each ending in a button: they read as ribs.
    float jacket = pdBlend(pdTaperD(m, hip + float2(0.0, 0.03), sh - float2(0.0, 0.088), 0.066, 0.094),
                           pdTaperD(m, hip + float2(-0.004, 0.03), hip + float2(-0.012, -0.065), 0.066, 0.08), 0.03);
    s = pdPaint(s, 0.085, 0.0, jacket, aa);
    float rows = (m.y - hip.y - 0.075) / 0.046;
    float rowY = (fract(rows) - 0.5) * 0.046;
    float outside = max(-rows, rows - 5.0) * 0.046;
    float spine = mix(hip.x, sh.x, clamp((m.y - hip.y) / 0.31, 0.0, 1.0)) - 0.02;
    s = pdMark(s, 0.74, 0.0, pdFill(max(max(abs(rowY) - 0.0065, spine - m.x), max(jacket + 0.016, outside)), aa));
    s = pdMark(s, 0.82, 0.0, pdFill(max(length(float2(m.x - spine, rowY)) - 0.012, outside), aa));

    // Neck, collar, skull and hat.
    s = pdPaint(s, 0.8, 0.0, pdSegD(m, sh + float2(0.012, 0.02), head + float2(-0.02, -0.05)) - 0.017, aa);
    s = pdPaint(s, 0.085, 0.0, pdBoxD(m, sh + float2(0.012, 0.03), float2(0.042, 0.024), 0.012), aa);
    float2 f = pdTurn(m - head, nod);
    s = pdSkull(s, f, open, aa);
    s = pdHat(s, f, who.hat, seated ? 1.0 : 0.0, major ? 0.24 : (seated ? 0.0 : 0.10), major ? 1.0 : 0.0,
              sin(pdTau * who.wave), aa);

    if (major) {
        // Mace pumped once per footfall, with two streamers under its head.
        float2 v = m - nearHand;
        float2 k = float2(dot(v, staffAxis), staffAxis.x * v.y - staffAxis.y * v.x);
        float2 knob = nearHand + 0.47 * staffAxis;
        s = pdPaint(s, 0.72, 1.0, pdRibbonD(m, knob, 0.30, 0.05, 1.3, who.wave, 0.20, 0.014), aa);
        s = pdPaint(s, 0.60, 1.0, pdRibbonD(m, knob, 0.23, 0.04, 1.0, who.wave + 0.4, 0.55, 0.011), aa);
        float staff = min(pdBoxD(k, float2(0.11, 0.0), float2(0.40, 0.010), 0.006),
                          pdTaperD(k, float2(-0.29, 0.0), float2(-0.36, 0.0), 0.012, 0.002));
        s = pdPaint(s, 0.12, 0.0, staff, aa);
        s = pdMark(s, 0.62, 0.0, pdFill(max(staff + 0.003, (abs(fract(k.x / 0.07) - 0.5) - 0.18) * 0.07), aa));
        float crownD = min(length(k - float2(0.545, 0.0)) - 0.044, pdTaperD(k, float2(0.58, 0.0), float2(0.66, 0.0), 0.016, 0.003));
        s = pdPaint(s, 0.74, 0.0, crownD, aa);
    } else if (drummer) {
        // Bass drum carried on the chest, struck on every footfall.
        float2 k = m - drum;
        float r = length(k);
        s = pdPaint(s, 0.3, 0.0, pdSegD(m, sh + float2(-0.03, 0.0), drum + float2(0.02, 0.19)) - 0.01, aa);
        s = pdPaint(s, 0.09, 0.0, r - 0.20, aa);
        s = pdPaint(s, 0.78 + 0.14 * exp(-7.0 * beat) - 0.1 * smoothstep(0.05, 0.172, r), 0.0, r - 0.172, aa);
        s = pdMark(s, 0.3, 0.0, pdFill(abs(r - 0.148) - 0.004, aa));
        float sector = pdTau / 10.0;
        float da = (fract(atan2(k.y, k.x) / sector) - 0.5) * sector;
        s = pdMark(s, 0.7, 0.0, pdFill(length(float2(r * cos(da) - 0.186, r * sin(da))) - 0.009, aa));
        s = pdPaint(s, pdRose(k / 0.09), 1.0, r - 0.09, aa);
        s = pdPaint(s, 0.2, 0.0, pdSegD(m, nearHand, mallet) - 0.009, aa);
        s = pdPaint(s, 0.9, 0.0, length(m - mallet) - 0.036, aa);
    } else if (bugler) {
        // Bugle with a swallow-tailed pennant hanging from its tube.
        float2 v = m - mouth;
        float2 k = float2(dot(v, bore), bore.x * v.y - bore.y * v.x);
        float2 e = float2(k.x - 0.225 + 0.35 * (k.y + 0.012) * sin(pdTau * who.wave), k.y);
        float flag = max(pdBoxD(e, float2(0.0, -0.085), float2(0.06, 0.075), 0.0), -0.118 - 0.9 * abs(e.x) - e.y);
        s = pdPaint(s, 0.08, 0.0, flag, aa);
        s = pdMark(s, 0.75, 1.0, pdFill(max(length(e - float2(0.0, -0.062)) - 0.03, flag), aa));
        float horn = min(pdBoxD(k, float2(0.14, 0.0), float2(0.14, 0.008), 0.006),
                         max(pdTaperD(k, float2(0.26, 0.0), float2(0.36, 0.0), 0.010, 0.055), k.x - 0.365));
        horn = min(horn, abs(pdEllD(k, float2(0.15, -0.016), float2(0.055, 0.018))) - 0.006);
        s = pdPaint(s, 0.76, 0.0, horn, aa);
    } else if (bearer) {
        s = pdPaint(s, 0.16, 0.0, pdSegD(m, butt, tip) - 0.011, aa);
        s = pdPaint(s, 0.78, 0.0, pdTaperD(m, tip, tip + float2(0.006, 0.075), 0.022, 0.002), aa);
    } else {
        s = pdPaint(s, 0.15, 0.0, pdSegD(m, nearHand, nearHand + float2(0.26, 0.40)) - 0.005, aa);
    }

    s = pdArm(s, m, arm, nearHand, 0.085, aa);
    float2 ep = m - sh - float2(-0.012, 0.0);
    float fringe = max(pdBoxD(ep, float2(0.0, -0.022), float2(0.05, 0.016), 0.0), abs(fract(ep.x / 0.012) - 0.5) * 0.012 - 0.0035);
    s = pdMark(s, 0.62, 0.0, pdFill(fringe, aa));
    return pdPaint(s, 0.72, 0.0, pdBoxD(ep, float2(0.0, 0.004), float2(0.055, 0.014), 0.012), aa);
}

// Far rank in body units: plain silhouettes with pikes, one every 0.56.
static float3 pdCrowd(float2 m, float aa, float c, float wave) {
    float3 s = float3(0.0);
    if (m.y < -0.03 || m.y > 1.9) return s;
    float cell = floor(m.x / 0.56 + 0.5);
    float h = hash21(float2(cell, 21.0));
    float2 k = float2(m.x - cell * 0.56, m.y);
    float swing = 0.17 * cos(pdTau * c);
    float bob = -0.015 * cos(2.0 * pdTau * c);
    float body = min(pdTaperD(k, float2(0.0, 0.5 + bob), float2(0.02, 0.78 + bob), 0.085, 0.10), length(k - float2(0.045, 0.92 + bob)) - 0.07);
    body = min(body, pdBoxD(k, float2(0.035, 1.05 + bob), float2(0.062, 0.075), 0.01));
    body = min(body, min(pdTaperD(k, float2(0.0, 0.47 + bob), float2(swing, 0.03), 0.06, 0.04),
                         pdTaperD(k, float2(0.0, 0.47 + bob), float2(-swing, 0.03), 0.06, 0.04)));
    float2 tip = float2(0.19, 1.58 + 0.2 * h + bob);
    body = min(body, pdSegD(k, float2(0.13, 0.5 + bob), tip) - 0.008);
    float flutter = 0.03 * sin(pdTau * (wave + h));
    body = min(body, pdTaperD(k, tip - float2(0.0, 0.03), tip + float2(-0.2, flutter - 0.07), 0.04, 0.004));
    return pdPaint(s, 0.12, 0.0, body, aa);
}

static float3 pdHorseLeg(float3 s, float2 b, float2 joint, float2 fetlock, float upper, float lower, float bend, float tone, float aa) {
    float2 knee = pdJoint(joint, fetlock, upper, lower, bend);
    float2 hoof = fetlock + float2(0.04, -0.06);
    float bones = min(min(pdTaperD(b, joint, knee, 0.04, 0.024), pdTaperD(b, knee, fetlock, 0.022, 0.02)), pdSegD(b, fetlock, hoof) - 0.02);
    bones = min(bones, min(length(b - knee), length(b - fetlock)) - 0.036);
    s = pdPaint(s, tone, 0.0, bones, aa);
    return pdPaint(s, tone * 0.2, 0.0, pdBoxD(b, hoof + float2(0.012, -0.012), float2(0.05, 0.03), 0.012), aa);
}

// Skeleton horse under a black caparison, walking toward +x. Horse units:
// origin on the ground under the barrel, one unit to the withers.
static float3 pdSteed(float2 g, float aa, float c, float wave, float stride) {
    float3 s = float3(0.0);
    if (g.x < -1.0 || g.x > 1.05 || g.y < -0.03 || g.y > 1.85) return s;
    float turn = pdTau * c;
    float bob = 0.012 * sin(2.0 * turn);
    float2 b = g - float2(0.0, bob);
    float2 rest = float2(0.0, 0.10 - bob);
    float2 hind = float2(-0.36, 0.66), fore = float2(0.30, 0.64);

    // Tail.
    float2 t1 = float2(-0.69, 0.87);
    float2 t2 = t1 + float2(-0.06 + 0.04 * sin(2.0 * turn), -0.22);
    float2 t3 = t2 + float2(0.02 + 0.06 * sin(2.0 * turn - 1.0), -0.24);
    float tail = pdBlend(pdBlend(pdTaperD(b, float2(-0.56, 0.93), t1, 0.045, 0.06), pdTaperD(b, t1, t2, 0.06, 0.05), 0.03),
                         pdTaperD(b, t2, t3, 0.05, 0.01), 0.03);
    s = pdPaint(s, 0.05, 0.0, tail + 0.03 * (noise2(b * 45.0) - 0.5), aa);

    // Four-beat walk: far hind, far fore, near hind, near fore.
    s = pdHorseLeg(s, b, hind + float2(0.03, 0.0), float2(hind.x - 0.01, 0.0) + rest + pdStep(c, 0.6, stride, 0.09), 0.33, 0.33, -1.0, 0.5, aa);
    s = pdHorseLeg(s, b, fore + float2(0.03, 0.0), float2(fore.x + 0.03, 0.0) + rest + pdStep(c + 0.25, 0.6, stride, 0.11), 0.32, 0.30, 1.0, 0.5, aa);
    s = pdHorseLeg(s, b, hind, float2(hind.x - 0.04, 0.0) + rest + pdStep(c + 0.5, 0.6, stride, 0.09), 0.33, 0.33, -1.0, 0.84, aa);
    s = pdHorseLeg(s, b, fore, float2(fore.x, 0.0) + rest + pdStep(c + 0.75, 0.6, stride, 0.11), 0.32, 0.30, 1.0, 0.84, aa);

    // Mane locks blow back from the crest of the neck.
    float nod = 0.05 * sin(2.0 * turn + 1.2);
    float2 crest = float2(0.33, 0.92);
    float2 poll = float2(0.63 + 0.5 * nod, 1.33 - 0.4 * nod);
    float2 along = normalize(poll - crest);
    float2 up = float2(-along.y, along.x);
    float mane = 1.0;
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float t = 0.12 + 0.16 * fi;
        float blow = pdTau * (wave + 0.17 * fi);
        float2 root = mix(crest, poll, t) + up * mix(0.15, 0.07, t);
        mane = min(mane, pdTaperD(b, root, root + float2(-0.15 + 0.03 * sin(blow), -0.02 - 0.012 * fi + 0.03 * cos(blow)), 0.045, 0.006));
    }
    s = pdPaint(s, 0.045, 0.0, mane, aa);

    // Caparison over the barrel and neck, with a scalloped, swinging hem.
    float trunk = min(pdSegD(b, float2(-0.40, 0.84), float2(0.30, 0.86)) - 0.17, length(b - float2(0.33, 0.80)) - 0.18);
    float sway = 0.012 * sin(2.0 * turn + 0.9 + b.x * 4.0);
    float hem = 0.47 + 0.028 * cos(pdTau * b.x / 0.17) + sway;
    float cloth = max(pdBoxD(b, float2(-0.06, 0.72), float2(0.48, 0.30), 0.14), hem - b.y);
    float drape = pdBlend(pdBlend(trunk, cloth, 0.05), pdTaperD(b, crest, poll, 0.17, 0.085), 0.05);
    s = pdPaint(s, 0.08, 0.0, drape, aa);
    s = pdMark(s, 0.62, 0.0, pdFill(max(abs(b.y - hem - 0.045) - 0.007, cloth + 0.004), aa));
    float2 tassel = float2((fract(b.x / 0.17) - 0.5) * 0.17, b.y - 0.428 - sway);
    s = pdPaint(s, 0.7, 1.0, max(length(tassel) - 0.018, abs(b.x + 0.06) - 0.46), aa);
    float2 e = b - float2(-0.12, 0.83);
    s = pdMark(s, 0.6, 0.0, pdFill(abs(length(e) - 0.115) - 0.006, aa));
    s = pdPaint(s, pdRose(e / 0.09), 1.0, length(e) - 0.09, aa);
    s = pdPaint(s, 0.42, 0.0, pdSegD(b, float2(0.30, 0.74), float2(-0.98, 0.62)) - 0.009, aa);

    // Head plume, then the bare skull with its bridle.
    float2 root = poll + float2(-0.01, 0.06);
    float2 end = root + float2(-0.07 - 0.05 * sin(pdTau * wave), 0.32);
    float2 mid = mix(root, end, 0.55) + float2(0.03, 0.0);
    float feather = pdBlend(pdTaperD(b, root, mid, 0.022, 0.06), pdTaperD(b, mid, end, 0.06, 0.012), 0.02);
    s = pdPaint(s, 0.8, 1.0, feather + 0.028 * (noise2(b * 55.0) - 0.5), aa);

    float2 h = pdTurn(b - poll, 0.6 * nod);
    float jaw = pdTaperD(h, float2(0.03, -0.115), float2(0.215, -0.325), 0.06, 0.022);
    float face = pdTaperD(h, float2(0.035, -0.03), float2(0.245, -0.30), 0.078, 0.038);
    s = pdPaint(s, 0.76, 0.0, jaw, aa);
    s = pdPaint(s, 0.88, 0.0, face, aa);
    s = pdMark(s, 0.04, 0.0, pdFill(pdEllD(pdTurn(h - float2(0.085, -0.075), 0.9), float2(0.0), float2(0.034, 0.025)), aa));
    s = pdMark(s, 0.05, 0.0, pdFill(max(pdTaperD(h, float2(0.185, -0.205), float2(0.262, -0.275), 0.005, 0.02), face + 0.008), aa));
    float2 axis = float2(0.614, -0.789);
    float2 hv = h - float2(0.035, -0.03);
    float2 hk = float2(dot(hv, axis), axis.x * hv.y - axis.y * hv.x);
    float gum = max(abs(hk.y + mix(0.078, 0.038, clamp(hk.x / 0.342, 0.0, 1.0)) - 0.006) - 0.013, max(0.19 - hk.x, hk.x - 0.335));
    s = pdMark(s, 0.12, 0.0, pdFill(max(gum, abs(fract(hk.x / 0.02) - 0.5) * 0.02 - 0.003), aa));
    s = pdMark(s, 0.1, 0.0, pdFill(max(abs(hk.x - 0.262) - 0.009, min(face, jaw)), aa));
    float2 rosette = h - float2(0.03, -0.005);
    return pdPaint(s, pdRose(rosette / 0.03), 1.0, length(rosette) - 0.03, aa);
}

// Spoked wheel; k is relative to the hub. It turns a whole number of spoke
// gaps per loop, close to the rate a wheel of this radius rolls.
static float3 pdWheel(float3 s, float2 k, float r, float ph, float aa) {
    float l = length(k);
    if (l > r + 0.02) return s;
    float sector = pdTau / 10.0;
    float gaps = round(pdRoad / (pdHorse * r * sector));
    float da = (fract((atan2(k.y, k.x) + 1e-4) / sector + gaps * ph + 0.5) - 0.5) * sector;
    float wheel = min(min(abs(l - r + 0.03) - 0.03, max(abs(l * sin(da)) - 0.014, l - r)), l - 0.06);
    s = pdPaint(s, 0.07, 0.0, wheel, aa);
    s = pdMark(s, 0.5, 0.0, pdFill(abs(l - r + 0.03) - 0.006, aa));
    return pdPaint(s, 0.6, 0.0, l - 0.028, aa);
}

// Bell float in horse units: origin on the ground under the middle of its bed.
static float3 pdWagon(float2 w, float aa, float ph, float wave) {
    float3 s = float3(0.0);
    if (abs(w.x) > 1.0 || w.y < -0.03 || w.y > 2.0) return s;
    float2 a = float2(abs(w.x), w.y);

    // Belfry: a streamer, two posts, a beam, braces and spiked finials.
    s = pdPaint(s, 0.7, 1.0, pdRibbonD(w, float2(0.0, 1.82), 0.78, 0.09, 2.0, wave, 0.25, 0.016), aa);
    float frame = min(pdBoxD(a, float2(0.25, 1.18), float2(0.022, 0.45), 0.0), pdBoxD(w, float2(0.0, 1.62), float2(0.31, 0.026), 0.01));
    frame = min(frame, pdSegD(a, float2(0.25, 1.42), float2(0.10, 1.60)) - 0.014);
    frame = min(frame, min(pdTaperD(a, float2(0.25, 1.64), float2(0.25, 1.78), 0.02, 0.003),
                           pdTaperD(w, float2(0.0, 1.64), float2(0.0, 1.84), 0.022, 0.003)));
    s = pdPaint(s, 0.1, 0.0, frame, aa);

    // Tolling bell with a lagging clapper.
    float toll = pdTau * ph * 48.0;
    float2 b = pdTurn(w - float2(0.0, 1.585), -0.36 * sin(toll));
    float t = -b.y;
    float flare = 0.055 + 0.075 * smoothstep(0.03, 0.22, t) + 0.085 * pow(clamp(t / 0.44, 0.0, 1.0), 5.0);
    float bell = 0.8 * max(abs(b.x) - flare, max(0.02 - t, t - 0.44));
    s = pdPaint(s, 0.1, 0.0, length(b - float2(0.075 * sin(toll - 1.1), -0.465)) - 0.034, aa);
    float glint = (b.x + 0.45 * flare) / 0.025;
    s = pdPaint(s, 0.22 + 0.3 * exp(-glint * glint), 0.0, bell, aa);
    s = pdMark(s, 0.5, 0.0, pdFill(max(bell + 0.004, abs(t - 0.405) - 0.012), aa));
    s = pdPaint(s, 0.1, 0.0, pdBoxD(b, float2(0.0, -0.008), float2(0.075, 0.022), 0.008), aa);

    // Heap of roses on the bed: mostly crimson, a few bone white.
    float heap = max(w.y - 0.76 - 0.17 * (1.0 - a.x * a.x / 0.3844) - 0.025 * sin(w.x * 23.0), max(a.x - 0.62, 0.70 - w.y));
    if (heap < 0.05) {
        s = pdPaint(s, 0.1, 0.0, heap, aa);
        float2 rg = w / 0.12;
        rg.x += 0.5 * pdWrap(floor(rg.y), 2.0);
        float2 id = floor(rg);
        float2 rl = (fract(rg) - 0.5) * 0.12 - 0.016 * (float2(hash21(id + 3.0), hash21(id + 9.0)) - 0.5);
        float rh = hash21(id + 31.0);
        float pale = step(0.84, rh);
        s = pdPaint(s, pdRose(pdTurn(rl, rh * 6.0) / 0.052), 1.0 - pale, max(length(rl) - 0.052, heap - 0.03), aa);
    }

    // Bed, footboard and box seat, hung with scalloped swags and rose knots.
    float bed = min(pdBoxD(w, float2(0.0, 0.64), float2(0.66, 0.10), 0.02), pdTaperD(w, float2(0.60, 0.62), float2(0.88, 0.47), 0.03, 0.02));
    bed = min(bed, pdBoxD(w, float2(0.50, 0.79), float2(0.13, 0.05), 0.02));
    s = pdPaint(s, 0.085, 0.0, bed, aa);
    s = pdMark(s, 0.6, 0.0, pdFill(max(abs(w.y - 0.70) - 0.006, a.x - 0.62), aa));
    s = pdMark(s, 0.4, 0.0, pdFill(max(abs(w.y - 0.585) - 0.004, a.x - 0.62), aa));
    float span = w.x / 0.22;
    float2 g = float2((fract(span) - 0.5) * 0.22, w.y - 0.555);
    float inside = max(g.y, a.x - 0.66);
    s = pdPaint(s, pdWrap(floor(span), 2.0) < 0.5 ? 0.07 : 0.2, 0.0, max(length(g) - 0.125, inside), aa);
    s = pdMark(s, 0.6, 0.0, pdFill(max(abs(length(g) - 0.105) - 0.005, inside), aa));
    float2 knot = float2((fract(span + 0.5) - 0.5) * 0.22, w.y - 0.555);
    s = pdPaint(s, pdRose(knot / 0.034), 1.0, max(length(knot) - 0.034, a.x - 0.68), aa);

    s = pdWheel(s, w - float2(-0.42, 0.29), 0.29, ph, aa);
    return pdWheel(s, w - float2(0.40, 0.21), 0.21, ph, aa);
}

// Smoky sepia sky with a low, veiled sun; a tone.
static float pdSky(float2 q, float ph) {
    float tone = mix(0.80, 0.46, smoothstep(-0.12, 0.62, q.y));
    float r = length(q - pdSun);
    tone += 0.14 * exp(-2.2 * r);
    tone = mix(tone, 1.0, smoothstep(0.165, 0.148, r));
    // The smoke wanders round a slow circle so that it meets itself at the loop.
    float2 drift = 0.9 * float2(cos(pdTau * ph), sin(pdTau * ph));
    float2 u = float2(q.x * 1.3, q.y * 2.6);
    float warp = fbm(u * 1.2 - 0.6 * drift.yx + 3.1);
    float smoke = fbm(u + drift + float2(1.2, 0.6) * warp);
    float bank = smoothstep(0.36, 0.66, smoke);
    return mix(tone, mix(0.34, 0.70, exp(-2.0 * r)) + 0.6 * (smoke - 0.5), (0.85 - 0.45 * exp(-5.0 * r)) * bank);
}

// Cobbled road in perspective; a tone. Setts repeat every pdRoad along the march.
static float pdGround(float2 q, float ph, float pixelSize, float hazeTone) {
    float d = max((pdHorizon - q.y) / pdDrop, 1e-3);   // 1 at the front row, 0 at the horizon
    float gz = 1.0 / d;
    float row = floor(gz / 0.03);
    float fz = gz / 0.03 - row;
    float sx = (q.x / d + pdRoad * ph) / 0.05 + 0.5 * pdWrap(row, 2.0);
    float col = floor(sx);
    float fx = sx - col;
    float detail = 1.0 - smoothstep(0.25, 0.7, pixelSize / (pdDrop * d * d * 0.03));
    float jointX = 1.0 - smoothstep(0.003, 0.003 + 1.5 * pixelSize / d, min(fx, 1.0 - fx) * 0.05);
    float jointZ = 1.0 - smoothstep(0.002, 0.002 + 1.5 * pixelSize / (pdDrop * d * d), min(fz, 1.0 - fz) * 0.03);
    float tone = mix(0.60, 0.36, smoothstep(0.0, 1.3, d));
    tone += detail * (0.08 * (hash21(float2(pdWrap(col, 1152.0), row)) - 0.5) - 0.12 * max(jointX, jointZ));
    float streak = (q.x - pdSun.x) / (0.12 + 0.25 * d);
    tone += 0.16 * exp(-streak * streak) * exp(-1.2 * d);
    return mix(0.92 * hazeTone, tone, smoothstep(0.0, 0.5, d));
}

// Height of one stretch of ruined wall, as a fraction of the tallest.
static float pdRuinTop(float stretch, float cells, float depth) {
    float part = pdWrap(stretch, 4.0 * cells);
    float tall = 0.25 + 0.75 * hash21(float2(floor(part / 4.0), 3.0 + 40.0 * depth));
    tall *= tall;
    return hash21(float2(part, 13.0 + 40.0 * depth)) < 0.22 ? 0.06 * tall : tall * (0.55 + 0.45 * hash21(float2(part, 7.0 + 40.0 * depth)));
}

// Ruined skyline at one depth: x is its cover and y marks hollow windows.
static float2 pdSkyline(float2 q, float ph, float depth, float cells, float height, float aa) {
    float y = q.y - pdHorizon + depth * pdDrop;
    if (y > height || y < -2.0 * aa) return float2(0.0);
    float lap = pdRoad * depth;
    float width = lap / (4.0 * cells);
    float sx = (q.x + lap * ph) / width;
    float i = floor(sx);
    float edge = clamp(1.5 * aa / width, 0.001, 0.5);
    float top = height * mix(pdRuinTop(i, cells, depth), pdRuinTop(i + 1.0, cells, depth), smoothstep(1.0 - edge, 1.0, sx - i));
    float block = floor(0.25 * sx);
    float2 bh = float2(hash21(float2(pdWrap(block, cells), 17.0 + 40.0 * depth)), hash21(float2(pdWrap(block, cells), 23.0 + 40.0 * depth)));
    top -= 0.05 * height * abs(fract(1.7 * sx + bh.x) - 0.5);
    if (bh.x > 0.78) top = max(top, height * (0.5 + 0.5 * bh.y) * (1.0 - 6.0 * abs(0.25 * sx - block - 0.5)));
    float2 wg = float2(sx * 3.0, y / (0.9 * width));
    float2 wf = abs(fract(wg) - 0.5);
    float hollow = step(0.55, hash21(float2(pdWrap(floor(wg.x), 12.0 * cells), floor(wg.y)) + 91.0 * depth));
    hollow *= smoothstep(0.30, 0.22, wf.x) * smoothstep(0.34, 0.26, wf.y) * step(y, top - 0.6 * width);
    return float2(pdFill(y - top, aa) * pdFill(-y, aa), hollow);
}

// Gas lamps along the route with pennant bunting strung between them; a layer.
static float3 pdLamps(float2 q, float ph, float aa) {
    float3 s = float3(0.0);
    float depth = 0.46, cells = 24.0;
    float2 k = float2(0.0, q.y - pdHorizon + depth * pdDrop);
    if (k.y < -0.01 || k.y > 0.62) return s;
    float lap = pdRoad * depth;
    float width = lap / cells;
    float x = (q.x + lap * ph) / width;
    float span = floor(x);
    float sx = x - span;      // 0 at one post, 1 at the next
    float post = sx < 0.5 ? span : span + 1.0;
    k.x = (x - post) * width;

    float iron = min(pdBoxD(k, float2(0.0, 0.25), float2(0.0055, 0.25), 0.0), pdBoxD(k, float2(0.0, 0.02), float2(0.014, 0.02), 0.004));
    iron = min(iron, min(pdSegD(k, float2(0.0, 0.50), float2(0.045, 0.53)) - 0.004, pdSegD(k, float2(0.045, 0.53), float2(0.045, 0.50)) - 0.002));
    s = pdPaint(s, 0.1, 0.0, iron, aa);
    float2 l = k - float2(0.045, 0.478);
    float flick = 0.85 + 0.15 * sin(pdTau * (ph * 300.0 + hash21(float2(pdWrap(post, cells), 4.0))));
    s = pdMark(s, 0.95, 0.0, 0.5 * flick * exp(-dot(l, l) / 0.0018));
    s = pdPaint(s, 0.1, 0.0, pdBoxD(l, float2(0.0), float2(0.012, 0.02), 0.003), aa);
    s = pdMark(s, 0.98, 0.0, flick * pdFill(pdBoxD(l, float2(0.0), float2(0.007, 0.014), 0.002), aa));

    float drop = 0.50 - 0.40 * sx * (1.0 - sx) - k.y;
    float flag = floor(sx * 24.0);
    float fh = hash21(float2(pdWrap(span, cells) * 24.0 + flag, 6.0));
    float fx = (sx * 24.0 - flag - 0.5) * width / 24.0 + 0.4 * drop * sin(pdTau * (ph * 120.0 + fh));
    float pennant = max(abs(fx) - 0.019 * (1.0 - drop / 0.05), max(-drop, drop - 0.05));
    s = pdPaint(s, fh > 0.82 ? 0.7 : 0.12 + 0.2 * fh, step(0.82, fh), 0.8 * pennant, aa);
    return pdMark(s, 0.15, 0.0, pdFill(abs(drop) - 0.0018, aa));
}

// Coverage (x) and shade (y) of tumbling petals: one in a `density` share of
// the cells of a field that drifts down the wind and wraps after `cells`, so
// `laps` whole fields pass in one loop.
static float2 pdPetals(float2 q, float ph, float cell, float2 cells, float2 laps, float density, float seed, float aa) {
    float2 g = q / cell + cells * laps * ph;
    float2 id = floor(g);
    float2 wid = float2(pdWrap(id.x, cells.x), pdWrap(id.y, cells.y)) + seed;
    float h = hash21(wid);
    if (h > density) return float2(0.0);
    float h2 = hash21(wid + 17.0);
    float2 l = fract(g) - 0.5;
    l -= 0.22 * float2(sin(pdTau * (ph * 60.0 + h2)), cos(pdTau * (ph * 45.0 + 3.0 * h)));
    l = pdTurn(l, pdTau * (ph * (h2 > 0.5 ? 48.0 : -36.0) + h2));
    float tumble = 0.2 + 0.8 * abs(cos(pdTau * (ph * 96.0 + 5.0 * h)));
    return float2(pdFill(pdEllD(l, float2(0.0), float2(0.2, 0.11 * tumble)) * cell, aa), 0.45 + 0.4 * tumble);
}

// Distance to a crow gliding toward the viewer; k is in wingspans.
static float pdCrowD(float2 k, float flap) {
    float lift = 0.55 * flap;
    float2 a = float2(abs(k.x), k.y);
    float2 elbow = float2(0.45 * cos(lift), 0.45 * sin(lift) + 0.02);
    float2 tip = elbow + 0.55 * float2(cos(1.8 * lift - 0.25), sin(1.8 * lift - 0.25));
    float wings = min(pdTaperD(a, float2(0.0), elbow, 0.09, 0.07), pdTaperD(a, elbow, tip, 0.07, 0.01));
    return min(wings, pdEllD(k, float2(0.0, -0.02), float2(0.12, 0.10)));
}

static float pdShadow(float2 q, float2 at, float2 radii) {
    return 1.0 - smoothstep(0.3, 1.0, length((q - at) / radii));
}

// Sepia for the tone, crimson where red says so; display-referred colour.
static float3 pdInk(float tone, float red) {
    tone = clamp(tone, 0.0, 1.0);
    float3 sepia = tone < 0.5 ? mix(float3(0.035, 0.024, 0.02), float3(0.45, 0.34, 0.23), 2.0 * tone)
                              : mix(float3(0.45, 0.34, 0.23), float3(0.94, 0.86, 0.69), 2.0 * tone - 1.0);
    float3 crimson = mix(float3(0.17, 0.0, 0.015), float3(0.82, 0.06, 0.07), tone);
    return mix(sepia, crimson, clamp(red, 0.0, 1.0));
}

// p: centred, height-normalized, Y up. halfWidth is half the aspect ratio and
// pixelSize one pixel in p units.
static float3 pdScene(float2 p, float time, float halfWidth, float pixelSize) {
    float ph = fmod(max(time, 0.0), 240.0) / 240.0;
    // The column from the float's back wheel to the tip of the mace is 1.9
    // wide. Narrower displays shrink the scene to keep all of it in view, and
    // lower it so the spare height goes to sky.
    float fit = clamp(halfWidth / 0.95, 0.45, 1.0);
    float2 q = p / fit + float2(0.0, 0.2 * (1.0 / fit - 1.0));
    float aa = 1.5 * pixelSize / fit;
    float sceneHalfWidth = halfWidth / fit;
    float c = ph * pdGait;
    float wave = ph * 180.0;
    float footfall = 0.5 * pdRoad / pdGait;      // road covered by one footfall
    float frontY = pdHorizon - pdDrop;
    float hazeTone = 0.68 + 0.24 * exp(-2.5 * length(q - pdSun));

    float2 scene = float2(pdSky(q, ph), 0.0);

    // Crows cross the sky against the march.
    for (int i = 0; i < 7; ++i) {
        float fi = float(i);
        float h = hash21(float2(fi, 71.0));
        float size = 0.028 + 0.03 * hash21(float2(fi, 73.0));
        float2 at = float2((0.5 - fract(h + ph * (5.0 + fi))) * (2.0 * sceneHalfWidth + 0.3),
                           0.24 + 0.2 * h + 0.015 * sin(pdTau * (ph * 30.0 + h)));
        float2 k = (q - at) / size;
        if (dot(k, k) > 1.6) continue;
        float bird = pdCrowD(k, sin(pdTau * (ph * (480.0 + 60.0 * fi) + h))) * size;
        scene.x = mix(scene.x, mix(0.1, hazeTone, 0.35), pdFill(bird, aa));
    }

    // Road, then two ranks of ruins standing on it.
    scene.x = mix(scene.x, pdGround(q, ph, pixelSize / fit, hazeTone), pdFill(q.y - pdHorizon, aa));
    float2 ruins = pdSkyline(q, ph, 0.15, 96.0, 0.30, aa);
    scene.x = mix(scene.x, mix(0.16, hazeTone, 0.78), ruins.x * (1.0 - 0.5 * ruins.y));
    ruins = pdSkyline(q, ph, 0.32, 128.0, 0.46, aa);
    scene.x = mix(scene.x, mix(0.12, hazeTone, 0.58), ruins.x * (1.0 - 0.6 * ruins.y));
    scene = pdOver(scene, pdLamps(q, ph, aa), 0.42, hazeTone);

    // Far rank of pikes, then standard bearers and buglers in step.
    float crowdSize = 0.58 * pdMan;
    scene = pdOver(scene, pdCrowd((q - float2(0.03, pdHorizon - 0.58 * pdDrop)) / crowdSize, aa / crowdSize, c, wave), 0.50, hazeTone);
    float rankSize = 0.72 * pdMan;
    float2 rank = (q - float2(0.212, pdHorizon - 0.72 * pdDrop)) / rankSize;
    float file = floor(rank.x + 0.5);
    rank.x -= file;
    PdMarcher member;
    member.gait = c;
    member.stride = footfall / pdMan;
    member.hat = 0.13;
    member.role = pdWrap(file, 2.0) < 0.5 || file < -2.5 ? 2.0 : 3.0;   // no standard behind the belfry
    member.wave = wave + hash21(float2(file, 9.0));
    scene = pdOver(scene, pdMarcher(rank, aa / rankSize, member), 0.32, hazeTone);

    // The sun is ahead, so the front row's shadows pool toward the viewer.
    float shadow = max(max(pdShadow(q, float2(-0.67, frontY - 0.025), float2(0.27, 0.05)), pdShadow(q, float2(-0.09, frontY - 0.025), float2(0.24, 0.045))),
                       max(pdShadow(q, float2(0.33, frontY - 0.025), float2(0.10, 0.04)), pdShadow(q, float2(0.64, frontY - 0.025), float2(0.11, 0.045))));
    scene.x *= 1.0 - 0.5 * shadow;
    float2 petal = pdPetals(q, ph, 0.05, float2(36.0, 20.0), float2(27.0, 14.0), 0.10, 0.0, aa);
    scene = mix(scene, float2(petal.y, 1.0), petal.x);

    // Bell float and its coachman.
    scene = pdOver(scene, pdWagon((q - float2(-0.67, frontY)) / pdHorse, aa / pdHorse, ph, wave), 0.0, hazeTone);
    PdMarcher coachman;
    coachman.gait = c;
    coachman.stride = 0.0;
    coachman.hat = 0.17;
    coachman.role = 4.0;
    coachman.wave = wave;
    float2 seat = float2(-0.51, frontY + 0.86 * pdHorse - 0.47 * pdMan);
    scene = pdOver(scene, pdMarcher((q - seat) / pdMan, aa / pdMan, coachman), 0.0, hazeTone);

    // Draught horse, and the reins sagging back from its bit to the coachman.
    scene = pdOver(scene, pdSteed((q - float2(-0.09, frontY)) / pdHorse, aa / pdHorse, c, wave, 0.6 * pdRoad / pdGait / pdHorse), 0.0, hazeTone);
    float2 grip = seat + pdMan * float2(0.243, 0.64), bit = float2(0.197, frontY + 0.347);
    float along = clamp((q.x - grip.x) / (bit.x - grip.x), 0.0, 1.0);
    float rein = abs(q.y - mix(grip.y, bit.y, along) + 0.14 * along * (1.0 - along) * (1.0 + 0.15 * sin(2.0 * pdTau * c)));
    scene.x = mix(scene.x, 0.3, pdFill(max(rein - 0.0022, max(grip.x - q.x, q.x - bit.x)), aa));

    // Bass drummer, and the drum major out in front.
    PdMarcher drummer;
    drummer.gait = c;
    drummer.stride = footfall / pdMan;
    drummer.hat = 0.13;
    drummer.role = 1.0;
    drummer.wave = wave + 0.3;
    scene = pdOver(scene, pdMarcher((q - float2(0.31, frontY)) / pdMan, aa / pdMan, drummer), 0.0, hazeTone);
    float majorSize = 0.5;
    PdMarcher major;
    major.gait = c;
    major.stride = footfall / majorSize;
    major.hat = 0.26;
    major.role = 0.0;
    major.wave = wave + 0.6;
    scene = pdOver(scene, pdMarcher((q - float2(0.63, frontY)) / majorSize, aa / majorSize, major), 0.0, hazeTone);

    // Petals blow back through the column; the nearest are out of focus.
    petal = pdPetals(q, ph, 0.085, float2(24.0, 14.0), float2(36.0, 17.0), 0.09, 40.0, aa);
    scene = mix(scene, float2(petal.y, 1.0), petal.x);
    petal = pdPetals(q, ph, 0.16, float2(14.0, 8.0), float2(48.0, 20.0), 0.07, 80.0, 5.0 * aa);
    scene = mix(scene, float2(petal.y, 1.0), 0.75 * petal.x);

    // Burnt edges and paper grain, then display-referred sepia to linear.
    scene.x *= 1.0 - 0.5 * smoothstep(0.55, 1.45, length(p / float2(halfWidth, 0.5)));
    scene.x += 0.035 * (noise2(q * 170.0) - 0.5) + 0.05 * (fbm(q * 3.0) - 0.5);
    return pow(pdInk(scene.x, scene.y), float3(2.2));
}

float3 shade(float2 p, float time, float2 pixel) {
    float pixelSize = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * pixelSize - p.x, 0.1);
    return pdScene(p, time, halfWidth, pixelSize);
}
