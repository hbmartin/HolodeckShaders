// Gingerbread Lane — original Holodeck vector illustration and animation.
// Analytic 2D shapes, value noise and hashed particles; no external assets.
// The clickpad position walks the gingerbread man across the snow. Play/Pause
// makes him hop, puffs a ring of sugar sparkles and flashes the string lights.
// Every animation is periodic over 240 seconds, so the loop has no seam.

// Matches the MetalShaderRuntime fragment buffer 1.
struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

constant float gbTau = 6.2831853;
constant float2 gbHouseBase = float2(-0.33, -0.205);
constant float2 gbTreeBase = float2(0.47, -0.205);
constant float2 gbTreeLights[12] = {
    float2(-0.075, 0.062), float2(0.010, 0.075), float2(0.070, 0.068), float2(-0.030, 0.105),
    float2(0.045, 0.140), float2(-0.060, 0.142), float2(0.000, 0.180), float2(-0.035, 0.225),
    float2(0.035, 0.232), float2(0.000, 0.270), float2(-0.018, 0.312), float2(0.014, 0.335)
};

// Coverage of a shape from its signed distance (negative inside).
static float gbFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

static float gbBoxD(float2 p, float2 center, float2 extent, float radius) {
    float2 d = abs(p - center) - extent + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

static float gbSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Rounded union of two distances; k is the width of the fillet.
static float gbBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 gbTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Five-colour cycle shared by the string lights, tree lights and gumdrops.
static float3 gbBulbColor(float index) {
    float k = index - 5.0 * floor(index / 5.0);
    if (k < 0.5) return float3(1.0, 0.14, 0.12);
    if (k < 1.5) return float3(1.0, 0.70, 0.12);
    if (k < 2.5) return float3(0.16, 0.92, 0.32);
    if (k < 3.5) return float3(0.20, 0.48, 1.0);
    return float3(1.0, 0.28, 0.72);
}

// Twinkling stars as additive RGB light. Adapted from the library's
// layered-stars recipe: one fixed layer, varied sizes and a looped twinkle.
static float3 gbStars(float2 q, float ph) {
    float2 g = q * 26.0;
    float2 cell = floor(g), local = fract(g) - 0.5;
    float seed = hash21(cell + 19.0);
    float2 offset = float2(hash21(cell + 8.3), hash21(cell + 3.1)) * 0.6 - 0.3;
    float dist = length(local - offset);
    float star = exp(-dist * dist * mix(500.0, 1700.0, fract(seed * 13.3))) * step(0.68, seed);
    float twinkle = 0.6 + 0.4 * sin(gbTau * (ph * floor(40.0 + 50.0 * fract(seed * 31.7)) + seed * 9.0));
    return mix(float3(0.60, 0.74, 1.0), float3(1.0, 0.86, 0.62), fract(seed * 7.3)) * star * twinkle;
}

// One sheet of falling flakes; returns coverage. The sheared grid makes the
// flakes drift sideways as they fall, and rows wrap so the loop is seamless.
static float gbFlakes(float2 q, float ph, float cells, float rows, float seed, float soft, float aa) {
    float2 uv = float2(q.x + q.y * 0.2, q.y) * cells;
    uv.y += ph * rows;
    float2 id = floor(uv), f = fract(uv);
    float2 key = float2(id.x + seed * 37.0, id.y - rows * floor(id.y / rows) + seed * 11.0);
    float h1 = hash21(key), h2 = hash21(key + 19.19), h3 = hash21(key + 7.7);
    float sway = 0.12 * sin(gbTau * (ph * floor(20.0 + 20.0 * h3) + h2));
    float2 c = float2(0.3 + 0.4 * h1 + sway, 0.3 + 0.4 * h2);
    float r = mix(0.04, 0.11, h3 * h3);
    float inner = min(r * (1.0 - soft), r - aa * cells);
    return (1.0 - smoothstep(inner, r, length(f - c))) * step(0.45, fract(h1 * 7.31 + h2));
}

static float gbRidge(float x, float row) {
    return row < 0.5 ? -0.035 + 0.045 * sin(x * 1.9 + 0.6) + 0.018 * sin(x * 4.7 + 2.1)
                     : -0.105 + 0.030 * sin(x * 2.7 + 3.9) + 0.012 * sin(x * 6.1 + 0.3);
}

// Pine silhouettes rooted on a ridge; returns (coverage, snow amount).
static float2 gbPines(float2 q, float row, float spacing, float aa) {
    float id = floor(q.x / spacing);
    float h1 = hash21(float2(id, 3.0 + row * 9.0)), h2 = hash21(float2(id + 31.0, 5.0 + row * 9.0));
    float cx = (id + 0.5 + (h1 - 0.5) * 0.12) * spacing;
    float base = gbRidge(cx, row) - 0.012;
    float tall = spacing * mix(1.2, 2.3, h2);
    float yy = (q.y - base) / tall;
    float tier = fract(yy * 4.0);
    float width = spacing * 0.42 * (1.0 - yy) * (1.0 - 0.42 * tier);
    float d = max(abs(q.x - cx) - width, max(-yy, yy - 1.0) * tall);
    return float2(gbFill(d, aa) * step(0.18, h1), smoothstep(0.35, 0.9, tier));
}

// Moonlit snow with drift bands, glints and warm light from the house.
static float3 gbSnow(float2 q, float ph, float glow) {
    float depth = clamp((-0.16 - q.y) / 0.4, 0.0, 1.0);
    float3 c = mix(float3(0.15, 0.24, 0.54), float3(0.36, 0.47, 0.78), depth);
    c *= 0.90 + 0.14 * noise2(float2(q.x * 4.0 + 3.0, q.y * 22.0));
    float2 g = q - gbHouseBase;
    float sx = abs(g.x) - 0.155;
    float pools = exp(-(g.x * g.x) / 0.0030 - (g.y + 0.040) * (g.y + 0.040) / 0.0016)
                + exp(-(sx * sx) / 0.0035 - (g.y + 0.035) * (g.y + 0.035) / 0.0010);
    float wide = exp(-(g.x * g.x) / 0.075 - (g.y + 0.050) * (g.y + 0.050) / 0.0070);
    c += float3(1.0, 0.55, 0.16) * glow * (0.30 * pools + 0.16 * wide);
    float2 sg = q * float2(150.0, 260.0);
    float sh = hash21(floor(sg));
    float glint = step(0.962, sh) * (1.0 - smoothstep(0.0, 0.38, length(fract(sg) - 0.5)));
    glint *= pow(0.5 + 0.5 * sin(gbTau * (ph * floor(40.0 + 60.0 * fract(sh * 91.7)) + sh * 40.0)), 6.0);
    return c + 0.6 * glint;
}

// Gingerbread house, front view; h is relative to the middle of its base.
static float3 gbHouse(float3 col, float2 h, float aa, float glow) {
    if (abs(h.x) > 0.36 || h.y < -0.02 || h.y > 0.52) return col;
    float3 bread = float3(0.47, 0.23, 0.085);
    float3 icing = float3(0.96, 0.97, 1.0);
    float3 red = float3(0.88, 0.09, 0.13);
    float2 s = float2(abs(h.x), h.y);

    // Chimney with piped mortar lines and a snowy cap, behind the roof.
    float chimney = gbBoxD(h, float2(0.16, 0.37), float2(0.030, 0.08), 0.0);
    col = mix(col, bread * 0.78, gbFill(chimney, aa));
    float mortar = abs(fract(h.y / 0.024) - 0.5) * 0.024 - 0.0016;
    col = mix(col, icing, 0.55 * gbFill(max(mortar, chimney), aa));
    col = mix(col, icing, gbFill(gbBoxD(h, float2(0.16, 0.455), float2(0.042, 0.013), 0.013), aa));

    // Wall and gable cut from one baked sheet.
    float wall = gbBoxD(h, float2(0.0, 0.11), float2(0.24, 0.11), 0.0);
    float gable = max((s.x * 0.195 + (s.y - 0.415) * 0.24) / 0.3092, 0.21 - s.y);
    float facade = min(wall, gable);
    float3 wallCol = bread * (0.90 + 0.10 * noise2(h * 38.0) + 0.06 * noise2(h * 90.0 + 7.0)) * (0.80 + 0.5 * s.y);
    wallCol = mix(wallCol * 0.6, wallCol, smoothstep(0.0, 0.014, -facade));
    col = mix(col, wallCol, gbFill(facade, aa));

    float trim = abs(s.y - 0.213 - 0.006 * sin(s.x * 95.0)) - 0.0035;
    col = mix(col, icing, gbFill(max(trim, s.x - 0.232), aa));

    // Lit windows with icing frames, glazing bars and snowy sills.
    float win = gbBoxD(s, float2(0.155, 0.118), float2(0.042, 0.048), 0.014);
    col += float3(1.0, 0.50, 0.12) * 0.22 * glow * exp(-max(win, 0.0) * 45.0) * gbFill(facade, aa);
    float3 lit = mix(float3(1.0, 0.60, 0.18), float3(1.0, 0.90, 0.55), smoothstep(0.07, 0.16, s.y)) * glow;
    col = mix(col, lit, gbFill(win, aa));
    float bars = min(abs(s.x - 0.155), abs(s.y - 0.118)) - 0.003;
    col = mix(col, icing, gbFill(max(bars, win), aa));
    col = mix(col, icing, gbFill(abs(win) - 0.005, aa));
    col = mix(col, icing, gbFill(gbBoxD(s, float2(0.155, 0.062), float2(0.056, 0.009), 0.009), aa));

    // Arched plank door, knob and wreath.
    float door = min(gbBoxD(h, float2(0.0, 0.05), float2(0.046, 0.052), 0.0), length(h - float2(0.0, 0.102)) - 0.046);
    float3 doorCol = float3(0.36, 0.17, 0.08) * (0.84 + 0.16 * smoothstep(0.06, 0.12, abs(fract(h.x * 43.0) - 0.5)));
    col = mix(col, doorCol, gbFill(door, aa));
    col = mix(col, icing, gbFill(abs(door) - 0.0045, aa));
    col = mix(col, float3(1.0, 0.80, 0.22), gbFill(length(h - float2(0.029, 0.050)) - 0.0065, aa));
    float2 wr = h - float2(0.0, 0.108);
    float wa = atan2(wr.y, wr.x);
    float wreath = abs(length(wr) - 0.021) - 0.0085 - 0.0025 * sin(wa * 11.0);
    float3 holly = mix(float3(0.04, 0.30, 0.13), float3(0.13, 0.55, 0.24), 0.5 + 0.5 * sin(wa * 11.0 + 1.0));
    col = mix(col, holly, gbFill(wreath, aa));
    col = mix(col, red, gbFill(length(float2(abs(wr.x) - 0.016, wr.y - 0.014)) - 0.0045, aa));
    col = mix(col, red, gbFill(max(abs(wr.y + 0.021) - 0.004 - abs(wr.x) * 0.55, abs(wr.x) - 0.014), aa));

    // Peppermint swirl in the gable.
    float2 pm = h - float2(0.0, 0.305);
    float pr = length(pm);
    float swirl = sin(atan2(pm.y, pm.x) * 6.0 + pr * 75.0);
    col = mix(col, mix(icing, red, smoothstep(-0.3, 0.3, swirl)), gbFill(pr - 0.036, aa));
    col = mix(col, icing, gbFill(abs(pr - 0.037) - 0.004, aa));

    // Candy canes either side of the door.
    float2 cc = s - float2(0.085, 0.108);
    float hook = cc.y > 0.0 ? abs(length(cc) - 0.013) : length(float2(abs(cc.x) - 0.013, cc.y));
    float cane = min(gbSegD(s, float2(0.072, 0.0), float2(0.072, 0.108)), hook) - 0.0075;
    float band = abs(fract((s.y + s.x * 0.9) * 42.0) - 0.5);
    float stripe = smoothstep(0.25 - aa * 56.0, 0.25 + aa * 56.0, band);
    col = mix(col, mix(red, icing, stripe), gbFill(cane, aa));

    // Roof slabs under thick icing, with scalloped drips and gumdrops.
    float2 rw = s - float2(0.0, 0.437);
    float ru = dot(rw, float2(0.7733, -0.6339)), rv = dot(rw, float2(0.6339, 0.7733));
    float slab = max(max(-(rv + 0.012), rv - 0.030 - 0.005 * sin(ru * 41.0 + 0.8)), ru - 0.405);
    slab = min(slab, length(float2(ru - 0.400, rv - 0.009)) - 0.021);
    float du = (fract(ru / 0.045) - 0.5) * 0.045;
    float drips = max(length(float2(du, rv + 0.012)) - 0.0195, ru - 0.41);
    float3 roofCol = mix(float3(0.62, 0.72, 0.93), icing, smoothstep(-0.03, 0.022, rv));
    col = mix(col, roofCol, gbFill(min(slab, drips), aa));
    float gi = floor(ru / 0.09);
    float2 gd = float2(ru - (gi + 0.5) * 0.09, rv - 0.011);
    float gum = max(length(gd) - 0.014, max(0.0 - ru, ru - 0.36));
    float3 gumCol = gbBulbColor(gi + (h.x > 0.0 ? 2.0 : 0.0)) * 0.88;
    gumCol = mix(gumCol, float3(1.0), 0.6 * (1.0 - smoothstep(0.0, 0.008, length(gd - float2(-0.004, 0.005)))));
    return mix(col, gumCol, gbFill(gum, aa));
}

static float3 gbSmoke(float3 col, float2 h, float ph) {
    for (int i = 0; i < 4; ++i) {
        float life = fract(ph * 40.0 + float(i) * 0.25);
        float2 c = float2(0.16 + 0.05 * life * life + 0.012 * sin(gbTau * (life * 1.5 + float(i) * 0.37)), 0.475 + 0.20 * life);
        float r = 0.018 + 0.035 * life;
        float puff = (1.0 - smoothstep(r * 0.1, r, length(h - c))) * (1.0 - life) * smoothstep(0.0, 0.1, life);
        col = mix(col, float3(0.50, 0.57, 0.76), 0.42 * puff);
    }
    return col;
}

// Decorated tree; tr is relative to the foot of its trunk.
static float3 gbTree(float3 col, float2 tr, float aa, float ph, float flash) {
    if (abs(tr.x) > 0.22 || tr.y < -0.02 || tr.y > 0.54) return col;
    float ax = abs(tr.x);
    col = mix(col, float3(0.28, 0.15, 0.07), gbFill(gbBoxD(tr, float2(0.0, 0.02), float2(0.017, 0.035), 0.0), aa));
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float yb = 0.035 + 0.085 * fi, tall = 0.16 - 0.012 * fi, w = 0.135 - 0.027 * fi;
        float slope = (ax / w + (tr.y - yb) / tall - 1.0) * (w * tall / length(float2(w, tall)));
        float hem = yb + 0.007 * sin(tr.x * 75.0 + fi * 2.0) - tr.y;
        float3 green = mix(float3(0.02, 0.17, 0.11), float3(0.07, 0.40, 0.22), clamp((tr.y - yb) / tall * 1.7, 0.0, 1.0));
        float rise = clamp((tr.y - yb) / tall, 0.0, 1.0);
        float snowLine = -mix(0.019, 0.004, rise) - 0.007 * sin(tr.y * 120.0 + fi * 1.7) * (1.0 - rise);
        green = mix(green, float3(0.88, 0.93, 1.0), smoothstep(snowLine - aa, snowLine + aa, slope));
        col = mix(col, green, gbFill(max(slope, hem), aa));
    }
    for (int i = 0; i < 12; ++i) {
        float fi = float(i);
        float2 dv = tr - gbTreeLights[i];
        float r2 = dot(dv, dv);
        float lum = max(mix(0.3, 1.0, 0.5 + 0.5 * sin(gbTau * (ph * 96.0 + fi * 0.37))), flash);
        float3 bc = gbBulbColor(fi);
        col = mix(col, mix(bc, float3(1.0), 0.45 * lum) * (0.45 + 0.55 * lum), gbFill(sqrt(r2) - 0.0065, aa));
        col += bc * lum * (0.5 * exp(-r2 / 0.00022) + 0.12 * exp(-r2 / 0.0016));
    }
    // Five-pointed star: fold the angle into one half point and test its edge.
    float2 st = tr - float2(0.0, 0.428);
    float seg = gbTau / 5.0;
    float sa = atan2(st.x, st.y);
    sa = abs(sa - seg * floor(sa / seg + 0.5));
    float2 sp = length(st) * float2(cos(sa), sin(sa));
    float2 e0 = float2(0.034, 0.0), ev = 0.015 * float2(0.809, 0.588) - e0;
    float starD = ((sp.x - e0.x) * ev.y - sp.y * ev.x) / length(ev);
    col = mix(col, float3(1.0, 0.86, 0.30), gbFill(starD, aa));
    float pulse = max(0.8 + 0.2 * sin(gbTau * ph * 120.0), flash * 1.4);
    return col + float3(1.0, 0.72, 0.22) * pulse * 0.35 * exp(-dot(st, st) / 0.0012);
}

// Distance to a wavy icing cuff piped across a limb, `along` of the way from a to b.
static float gbCuff(float2 p, float2 a, float2 b, float along, float radius) {
    float2 v = b - a;
    float len = max(length(v), 1e-5);
    float2 dir = v / len;
    float u = dot(p - a, dir) - along * len;
    float c = (p.x - a.x) * dir.y - (p.y - a.y) * dir.x;
    return max(abs(u + 0.016 * sin(c * 52.0)) - 0.013, abs(c) - radius);
}

// Gingerbread man; m has its origin between the feet and is about one unit tall.
// cheer (0…1) throws both arms up during a hop.
static float3 gbMan(float3 col, float2 m, float aa, float ph, float cheer) {
    if (abs(m.x) > 0.62 || m.y < -0.12 || m.y > 1.12) return col;
    float3 icing = float3(0.97, 0.97, 1.0);
    float beat = sin(gbTau * ph * 120.0);
    float2 b = gbTurn(m, 0.06 * beat);
    float cycle = fract(ph * 30.0);
    float hello = max(smoothstep(0.02, 0.10, cycle) * (1.0 - smoothstep(0.38, 0.46, cycle)), cheer);
    float2 shoulderL = float2(-0.10, 0.60), shoulderR = float2(0.10, 0.60);
    float2 hipL = float2(-0.075, 0.34), hipR = float2(0.075, 0.34);
    float2 handL = mix(float2(-0.37, 0.50), float2(-0.33, 0.80), cheer);
    float2 handR = mix(float2(0.37, 0.50), float2(0.33 + 0.05 * sin(gbTau * ph * 360.0), 0.80), hello);
    float2 footL = float2(-0.17, 0.085 + 0.035 * max(beat, 0.0));
    float2 footR = float2(0.17, 0.085 + 0.035 * max(-beat, 0.0));

    float d = length(b - float2(0.0, 0.80)) - 0.165;
    d = gbBlend(d, gbSegD(b, float2(0.0, 0.60), float2(0.0, 0.40)) - 0.15, 0.05);
    d = gbBlend(d, gbSegD(b, shoulderL, handL) - 0.078, 0.05);
    d = gbBlend(d, gbSegD(b, shoulderR, handR) - 0.078, 0.05);
    d = gbBlend(d, gbSegD(b, hipL, footL) - 0.085, 0.05);
    d = gbBlend(d, gbSegD(b, hipR, footR) - 0.085, 0.05);

    float3 cookie = float3(0.60, 0.31, 0.11) * (0.92 + 0.12 * noise2(b * 24.0));
    cookie = mix(cookie * 0.58, cookie, smoothstep(0.0, 0.045, -d));
    col = mix(col, cookie, gbFill(d, aa));

    float cuffs = min(min(gbCuff(b, shoulderL, handL, 0.78, 0.07), gbCuff(b, shoulderR, handR, 0.78, 0.07)),
                      min(gbCuff(b, hipL, footL, 0.72, 0.075), gbCuff(b, hipR, footR, 0.72, 0.075)));
    col = mix(col, icing, gbFill(cuffs, aa) * smoothstep(0.010, 0.028, -d));

    // Face: blinking eyes, icing smile and rosy cheeks.
    float2 f = b - float2(0.0, 0.80);
    float open = 1.0 - 0.85 * smoothstep(0.985, 1.0, sin(gbTau * ph * 53.0 + 1.0));
    float eyes = length(float2(abs(f.x) - 0.062, (f.y - 0.035) / open)) - 0.024;
    col = mix(col, float3(0.17, 0.07, 0.03), gbFill(eyes, aa));
    float shine = min(length(f - float2(0.070, 0.044)), length(f - float2(-0.054, 0.044))) - 0.007;
    col = mix(col, float3(1.0), gbFill(shine, aa) * step(0.5, open));
    col = mix(col, icing, gbFill(max(abs(length(f) - 0.085) - 0.010, f.y + 0.045), aa));
    col = mix(col, float3(0.93, 0.42, 0.36), 0.55 * gbFill(length(float2(abs(f.x) - 0.108, f.y + 0.02)) - 0.026, aa * 3.0));

    // Bow tie and three gumdrop buttons.
    float2 bt = b - float2(0.0, 0.648);
    float bow = max(abs(bt.x) - 0.085, abs(bt.y) - 0.010 - abs(bt.x) * 0.50) * 0.9;
    col = mix(col, float3(0.86, 0.10, 0.14), gbFill(bow, aa));
    col = mix(col, float3(0.62, 0.05, 0.09), gbFill(length(bt) - 0.019, aa));
    for (int i = 0; i < 3; ++i) {
        float2 bc = b - float2(0.0, 0.545 - 0.095 * float(i));
        float3 gum = i == 1 ? float3(0.16, 0.72, 0.30) : float3(0.90, 0.12, 0.16);
        gum = mix(gum, float3(1.0), 0.5 * (1.0 - smoothstep(0.0, 0.014, length(bc - float2(-0.009, 0.010)))));
        col = mix(col, gum, gbFill(length(bc) - 0.030, aa));
    }
    return col;
}

// Where a normalized clickpad position puts the gingerbread man: (feet.x, feet.y, height).
// Dragging down brings him nearer, so he grows. frame is the width of the
// string-light border in scene units; his outstretched arms stay inside it.
static float3 gbStand(float2 pad, float sceneHalfWidth, float frame) {
    float2 pos = clamp(pad, 0.0, 1.0);
    float size = mix(0.17, 0.26, pos.y);
    float reach = max(sceneHalfWidth - frame - 0.46 * size, 0.02);
    return float3((pos.x - 0.5) * 2.0 * reach, mix(-0.225, -0.385, pos.y), size);
}

// One edge of the string-light frame. along runs from one corner (0…len);
// inset is the distance from the screen edge toward the centre. Bulbs closer
// than margin to a corner are left to the neighbouring edge.
static float3 gbStrand(float3 col, float along, float inset, float len, float margin, float aa, float ph, float seed, float flash) {
    if (inset > 0.22) return col;
    float swagLen = len / max(floor(len / 0.21 + 0.5), 1.0);
    float f = fract(along / swagLen);
    float wire = abs(inset - 0.022 - 0.096 * f * (1.0 - f)) - 0.0016;
    col = mix(col, float3(0.02, 0.07, 0.04), gbFill(wire, aa));
    float spacing = swagLen / 3.0;
    float nearest = floor(along / spacing);
    for (int k = -2; k <= 2; ++k) {
        float index = nearest + float(k);
        float center = (index + 0.5) * spacing;
        if (center < margin || center > len - margin) continue;
        float cf = fract(center / swagLen);
        float jitter = hash21(float2(index, seed * 7.0));
        float tilt = (jitter - 0.5) * 0.7 + 0.10 * sin(gbTau * (ph * 60.0 + jitter));
        float2 d = gbTurn(float2(along - center, inset - 0.022 - 0.096 * cf * (1.0 - cf)), tilt);
        float2 core = d - float2(0.0, 0.021);
        float r2 = dot(core, core);
        float3 bc = gbBulbColor(index + seed);
        float group = index - 5.0 * floor(index / 5.0);
        float chase = 0.5 + 0.5 * sin(gbTau * (ph * 80.0 - group / 5.0 + seed * 0.13));
        float lum = max(mix(0.30, 1.0, smoothstep(0.1, 0.9, chase)), flash);
        col += bc * lum * (0.40 * exp(-r2 / 0.0007) + 0.06 * exp(-r2 / 0.006));
        float taper = clamp((d.y - 0.012) / 0.022, 0.0, 1.0);
        float glassD = length(float2(d.x, d.y - mix(0.012, 0.034, taper))) - mix(0.0105, 0.0035, taper * taper);
        float3 glass = mix(bc, float3(1.0), 0.55 * lum * (1.0 - smoothstep(0.0, 0.009, sqrt(r2)))) * (0.40 + 0.75 * lum);
        col = mix(col, glass, gbFill(glassD, aa));
        col = mix(col, float3(0.04, 0.15, 0.08), gbFill(gbBoxD(d, float2(0.0, 0.003), float2(0.0055, 0.006), 0.002), aa));
    }
    return col;
}

// p: centred, height-normalized, Y up. halfWidth is half the aspect ratio and
// pixelSize one pixel in p units. pad and pressOrigin are normalized with the
// origin at the top left; a negative pressTime means no press yet.
static float3 gbScene(float2 p, float time, float halfWidth, float pixelSize, float2 pad, float2 pressOrigin, float pressTime) {
    float ph = fmod(max(time, 0.0), 240.0) / 240.0;
    // Narrow displays shrink the bulbs, then the scene, so the house and tree
    // stay inside the frame of lights.
    float lightScale = clamp(halfWidth / 0.6, 0.45, 1.0);
    float fit = min(1.0, (halfWidth - 0.07 * lightScale) / 0.66);
    float2 q = p / fit;
    float aa = 1.5 * pixelSize / fit;
    float sceneHalfWidth = halfWidth / fit;
    float frame = 0.10 * lightScale / fit;

    float age = time - pressTime;
    bool pressed = pressTime >= 0.0 && age >= 0.0;
    float hopPhase = pressed ? clamp(age / 0.6, 0.0, 1.0) : 1.0;
    float hop = 4.0 * hopPhase * (1.0 - hopPhase);
    float flash = pressed ? exp(-age * 2.2) : 0.0;
    float glow = 0.90 + 0.06 * sin(gbTau * ph * 150.0) + 0.04 * sin(gbTau * ph * 410.0 + 1.3);

    // Night sky, stars and moon.
    float3 col = mix(float3(0.05, 0.09, 0.27), float3(0.005, 0.011, 0.048), smoothstep(-0.2, 0.55, q.y));
    col += gbStars(q, ph);
    float2 moon = q - float2(0.17, 0.30);
    float moonR = length(moon);
    col += float3(0.30, 0.40, 0.62) * (0.16 * exp(-moonR * 7.0) + 0.22 * exp(-moonR * 26.0));
    float3 moonCol = float3(1.0, 0.96, 0.84) * (0.90 + 0.10 * noise2(moon * 55.0 + 4.0));
    col = mix(col, moonCol, gbFill(moonR - 0.052, aa));

    // Two snowy ridges with pines.
    col = mix(col, float3(0.030, 0.055, 0.19), gbFill(q.y - gbRidge(q.x, 0.0), aa));
    float2 pines = gbPines(q, 0.0, 0.075, aa);
    col = mix(col, mix(float3(0.010, 0.026, 0.080), float3(0.060, 0.105, 0.27), pines.y), pines.x);
    col = mix(col, float3(0.070, 0.125, 0.36), gbFill(q.y - gbRidge(q.x, 1.0), aa));
    pines = gbPines(q, 1.0, 0.125, aa);
    col = mix(col, mix(float3(0.008, 0.035, 0.060), float3(0.15, 0.23, 0.46), pines.y), pines.x);

    // Snowfield, then the far flakes that fall behind the house.
    float3 snow = gbSnow(q, ph, glow);
    float ground = -0.165 + 0.012 * sin(q.x * 3.3 + 1.2) + 0.006 * sin(q.x * 8.1);
    col = mix(col, snow, gbFill(q.y - ground, aa));
    float3 flakeCol = float3(0.90, 0.94, 1.0);
    col = mix(col, flakeCol, 0.50 * gbFlakes(q, ph, 34.0, 330.0, 1.0, 0.3, aa));
    col = mix(col, flakeCol, 0.60 * gbFlakes(q, ph, 24.0, 300.0, 2.0, 0.3, aa));

    // House, tree and the drift they stand in.
    float2 h = q - gbHouseBase;
    col = gbSmoke(col, h, ph);
    col = gbHouse(col, h, aa, glow);
    col = gbTree(col, q - gbTreeBase, aa, ph, flash);
    float drift = gbHouseBase.y + 0.012 + 0.007 * sin(q.x * 21.0) + 0.005 * sin(q.x * 47.0 + 1.3);
    float front = gbFill(q.y - drift, aa);
    col = mix(col, snow + 0.05 * exp(min(q.y - drift, 0.0) * 70.0), front);

    // Sugar-sparkle ring where the last press landed.
    if (pressed && age < 1.8) {
        float3 from = gbStand(pressOrigin, sceneHalfWidth, frame);
        float2 rp = (q - from.xy) * float2(1.0, 2.6);
        float ring = length(rp) - (0.08 + 1.0 * age) * from.z;
        float2 grain = q * float2(90.0, 160.0);
        float2 gid = floor(grain);
        float gh = hash21(gid);
        float2 spot = fract(grain) - 0.5 - 0.5 * (float2(hash21(gid + 5.3), hash21(gid + 9.1)) - 0.5);
        float glitter = step(0.65, gh) * (1.0 - smoothstep(0.0, 0.12 + 0.18 * fract(gh * 17.0), length(spot)));
        glitter *= 0.5 + 0.5 * sin(age * 18.0 + gh * 60.0);
        float fade = (1.0 - smoothstep(0.3, 1.8, age)) * front;
        col += float3(1.0, 0.93, 0.75) * exp(-ring * ring / (0.0006 + 0.004 * age)) * (0.22 + 2.4 * glitter) * fade;
    }

    // Gingerbread man and his shadow.
    float3 stand = gbStand(pad, sceneHalfWidth, frame);
    float2 shadow = (q - stand.xy + float2(0.0, 0.004)) / (stand.z * float2(0.30 * (1.0 - 0.35 * hop), 0.045));
    col = mix(col, col * float3(0.30, 0.36, 0.60), 0.7 * (1.0 - smoothstep(0.45, 1.0, length(shadow))));
    float2 m = (q - stand.xy) / stand.z;
    m.y -= 0.36 * hop;
    col = gbMan(col, m, aa / stand.z, ph, hop);

    // Near flakes in front of everything in the scene.
    col = mix(col, flakeCol, 0.72 * gbFlakes(q, ph, 16.0, 290.0, 3.0, 0.45, aa));
    col = mix(col, flakeCol, 0.66 * gbFlakes(q, ph, 10.0, 250.0, 4.0, 0.6, aa));
    col = mix(col, flakeCol, 0.32 * gbFlakes(q, ph, 6.0, 200.0, 5.0, 0.85, aa));

    // Vignette, then string lights framing the screen in display coordinates.
    float2 v = p / float2(halfWidth, 0.5);
    col *= 1.0 - 0.30 * smoothstep(0.55, 1.35, length(v));
    float lightAA = 1.5 * pixelSize / lightScale;
    float2 edge = float2(halfWidth, 0.5) / lightScale, lp = p / lightScale;
    col = gbStrand(col, lp.x + edge.x, edge.y - abs(lp.y), 2.0 * edge.x, 0.0, lightAA, ph, p.y > 0.0 ? 0.0 : 2.0, flash);
    col = gbStrand(col, lp.y + edge.y, edge.x - abs(lp.x), 2.0 * edge.y, 0.05, lightAA, ph, p.x > 0.0 ? 1.0 : 3.0, flash);
    return col;
}

// The standard fragment wrapper supplies the idle scene to older renderers.
float3 shade(float2 p, float time, float2 pixel) {
    float pixelSize = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * pixelSize - p.x, 0.1);
    return gbScene(p, time, halfWidth, pixelSize, float2(0.5), float2(0.5), -1.0);
}

fragment float4 fragmentShaderWithInput(RasterData in [[stage_in]],
                                       constant ShaderUniforms &u [[buffer(0)]],
                                       constant ShaderInteractionUniforms &input [[buffer(1)]]) {
    float2 resolution = max(u.resolution, float2(1.0));
    float2 p = (in.position.xy - resolution * 0.5) / resolution.y;
    p.y = -p.y;
    float3 color = gbScene(p, u.time, 0.5 * resolution.x / resolution.y, 1.0 / resolution.y,
                           input.position, input.rippleOrigin, input.rippleStartTime);
    return float4(clamp(color, 0.0, 1.0), 1.0);
}
