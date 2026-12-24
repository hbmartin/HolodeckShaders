// Banff Chateau — original Holodeck landscape illustration and animation.
// Analytic 2D shapes, value noise and hashed instances; no external assets.
// An autumn afternoon in the Canadian Rockies: a stone château hotel with
// steep slate roofs stands backlit under limestone peaks. The camera trucks
// slowly from side to side, so the sun slips behind the great tower's spire
// and bursts out again while the hotel's shadow swings across the forecourt,
// where two guests stand. Cloud drifts over the peaks, golden larches shimmer
// and flags stir under the entrance canopy.
// Colours are authored display-referred and converted to linear at the end.

constant float bfGround = -0.200;                  // the hotel's foot on screen
constant float bfEye = -0.160;                     // eye level, where the forecourt vanishes
constant float2 bfSun = float2(-0.090, 0.290);
constant float bfSunR = 0.019;
constant float bfHotelX = -0.060;                  // the great tower's axis with the camera at rest
constant float bfTruck = 0.023;                    // how far the hotel slides against the sky
constant float bfTreeFoot = -0.232;                // where the near trees stand
constant float bfGuestFoot = -0.305;               // where the guests stand

// The hotel's blocks, back to front, in screen units from the foot of the
// tower's axis: x centre, half-width, top of the wall, top of the roof.
constant int bfMassCount = 7;
constant float4 bfMasses[7] = {
    float4(-0.255, 0.170, 0.222, 0.305),           // west wing
    float4( 0.245, 0.165, 0.204, 0.282),           // east wing
    float4(-0.450, 0.052, 0.300, 0.455),           // west pavilion
    float4( 0.432, 0.048, 0.272, 0.415),           // east pavilion
    float4( 0.000, 0.074, 0.370, 0.570),           // great tower
    float4(-0.088, 0.016, 0.398, 0.492),           // its corner turrets
    float4( 0.088, 0.016, 0.398, 0.492)
};
// Half-length of each roof's ridge: long for a wing, nearly nothing for a spire.
constant float bfRidges[7] = {0.140, 0.136, 0.010, 0.009, 0.004, 0.0, 0.0};

// Near trees: x at rest, height, seed, and 1 for a golden larch.
constant float4 bfNearTrees[6] = {
    float4(-0.850, 0.300, 0.13, 1.0), float4(-0.715, 0.420, 0.57, 0.0), float4(-0.600, 0.215, 0.31, 1.0),
    float4( 0.655, 0.360, 0.77, 0.0), float4( 0.775, 0.530, 0.21, 0.0), float4( 0.880, 0.300, 0.45, 1.0)
};

// Coverage of a shape from its signed distance (negative inside).
static float bfFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

// Adds display-referred light without clipping.
static float3 bfScreen(float3 base, float3 glow) {
    return 1.0 - (1.0 - base) * (1.0 - clamp(glow, 0.0, 1.0));
}

static float bfCapsule(float2 p, float2 a, float2 b, float r) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0)) - r;
}

// Ridged profile in 0..1: sharp crests of uneven height over rounded passes.
static float bfCrags(float x, float seed) {
    float swell = noise2(float2(x * 0.5 + 1.7, seed + 2.2));
    float a = 1.0 - abs(2.0 * noise2(float2(x * 1.9, seed)) - 1.0);
    float b = 1.0 - abs(2.0 * noise2(float2(x * 5.3 + 3.1, seed + 4.3)) - 1.0);
    float c = 1.0 - abs(2.0 * noise2(float2(x * 13.7, seed + 8.9)) - 1.0);
    float d = noise2(float2(x * 37.0, seed + 12.1));
    return (0.30 + 0.70 * swell) * (0.52 * a + 0.26 * b * (0.4 + 0.6 * a) + 0.13 * c + 0.05 * d);
}

// One summit with its own slope to the west and to the east.
static float bfPeak(float x, float centre, float height, float west, float east) {
    float d = x - centre;
    return height * max(1.0 - (d < 0.0 ? -d / west : d / east), 0.0);
}

// Skyline of the main range: a tilted wedge to the west that breaks off in a
// cliff, a pyramid to the east, and a low pass between them for the sun.
static float bfPeaks(float x) {
    float h = bfPeak(x, -0.480, 0.385, 0.800, 0.190);
    h = max(h, bfPeak(x, -0.820, 0.300, 0.600, 0.180));
    h = max(h, bfPeak(x, -0.270, 0.170, 0.450, 0.130));
    h = max(h, bfPeak(x, 0.490, 0.320, 0.330, 0.400));
    h = max(h, bfPeak(x, 0.840, 0.260, 0.300, 0.300));
    h = max(h, bfPeak(x, 0.200, 0.110, 0.200, 0.260));
    float crag = bfCrags(x * 2.3 + 1.0, 17.0);
    return -0.030 + h * (0.80 + 0.45 * crag) + 0.030 * crag;
}

// Approximate signed distance to one block of the hotel: a wall under a
// steep roof whose sides curve in toward the ridge.
static float bfMassDist(float2 q, float4 m, float ridge) {
    float x = abs(q.x - m.x);
    float eave = m.y + 0.008, rise = m.w - m.z;
    float s = clamp((q.y - m.z) / rise, 0.0, 1.0);
    float w = ridge + (eave - ridge) * pow(1.0 - s, 1.3);
    float lean = rise / length(float2(rise, eave - ridge));
    float wall = max(x - m.y, max(q.y - m.z, -q.y));
    float roof = max((x - w) * lean, max(q.y - m.w, m.z - q.y));
    return min(wall, roof);
}

// Approximate signed distance to the hotel's whole outline.
static float bfHotelDist(float2 q) {
    float d = 1.0;
    for (int i = 0; i < bfMassCount; ++i) d = min(d, bfMassDist(q, bfMasses[i], bfRidges[i]));
    return d;
}

// Paints one block: coursed stone with rows of windows, a slate roof with
// dormers, and chimneys or a finial. rim is backlight for the roof's edges.
static float3 bfMass(float3 col, float2 q, float aa, float4 m, float ridge, float id,
                     float3 stone, float3 slate, float3 glass, float3 rim) {
    float x = q.x - m.x, ax = abs(x);
    if (ax > m.y + 0.02 || q.y > m.w + 0.045 || q.y < 0.0) return col;
    bool wing = ridge > 0.05, turret = m.y < 0.03;
    float eave = m.y + 0.008, rise = m.w - m.z;

    if (wing) {
        // Chimneys stand behind the ridge of the long roofs.
        float stack = max(abs(ax - 0.62 * ridge) - 0.0065, max(q.y - (m.w + 0.026), m.w - 0.02 - q.y));
        col = mix(col, stone * 0.70, bfFill(stack, aa));
    } else {
        // A finial on every pointed roof.
        float tall = turret ? 0.016 : 0.034;
        float spike = max(ax - 0.0013, max(q.y - (m.w + tall), m.w - 0.01 - q.y));
        float ball = length(float2(x, q.y - (m.w + 0.55 * tall))) - (turret ? 0.0020 : 0.0032);
        col = mix(col, slate * 0.55, bfFill(min(spike, ball), aa));
    }

    float cover = bfFill(max(ax - m.y, q.y - m.z), aa);
    if (cover > 0.0) {
        float3 wall = stone * (0.90 + 0.20 * noise2(float2(x * 70.0 + id * 9.0, q.y * 240.0)));
        wall *= 0.86 + 0.24 * smoothstep(0.0, 0.45, q.y);
        float across = x / m.y;
        wall *= turret ? 1.0 - 0.30 * across * across : 1.0 - 0.04 * across;
        wall *= 1.0 - 0.32 * exp(-max(m.z - q.y, 0.0) / 0.009);            // shade under the eaves

        float storey = 0.040;
        float v = q.y / storey, row = floor(v), fv = fract(v);
        float bays = max(floor(2.0 * m.y / 0.031 + 0.5), 1.0), cell = 2.0 * m.y / bays;
        float u = (x + m.y) / cell, bay = floor(u), fu = fract(u);
        wall *= 1.0 + 0.10 * (1.0 - smoothstep(0.0, 0.08, fv));             // string course at each floor
        float fits = step((row + 0.86) * storey, m.z);                      // no window cut off by the eaves
        float2 w = float2(abs(fu - 0.5) * cell, abs(fv - 0.52) * storey);
        float2 size = turret ? float2(0.0032, 0.0105) : float2(0.0060, 0.0115);
        float d = max(w.x - size.x, w.y - size.y);
        float h = hash21(float2(bay + id * 17.0, row + 3.0));
        float3 pane = glass * (h < 0.16 ? 0.30 : 0.52 + 0.58 * h);
        pane *= 1.0 - 0.40 * bfFill(min(w.x, abs(w.y - 0.002)) - 0.0006, aa);   // glazing bars
        wall = mix(wall, stone * 1.14, fits * bfFill(d - 0.0022, aa));
        wall = mix(wall, pane, fits * bfFill(d, aa));
        col = mix(col, wall, cover);
    }

    float s = clamp((q.y - m.z) / rise, 0.0, 1.0);
    float w = ridge + (eave - ridge) * pow(1.0 - s, 1.3);
    float lean = rise / length(float2(rise, eave - ridge));
    float edge = (ax - w) * lean;
    float rc = bfFill(max(edge, max(q.y - m.w, m.z - q.y)), aa);
    if (rc > 0.0) {
        float3 roof = slate * (0.86 + 0.28 * noise2(float2(x * 100.0 + id * 5.0, q.y * 320.0)));
        roof *= 0.84 + 0.30 * s;
        roof *= 1.0 - 0.28 * exp(-(q.y - m.z) / 0.0035);                    // gutter
        if (turret) roof *= 1.0 - 0.25 * smoothstep(-1.0, 1.0, x / max(w, 1e-4));
        if (!turret) {
            // Gabled dormers along the foot of the roof.
            float pitch = 0.054;
            float k = floor(x / pitch + 0.5), fx = x - k * pitch;
            if (abs(k * pitch) < ridge + 0.02) {
                float base = m.z + 0.006, top = base + 0.024;
                float body = max(abs(fx) - 0.0085, max(q.y - top, base - q.y));
                float gable = max((abs(fx) * 1.25 + q.y - (top + 0.014)) * 0.62, top - q.y);
                float3 dormer = mix(stone * 0.96, slate * 0.74, bfFill(gable, aa));
                float2 win = abs(float2(fx, q.y - (base + 0.013))) - float2(0.0048, 0.0078);
                dormer = mix(dormer, glass * (0.55 + 0.50 * hash21(float2(k + id * 7.0, 9.0))), bfFill(max(win.x, win.y), aa));
                roof = mix(roof, dormer, bfFill(min(body, gable), aa));
            }
        }
        roof = bfScreen(roof, rim * (exp(edge / 0.0030) + exp((q.y - m.w) / 0.0030)));
        col = mix(col, roof, rc);
    }
    return col;
}

// The entrance canopy at the foot of the tower: a timber gable on fieldstone
// piers, three flags hanging in it and the lobby's lamps glowing behind.
static float3 bfCanopy(float3 col, float2 q, float aa, float t, float3 stone, float3 rim) {
    if (abs(q.x) > 0.175 || q.y > 0.235 || q.y < -0.016) return col;
    float ax = abs(q.x);

    float open = bfFill(max(ax - 0.150, max(q.y - 0.094, -0.004 - q.y)), aa);
    float3 dark = float3(0.070, 0.066, 0.072) + float3(0.050, 0.050, 0.056) * smoothstep(0.09, 0.0, q.y);
    float door = max(abs(fract(q.x / 0.030) - 0.5) * 0.030 - 0.0105, abs(q.y - 0.032) - 0.025);
    float3 lamp = float3(0.900, 0.620, 0.280) * (0.50 + 0.50 * noise2(float2(q.x * 70.0, 3.0)));
    dark = mix(dark, lamp, 0.80 * bfFill(door, aa) * step(ax, 0.090));
    col = mix(col, dark, open);

    // Fieldstone piers with a brass plate on each.
    float pier = max(abs(ax - 0.128) - 0.019, max(q.y - 0.094, -0.012 - q.y));
    float2 g = float2(q.x * 130.0, q.y * 210.0);
    g.x += 0.5 * fmod(floor(g.y), 2.0);
    float2 gf = abs(fract(g) - 0.5);
    float3 rock = stone * (0.62 + 0.50 * hash21(floor(g) + 5.0)) * (0.80 + 0.20 * smoothstep(0.50, 0.36, max(gf.x, gf.y)));
    rock = mix(rock, float3(0.720, 0.560, 0.220), bfFill(max(abs(ax - 0.128) - 0.0085, abs(q.y - 0.056) - 0.0095), aa));
    col = mix(col, rock, bfFill(pier, aa));

    // The gable: glazing behind timber posts, a metal roof and a heavy beam.
    float slope = 0.84;
    float edge = (ax * slope + q.y - 0.218) / 1.306;
    float tri = max(edge, 0.090 - q.y);
    float3 glazing = mix(float3(0.215, 0.265, 0.310), float3(0.440, 0.520, 0.585), smoothstep(0.09, 0.22, q.y));
    glazing *= 0.82 + 0.36 * noise2(float2(q.x * 46.0 + 0.6 * q.y * 46.0, q.y * 5.0));
    float post = abs(fract(q.x / 0.050 + 0.5) - 0.5) * 0.050 - 0.0022;
    glazing = mix(glazing, float3(0.300, 0.215, 0.150), bfFill(post, aa));

    // Flags hang from the rafters and stir in the draught.
    for (int i = 0; i < 3; ++i) {
        float n = float(i) - 1.0;
        float top = 0.172 - 0.034 * abs(n);
        float drop = top - q.y;
        float wave = sin(drop * 150.0 - t * 2.1 + n * 2.0);
        float fx = q.x - n * 0.060 + 0.0026 * wave * smoothstep(0.0, 0.042, drop);
        float cloth = max(abs(fx) - 0.0125, abs(drop - 0.021) - 0.021);
        float3 dye = float3(0.900, 0.900, 0.880);
        if (i == 0) dye = abs(fx) > 0.0062 ? float3(0.800, 0.120, 0.110) : dye;
        if (i == 1) dye = mix(dye, float3(0.130, 0.330, 0.300), bfFill(length(float2(fx, drop - 0.019)) - 0.0058, aa));
        if (i == 2) dye = drop < 0.019 ? float3(0.130, 0.200, 0.520) : float3(0.880, 0.690, 0.180);
        glazing = mix(glazing, dye * (0.74 + 0.16 * wave), bfFill(cloth, aa));
    }

    float3 gableCol = mix(glazing, float3(0.560, 0.610, 0.615) * (0.90 + 0.20 * noise2(float2(q.x * 90.0, q.y * 30.0))),
                          smoothstep(-0.0135, -0.0115, edge));
    gableCol = mix(gableCol, float3(0.330, 0.225, 0.150), step(q.y, 0.103));
    gableCol = bfScreen(gableCol, rim * exp(edge / 0.0035));
    return mix(col, gableCol, bfFill(tri, aa));
}

// One conifer of unit height standing on the origin: coverage in x, light on
// the upper side of its boughs in y, and nearness to its outline in z.
static float3 bfConifer(float2 q, float aa, float seed) {
    if (q.y < 0.0 || q.y > 1.0 || abs(q.x) > 0.34) return float3(0.0);
    float tiers = 8.0 + floor(5.0 * fract(seed * 7.3));
    // Boughs droop toward their tips, each side on its own rhythm.
    float v = (q.y + 0.55 * abs(q.x)) * tiers + seed * 3.0 + (q.x < 0.0 ? 0.37 : 0.0) + 0.5 * noise2(float2(q.y * 5.0, seed * 23.0)), f = fract(v);
    float taper = pow(1.0 - q.y, 0.8);
    float skirt = (1.0 - f) * smoothstep(0.0, 0.12, f);
    float w = taper * (0.105 + 0.100 * skirt) * (0.80 + 0.40 * noise2(float2(floor(v) * 3.1 + seed * 17.0, q.x < 0.0 ? 2.0 : 7.0)));
    w += 0.030 * taper * (noise2(q * float2(40.0, 110.0) + seed * 31.0) - 0.5);
    w = q.y < 0.05 ? 0.018 : w;
    return float3(bfFill(abs(q.x) - w, aa), f, clamp(abs(q.x) / max(w, 1e-4), 0.0, 1.0));
}

// Paints a spruce or, where gold is 1, a larch in its autumn needles.
// toSun is +1 where the sun stands to the tree's right.
static float3 bfTree(float3 col, float2 l, float aa, float t, float seed, float gold, float3 rim, float toSun) {
    l.x -= 0.018 * l.y * l.y * sin(t * 0.7 + seed * 40.0);
    float3 tree = bfConifer(l, aa, seed);
    if (tree.x <= 0.0) return col;
    float side = smoothstep(-1.0, 1.0, toSun * sign(l.x) * tree.z);
    float3 spruce = mix(float3(0.040, 0.085, 0.070), float3(0.115, 0.215, 0.140), 0.65 * tree.y + 0.35 * side);
    spruce *= 0.70 + 0.60 * noise2(l * float2(55.0, 75.0) + seed * 13.0);
    float shimmer = noise2(l * float2(26.0, 34.0) + float2(0.35 * t, seed * 9.0));
    float3 larch = mix(float3(0.560, 0.330, 0.060), float3(0.960, 0.700, 0.190), 0.28 * tree.y + 0.34 * side + 0.38 * shimmer);
    float3 body = mix(spruce, larch, gold);
    body = bfScreen(body, rim * (0.25 + 0.75 * gold) * smoothstep(0.45, 1.0, tree.z) * (0.4 + 0.6 * side));
    return mix(col, body, tree.x);
}

// A row of trees, one to a cell, standing on y = 0.
static float3 bfTreeRow(float3 col, float2 q, float aa, float t, float pitch, float2 heights, float seed, float3 rim, float sunX) {
    if (q.y < 0.0 || q.y > heights.y) return col;
    float cell = floor(q.x / pitch);
    for (int i = -1; i <= 1; ++i) {
        float id = cell + float(i);
        float h = hash21(float2(id, seed));
        float height = mix(heights.x, heights.y, fract(h * 5.7));
        float x = (id + 0.5 + 0.6 * (fract(h * 9.3) - 0.5)) * pitch;
        col = bfTree(col, float2(q.x - x, q.y) / height, aa / height, t, h, step(fract(h * 3.1), 0.24), rim, sign(sunX - x));
    }
    return col;
}

// A standing guest one unit tall with their feet at the origin: distances to
// legs, clothes above the waist, skin and hair.
static float4 bfGuest(float2 q, float longHair) {
    float legs = min(bfCapsule(q, float2(-0.052, 0.500), float2(-0.066, 0.075), 0.050),
                     bfCapsule(q, float2(0.052, 0.500), float2(0.066, 0.075), 0.050));
    float top = min(bfCapsule(q, float2(0.0, 0.565), float2(0.0, 0.745), 0.112),
                    bfCapsule(q, float2(-0.095, 0.805), float2(0.095, 0.805), 0.048));
    top = min(top, min(bfCapsule(q, float2(-0.150, 0.790), float2(-0.168, 0.490), 0.040),
                       bfCapsule(q, float2(0.150, 0.790), float2(0.168, 0.490), 0.040)));
    float skin = min(length(q - float2(0.0, 0.922)) - 0.066, bfCapsule(q, float2(0.0, 0.840), float2(0.0, 0.875), 0.030));
    skin = min(skin, length(float2(abs(q.x) - 0.170, q.y - 0.455)) - 0.034);
    float hair = max(length(q - float2(0.0, 0.934)) - 0.075, 0.948 - q.y - 0.5 * abs(q.x));
    float fall = bfCapsule(float2(abs(q.x), q.y), float2(0.060, 0.935), float2(0.088, 0.770), 0.036);
    hair = mix(hair, min(hair, fall), longHair);
    return float4(legs, top, skin, hair);
}

static float3 bfGuestPaint(float3 col, float2 q, float aa, float3 legs, float3 top, float3 hair, float longHair,
                           float3 rim, float2 toSun) {
    if (abs(q.x) > 0.32 || q.y < -0.02 || q.y > 1.05) return col;
    float4 d = bfGuest(q, longHair);
    float4 e = bfGuest(q + 0.03 * toSun, longHair);
    float all = min(min(d.x, d.y), min(d.z, d.w));
    float facing = clamp((min(min(e.x, e.y), min(e.z, e.w)) - all) / 0.03, 0.0, 1.0);
    float2 shoe = (float2(abs(q.x) - 0.076, q.y - 0.028)) / float2(0.064, 0.030);
    col = mix(col, legs, bfFill(d.x, aa));
    col = mix(col, float3(0.900, 0.900, 0.910), bfFill((length(shoe) - 1.0) * 0.030, aa));
    col = mix(col, top * (0.86 + 0.28 * smoothstep(0.5, 0.85, q.y)), bfFill(d.y, aa));
    col = mix(col, float3(0.730, 0.560, 0.460), bfFill(d.z, aa));
    col = mix(col, hair, bfFill(d.w, aa));
    all = min(all, (length(shoe) - 1.0) * 0.030);
    return bfScreen(col, rim * exp(min(all, 0.0) / 0.020) * facing * bfFill(all, aa));
}

// The forecourt in front of the hotel. A point is in shadow when the line
// from it to the sun meets the hotel; on screen that line runs straight
// toward the sun's disc and reaches the hotel's face a known share of the way.
static float3 bfForecourt(float2 p, float2 origin, float shift, float px, float3 sunCol) {
    float g = max(bfEye - p.y, 0.030);
    float r = clamp((bfEye - bfGround) / g, 0.0, 1.0);
    float2 hit = mix(bfSun, p, r) - origin;
    float lit = smoothstep(-1.0, 1.0, bfHotelDist(hit) / (0.0025 + 0.8 * bfSunR * (1.0 - r)));

    // Ground coordinates: across, and away from the viewer.
    float z = 1.0 / g;
    float2 w = float2(p.x * z - shift / (bfEye - bfGround), z);
    float blur = z * z * px;
    float3 tar = mix(float3(0.285, 0.310, 0.370), float3(0.650, 0.615, 0.560), lit);
    tar *= 0.90 + 0.20 * noise2(float2(w.x * 1.6 + 3.0, w.y * 0.8));
    tar *= 1.0 + (0.16 * (noise2(float2(w.x * 9.0, w.y * 3.4)) - 0.5)) * smoothstep(0.30, 0.08, blur);
    float fine = smoothstep(0.034, 0.010, blur);
    tar *= 1.0 + fine * 0.34 * (noise2(float2(w.x * 92.0, w.y * 30.0)) - 0.5);
    tar += fine * 0.08 * smoothstep(0.72, 0.86, noise2(float2(w.x * 170.0 + 9.0, w.y * 56.0)));
    float crack = abs(noise2(float2(w.x * 1.3 + 7.0, w.y * 0.9 + 2.0)) - 0.5);
    tar *= 1.0 - 0.26 * smoothstep(0.007, 0.002, crack) * smoothstep(0.20, 0.03, blur)
         * smoothstep(0.55, 0.70, noise2(float2(w.x * 0.5 + 11.0, w.y * 0.35 + 5.0)));
    tar = bfScreen(tar, sunCol * 0.14 * lit * exp(-(p.x - bfSun.x) * (p.x - bfSun.x) / 0.20));

    // A kerb, a pale pavement and a clipped hedge against the wall.
    float3 paving = mix(float3(0.420, 0.440, 0.500), float3(0.800, 0.770, 0.700), lit);
    paving *= 0.92 + 0.16 * noise2(float2(w.x * 2.4, 4.0));
    tar *= 1.0 - 0.35 * bfFill(abs(p.y + 0.2215) - 0.0012, px);
    tar = mix(tar, paving, bfFill(-0.2200 - p.y, px));
    float hedge = -0.2085 + 0.0030 * noise2(float2(w.x * 3.0, 8.0));
    float3 leaf = float3(0.085, 0.150, 0.085) * (0.75 + 0.50 * noise2(float2(w.x * 9.0, p.y * 900.0)));
    return mix(tar, leaf, bfFill(hedge - p.y, px));
}

// Rays thrown by the lens around the sun, as a 0..1 mask.
static float bfBurst(float2 s, float t) {
    float r = length(s);
    float2 dir = s / max(r, 1e-4);
    float a = noise2(dir * 6.5 + float2(13.0, 7.0) + 0.010 * t);
    float b = noise2(dir * 17.0 + float2(41.0, 3.0) - 0.014 * t);
    float bold = smoothstep(0.50, 0.95, a);
    return bold * bold * exp(-r / (0.060 + 0.200 * a)) + 0.50 * smoothstep(0.55, 0.95, b) * exp(-r / 0.055);
}

// Everything behind the hotel: sky, cloud, the ranges, mist and forested slopes.
static float3 bfBackdrop(float2 p, float t, float shift, float px, float3 sunCol) {
    float2 s = p - bfSun;
    float sunDist = length(s);

    // Sky, whitening toward the sun.
    float3 col = mix(float3(0.640, 0.790, 0.940), float3(0.190, 0.410, 0.800), smoothstep(-0.15, 0.55, p.y));
    col = bfScreen(col, sunCol * (0.78 * exp(-sunDist / 0.10) + 0.34 * exp(-sunDist / 0.35)));

    // Cloud, lit on the side that faces the sun.
    float2 cp = float2(p.x + 0.0050 * t, p.y * 1.9) * 2.4 + float2(3.0, 1.0);
    float billow = fbm(cp);
    float detail = fbm(cp * 2.9 + float2(0.012 * t, 7.0));
    float bank = billow + 0.30 * (detail - 0.5) + 0.10 * smoothstep(0.35, -0.05, p.y);
    float cloud = smoothstep(0.50, 0.68, bank) * (1.0 - 0.55 * exp(-sunDist * sunDist / 0.03));
    float lee = fbm(cp - 0.30 * s / max(sunDist, 1e-4));
    float3 cloudCol = mix(float3(0.590, 0.650, 0.780), float3(1.000, 0.990, 0.970), clamp(0.55 + 2.2 * (billow - lee), 0.0, 1.0));
    cloudCol = bfScreen(cloudCol, sunCol * 0.80 * exp(-sunDist / 0.22));
    col = mix(col, cloudCol, 0.92 * cloud);
    col = bfScreen(col, float3(bfFill(sunDist - bfSunR, 1.5 * px + 0.003)));

    // A pale range far off.
    float mx = p.x - 0.06 * shift;
    float yFar = 0.020 + 0.115 * bfCrags(mx * 1.3 + 9.0, 5.0);
    if (p.y < yFar + px) {
        float3 range = mix(float3(0.600, 0.700, 0.860), float3(0.830, 0.880, 0.950), smoothstep(0.04, 0.0, yFar - p.y));
        range = bfScreen(range, sunCol * 0.50 * exp(-sunDist / 0.20));
        col = mix(col, range, bfFill(p.y - yFar, px));
    }

    // The main range: banded limestone, snow on its ledges, forest below.
    mx = p.x - 0.12 * shift;
    float yMain = bfPeaks(mx);
    if (p.y < yMain + px) {
        float below = yMain - p.y;
        // Buttresses run down from the crest, leaning away from the pass; each
        // has a face toward the sun and a face in shade.
        float lean = mx < bfSun.x ? 1.0 : -1.0;
        float rib = noise2(float2(mx * 17.0 + lean * below * 11.0, below * 4.0 + 3.0))
                  + 0.45 * noise2(float2(mx * 41.0 + lean * below * 26.0, below * 9.0 + 8.0));
        float facing = smoothstep(0.52, 0.86, rib);
        // Limestone beds tilt up toward the west summit and lie flatter in the east.
        float bed = p.y - mix(0.30, -0.14, smoothstep(-0.10, 0.10, mx)) * mx + 0.010 * noise2(float2(mx * 9.0, p.y * 9.0));
        float bands = 0.6 * noise2(float2(bed * 95.0, mx * 2.0 + 2.0)) + 0.4 * noise2(float2(bed * 260.0, mx * 5.0 + 6.0));
        float ledge = smoothstep(0.44, 0.54, noise2(float2(bed * 46.0, mx * 1.5 + 7.0)) + 0.10 * (noise2(float2(mx * 60.0, p.y * 60.0)) - 0.5));
        float3 rock = mix(float3(0.300, 0.335, 0.440), float3(0.700, 0.670, 0.640), facing);
        rock *= 0.78 + 0.40 * bands;
        float snowLine = 0.150 + 0.06 * (noise2(float2(mx * 7.0, 13.0)) - 0.5);
        float snow = smoothstep(snowLine - 0.06, snowLine + 0.08, p.y) * (0.25 + 0.75 * ledge)
                   + 0.6 * smoothstep(0.022, 0.0, below) * smoothstep(0.10, 0.18, p.y);
        float3 snowCol = mix(float3(0.600, 0.690, 0.880), float3(0.970, 0.975, 0.990), 0.25 + 0.75 * facing);
        float3 range = mix(rock, snowCol, clamp(snow, 0.0, 1.0));
        float treeLine = 0.040 + 0.035 * noise2(float2(mx * 6.0 + 1.0, 21.0));
        float wood = 1.0 - smoothstep(treeLine - 0.012, treeLine + 0.020, p.y + 0.014 * noise2(float2(mx * 70.0, p.y * 40.0)));
        range = mix(range, float3(0.120, 0.205, 0.195) * (0.80 + 0.40 * noise2(float2(mx * 160.0, p.y * 90.0))), wood);
        range = mix(range, float3(0.600, 0.720, 0.880), 0.16 + 0.14 * smoothstep(0.15, 0.0, p.y));
        range = bfScreen(range, sunCol * 0.40 * exp(-sunDist / 0.20));
        col = mix(col, range, bfFill(p.y - yMain, px));
    }

    // Mist drifting along the foot of the peaks.
    float mist = noise2(float2(p.x * 2.6 + 0.012 * t, p.y * 16.0 + 4.0));
    col = mix(col, float3(0.860, 0.900, 0.960), 0.50 * smoothstep(0.10, -0.06, p.y) * smoothstep(0.35, 0.80, mist));

    // Forested slopes behind the hotel, with larches turning gold.
    float fx = p.x - 0.45 * shift;
    float yWood = -0.135 + 0.070 * noise2(float2(fx * 1.6 + 4.0, 9.0)) + 0.090 * smoothstep(0.30, 0.95, abs(fx + 0.05))
                + 0.012 * noise2(float2(fx * 23.0, 2.0));
    yWood += 0.014 * abs(2.0 * fract(fx * 70.0 + 2.0 * noise2(float2(fx * 9.0, 4.0))) - 1.0);
    if (p.y < yWood + px) {
        float3 wood = float3(0.085, 0.160, 0.140) * (0.75 + 0.50 * noise2(float2(fx * 120.0, p.y * 70.0)));
        // Larches stand among the spruce as small gold cones, in groves.
        float2 lc = float2(fx * 58.0, p.y * 36.0);
        lc.x += 0.5 * fmod(floor(lc.y), 2.0);
        float2 lf = fract(lc) - 0.5;
        float larch = step(0.66, hash21(floor(lc) + 9.0)) * bfFill(abs(lf.x) - 0.34 * (0.5 - lf.y), 0.08)
                    * smoothstep(0.40, 0.58, noise2(float2(fx * 5.0, p.y * 8.0 + 2.0)));
        wood = mix(wood, float3(0.800, 0.560, 0.130) * (0.80 + 0.30 * noise2(float2(fx * 150.0, p.y * 150.0))), 0.80 * larch);
        wood = mix(wood, float3(0.560, 0.680, 0.840), 0.22);
        wood = bfScreen(wood, sunCol * 0.30 * exp(-sunDist / 0.18));
        col = mix(col, wood, bfFill(p.y - yWood, px));
    }
    return col;
}

float3 shade(float2 p, float time, float2 pixel) {
    float px = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * px - p.x, 0.1);
    float t = max(time, 0.0);

    // The camera's slow truck from side to side. Everything slides against the
    // sky in proportion to its nearness; the hotel moves by shift.
    float sway = 0.80 * sin(t * 0.085 + 0.9) + 0.20 * sin(t * 0.033 + 2.0);
    float shift = bfTruck * sway;
    float2 origin = float2(bfHotelX + shift, bfGround);
    float near = 1.0 / (bfEye - bfGround);

    float2 s = p - bfSun;
    float sunDist = length(s);
    float3 sunCol = float3(1.000, 0.960, 0.860);
    // Share of the sun's disc that clears the roofs.
    float vis = smoothstep(-bfSunR, bfSunR, bfHotelDist(bfSun - origin));

    // The forecourt hides everything behind it below the hotel's foot.
    float3 col = p.y > bfGround - 2.0 * px ? bfBackdrop(p, t, shift, px, sunCol) : float3(0.0);

    // Trees at the hotel's shoulders, then the forecourt and the hotel itself.
    float2 q = p - origin;
    float3 rim = sunCol * (0.25 + 0.75 * vis) * exp(-sunDist / 0.16);
    col = bfTreeRow(col, q, px, t, 0.075, float2(0.120, 0.220), 3.0, rim, bfSun.x - origin.x);
    if (p.y < bfGround + px) col = mix(col, bfForecourt(p, origin, shift, px, sunCol), bfFill(p.y - bfGround, px));

    if (q.y > 0.0 && q.y < 0.62 && abs(q.x) < 0.53) {
        float3 stone = float3(0.640, 0.560, 0.450), slate = float3(0.320, 0.375, 0.380), glass = float3(0.640, 0.740, 0.860);
        for (int i = 0; i < bfMassCount; ++i) {
            float back = i < 2 ? 0.92 : 1.0;
            col = bfMass(col, q, px, bfMasses[i], bfRidges[i], float(i), stone * back, slate, glass, rim);
        }
    }
    col = bfCanopy(col, q, px, t, float3(0.560, 0.520, 0.470), rim);

    // Near trees, sliding faster than the hotel.
    float slide = shift * near * (bfEye - bfTreeFoot);
    for (int i = 0; i < 6; ++i) {
        float4 tree = bfNearTrees[i];
        float x = tree.x + slide;
        col = bfTree(col, float2(p.x - x, p.y - bfTreeFoot) / tree.y, px / tree.y, t, tree.z, tree.w, rim * 1.4, sign(bfSun.x - x));
    }

    // Two guests in the forecourt, standing in the hotel's shade.
    slide = shift * near * (bfEye - bfGuestFoot);
    float2 feet = float2(0.200 + slide, bfGuestFoot);
    float2 d = p - feet - float2(0.020, 0.0);
    col *= 1.0 - 0.30 * exp(-(d.x * d.x / 0.0030 + d.y * d.y / 0.000040));
    float2 toSun = normalize(bfSun - feet - float2(0.0, 0.10));
    float3 backlight = sunCol * 0.55;
    col = bfGuestPaint(col, (p - feet) / 0.150, px / 0.150, float3(0.070, 0.072, 0.085), float3(0.060, 0.062, 0.070),
                       float3(0.560, 0.560, 0.570), 0.0, backlight, toSun);
    col = bfGuestPaint(col, (p - feet - float2(0.041, 0.0)) / 0.138, px / 0.138, float3(0.130, 0.170, 0.270), float3(0.070, 0.068, 0.080),
                       float3(0.700, 0.570, 0.360), 1.0, backlight, toSun);

    // Glare, rays and a ghost of the sun thrown by the lens.
    float strength = 0.22 + 0.78 * vis;
    col = bfScreen(col, sunCol * strength * (0.50 * exp(-sunDist * sunDist / 0.0030) + 0.20 * exp(-sunDist / 0.10)));
    col = bfScreen(col, sunCol * sqrt(vis) * 0.90 * bfBurst(s, t));
    float ghost = length(p + 0.50 * bfSun);
    float ring = (ghost - 0.050) / 0.0045;
    col = bfScreen(col, float3(0.450, 0.800, 0.650) * vis * (0.060 * exp(-ring * ring) + 0.025 * smoothstep(0.050, 0.030, ghost)));
    col = bfScreen(col, float3(0.900, 0.650, 0.400) * vis * 0.045 * smoothstep(0.024, 0.018, length(p - 0.42 * bfSun)));

    col *= 1.0 - 0.22 * smoothstep(0.55, 1.40, length(p / float2(halfWidth, 0.5)));
    // Break up banding in the sky's gradients, then convert to linear.
    col += (hash21(pixel) - 0.5) / 255.0;
    return pow(max(col, 0.0), float3(2.2));
}
