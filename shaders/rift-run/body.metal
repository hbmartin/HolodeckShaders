// Rift Run — original Holodeck vector targeting scope.
// The hexagonal conduit, spinning beacon, chevron lock sequence, pulse, burst and instruments are original work.
// The 5x7 dot-matrix alphabet and slanted seven-segment numerals are original work.
// Graticule coverage adapted from the repository's original grid-lines recipe.
// Single pass: the flight path, tracking and lock cycle are automatic and repeat every 30 s.
// No textures, audio, input or temporal buffers.

// A to Z, two words per letter: rows 0-3 then rows 4-6, five bits per row, bit 0 at the left.
constant uint rrGlyphs[52] = {
    1033774u, 17969u, 509487u, 15921u, 33854u, 30753u, 575023u, 15921u, 492607u, 31777u,
    492607u, 1057u, 951358u, 14897u, 1033777u, 17969u, 135327u, 31876u, 541212u, 14896u,
    103729u, 17701u, 33825u, 31777u, 710513u, 17969u, 708209u, 18233u, 575022u, 14897u,
    509487u, 1057u, 575022u, 22837u, 509487u, 17701u, 459838u, 15888u, 135327u, 4228u,
    575025u, 14897u, 575025u, 4433u, 706097u, 18293u, 141873u, 17962u, 141873u, 4228u,
    139807u, 31778u
};
constant int rrWords[11][8] = {
    {82, 73, 70, 84, 32, 82, 85, 78},
    {82, 65, 78, 71, 69, 32, 32, 32},
    {68, 82, 73, 70, 84, 32, 32, 32},
    {67, 76, 79, 83, 85, 82, 69, 32},
    {83, 69, 69, 75, 32, 32, 32, 32},
    {84, 82, 65, 67, 75, 32, 32, 32},
    {76, 79, 67, 75, 32, 32, 32, 32},
    {82, 69, 76, 69, 65, 83, 69, 32},
    {71, 65, 84, 69, 32, 32, 32, 32},
    {66, 69, 65, 82, 73, 78, 71, 32},
    {82, 85, 78, 32, 32, 32, 32, 32}
};
// Conduit corners (flat floor and ceiling) and the twelve edges of the beacon bipyramid.
constant float2 rrCorner[6] = {
    float2(1.0, 0.0), float2(0.5, 0.8660254), float2(-0.5, 0.8660254),
    float2(-1.0, 0.0), float2(-0.5, -0.8660254), float2(0.5, -0.8660254)
};
constant int rrEdgeA[12] = {0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3};
constant int rrEdgeB[12] = {2, 3, 4, 5, 2, 3, 4, 5, 4, 5, 4, 5};
// Path frequencies are whole multiples of 2*pi/5760 so the flight repeats exactly every 720 s.
constant float4 rrK = float4(0.0599957, 0.0370882, 0.0469057, 0.0229074);

// Box-filtered grid: lines of width thickness every spacing units in coord. footprint is the size of one pixel
// in coord units (per axis, e.g. fwidth(coord) or an analytic estimate). Returns a 0..1 coverage mask.
float hdGridLine(float2 coord, float spacing, float thickness, float2 footprint) {
    float2 x = coord / spacing;
    float w = thickness / spacing;
    float2 fp = max(footprint / spacing, 1e-4);
    float2 a = x - 0.5 * fp + 0.5 * w;
    float2 b = x + 0.5 * fp + 0.5 * w;
    float2 coverage = (floor(b) - floor(a)) * w + min(fract(b), w) - min(fract(a), w);
    coverage = saturate(coverage / fp);
    return 1.0 - (1.0 - coverage.x) * (1.0 - coverage.y);
}

// Beam light for a stroke at distance d (screen-height units): sharp core plus phosphor halo.
float rrInk(float d, float aa) {
    return 0.8 * (1.0 - smoothstep(0.0006, 0.0006 + aa, abs(d))) + 0.2 * exp(-abs(d) * 340.0);
}
// Segment query: x is the squared distance, y the 0..1 position of the closest point.
float2 rrSeg(float2 p, float2 a, float2 b) {
    float2 e = b - a, w = p - a;
    float h = saturate(dot(w, e) / max(dot(e, e), 1e-8));
    float2 d = w - e * h;
    return float2(dot(d, d), h);
}
float rrLine(float2 p, float2 a, float2 b) { return sqrt(rrSeg(p, a, b).x); }
// Unsigned distance to a flat-topped regular hexagon outline of circumradius r.
// Each edge normal serves two opposite sides.
float rrHex(float2 p, float r) {
    float apothem = r * 0.8660254, halfSide = r * 0.5;
    float2 a = float2(abs(p.y) - apothem, max(abs(p.x) - halfSide, 0.0));
    float2 b = float2(abs(dot(p, float2(0.8660254, 0.5))) - apothem,
                      max(abs(dot(p, float2(-0.5, 0.8660254))) - halfSide, 0.0));
    float2 c = float2(abs(dot(p, float2(-0.8660254, 0.5))) - apothem,
                      max(abs(dot(p, float2(-0.5, -0.8660254))) - halfSide, 0.0));
    return sqrt(min(dot(a, a), min(dot(b, b), dot(c, c))));
}
// Signed distance to a box with chamfered corners.
float rrPanel(float2 p, float2 halfSize, float chamfer) {
    float2 a = abs(p) - halfSize;
    float box = length(max(a, 0.0)) + min(max(a.x, a.y), 0.0);
    return max(box, (a.x + a.y + chamfer) * 0.70710678);
}
// Conduit centreline offset and slope at absolute depth z (world units).
float2 rrPath(float z) {
    return float2(2.0 * sin(z * rrK.x) + 1.4 * sin(z * rrK.y + 1.3),
                  1.1 * sin(z * rrK.z + 0.6) + 0.7 * sin(z * rrK.w + 2.1));
}
float2 rrSlope(float z) {
    return float2(2.0 * rrK.x * cos(z * rrK.x) + 1.4 * rrK.y * cos(z * rrK.y + 1.3),
                  1.1 * rrK.z * cos(z * rrK.z + 0.6) + 0.7 * rrK.w * cos(z * rrK.w + 2.1));
}
// Screen position of the centreline z units ahead of a camera that looks along the local tangent.
float2 rrAhead(float camZ, float2 c0, float2 s0, float z) {
    return 0.9 * (rrPath(camZ + z) - c0 - s0 * z) / z;
}
// Dot-matrix word: cells are s wide, glyphs 5x7 on a 6-cell pitch, origin at the top-left corner.
float rrLabel(float2 p, int word, float s, float aa) {
    float2 uv = float2(p.x, -p.y) / s;
    if (uv.x < 0.0 || uv.x >= 48.0 || uv.y < 0.0 || uv.y >= 7.0) return 0.0;
    int col = int(floor(uv.x / 6.0));
    int gx = int(floor(uv.x)) - col * 6;
    int gy = int(floor(uv.y));
    int ch = rrWords[word][col];
    if (gx > 4 || ch < 65 || ch > 90) return 0.0;
    uint bits = gy < 4 ? rrGlyphs[(ch - 65) * 2] >> uint(gy * 5 + gx)
                       : rrGlyphs[(ch - 65) * 2 + 1] >> uint((gy - 4) * 5 + gx);
    float2 f = fract(uv);
    float2 edge = min(f, 1.0 - f);
    return float(bits & 1u) * smoothstep(0.0, clamp(aa / s, 0.08, 0.3), min(edge.x, edge.y));
}
// Slanted seven-segment numeral of half-height 0.8*s; digit 10 draws a dash.
float rrDigit(float2 p, int digit, float s, float aa) {
    if (abs(p.x) > 0.62 * s + 0.012 || abs(p.y) > 0.8 * s + 0.012) return 0.0;
    const uint masks[11] = {63u, 6u, 91u, 79u, 102u, 109u, 125u, 7u, 127u, 111u, 64u};
    const float2 a[7] = {float2(-0.4, 0.8), float2(0.4, 0.8), float2(0.4, 0.0), float2(-0.4, -0.8),
                         float2(-0.4, -0.8), float2(-0.4, 0.0), float2(-0.4, 0.0)};
    const float2 b[7] = {float2(0.4, 0.8), float2(0.4, 0.0), float2(0.4, -0.8), float2(0.4, -0.8),
                         float2(-0.4, 0.0), float2(-0.4, 0.8), float2(0.4, 0.0)};
    float2 g = float2(p.x - 0.16 * p.y, p.y) / s;
    uint mask = masks[clamp(digit, 0, 10)];
    float d2 = 1e9;
    for (int i = 0; i < 7; ++i) {
        if ((mask & (1u << uint(i))) != 0u)
            d2 = min(d2, rrSeg(g, mix(a[i], b[i], 0.14), mix(a[i], b[i], 0.86)).x);
    }
    return rrInk(sqrt(d2) * s, aa);
}
// Right-aligned decimal readout; pitch is the spacing between numerals.
float rrNumber(float2 p, int value, int digits, float pitch, float s, float aa) {
    float light = 0.0;
    int rest = max(value, 0);
    for (int i = digits - 1; i >= 0; --i) {
        light += rrDigit(p - float2(float(i) * pitch, 0.0), value < 0 ? 10 : rest % 10, s, aa);
        rest /= 10;
    }
    return light;
}

float3 shade(float2 p, float time, float2 pixel) {
    float px = max(fwidth(p.y), 0.00001);
    float aspect = max(2.0 * (pixel.x * px - p.x), 0.5);
    float fit = min(1.0, aspect / 1.7777778);
    float2 q = p / fit;
    float aa = px / fit;
    float t = fmod(time, 720.0);
    float tau = fmod(t, 30.0);

    float3 indigo = float3(0.34, 0.47, 1.0);
    float3 ice = float3(0.70, 0.92, 1.0);
    float3 rose = float3(1.0, 0.24, 0.50);
    float3 color = float3(0.003, 0.004, 0.011);

    // One run: seek 0-16 s, track 16-25.5 s, lock 25.5-27 s, release at 27 s, strike at 28.25 s, fly-through at 30 s.
    const float speed = 8.0, focal = 0.9, strike = 28.25;
    float camZ = speed * t;
    float2 c0 = rrPath(camZ);
    float2 s0 = rrSlope(camZ);
    float bend = -(2.0 * rrK.x * rrK.x * sin(camZ * rrK.x) + 1.4 * rrK.y * rrK.y * sin(camZ * rrK.y + 1.3));
    float bank = 34.0 * bend;
    float cb = cos(bank), sb = sin(bank);
    float zb = max(speed * (30.0 - tau), 0.3);
    float beaconSize = max(0.9, 0.013 * zb / focal);
    float beaconScreen = focal * beaconSize / zb;
    float2 tv = rrAhead(camZ, c0, s0, zb);
    float lockAmt = smoothstep(16.0, 25.5, tau) * (1.0 - smoothstep(strike, 29.2, tau));
    float released = smoothstep(strike + 0.15, 29.6, tau) + 1.0 - smoothstep(0.3, 2.5, tau);
    float since = tau - strike;

    // Scope window; world geometry is drawn in the banked frame v.
    float2 sc = q - float2(0.0, 0.012);
    float scopeD = rrPanel(sc, float2(0.50, 0.36), 0.05);
    float scopeMask = 1.0 - smoothstep(-aa, aa, scopeD);
    float2 v = float2(cb * sc.x - sb * sc.y, sb * sc.x + cb * sc.y);
    float2 tgt = float2(cb * tv.x + sb * tv.y, cb * tv.y - sb * tv.x);
    tgt = clamp(tgt, float2(-0.43, -0.29), float2(0.43, 0.29));

    if (scopeD < 0.004) {
        float3 view = indigo * hdGridLine(sc + float2(0.0, 0.045), 0.09, 0.0007, float2(aa)) * 0.05;

        // Conduit: ring frames every 4 units joined by six rails, every fifth frame a doubled gate.
        const float spacing = 4.0, radius = 1.6;
        float first = spacing - fmod(camZ, spacing);
        float ringIndex = floor(camZ / spacing) + 1.0;
        float zPrev = 0.3;
        float2 cPrev = rrAhead(camZ, c0, s0, zPrev);
        float rPrev = focal * radius / zPrev;
        float rails = 0.0, frames = 0.0, gates = 0.0, keel = 0.0;
        for (int i = 0; i < 14; ++i) {
            float z = max(first + float(i) * spacing, 0.3);
            float2 c = rrAhead(camZ, c0, s0, z);
            float r = focal * radius / z;
            float fade = exp(-z * 0.04) * (1.0 - smoothstep(42.0, 56.0, z));
            float2 best = float2(1e9, 0.0);
            for (int k = 0; k < 6; ++k) {
                float2 s = rrSeg(v, cPrev + rPrev * rrCorner[k], c + r * rrCorner[k]);
                best = s.x < best.x ? s : best;
            }
            float zAlong = 1.0 / mix(1.0 / zPrev, 1.0 / z, best.y);
            rails = max(rails, rrInk(sqrt(best.x), aa) * exp(-zAlong * 0.04) * (1.0 - smoothstep(42.0, 56.0, zAlong)));
            float index = ringIndex + float(i);
            float2 local = v - c;
            if (fmod(index, 5.0) < 0.5) {
                gates = max(gates, rrInk(min(rrHex(local, r), rrHex(local, r * 0.8)), aa) * fade);
            } else {
                frames = max(frames, rrInk(rrHex(local, r), aa) * fade);
            }
            // Dashed keel along the floor gives the speed cue.
            if (fmod(index, 2.0) < 0.5) {
                float2 foot = float2(0.0, -0.8660254);
                keel = max(keel, rrInk(rrLine(v, cPrev + rPrev * foot, c + r * foot), aa) * fade);
            }
            zPrev = z; cPrev = c; rPrev = r;
        }
        view += indigo * (rails * 0.62 + frames * 0.95) + mix(indigo, ice, 0.6) * gates * 1.15 + ice * keel * 0.42;

        // Beacon: an elongated bipyramid spinning on the centreline until the pulse strikes it.
        float2 lb = tv * zb / focal;
        if (tau < strike) {
            float spin = t * 1.0995574, tilt = 0.5 + 0.2 * sin(t * 0.6108652);
            float ca = cos(spin), sa = sin(spin), ct = cos(tilt), st = sin(tilt);
            float3 e1 = float3(ca, 0.0, -sa) * beaconSize;
            float3 e2 = float3(st * sa, ct, st * ca) * beaconSize * 1.55;
            float3 e3 = float3(ct * sa, -st, ct * ca) * beaconSize;
            float2 pv[6];
            pv[0] = focal * (lb + e1.xy) / (zb + e1.z);
            pv[1] = focal * (lb - e1.xy) / (zb - e1.z);
            pv[2] = focal * (lb + e2.xy) / (zb + e2.z);
            pv[3] = focal * (lb - e2.xy) / (zb - e2.z);
            pv[4] = focal * (lb + e3.xy) / (zb + e3.z);
            pv[5] = focal * (lb - e3.xy) / (zb - e3.z);
            float d2 = 1e9;
            for (int i = 0; i < 12; ++i) d2 = min(d2, rrSeg(v, pv[rrEdgeA[i]], pv[rrEdgeB[i]]).x);
            float appear = smoothstep(0.2, 1.6, tau);
            view += rose * (rrInk(sqrt(d2), aa) * 1.15 + 0.5 * exp(-length(v - tv) / beaconScreen * 2.4)) * appear;
        }
        // Pulse: a contracting ring pair racing down the centreline after release.
        if (tau > 27.0 && tau < strike) {
            float zp = mix(1.2, zb, (tau - 27.0) / 1.25);
            float2 pc = rrAhead(camZ, c0, s0, zp);
            float2 lp = v - pc;
            float ring = min(rrHex(lp, focal * 0.62 / zp), rrHex(lp, focal * 0.30 / zp));
            view += mix(rose, ice, 0.55) * (rrInk(ring, aa) * 1.5 + 0.9 * exp(-length(lp) * zp * 9.0));
        }
        // Burst: shock rings and shards expanding from the strike, then swept past the camera.
        if (since > 0.0) {
            float2 bv = v - tv;
            float scale = focal / zb;
            float dist = length(bv);
            float rings = min(abs(dist - (0.7 + 3.4 * since) * scale), abs(dist - (0.3 + 1.9 * since) * scale));
            float angle = atan2(bv.y, bv.x);
            float sector = floor(angle / 0.5235988 + 0.5);
            float seed = hash21(float2(sector + 7.0, floor(t / 30.0) + 3.0));
            float turn = angle - (sector + 0.5 * (seed - 0.5)) * 0.5235988;
            float2 shard = dist * float2(cos(turn), sin(turn));
            float inner = (0.5 + (1.6 + 3.2 * seed) * since) * scale;
            float outer = inner + (0.35 + 0.5 * seed) * scale;
            float shards = length(float2(shard.x - clamp(shard.x, inner, outer), shard.y));
            float decay = exp(-since * 1.5);
            view += mix(rose, ice, 0.35) * (rrInk(rings, aa) * 0.9 + rrInk(shards, aa)) * decay;
            view += mix(rose, ice, 0.5) * exp(-since * 6.0) * (0.10 + 0.6 * exp(-dist / scale * 0.9));
        }

        // Reticle: four chevrons hunt, close and square up on the beacon as lock builds.
        float2 hunt = (1.0 - lockAmt) * float2(0.034 * sin(t * 1.3089969), 0.025 * cos(t * 1.9024089));
        float2 rp = sc - mix(tgt + hunt, float2(0.0), saturate(released));
        float gap = mix(0.15, beaconScreen * 1.9 + 0.014, lockAmt);
        float rock = (1.0 - lockAmt) * (0.7853982 + 0.45 * sin(t * 0.8726646));
        float cr = cos(rock), sr = sin(rock);
        float2 rr = abs(float2(cr * rp.x - sr * rp.y, sr * rp.x + cr * rp.y));
        rr = rr.y > rr.x ? rr.yx : rr;
        float chevron = rrLine(rr, float2(gap, 0.0), float2(gap + 0.024, 0.024));
        float tracking = step(16.0, tau) * step(tau, 25.5);
        float chirp = 0.11 * (tau - 16.0) * (tau - 16.0);
        float blink = mix(1.0, 0.35 + 0.65 * step(0.4, fract(chirp)), tracking);
        float locked = step(25.5, tau) * step(tau, strike);
        float3 reticle = rose * rrInk(chevron, aa) * blink * (0.85 + 0.5 * locked);
        float diamond = abs(abs(rp.x) + abs(rp.y) - gap * 0.74) * 0.70710678;
        reticle += rose * rrInk(diamond, aa) * locked * (0.45 + 0.55 * step(0.5, fract(tau * 6.0)));
        float clear = gap + 0.04;
        reticle += rose * (rrInk(rp.x, aa) * step(clear, abs(rp.y)) + rrInk(rp.y, aa) * step(clear, abs(rp.x))) * 0.17;
        view += reticle;

        color += view * scopeMask;
    }
    color += ice * rrInk(scopeD, aa) * 0.55;

    // Outer frame, title, run counter and bearing tape.
    color += ice * rrInk(rrPanel(q, float2(0.86, 0.465), 0.035), aa) * 0.32;
    color += ice * rrLabel(q - float2(-0.832, 0.447), 0, 0.0042, aa) * 0.85;
    color += ice * rrLabel(q - float2(0.668, 0.443), 10, 0.0033, aa) * 0.6;
    color += ice * rrNumber(q - float2(0.762, 0.432), int(floor(t / 30.0)) + 1, 2, 0.034, 0.019, aa) * 0.7;
    float tapeX = (q.x + s0.x * 1.6) / 0.03;
    float tick = abs(fract(tapeX + 0.5) - 0.5) * 0.03;
    float tall = fmod(abs(floor(tapeX + 0.5)), 5.0) < 0.5 ? 0.024 : 0.011;
    float tape = rrInk(tick, aa) * step(0.398, q.y) * step(q.y, 0.398 + tall) * step(abs(q.x), 0.30);
    color += ice * tape * 0.5;
    color += ice * rrInk(rrLine(q, float2(-0.30, 0.398), float2(0.30, 0.398)), aa) * 0.3;
    float2 caret = float2(abs(q.x), q.y);
    color += rose * rrInk(rrLine(caret, float2(0.0, 0.428), float2(0.009, 0.446)), aa) * 0.9;

    // Left panel: range readout, signal stack and range ladder.
    float2 lq = q - float2(-0.70, 0.012);
    color += ice * rrInk(rrPanel(lq, float2(0.135, 0.36), 0.03), aa) * 0.32;
    color += ice * rrLabel(q - float2(-0.812, 0.348), 1, 0.0035, aa) * 0.7;
    int range = tau < strike ? int(zb * 20.0) : -1;
    color += ice * rrNumber(q - float2(-0.776, 0.266), range, 4, 0.05, 0.030, aa);
    color += ice * rrInk(rrLine(q, float2(-0.812, 0.214), float2(-0.588, 0.214)), aa) * 0.25;
    float near = 1.0 - saturate(zb / 240.0);
    float ladderY = (q.y + 0.31) / 0.04;
    float inLadder = step(-0.31, q.y) * step(q.y, 0.17);
    float rung = abs(fract(ladderY + 0.5) - 0.5) * 0.04;
    float rungLength = fmod(floor(ladderY + 0.5), 3.0) < 0.5 ? 0.032 : 0.016;
    color += ice * rrInk(rung, aa) * step(-0.66 - rungLength, q.x) * step(q.x, -0.66)
           * step(-0.312, q.y) * step(q.y, 0.172) * 0.5;
    color += ice * rrInk(q.x + 0.66, aa) * inLadder * 0.5;
    float markY = 0.17 - 0.48 * near;
    color += rose * rrInk(q.x + 0.652, aa) * step(markY, q.y) * step(q.y, 0.17) * 0.7;
    float2 mark = float2(q.x + 0.648, abs(q.y - markY));
    color += rose * rrInk(min(rrLine(mark, float2(0.0, 0.0), float2(0.022, 0.011)),
                              rrLine(mark, float2(0.022, 0.0), float2(0.022, 0.011))), aa);
    color += rose * rrInk(rrLine(q, float2(-0.648, -0.238), float2(-0.612, -0.238)), aa) * 0.3;
    float stackY = (q.y + 0.31) / 0.04;
    float cell = floor(stackY);
    float2 cq = float2(q.x + 0.775, (fract(stackY) - 0.5) * 0.04);
    float cellD = rrPanel(cq, float2(0.024, 0.012), 0.005);
    float lit = step(cell + 0.5, 1.0 + 11.0 * near * (0.93 + 0.07 * sin(t * 2.6179939)));
    float inStack = step(0.0, cell) * step(cell, 11.0);
    color += mix(indigo, ice, 0.4) * inStack
           * (rrInk(cellD, aa) * 0.4 + lit * (1.0 - smoothstep(-aa, aa, cellD)) * 0.55);

    // Right panel: drift scope with bank bar, closure, bearing and gate counters, link trace.
    float2 rq = q - float2(0.70, 0.012);
    color += ice * rrInk(rrPanel(rq, float2(0.135, 0.36), 0.03), aa) * 0.32;
    color += ice * rrLabel(q - float2(0.588, 0.348), 2, 0.0035, aa) * 0.7;
    float2 dq = q - float2(0.70, 0.212);
    float dr = length(dq);
    float inDial = step(dr, 0.086);
    color += ice * (rrInk(dr - 0.086, aa) * 0.6 + rrInk(dr - 0.043, aa) * 0.22
                  + (rrInk(dq.x, aa) + rrInk(dq.y, aa)) * inDial * 0.16);
    float2 level = float2(cb * dq.x + sb * dq.y, cb * dq.y - sb * dq.x);
    color += ice * rrInk(level.y, aa) * step(0.05, abs(level.x)) * step(abs(level.x), 0.086) * 0.6;
    float2 blip = dq - float2(tgt.x / 0.43, tgt.y / 0.29) * 0.066 * (1.0 - saturate(released));
    color += rose * (exp(-length(blip) * 420.0) * 1.5 + rrInk(length(blip) - 0.009, aa) * 0.6);
    color += ice * rrLabel(q - float2(0.588, 0.102), 3, 0.0031, aa) * 0.6;
    color += ice * rrNumber(q - float2(0.676, 0.044), 792 + int(8.0 + 8.0 * sin(t * 0.4363323)), 3, 0.046, 0.026, aa) * 0.85;
    color += ice * rrLabel(q - float2(0.588, -0.022), 9, 0.0031, aa) * 0.6;
    color += ice * rrNumber(q - float2(0.676, -0.080), int(180.0 + s0.x * 300.0), 3, 0.046, 0.026, aa) * 0.85;
    color += ice * rrLabel(q - float2(0.588, -0.146), 8, 0.0031, aa) * 0.6;
    color += ice * rrNumber(q - float2(0.722, -0.204), int(floor(tau * speed / 20.0)), 2, 0.046, 0.026, aa) * 0.85;
    float trace = -0.292 + 0.022 * sin(q.x * 70.0 - t * 5.2359878) * sin(q.x * 23.0 + t * 1.7453293);
    color += mix(indigo, ice, 0.4) * rrInk(q.y - trace, aa) * step(abs(q.x - 0.70), 0.108) * 0.6;

    // Bottom strip: run state and the lock meter.
    int state = tau < 16.0 ? 4 : (tau < 25.5 ? 5 : (tau < 27.0 ? 6 : 7));
    float3 stateTint = state > 5 ? rose : ice;
    float stateBlink = state == 6 ? 0.45 + 0.55 * step(0.5, fract(tau * 6.0)) : 1.0;
    color += stateTint * rrLabel(q - float2(-0.50, -0.392), state, 0.0058, aa) * stateBlink;
    float meterX = (q.x + 0.21) / 0.034;
    float slot = floor(meterX);
    float2 mq = float2((fract(meterX) - 0.5) * 0.034, q.y + 0.413);
    mq.x -= mq.y * 0.55;
    float slotD = rrPanel(mq, float2(0.011, 0.014), 0.0);
    float inMeter = step(0.0, slot) * step(slot, 20.0);
    float filled = step(slot + 0.5, lockAmt * 21.0);
    color += inMeter * (indigo * rrInk(slotD, aa) * 0.5 + rose * filled * (1.0 - smoothstep(-aa, aa, slotD)) * 0.8);

    // Vector tube: no raster, only gentle beam flicker and a soft vignette.
    color *= 0.965 + 0.035 * sin(t * 13.0899694);
    color *= 1.0 - 0.22 * dot(q, q);
    return color;
}
