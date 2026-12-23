// Yule Logs — original Holodeck vector illustration and animation.
// Analytic 2D shapes, value noise and hashed events; no external assets.
// Santa's reindeer answer the call of nature in flight. Each one strains, lifts
// its tail and lets go a burst that tumbles down onto the village scrolling
// below, lands on whatever stands there and steams in the cold, while the
// fumes blow back into Santa's face. Every animation is periodic over 240
// seconds, so the loop has no seam.

constant float ylTau = 6.2831853;
constant float ylLoop = 240.0;
constant float ylPlot = 0.64;            // width of one village plot
constant float ylPlots = 112.0;          // plots passing beneath in one loop
constant float ylWorld = 71.68;          // ylPlot * ylPlots
constant float ylSpeed = 0.29866667;     // ylWorld / ylLoop: ground speed, scene units per second
constant float ylSize = 0.105;           // scene size of one reindeer unit
constant float ylPile = 0.029;           // scene size of one dropping unit
constant float ylGap = 0.17;             // seconds between the droppings of one burst
constant float ylLife = 6.5;             // seconds a dropping is drawn for
constant float ylEave = 0.022;           // roof overhang past the wall
constant float2 ylWaft = float2(-0.22, 0.11);     // fumes blowing back along the team, per second
constant float2 ylRear = float2(-0.98, -0.12);    // where droppings leave, in reindeer units
constant float2 ylGrip = float2(0.105, 0.168);    // Santa's rein hand, relative to the sleigh
constant float2 ylSeat = float2(-0.635, 0.040);   // sleigh rest position
constant float2 ylMoon = float2(0.13, 0.26);
constant float ylPeriod[4] = { 3.0, 5.0, 4.0, 3.0 };   // seconds between bursts, sleigh end first

// Coverage of a shape from its signed distance (negative inside).
static float ylFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

static float ylWrap(float x, float n) { return x - n * floor(x / n); }

static float ylBoxD(float2 p, float2 center, float2 extent, float radius) {
    float2 d = abs(p - center) - extent + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

static float ylSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Capsule whose radius runs from ra at a to rb at b.
static float ylTaperD(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 v = b - a, w = p - a;
    float h = clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
    return length(w - v * h) - mix(ra, rb, h);
}

// Approximate distance to an ellipse; accurate near its edge.
static float ylEllD(float2 p, float2 center, float2 radii) {
    float2 q = p - center;
    float k0 = length(q / radii), k1 = length(q / (radii * radii));
    return k1 > 1e-6 ? k0 * (k0 - 1.0) / k1 : -min(radii.x, radii.y);
}

// Rounded union of two distances; k is the width of the fillet.
static float ylBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 ylTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Lays a shape over the picture with a line of the given width around it.
static float3 ylToon(float3 col, float3 paint, float3 line, float d, float width, float aa) {
    col = mix(col, line, ylFill(d - width, aa));
    return mix(col, paint, ylFill(d, aa));
}

// Slow wander of the whole team.
static float2 ylDrift(float t) {
    return float2(0.010 * sin(ylTau * t * 7.0 / ylLoop), 0.016 * sin(ylTau * t * 11.0 / ylLoop + 1.0));
}

// Centre (xy) and pitch (z) of a reindeer at loop time t. Number 0 runs just
// ahead of the sleigh and number 3 leads.
static float3 ylPose(float index, float t) {
    float g = ylTau * (t * 1.5 + index * 0.23);
    float2 drift = ylDrift(t);
    return float3(-0.25 + 0.28 * index + drift.x, 0.14 + 0.034 * index + 0.013 * sin(g) + drift.y, 0.10 + 0.06 * cos(g));
}

// Origin (xy) and roll (z) of the sleigh at loop time t.
static float3 ylSleighPose(float t) {
    float2 at = ylSeat + ylDrift(t);
    return float3(at.x, at.y + 0.008 * sin(ylTau * t * 0.75 + 2.0), 0.035 * sin(ylTau * t * 0.375 + 0.5));
}

// Burst k of a reindeer: (time of its first dropping, how many, two seeds).
// Bursts keep to their own slot of the period, so k orders them in time.
static float4 ylBurst(int index, float k) {
    float period = ylPeriod[index];
    float key = ylWrap(k, ylLoop / period);
    float h1 = hash21(float2(key + 3.7, float(index) * 17.0 + 1.3));
    float h2 = hash21(float2(key + 41.3, float(index) * 5.0 + 9.1));
    return float4((k + 0.12 + 0.70 * h1) * period, 1.0 + floor(h2 * 2.999), h1, h2);
}

// (strain, relief) of a reindeer at loop time t: strain builds before a burst
// and holds through it, relief follows.
static float2 ylMood(int index, float t) {
    float k0 = floor(t / ylPeriod[index]);
    float2 mood = float2(0.0);
    for (int n = -1; n <= 1; ++n) {
        float4 burst = ylBurst(index, k0 + float(n));
        float u = t - burst.x;
        float done = (burst.y - 1.0) * ylGap + 0.12;
        mood.x = max(mood.x, smoothstep(-0.95, -0.35, u) * (1.0 - smoothstep(done, done + 0.15, u)));
        mood.y = max(mood.y, smoothstep(done, done + 0.2, u) * (1.0 - smoothstep(done + 0.9, done + 1.5, u)));
    }
    return mood;
}

// How strongly the fumes are reaching Santa (0…1).
static float ylWhiff(float t) {
    float whiff = 0.0;
    for (int i = 0; i < 2; ++i) {
        float k0 = floor(t / ylPeriod[i]);
        float reach = (0.26 + 0.28 * float(i)) / -ylWaft.x;   // seconds for a cloud to drift back to him
        for (int b = 0; b < 2; ++b) {
            float age = t - ylBurst(i, k0 - float(b)).x;
            float hit = smoothstep(reach - 0.5, reach, age) * (1.0 - smoothstep(reach + 0.8, reach + 1.5, age));
            whiff = max(whiff, hit * (i == 0 ? 1.0 : 0.5));
        }
    }
    return whiff;
}

// Twinkling stars as additive light. Adapted from the library's
// layered-stars recipe: one fixed layer, varied sizes and a looped twinkle.
static float3 ylStars(float2 q, float t) {
    float2 g = q * 24.0;
    float2 cell = floor(g), local = fract(g) - 0.5;
    float seed = hash21(cell + 19.0);
    float2 offset = float2(hash21(cell + 8.3), hash21(cell + 3.1)) * 0.6 - 0.3;
    float dist = length(local - offset);
    float star = exp(-dist * dist * mix(500.0, 1700.0, fract(seed * 13.3))) * step(0.66, seed);
    float twinkle = 0.6 + 0.4 * sin(ylTau * (t / ylLoop * floor(40.0 + 50.0 * fract(seed * 31.7)) + seed * 9.0));
    return mix(float3(0.70, 0.82, 1.0), float3(1.0, 0.90, 0.70), fract(seed * 7.3)) * star * twinkle;
}

// One sheet of snow blowing back past the team; returns coverage. cols and
// rows are the whole cells the sheet crosses in one loop, so it wraps cleanly.
static float ylFlakes(float2 q, float t, float cells, float cols, float rows, float seed, float soft, float aa) {
    float ph = t / ylLoop;
    float2 uv = q * cells + float2(ph * cols, ph * rows);
    float2 id = floor(uv), f = fract(uv);
    float2 key = float2(ylWrap(id.x, cols) + seed * 37.0, ylWrap(id.y, rows) + seed * 11.0);
    float h1 = hash21(key), h2 = hash21(key + 19.19), h3 = hash21(key + 7.7);
    float2 c = float2(0.3 + 0.4 * h1, 0.3 + 0.4 * h2 + 0.10 * sin(ylTau * (ph * floor(30.0 + 30.0 * h3) + h2)));
    float r = mix(0.04, 0.11, h3 * h3);
    float inner = min(r * (1.0 - soft), r - aa * cells);
    return (1.0 - smoothstep(inner, r, length(f - c))) * step(0.5, fract(h1 * 7.31 + h2));
}

// Height of a far ridge at its own scrolled coordinate u. Row 0 scrolls 18
// units in one loop and row 1 scrolls 36, and whole waves fit those spans.
static float ylRidge(float u, float row) {
    return row < 0.5 ? -0.205 + 0.034 * sin(ylTau * u * 13.0 / 18.0 + 0.6) + 0.014 * sin(ylTau * u * 31.0 / 18.0 + 2.1)
                     : -0.275 + 0.024 * sin(ylTau * u * 17.0 / 36.0 + 3.9) + 0.010 * sin(ylTau * u * 43.0 / 36.0 + 0.3);
}

// Pine silhouettes rooted on a ridge; returns (coverage, snow amount). count
// is the number of pines passing in one loop.
static float2 ylPines(float2 r, float row, float spacing, float count, float aa) {
    float id = floor(r.x / spacing);
    float key = ylWrap(id, count);
    float h1 = hash21(float2(key, 3.0 + row * 9.0)), h2 = hash21(float2(key + 31.0, 5.0 + row * 9.0));
    float cx = (id + 0.5 + (h1 - 0.5) * 0.12) * spacing;
    float base = ylRidge(cx, row) - 0.012;
    float tall = spacing * mix(1.1, 2.1, h2);
    float yy = (r.y - base) / tall;
    float tier = fract(yy * 4.0);
    float width = spacing * 0.42 * (1.0 - yy) * (1.0 - 0.42 * tier);
    float d = max(abs(r.x - cx) - width, max(-yy, yy - 1.0) * tall);
    return float2(ylFill(d, aa) * step(0.2, h1), smoothstep(0.35, 0.9, tier));
}

// Snow line of the village at world position wx; whole waves fit ylWorld.
static float ylGround(float wx) {
    return -0.385 + 0.012 * sin(ylTau * wx * 40.0 / ylWorld) + 0.006 * sin(ylTau * wx * 97.0 / ylWorld + 1.3);
}

static float4 ylPlotSeed(float n) {
    float k = ylWrap(n, ylPlots);
    return float4(hash21(float2(k, 2.3)), hash21(float2(k + 57.0, 7.9)), hash21(float2(k + 113.0, 4.1)), hash21(float2(k + 171.0, 9.7)));
}

struct YlHouse {
    float2 foot;        // middle of the base, world position
    float halfWidth;
    float wall;         // height of the eaves
    float rise;         // height of the ridge above the eaves
    float chimney;      // offset of the chimney from the middle
};

static YlHouse ylHouseAt(float n, float4 h) {
    YlHouse house;
    float x = (n + 0.40) * ylPlot + 0.03 * (h.x - 0.5);
    house.foot = float2(x, ylGround(x) - 0.006);
    house.halfWidth = mix(0.085, 0.115, h.y);
    house.wall = mix(0.085, 0.125, h.z);
    house.rise = mix(0.070, 0.100, h.w);
    house.chimney = (h.x > 0.5 ? 0.5 : -0.5) * house.halfWidth;
    return house;
}

// What stands beside the house: 0 pine, 1 snowman, 2 street lamp.
static float ylNeighbour(float4 h) { return floor(fract(h.z * 7.31 + h.w * 3.17) * 3.0); }

static float2 ylNeighbourFoot(float n) {
    float x = (n + 0.82) * ylPlot;
    return float2(x, ylGround(x) - 0.004);
}

// Height (x) and slope (y) of the village skyline at world position wx: the
// first thing a falling dropping meets. Matches what ylVillage draws.
static float2 ylTop(float wx) {
    float n = floor(wx / ylPlot);
    float4 h = ylPlotSeed(n);
    float2 top = float2(ylGround(wx), 0.0);
    YlHouse house = ylHouseAt(n, h);
    float dx = wx - house.foot.x;
    float reach = house.halfWidth + ylEave;
    if (abs(dx) < reach) {
        float eaves = house.foot.y + house.wall;
        top = float2(eaves + house.rise * (1.0 - abs(dx) / reach) + 0.016, (dx > 0.0 ? -1.0 : 1.0) * house.rise / reach);
        float stack = eaves + house.rise + 0.020;
        if (abs(dx - house.chimney) < 0.020 && stack > top.x) top = float2(stack, 0.0);
    }
    float2 foot = ylNeighbourFoot(n);
    float ex = abs(wx - foot.x);
    float kind = ylNeighbour(h);
    float high = -1.0;
    if (kind < 0.5) {
        if (ex < 0.050) high = 0.035 + 0.150 * (1.0 - ex / 0.050);
    } else if (kind < 1.5) {
        if (ex < 0.036) high = 0.030 + sqrt(0.001296 - ex * ex);
        if (ex < 0.026) high = max(high, 0.078 + sqrt(0.000676 - ex * ex));
        if (ex < 0.019) high = max(high, 0.114 + sqrt(0.000361 - ex * ex));
        if (ex < 0.014) high = 0.154;
    } else if (ex < 0.014) {
        high = 0.186;
    }
    if (high > 0.0 && foot.y + high > top.x) top = float2(foot.y + high, kind < 0.5 ? (wx > foot.x ? -0.7 : 0.7) : 0.0);
    return top;
}

// One plot of the village: a neighbour, a cottage and the snow they stand in.
// w is the scene position with x in world coordinates.
static float3 ylVillage(float3 col, float2 w, float aa, float t) {
    float ground = ylGround(w.x);
    if (w.y > ground + 0.44) return col;
    float n = floor(w.x / ylPlot);
    float4 h = ylPlotSeed(n);
    float3 snow = float3(0.93, 0.96, 1.0), shadow = float3(0.58, 0.68, 0.93), ink = float3(0.10, 0.09, 0.15);
    float3 berry = float3(0.86, 0.12, 0.14);

    float2 foot = ylNeighbourFoot(n);
    float2 e = w - foot;
    float ex = abs(e.x);
    float kind = ylNeighbour(h);
    if (ex < 0.062 && e.y < 0.20) {
        if (kind < 0.5) {
            // Pine in three snowy tiers.
            col = mix(col, float3(0.30, 0.18, 0.10), ylFill(ylBoxD(e, float2(0.0, 0.02), float2(0.008, 0.03), 0.0), aa));
            for (int i = 0; i < 3; ++i) {
                float fi = float(i);
                float yb = 0.030 + 0.047 * fi, tall = 0.085 - 0.012 * fi, wide = 0.050 - 0.011 * fi;
                float slope = (ex / wide + (e.y - yb) / tall - 1.0) * (wide * tall / length(float2(wide, tall)));
                float hem = yb + 0.004 * sin(e.x * 260.0 + fi * 2.0) - e.y;
                float rise = clamp((e.y - yb) / tall, 0.0, 1.0);
                float3 green = mix(float3(0.05, 0.26, 0.19), float3(0.12, 0.47, 0.28), rise);
                float lip = -mix(0.011, 0.003, rise);
                green = mix(green, snow, smoothstep(lip - aa, lip + aa, slope));
                col = mix(col, green, ylFill(max(slope, hem), aa));
            }
        } else if (kind < 1.5) {
            // Snowman with his arms thrown up.
            float2 side = float2(ex, e.y);
            float arms = min(ylSegD(side, float2(0.020, 0.082), float2(0.052, 0.112)) - 0.0026,
                             ylSegD(side, float2(0.042, 0.103), float2(0.055, 0.096)) - 0.0018);
            col = mix(col, float3(0.34, 0.20, 0.11), ylFill(arms, aa));
            float balls = min(min(length(e - float2(0.0, 0.030)) - 0.036, length(e - float2(0.0, 0.078)) - 0.026),
                              length(e - float2(0.0, 0.114)) - 0.019);
            col = ylToon(col, mix(shadow, snow, smoothstep(-0.028, 0.012, e.x)), float3(0.36, 0.45, 0.72), balls, 0.0022, aa);
            col = mix(col, berry, ylFill(max(balls, abs(e.y - 0.097) - 0.0055), aa));
            col = mix(col, berry, ylFill(ylSegD(e, float2(0.012, 0.094), float2(0.021, 0.070)) - 0.0048, aa));
            col = mix(col, ink, ylFill(min(ylBoxD(e, float2(0.0, 0.141), float2(0.013, 0.013), 0.002),
                                           ylBoxD(e, float2(0.0, 0.1285), float2(0.022, 0.003), 0.002)), aa));
            col = mix(col, berry, ylFill(ylBoxD(e, float2(0.0, 0.1345), float2(0.013, 0.003), 0.0), aa));
            col = mix(col, ink, ylFill(length(float2(ex - 0.007, e.y - 0.119)) - 0.0028, aa));
            col = mix(col, ink, ylFill(abs(length(e - float2(0.0, 0.1035)) - 0.0034) - 0.0012, aa));
            col = mix(col, float3(1.0, 0.52, 0.12), ylFill(ylTaperD(e, float2(0.001, 0.112), float2(0.019, 0.116), 0.0042, 0.0006), aa));
            col = mix(col, ink, ylFill(length(float2(e.x, abs(e.y - 0.0775) - 0.0085)) - 0.003, aa));
        } else {
            // Street lamp with a cap of snow.
            float post = min(ylBoxD(e, float2(0.0, 0.075), float2(0.0035, 0.075), 0.0), ylBoxD(e, float2(0.0, 0.1485), float2(0.012, 0.0025), 0.001));
            post = min(post, ylBoxD(e, float2(0.0, 0.179), float2(0.014, 0.003), 0.002));
            col = mix(col, ink, ylFill(post, aa));
            col = mix(col, float3(1.0, 0.90, 0.55), ylFill(ylBoxD(e, float2(0.0, 0.163), float2(0.010, 0.013), 0.003), aa));
            col = mix(col, snow, ylFill(ylEllD(e, float2(0.0, 0.184), float2(0.013, 0.0045)), aa));
        }
    }
    float2 lamp = e - float2(0.0, 0.163);
    if (kind > 1.5) col += float3(1.0, 0.62, 0.22) * 0.5 * exp(-dot(lamp, lamp) / 0.0016);

    YlHouse house = ylHouseAt(n, h);
    float2 m = w - house.foot;
    float ax = abs(m.x);
    float reach = house.halfWidth + ylEave;
    if (ax < reach + 0.035 && m.y < house.wall + house.rise + 0.20) {
        float style = floor(fract(h.y * 9.7 + h.x) * 4.0);
        float3 paint = style < 0.5 ? float3(0.72, 0.22, 0.20) : style < 1.5 ? float3(0.20, 0.50, 0.55)
                     : style < 2.5 ? float3(0.86, 0.64, 0.26) : float3(0.82, 0.72, 0.58);
        float3 trim = float3(0.96, 0.95, 0.90);
        float cosine = reach / length(float2(reach, house.rise));
        float pitch = (m.y - house.wall - house.rise * (1.0 - ax / reach)) * cosine;   // distance above the roof line

        // Chimney smoke, then the stack and its cap of snow.
        float2 c = m - float2(house.chimney, house.wall + house.rise);
        for (int i = 0; i < 3; ++i) {
            float life = fract(t * 0.25 + float(i) / 3.0 + h.w);
            float2 pc = float2(-0.05 * life * life - 0.004, 0.030 + 0.12 * life);
            float r = 0.012 + 0.022 * life;
            float puff = (1.0 - smoothstep(r * 0.2, r, length(c - pc))) * (1.0 - life) * smoothstep(0.0, 0.12, life);
            col = mix(col, float3(0.62, 0.69, 0.86), 0.40 * puff);
        }
        float stack = ylBoxD(c, float2(0.0, -0.022), float2(0.015, 0.032), 0.0);
        float3 brick = float3(0.58, 0.28, 0.22) * (0.88 + 0.12 * step(0.5, fract(c.y * 110.0)));
        col = mix(col, brick, ylFill(stack, aa));
        col = mix(col, snow, ylFill(ylBoxD(c, float2(0.0, 0.014), float2(0.020, 0.006), 0.005), aa));

        // Painted wall and gable, cut from one sheet and sunk into the snow.
        float facade = max(max(ax - house.halfWidth, -(m.y + 0.03)), pitch);
        float3 wallCol = paint * (0.70 + 0.30 * clamp(m.y / house.wall, 0.0, 1.3)) * (0.95 + 0.05 * step(0.5, fract(m.y * 95.0)));
        wallCol = mix(wallCol * 0.72, wallCol, smoothstep(0.0, 0.010, -facade));
        col = mix(col, wallCol, ylFill(facade, aa));

        // Lit windows, door with a wreath, and a round attic light.
        float glow = 0.90 + 0.10 * sin(ylTau * (t * 0.5 + h.w * 5.0));
        float3 lit = float3(1.0, 0.84, 0.42) * glow;
        float2 sw = float2(ax - 0.52 * house.halfWidth, m.y - 0.50 * house.wall);
        float win = ylBoxD(sw, float2(0.0), float2(0.017, 0.021), 0.004);
        col += float3(1.0, 0.55, 0.15) * 0.22 * glow * exp(-max(win, 0.0) * 60.0) * ylFill(facade, aa);
        col = mix(col, lit, ylFill(win, aa));
        col = mix(col, trim, ylFill(max(min(abs(sw.x), abs(sw.y)) - 0.0016, win), aa));
        col = mix(col, trim, ylFill(abs(win) - 0.0028, aa));
        float door = min(ylBoxD(m, float2(0.0, 0.012), float2(0.014, 0.036), 0.0), length(m - float2(0.0, 0.048)) - 0.014);
        col = mix(col, float3(0.42, 0.24, 0.13), ylFill(door, aa));
        col = mix(col, trim, ylFill(abs(door) - 0.0024, aa));
        float2 wr = m - float2(0.0, 0.043);
        col = mix(col, float3(0.10, 0.48, 0.22), ylFill(abs(length(wr) - 0.0065) - 0.0028, aa));
        col = mix(col, berry, ylFill(length(wr + float2(0.0, 0.0065)) - 0.0026, aa));
        float attic = length(m - float2(0.0, house.wall + 0.30 * house.rise)) - 0.011;
        col = mix(col, lit, ylFill(attic, aa));
        col = mix(col, trim, ylFill(abs(attic) - 0.0024, aa));

        // Coloured lights under the eaves, then the roof under its snow.
        float bulb = floor(ax / 0.024);
        float2 bd = float2(ax - (bulb + 0.5) * 0.024, pitch + 0.010);
        float hue = ylWrap(bulb + (m.x > 0.0 ? 2.0 : 0.0), 4.0);
        float3 bc = hue < 0.5 ? float3(1.0, 0.20, 0.16) : hue < 1.5 ? float3(1.0, 0.78, 0.16)
                  : hue < 2.5 ? float3(0.24, 0.95, 0.38) : float3(0.30, 0.58, 1.0);
        float blink = 0.55 + 0.45 * sin(ylTau * (t * 0.5 + hue * 0.25 + h.w));
        float r2 = dot(bd, bd);
        float strung = step(ax, reach - 0.006) * step(-0.03, m.y);
        col += bc * blink * 0.55 * exp(-r2 / 0.00004) * strung;
        col = mix(col, bc * (0.6 + 0.4 * blink), ylFill(sqrt(r2) - 0.0032, aa) * strung);
        float slab = max(abs(pitch - 0.006) - 0.010, ax - reach - 0.006);
        col = mix(col, mix(shadow, snow, smoothstep(-0.004, 0.009, pitch)), ylFill(slab, aa));
    }

    // Moonlit snow with glints and warm pools under the windows and the lamp.
    float depth = clamp((ground - w.y) / 0.13, 0.0, 1.0);
    float3 field = mix(float3(0.84, 0.90, 1.0), float3(0.52, 0.62, 0.92), depth);
    field *= 0.97 + 0.03 * sin(ylTau * w.x * 330.0 / ylWorld + w.y * 60.0);
    field += float3(0.30, 0.14, 0.0) * 0.55 * exp(-(m.x * m.x) / 0.012 - (m.y + 0.012) * (m.y + 0.012) / 0.0010);
    if (kind > 1.5) field += float3(0.34, 0.17, 0.0) * exp(-(e.x * e.x) / 0.004 - (e.y * e.y) / 0.0008);
    float2 sg = w * float2(150.0, 260.0);
    float2 gid = floor(sg);
    float sh = hash21(float2(ylWrap(gid.x, 10752.0), gid.y));
    float glint = step(0.955, sh) * (1.0 - smoothstep(0.0, 0.38, length(fract(sg) - 0.5)));
    glint *= pow(0.5 + 0.5 * sin(ylTau * (t / ylLoop * floor(40.0 + 60.0 * fract(sh * 91.7)) + sh * 40.0)), 6.0);
    return mix(col, field + 0.5 * glint, ylFill(w.y - ground, aa));
}

// One antler; a is relative to its root on the crown, in reindeer units.
static float ylAntlerD(float2 a) {
    float d = min(ylSegD(a, float2(0.0, 0.0), float2(-0.10, 0.34)), ylSegD(a, float2(-0.10, 0.34), float2(-0.02, 0.74)));
    d = min(d, ylSegD(a, float2(-0.05, 0.16), float2(0.24, 0.40)));
    d = min(d, ylSegD(a, float2(-0.10, 0.34), float2(-0.38, 0.54)));
    d = min(d, ylSegD(a, float2(-0.07, 0.54), float2(0.20, 0.82)));
    return d - 0.055;
}

// The fore and hind leg of one side. phase is the gallop angle; squat (0…1)
// braces them for a strain. shift moves the far pair along the body.
static float3 ylLegs(float3 col, float2 b, float aa, float phase, float squat, float shift, float3 tone, float3 line) {
    float3 sock = tone * 0.62, hoofCol = float3(0.13, 0.09, 0.08);
    for (int leg = 0; leg < 2; ++leg) {
        float reachOut = 0.5 + 0.5 * sin(phase - (leg == 0 ? 0.0 : 0.4));   // 1 with the leg flung out, 0 gathered
        float a1, a2;
        float2 top;
        if (leg == 0) {
            a1 = mix(mix(-0.35, 1.00, reachOut), 0.55, squat);
            a2 = mix(mix(-1.60, 1.15, reachOut), 0.45, squat);
            top = float2(0.60 + shift, -0.26);
        } else {
            a1 = mix(mix(0.55, -0.95, reachOut), 0.80, squat);
            a2 = mix(mix(-0.75, -1.15, reachOut), -0.50, squat);
            top = float2(-0.62 + shift, -0.22);
        }
        float2 dir = float2(sin(a2), -cos(a2));
        float2 knee = top + 0.56 * float2(sin(a1), -cos(a1));
        float2 hoof = knee + 0.54 * dir;
        col = ylToon(col, tone, line, ylTaperD(b, top, knee, 0.17, 0.10), 0.035, aa);
        col = ylToon(col, sock, line, ylTaperD(b, knee, hoof, 0.095, 0.075), 0.035, aa);
        col = ylToon(col, hoofCol, line, ylSegD(b, hoof, hoof + 0.10 * dir) - 0.085, 0.03, aa);
    }
    return col;
}

// One reindeer, facing right; b has its origin at the middle of the body and
// the body is two units long. mood is (strain, relief); the lead gets the nose.
static float3 ylReindeer(float3 col, float2 b, float aa, float t, int index, float2 mood) {
    bool lead = index == 3;
    if (b.x < -1.9 || b.x > (lead ? 3.0 : 2.4) || b.y < -1.8 || b.y > 2.6) return col;
    float fi = float(index);
    float strain = mood.x, relief = mood.y;
    float g = ylTau * (t * 1.5 + fi * 0.23);
    float3 coat = float3(0.68, 0.45, 0.26), cream = float3(0.97, 0.89, 0.74), line = float3(0.22, 0.12, 0.07);
    float3 gold = float3(1.0, 0.78, 0.24), ink = float3(0.12, 0.06, 0.04);
    b.x += 0.02 * strain * sin(ylTau * t * 13.0);   // trembling with effort

    // The head nods on the crest of the neck: down to push, up in bliss.
    float2 crest = float2(1.20, 0.98);
    float2 hp = ylTurn(b - crest, -(0.10 * sin(g + 1.0) + 0.30 * relief - 0.22 * strain));

    // Far antler, far legs, and the tail that lifts out of the way.
    float3 horn = float3(0.93, 0.82, 0.60);
    col = ylToon(col, horn * 0.66, line, ylAntlerD(hp - float2(0.17, 0.40)), 0.03, aa);
    col = ylLegs(col, b, aa, g + 0.6, strain, 0.12, coat * 0.62, line);
    float wag = mix(-0.55, 1.35, max(strain, 0.35 * relief)) + 0.40 * relief * sin(ylTau * t * 6.0);
    float2 dock = float2(-0.92, 0.22);
    col = ylToon(col, cream, line, ylTaperD(b, dock, dock + 0.42 * float2(-cos(wag), sin(wag)), 0.14, 0.09), 0.035, aa);

    // Body, neck and head in one outline; the near antler roots behind the skull.
    float body = ylEllD(b, float2(0.0, 0.0), float2(1.0, 0.56));
    body = ylBlend(body, length(b - float2(0.52, 0.05)) - 0.57, 0.2);
    body = ylBlend(body, length(b - float2(-0.52, 0.02)) - 0.56, 0.2);
    float shape = ylBlend(body, ylTaperD(b, float2(0.74, 0.22), crest, 0.34, 0.25), 0.18);
    shape = ylBlend(shape, ylEllD(hp, float2(0.16, 0.14), float2(0.37, 0.31)), 0.08);
    float muzzle = ylEllD(hp, float2(0.54, 0.03), float2(0.29, 0.21));
    col = mix(col, line, ylFill(min(shape, muzzle) - 0.035, aa));
    col = ylToon(col, horn, line, ylAntlerD(hp - float2(0.02, 0.40)), 0.03, aa);
    float3 fur = coat * (0.84 + 0.24 * smoothstep(-0.6, 0.8, b.y));
    fur = mix(fur, cream, smoothstep(-0.22, -0.46, b.y));
    fur = mix(fur, cream, ylFill(ylEllD(b, float2(1.12, 0.42), float2(0.17, 0.36)), 0.08));
    fur = mix(fur, float3(0.90, 0.30, 0.22), 0.55 * strain * smoothstep(0.75, 0.2, length(hp - float2(0.2, 0.1))));
    col = mix(col, fur, ylFill(shape, aa));
    col = mix(col, cream, ylFill(muzzle, aa));

    // Girth, blanket, collar and bell.
    float3 red = float3(0.84, 0.10, 0.12);
    col = mix(col, red, ylFill(max(shape, abs(b.x + 0.10) - 0.055), aa));
    col = mix(col, gold, ylFill(max(shape, ylBoxD(b, float2(-0.10, 0.35), float2(0.37, 0.42), 0.06)), aa));
    col = mix(col, float3(0.10, 0.48, 0.24), ylFill(max(shape, ylBoxD(b, float2(-0.10, 0.40), float2(0.32, 0.37), 0.04)), aa));
    col = mix(col, red, ylFill(max(shape, ylSegD(b, float2(0.47, 0.74), float2(1.32, 0.22)) - 0.07), aa));
    float2 bell = b - float2(1.22 + 0.03 * sin(2.0 * g), 0.24);
    col = ylToon(col, gold, line, length(bell) - 0.105, 0.03, aa);
    col = mix(col, line, ylFill(max(abs(bell.y + 0.02) - 0.012, abs(bell.x) - 0.07), aa));

    col = ylLegs(col, b, aa, g, strain, 0.0, coat, line);

    // Ear: flat with effort, pricked in relief.
    float perk = 0.5 + 0.25 * relief - 0.5 * strain + 0.12 * sin(g);
    float2 earTip = float2(-0.10, 0.32) + 0.38 * float2(-cos(perk), sin(perk));
    col = ylToon(col, coat, line, ylTaperD(hp, float2(-0.10, 0.32), earTip, 0.12, 0.05), 0.03, aa);
    col = mix(col, float3(0.93, 0.66, 0.60), ylFill(ylTaperD(hp, float2(-0.13, 0.33), mix(float2(-0.10, 0.32), earTip, 0.8), 0.055, 0.02), aa));

    // Eye: round when calm, screwed shut to push, a happy arc afterwards.
    float calm = 1.0 - smoothstep(0.3, 0.6, max(strain, relief));
    float clench = smoothstep(0.4, 0.7, strain);
    float bliss = smoothstep(0.4, 0.7, relief) * (1.0 - clench);
    float2 eye = hp - float2(0.30, 0.20);
    float open = 1.0 - 0.9 * smoothstep(0.97, 1.0, sin(ylTau * (t * 0.25 + fi * 0.31)));
    col = mix(col, ink, calm * ylFill(ylEllD(eye, float2(0.0), float2(0.075, 0.10 * open)), aa));
    col = mix(col, float3(1.0), calm * step(0.5, open) * ylFill(length(eye - float2(0.02, 0.035)) - 0.028, aa));
    float shut = min(ylSegD(eye, float2(-0.07, 0.08), float2(0.07, 0.0)), ylSegD(eye, float2(-0.07, -0.08), float2(0.07, 0.0))) - 0.026;
    col = mix(col, ink, clench * ylFill(shut, aa));
    col = mix(col, ink, clench * ylFill(ylSegD(hp, float2(0.18, 0.37), float2(0.42, 0.31)) - 0.024, aa));
    col = mix(col, ink, bliss * ylFill(max(abs(length(eye + float2(0.0, 0.03)) - 0.075) - 0.024, -(eye.y + 0.03)), aa));
    float cheek = 1.0 - smoothstep(0.04, 0.13, length(hp - float2(0.33, -0.02)));
    col = mix(col, float3(1.0, 0.45, 0.45), 0.75 * max(clench, 0.8 * bliss) * cheek);

    // Mouth: a small smile, gritted teeth, then a sigh with the tongue out.
    float smile = min(ylSegD(hp, float2(0.78, -0.06), float2(0.46, -0.09)), ylSegD(hp, float2(0.46, -0.09), float2(0.40, -0.03))) - 0.016;
    col = mix(col, ink, calm * ylFill(smile, aa));
    float teeth = ylBoxD(hp, float2(0.62, -0.075), float2(0.15, 0.05), 0.03);
    col = mix(col, ink, clench * ylFill(teeth - 0.018, aa));
    col = mix(col, float3(1.0), clench * ylFill(teeth, aa));
    float gaps = min(abs(fract((hp.x - 0.47) / 0.075) - 0.5) * 0.075, abs(hp.y + 0.075)) - 0.007;
    col = mix(col, ink, clench * ylFill(max(gaps, teeth), aa));
    float sigh = max(ylEllD(hp, float2(0.60, -0.05), float2(0.15, 0.115)), hp.y + 0.045);
    col = mix(col, float3(0.45, 0.08, 0.10), bliss * ylFill(sigh, aa));
    col = mix(col, float3(1.0, 0.55, 0.60), bliss * ylFill(max(sigh, ylEllD(hp, float2(0.62, -0.14), float2(0.09, 0.05))), aa));

    // Beads of sweat fly off the brow.
    for (int i = 0; i < 2; ++i) {
        float f = fract(t * 2.0 + 0.5 * float(i));
        float2 at = float2(-0.05 - 0.40 * f, 0.52 + 0.50 * f - 0.45 * f * f);
        col = mix(col, float3(0.70, 0.90, 1.0), clench * (1.0 - f) * ylFill(ylTaperD(hp, at, at + float2(0.07, -0.08), 0.045, 0.012), aa));
    }

    // Nose; the lead's glows.
    float2 nose = hp - float2(0.82, 0.09);
    if (lead) {
        float pulse = 0.85 + 0.15 * sin(ylTau * t * 0.75);
        float r2 = dot(nose, nose);
        col = ylToon(col, float3(1.0, 0.12, 0.10), line, sqrt(r2) - 0.135, 0.03, aa);
        col = mix(col, float3(1.0, 0.80, 0.76), ylFill(length(nose - float2(-0.04, 0.05)) - 0.04, aa));
        float2 an = abs(nose);
        float flare = exp(-28.0 * an.x - 2.5 * an.y) + exp(-28.0 * an.y - 2.5 * an.x);
        col += float3(1.0, 0.20, 0.10) * pulse * (0.50 * exp(-r2 / 0.05) + 0.18 * exp(-r2 / 0.25)) + float3(1.0, 0.55, 0.45) * 0.45 * pulse * flare;
    } else {
        col = ylToon(col, float3(0.13, 0.08, 0.07), line, length(nose) - 0.10, 0.02, aa);
        col = mix(col, float3(0.75, 0.70, 0.70), ylFill(length(nose - float2(-0.03, 0.04)) - 0.028, aa));
    }
    return col;
}

// Sleigh, sack and Santa; s has its origin at the bottom middle of the hull,
// in scene units. whiff (0…1) is how much of the fumes he is getting.
static float3 ylSleigh(float3 col, float2 s, float aa, float t, float whiff) {
    if (abs(s.x + 0.01) > 0.24 || s.y < -0.075 || s.y > 0.36) return col;
    float3 red = float3(0.86, 0.10, 0.12), gold = float3(1.0, 0.78, 0.24), fur = float3(0.97, 0.98, 1.0);
    float3 line = float3(0.24, 0.05, 0.07), green = float3(0.12, 0.52, 0.26), ink = float3(0.10, 0.06, 0.06);

    // Runners with a curled toe, and the struts that carry the hull.
    float2 curl = s - float2(0.125, -0.012);
    float toe = (curl.x < 0.0 && curl.y < 0.0) ? length(curl - float2(-0.034, 0.0)) : abs(length(curl) - 0.034);
    float runner = min(min(ylSegD(s, float2(-0.165, -0.046), float2(0.125, -0.046)), toe),
                       ylSegD(s, float2(-0.165, -0.046), float2(-0.190, -0.022))) - 0.0055;
    runner = min(runner, min(ylSegD(s, float2(-0.09, -0.046), float2(-0.09, 0.0)), ylSegD(s, float2(0.065, -0.046), float2(0.065, 0.0))) - 0.0045);
    col = ylToon(col, gold, float3(0.42, 0.25, 0.06), runner, 0.003, aa);

    // A present, a candy cane and the sack ride behind the seat.
    float2 gift = ylTurn(s - float2(-0.135, 0.228), 0.35);
    float box = ylBoxD(gift, float2(0.0), float2(0.024, 0.022), 0.003);
    col = ylToon(col, float3(0.22, 0.48, 0.90), line, box, 0.003, aa);
    col = mix(col, gold, ylFill(max(box, min(abs(gift.x), abs(gift.y)) - 0.0045), aa));
    float2 cn = s - float2(-0.045, 0.238);
    float hook = cn.y > 0.0 ? abs(length(cn - float2(0.012, 0.0)) - 0.012) : min(length(cn), length(cn - float2(0.024, 0.0)));
    float cane = min(ylSegD(s, float2(-0.045, 0.17), float2(-0.045, 0.238)), hook) - 0.0065;
    col = ylToon(col, mix(fur, red, step(0.5, fract((s.x + s.y) * 62.0))), line, cane, 0.003, aa);
    float2 k = s - float2(-0.088, 0.150);
    float sack = ylBlend(ylEllD(k, float2(0.0), float2(0.060, 0.072)), ylEllD(k, float2(-0.004, 0.082), float2(0.024, 0.016)), 0.02);
    col = ylToon(col, green * (0.78 + 0.30 * smoothstep(-0.05, 0.07, k.y + k.x * 0.4)), line, sack, 0.003, aa);
    col = mix(col, gold, ylFill(max(sack, abs(k.y - 0.066) - 0.005), aa));

    // Far arm on the reins, then his coat.
    col = ylToon(col, red * 0.70, line, ylTaperD(s, float2(0.015, 0.180), ylGrip - float2(0.016, 0.0), 0.024, 0.018), 0.003, aa);
    col = ylToon(col, fur, line, length(s - ylGrip + float2(0.016, 0.0)) - 0.019, 0.003, aa);
    col = ylToon(col, green, line, length(s - ylGrip) - 0.015, 0.003, aa);
    float torso = ylEllD(s, float2(0.0, 0.132), float2(0.064, 0.074));
    col = ylToon(col, red * (0.80 + 0.25 * smoothstep(0.08, 0.20, s.y)), line, torso, 0.003, aa);

    // Hull: a scooped seat between a tall back and a curled dash.
    float hull = ylBoxD(s, float2(-0.005, 0.068), float2(0.165, 0.076), 0.05);
    hull = max(hull, -ylEllD(s, float2(0.005, 0.180), float2(0.110, 0.095)));
    hull = ylBlend(hull, ylTaperD(s, float2(-0.140, 0.100), float2(-0.170, 0.190), 0.030, 0.020), 0.02);
    hull = ylBlend(hull, length(s - float2(-0.185, 0.200)) - 0.022, 0.012);
    hull = ylBlend(hull, ylTaperD(s, float2(0.130, 0.095), float2(0.166, 0.150), 0.028, 0.017), 0.02);
    hull = ylBlend(hull, length(s - float2(0.183, 0.160)) - 0.018, 0.010);
    col = ylToon(col, red * (0.72 + 0.34 * smoothstep(-0.01, 0.16, s.y)), line, hull, 0.0035, aa);
    col = mix(col, gold, ylFill(abs(hull + 0.013) - 0.003, aa));
    // Five-pointed star: fold the angle into one half point and test its edge.
    float2 st = s - float2(0.005, 0.036);
    float seg = ylTau / 5.0;
    float sa = atan2(st.x, st.y);
    sa = abs(sa - seg * floor(sa / seg + 0.5));
    float2 sp = length(st) * float2(cos(sa), sin(sa));
    float2 e0 = float2(0.024, 0.0), ev = 0.0105 * float2(0.809, 0.588) - e0;
    col = mix(col, gold, ylFill(((sp.x - e0.x) * ev.y - sp.y * ev.x) / length(ev), aa));

    // His head rocks back from the smell; hd has its origin at the middle of it.
    float2 neck = float2(0.010, 0.200), headAt = float2(0.012, 0.038);
    float lean = 0.22 * whiff + 0.04 * whiff * sin(ylTau * t * 5.0);
    float2 hd = ylTurn(s - neck, -lean) - headAt;
    float3 skin = mix(float3(1.0, 0.80, 0.68), float3(0.66, 0.84, 0.46), 0.8 * whiff);

    // Hat: the cone streams back in the wind with its bobble.
    float flap = sin(ylTau * t * 3.0);
    float2 mid = float2(-0.052, 0.074 + 0.004 * flap), tip = float2(-0.108, 0.048 + 0.014 * sin(ylTau * t * 3.0 - 1.0));
    float cone = ylBlend(ylTaperD(hd, float2(-0.004, 0.040), mid, 0.032, 0.020), ylTaperD(hd, mid, tip, 0.020, 0.009), 0.01);
    col = ylToon(col, red, line, cone, 0.003, aa);
    col = ylToon(col, fur, line, length(hd - tip) - 0.017, 0.003, aa);
    col = ylToon(col, fur, line, length(hd - float2(-0.030, -0.008)) - 0.020, 0.003, aa);
    col = ylToon(col, skin, line, length(hd) - 0.040, 0.003, aa);
    float beard = ylBlend(length(hd - float2(0.016, -0.038)) - 0.034, length(hd - float2(0.026, -0.066)) - 0.025, 0.02);
    beard = ylBlend(beard, length(hd - float2(-0.016, -0.030)) - 0.028, 0.015);
    col = ylToon(col, fur, float3(0.50, 0.58, 0.80), beard, 0.0025, aa);
    col = ylToon(col, fur, line, ylSegD(hd, float2(-0.036, 0.022), float2(0.032, 0.032)) - 0.0105, 0.003, aa);

    // Face: a glare under a bushy brow, screwed shut when the cloud arrives.
    float squint = smoothstep(0.3, 0.6, whiff);
    float2 eye = hd - float2(0.019, 0.004);
    col = mix(col, ink, (1.0 - squint) * ylFill(length(eye) - 0.0062, aa));
    col = mix(col, float3(1.0), (1.0 - squint) * ylFill(length(eye - float2(0.002, 0.002)) - 0.002, aa));
    float shut = min(ylSegD(eye, float2(-0.008, 0.007), float2(0.007, 0.0)), ylSegD(eye, float2(-0.008, -0.007), float2(0.007, 0.0))) - 0.0022;
    col = mix(col, ink, squint * ylFill(shut, aa));
    col = mix(col, mix(float3(1.0, 0.50, 0.46), float3(0.42, 0.68, 0.30), whiff), 0.7 * (1.0 - smoothstep(0.004, 0.011, length(hd - float2(0.006, -0.008)))));
    col = ylToon(col, fur, line, ylSegD(hd, float2(0.003, 0.019), float2(0.031, 0.011)) - 0.0036, 0.0022, aa);

    // Near arm: he holds his nose.
    float2 nose = neck + ylTurn(headAt + float2(0.044, -0.004), lean);
    float arm = ylBlend(ylTaperD(s, float2(-0.014, 0.172), float2(0.046, 0.142), 0.025, 0.021),
                        ylTaperD(s, float2(0.046, 0.142), nose + float2(-0.004, -0.032), 0.021, 0.017), 0.008);
    col = ylToon(col, red, line, arm, 0.003, aa);
    col = ylToon(col, fur, line, length(s - nose - float2(-0.003, -0.028)) - 0.019, 0.003, aa);
    col = ylToon(col, float3(1.0, 0.52, 0.46), line, length(s - nose - float2(0.002, 0.004)) - 0.0105, 0.0025, aa);
    float mitten = min(length(s - nose - float2(0.004, -0.011)) - 0.0145, length(s - nose - float2(-0.009, 0.002)) - 0.0075);
    return ylToon(col, green, line, mitten, 0.003, aa);
}

// A cloud of fumes behind each reindeer that has just been, blowing back and up.
static float3 ylFumes(float3 col, float2 q, float aa, float t) {
    if (q.y < 0.0) return col;
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float rearX = -0.25 + 0.28 * fi + ylRear.x * ylSize;
        if (q.x > rearX + 0.12 || q.x < rearX - 0.95) continue;
        float k0 = floor(t / ylPeriod[i]);
        for (int b = 0; b < 2; ++b) {
            float4 burst = ylBurst(i, k0 - float(b));
            float age = t - burst.x;
            if (age < 0.0 || age > 3.2) continue;
            float3 pose = ylPose(fi, burst.x);
            float2 d = q - pose.xy - ylTurn(ylRear * ylSize, pose.z) - float2(-0.035, 0.0) - ylWaft * age;
            float r = 0.030 + 0.028 * age;
            if (dot(d, d) > 2.9 * r * r) continue;
            // The cloud keeps its colour and breaks up into shrinking puffs.
            float thin = 1.0 - smoothstep(1.5, 3.2, age);
            float spin = age * 0.7 + burst.z * 6.0;
            float cloud = length(d) - 0.58 * r * thin;
            for (int lobe = 0; lobe < 5; ++lobe) {
                float fl = float(lobe);
                float a = spin + fl * 1.2566;
                float puff = (0.40 + 0.10 * sin(fl * 2.4 + burst.w * 6.0)) * r * thin;
                cloud = min(cloud, length(d - (0.90 - 0.30 * thin) * r * float2(cos(a), sin(a))) - puff);
            }
            float cover = smoothstep(0.0, 0.15, age) * smoothstep(0.0, 0.25, thin) * (1.0 - smoothstep(-0.10 * r, aa, cloud));
            float3 tint = mix(float3(0.50, 0.78, 0.14), float3(0.80, 0.96, 0.42), smoothstep(-0.12 * r, -0.50 * r, cloud));
            col = mix(col, tint, 0.62 * cover);
        }
    }
    return col;
}

// One coil of a dropping.
static float3 ylCoil(float3 col, float2 m, float2 center, float2 radii, float aa, float alpha) {
    float d = ylEllD(m, center, radii);
    col = mix(col, float3(0.21, 0.11, 0.05), alpha * ylFill(d - 0.075, aa));
    float3 mud = float3(0.50, 0.31, 0.15) * (0.86 + 0.20 * center.y);
    float shine = ylFill(ylEllD(m, center + radii * float2(-0.36, 0.30), radii * float2(0.36, 0.22)), 2.0 * aa);
    return mix(col, mix(mud, float3(0.76, 0.56, 0.34), 0.8 * shine), alpha * ylFill(d, aa));
}

// One dropping, upright with its base at the origin; m is in dropping units.
// It screams on the way down (falling 1) and smiles once it has landed.
static float3 ylDropping(float3 col, float2 m, float aa, float look, float falling, float alpha) {
    if (abs(m.x) > 1.15 || m.y < -0.2 || m.y > 1.75) return col;
    float3 line = float3(0.21, 0.11, 0.05);
    col = ylCoil(col, m, float2(0.0, 0.30), float2(0.94, 0.36), aa, alpha);
    col = ylCoil(col, m, float2(0.0, 0.74), float2(0.68, 0.31), aa, alpha);
    float tip = ylTaperD(m, float2(0.08, 1.32), float2(0.25, 1.54), 0.13, 0.045);
    col = mix(col, line, alpha * ylFill(tip - 0.075, aa));
    col = mix(col, float3(0.60, 0.39, 0.20), alpha * ylFill(tip, aa));
    col = ylCoil(col, m, float2(0.03, 1.13), float2(0.42, 0.27), aa, alpha);
    float eyes = ylEllD(float2(abs(m.x) - 0.25, m.y - 0.80), float2(0.0), float2(0.15, 0.19));
    col = mix(col, float3(1.0), alpha * ylFill(eyes, aa));
    float pupils = length(float2(abs(m.x - 0.05 * look) - 0.25, m.y - 0.78 - 0.05 * falling)) - 0.075;
    col = mix(col, float3(0.07, 0.04, 0.03), alpha * ylFill(pupils, aa));
    float grin = max(ylEllD(m, float2(0.0, 0.46), float2(0.30, 0.20)), m.y - 0.44);
    float yell = ylEllD(m, float2(0.0, 0.34), float2(0.15, 0.18));
    return mix(col, mix(float3(1.0), float3(0.30, 0.06, 0.06), falling), alpha * ylFill(mix(grin, yell, falling), aa));
}

// Every dropping in the air or on the village. Each leaves a reindeer with
// the team's speed, is slowed to the ground's by the time it lands, and rides
// the village out of the picture from there.
static float3 ylDroppings(float3 col, float2 q, float aa, float t) {
    if (q.y > 0.34) return col;
    float3 snow = float3(0.93, 0.96, 1.0);
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float rearX = -0.25 + 0.28 * fi + ylRear.x * ylSize;
        if (q.x > rearX + 0.16) continue;
        float k0 = floor(t / ylPeriod[i]);
        for (int b = 0; b < 3; ++b) {
            float4 burst = ylBurst(i, k0 - float(b));
            if (t < burst.x || t > burst.x + ylLife + 2.0 * ylGap) continue;
            for (int j = 0; j < 3; ++j) {
                float fj = float(j);
                if (fj >= burst.y) break;
                float born = burst.x + fj * ylGap;
                float age = t - born;
                if (age < 0.0 || age > ylLife) continue;
                float s1 = fract(burst.z * 13.7 + fj * 0.37), s2 = fract(burst.w * 29.3 + fj * 0.61);
                float fall = mix(1.5, 1.9, s1);                      // seconds in the air
                float2 push = float2(-0.05 - 0.05 * s2, -0.03);      // parting speed relative to the team
                float drag = (ylSpeed + push.x) / fall;
                float flight = min(age, fall);
                float dx = push.x * flight - 0.5 * drag * flight * flight - ylSpeed * (age - flight);
                if (abs(q.x - rearX - dx) > 0.16) continue;
                float3 pose = ylPose(fi, born);
                float2 from = pose.xy + ylTurn(ylRear * ylSize, pose.z);
                float landX = from.x + push.x * fall - 0.5 * drag * fall * fall;
                float2 top = ylTop(landX + ylSpeed * (born + fall));
                float rest = top.x - 0.004;
                float gravity = 2.0 * (from.y + push.y * fall - rest) / (fall * fall);
                float2 d = q - float2(from.x + dx, from.y + push.y * flight - 0.5 * gravity * flight * flight);
                if (abs(d.x) > 0.13 || d.y < -0.07 || d.y > 0.12) continue;

                float s = flight / fall;
                float landed = age - fall;
                float fade = 1.0 - smoothstep(ylLife - 0.6, ylLife, age);
                float size = ylPile * mix(0.85, 1.15, s1) * mix(0.35, 1.0, smoothstep(0.0, 0.2, age));
                if (landed < 0.0) {
                    // Speed lines trail behind it.
                    float2 v = normalize(float2(push.x - drag * age, push.y - gravity * age));
                    float2 wake = float2(-dot(d, v), abs(d.x * v.y - d.y * v.x) - 0.012);
                    float streak = max(abs(wake.x - 0.062) - 0.022, abs(wake.y) - 0.0016);
                    col = mix(col, snow, 0.6 * smoothstep(0.25, 0.55, age) * ylFill(streak, aa));
                } else {
                    // Snow flies up where it lands, and then it steams.
                    if (landed < 0.45) {
                        float k = landed / 0.45;
                        for (int n = 0; n < 5; ++n) {
                            float a = 0.45 + 0.56 * float(n);
                            float2 fleck = float2(cos(a), sin(a)) * (0.015 + 0.10 * k) - float2(0.0, 0.11 * k * k);
                            col = mix(col, snow, (1.0 - k) * ylFill(length(d - fleck) - 0.006 * (1.0 - 0.5 * k), aa));
                        }
                    }
                    float2 w = d / size;
                    float wisp = abs(abs(w.x) - 0.38 + 0.15 * sin(w.y * 4.5 - landed * 4.0)) - 0.055;
                    float band = smoothstep(1.7, 2.1, w.y) * (1.0 - smoothstep(2.6, 3.4, w.y));
                    float warm = smoothstep(0.2, 0.7, landed) * (1.0 - smoothstep(2.5, 4.5, landed));
                    col = mix(col, snow, 0.55 * band * warm * fade * ylFill(wisp * size, aa));
                }
                // It tumbles about its middle in the air and settles on its base.
                float tilt = clamp(0.8 * atan(top.y), -0.6, 0.6);
                float angle = tilt * s * s + (s2 > 0.5 ? ylTau : -ylTau) * (1.0 - s) * (1.0 - s);
                float bounce = landed > 0.0 ? exp(-landed * 8.0) * cos(landed * 26.0) : 0.0;
                float2 m = ylTurn(d, -angle) / size + float2(0.0, 0.7 * (1.0 - s * s));
                m /= float2(1.0 + 0.25 * bounce, 1.0 - 0.30 * bounce);
                col = ylDropping(col, m, aa / size, s2 > 0.5 ? 1.0 : -1.0, landed < 0.0 ? 1.0 : 0.0, fade);
            }
        }
    }
    return col;
}

// p: centred, height-normalized, Y up. halfWidth is half the aspect ratio and
// pixelSize one pixel in p units.
static float3 ylScene(float2 p, float time, float halfWidth, float pixelSize) {
    float t = fmod(max(time, 0.0), ylLoop);
    // The team is 1.7 wide from the back of the sleigh to the lead's nose.
    // Narrower displays shrink the scene to keep all of it in view, standing
    // on the bottom edge so the spare height goes to sky.
    float fit = clamp(halfWidth / 0.87, 0.45, 1.0);
    float2 q = float2(p.x, p.y + 0.5) / fit - float2(0.0, 0.5);
    float aa = 1.5 * pixelSize / fit;

    // Night sky, stars and a full moon behind the team.
    float3 col = mix(float3(0.17, 0.30, 0.58), float3(0.035, 0.05, 0.17), smoothstep(-0.32, 0.50, q.y));
    col += ylStars(q, t);
    float2 mo = q - ylMoon;
    float moonR = length(mo);
    col += float3(0.36, 0.46, 0.66) * (0.20 * exp(-moonR * 5.0) + 0.22 * exp(-moonR * 15.0));
    float3 moonCol = float3(1.0, 0.97, 0.84) * (0.94 + 0.06 * noise2(mo * 38.0 + 4.0));
    float craters = min(min(length(mo - float2(-0.055, 0.045)) - 0.032, length(mo - float2(0.055, -0.035)) - 0.024),
                        min(length(mo - float2(0.025, 0.075)) - 0.015, length(mo - float2(-0.030, -0.070)) - 0.018));
    moonCol *= 1.0 - 0.09 * ylFill(craters, 2.0 * aa);
    col = mix(col, moonCol, ylFill(moonR - 0.15, aa));

    // Two far ridges of pines scroll slowly, then the snow falling behind the village.
    if (q.y < 0.04) {
        float u = q.x + 0.075 * t;
        col = mix(col, float3(0.10, 0.17, 0.38), ylFill(q.y - ylRidge(u, 0.0), aa));
        float2 pines = ylPines(float2(u, q.y), 0.0, 0.075, 240.0, aa);
        col = mix(col, mix(float3(0.05, 0.10, 0.24), float3(0.20, 0.30, 0.54), pines.y), pines.x);
        u = q.x + 0.15 * t;
        col = mix(col, float3(0.19, 0.29, 0.56), ylFill(q.y - ylRidge(u, 1.0), aa));
        pines = ylPines(float2(u, q.y), 1.0, 0.12, 300.0, aa);
        col = mix(col, mix(float3(0.04, 0.13, 0.20), float3(0.34, 0.45, 0.70), pines.y), pines.x);
    }
    float3 flakeCol = float3(0.92, 0.95, 1.0);
    col = mix(col, flakeCol, 0.50 * ylFlakes(q, t, 34.0, 2448.0, 1020.0, 1.0, 0.3, aa));
    col = mix(col, flakeCol, 0.60 * ylFlakes(q, t, 24.0, 2016.0, 864.0, 2.0, 0.3, aa));

    col = ylVillage(col, float2(q.x + ylSpeed * t, q.y), aa, t);

    // Reins sag from Santa's hand along the collars to the lead.
    float3 seat = ylSleighPose(t);
    if (q.y > -0.02 && q.y < 0.46 && q.x > -0.60) {
        float2 a = seat.xy + ylTurn(ylGrip, seat.z);
        float rein = 1e3;
        for (int i = 0; i < 4; ++i) {
            float3 pose = ylPose(float(i), t);
            float2 b = pose.xy + ylTurn(float2(0.86, 0.48) * ylSize, pose.z);
            float2 v = b - a;
            float along = clamp(dot(q - a, v) / dot(v, v), 0.0, 1.0);
            rein = min(rein, length(q - a - v * along + float2(0.0, 0.05 * along * (1.0 - along))));
            a = b;
        }
        col = mix(col, float3(0.70, 0.14, 0.12), ylFill(rein - 0.0022, aa));
    }

    // Sleigh, then the team from the sleigh forward.
    float2 s = ylTurn(q - seat.xy, -seat.z);
    if (abs(s.x) < 0.27 && abs(s.y - 0.14) < 0.23) col = ylSleigh(col, s, aa, t, ylWhiff(t));
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        if (abs(q.x + 0.19 - 0.28 * fi) > 0.31 || q.y < -0.12) continue;
        float3 pose = ylPose(fi, t);
        col = ylReindeer(col, ylTurn(q - pose.xy, -pose.z) / ylSize, aa / ylSize, t, i, ylMood(i, t));
    }
    col = ylFumes(col, q, aa, t);
    col = ylDroppings(col, q, aa, t);

    // Near snow in front of everything, a vignette, then display colour to linear.
    col = mix(col, flakeCol, 0.72 * ylFlakes(q, t, 16.0, 1728.0, 720.0, 3.0, 0.45, aa));
    col = mix(col, flakeCol, 0.62 * ylFlakes(q, t, 10.0, 1320.0, 540.0, 4.0, 0.6, aa));
    col = mix(col, flakeCol, 0.30 * ylFlakes(q, t, 6.0, 960.0, 384.0, 5.0, 0.85, aa));
    col *= 1.0 - 0.28 * smoothstep(0.55, 1.35, length(p / float2(halfWidth, 0.5)));
    return pow(clamp(col, 0.0, 1.0), float3(2.2));
}

float3 shade(float2 p, float time, float2 pixel) {
    float pixelSize = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * pixelSize - p.x, 0.1);
    return ylScene(p, time, halfWidth, pixelSize);
}
