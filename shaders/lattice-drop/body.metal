// Lattice Drop — original Holodeck falling-block puzzle, artwork and animation.
// Analytic 2D blocks in front of a ray-cast grid room; no external assets.
//
// The scene keeps no state between frames, so every round is derived from the
// clock. A round deals one piece and one slab of full rows with a pocket shaped
// like that piece. Swiping left or right picks the column, swiping up or down
// turns the piece, and Play/Pause drops it where the pointer was at the press.
// A piece that fills the pocket clears the slab; anything else derezzes it at
// the deadline. The stack then rises by the slab's height and exposes the next
// pocket. With no press for 25 seconds an autopilot plays instead, which is
// also what Mac playback, previews and older renderers show.

// Matches the MetalShaderRuntime fragment buffer 1.
struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

// --- grid-lines recipe ---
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

// --- box-room recipe ---
// Exit intersection of a ray starting inside an axis-aligned box centred at the origin.
// xyz = inward face normal, w = distance to the exit point.
float4 hdRoomHit(float3 ro, float3 rd, float3 halfExtents) {
    float3 s = select(float3(-1.0), float3(1.0), rd >= 0.0);
    float3 tExit = (s * halfExtents - ro) / (s * max(abs(rd), 1e-6));
    float3 n = float3(0.0, 0.0, -s.z);
    float t = tExit.z;
    if (tExit.x < t) { t = tExit.x; n = float3(-s.x, 0.0, 0.0); }
    if (tExit.y < t) { t = tExit.y; n = float3(0.0, -s.y, 0.0); }
    return float4(n, t);
}

// --- noise-dissolve recipe ---
// noiseValue in 0..1; reveal 0 = fully hidden, 1 = fully visible; width = edge band in noise units.
// x = visibility mask, y = edge glow mask (inside the visible side of the threshold).
float2 hdDissolve(float noiseValue, float reveal, float width) {
    float d = mix(-width, 1.0 + width, saturate(reveal)) - noiseValue;
    float visible = smoothstep(-0.15 * width, 0.15 * width, d);
    float edge = visible * (1.0 - smoothstep(0.0, width, d));
    return float2(visible, edge);
}

// --- game ---
constant float ldTau = 6.2831853;
constant int ldColumns = 9;
constant float ldCell = 0.054;       // cell size in scene units
constant float ldStackRows = 6.0;    // visible stack rows, below the stack line
constant float ldAirRows = 10.0;     // rows between the stack line and the rim
constant float ldResolve = 1.0;      // seconds closing a round: derez, then rise
constant float ldRise = 0.45;        // seconds the stack takes to rise
constant float ldDrop = 0.12;        // seconds a dropped piece takes to land
constant float ldIdle = 25.0;        // seconds without a press before the autopilot plays
constant float3 ldRoomHalf = float3(15.0, 10.0, 25.0);
constant float3 ldWrong = float3(1.0, 0.10, 0.07);

// Four rotations per piece as 4x4 bit masks. Bit x + 4y is the cell in column
// x and row y, counted from the top-left corner of the piece's bounding box.
constant int ldShapes[32] = {
    0x0007, 0x0111, 0x0007, 0x0111,   // bar of three
    0x000F, 0x1111, 0x000F, 0x1111,   // bar of four
    0x0013, 0x0023, 0x0032, 0x0031,   // corner
    0x0033, 0x0033, 0x0033, 0x0033,   // square
    0x0027, 0x0232, 0x0072, 0x0131,   // tee
    0x0017, 0x0223, 0x0074, 0x0311,   // ell
    0x0047, 0x0322, 0x0071, 0x0113,   // mirrored ell
    0x0057, 0x0323, 0x0075, 0x0313    // arch
};
// Two rotations per piece in which every column's cells run down from the top
// row without a gap. Only those can drop straight into a pocket of their own
// shape and leave every row of the slab full.
constant int ldPocketTurns[16] = {0, 1,  0, 1,  0, 1,  0, 0,  0, 0,  0, 1,  0, 3,  0, 0};

struct LdRound { int index; int block; float tau; float duration; };
struct LdSlab { int piece; int mask; int column; int rows; };
struct LdPlace { int mask; int column; };
struct LdPilot { int mask; int column; float dropTau; };

static int ldShape(int piece, int turn) { return ldShapes[piece * 4 + (turn & 3)]; }

static bool ldBit(int mask, int x, int y) {
    return x >= 0 && x < 4 && y >= 0 && y < 4 && ((mask >> (x + 4 * y)) & 1) != 0;
}

static int ldWidth(int mask) {
    return ((mask & 0x1111) != 0 ? 1 : 0) + ((mask & 0x2222) != 0 ? 1 : 0)
         + ((mask & 0x4444) != 0 ? 1 : 0) + ((mask & 0x8888) != 0 ? 1 : 0);
}

static int ldHeight(int mask) {
    return ((mask & 0x000F) != 0 ? 1 : 0) + ((mask & 0x00F0) != 0 ? 1 : 0)
         + ((mask & 0x0F00) != 0 ? 1 : 0) + ((mask & 0xF000) != 0 ? 1 : 0);
}

// Number of cells in column x (0…3) of a mask.
static int ldColumnCount(int mask, int x) {
    int c = (mask >> x) & 0x1111;
    return (c & 1) + ((c >> 4) & 1) + ((c >> 8) & 1) + ((c >> 12) & 1);
}

// Row of the lowest cell in column x (0…3) of a mask, or -1 for an empty column.
static int ldColumnBottom(int mask, int x) {
    int c = (mask >> x) & 0x1111;
    return (c & 0x1000) != 0 ? 3 : ((c & 0x0100) != 0 ? 2 : ((c & 0x0010) != 0 ? 1 : ((c & 1) != 0 ? 0 : -1)));
}

// The round on the clock at time t. Tempo runs in a 240-second wave of four
// one-minute blocks whose rounds last 5, 4, 3 and 4 seconds: 62 rounds a wave.
static LdRound ldRoundAt(float t) {
    t = max(t, 0.0);
    float wave = floor(t / 240.0);
    float local = t - wave * 240.0;
    int block = clamp(int(local / 60.0), 0, 3);
    float duration = block == 0 ? 5.0 : (block == 2 ? 3.0 : 4.0);
    int count = block == 0 ? 12 : (block == 2 ? 20 : 15);
    int base = block == 0 ? 0 : (block == 1 ? 12 : (block == 2 ? 27 : 47));
    float inBlock = local - 60.0 * float(block);
    int k = clamp(int(inBlock / duration), 0, count - 1);
    LdRound r;
    r.index = int(wave) * 62 + base + k;
    r.block = block;
    r.tau = inBlock - float(k) * duration;
    r.duration = duration;
    return r;
}

// The slab a round deals: its piece, and the pocket that piece leaves in the
// slab's rows (mask and leftmost column).
static LdSlab ldSlabAt(int index) {
    float seed = float(index & 4095);
    LdSlab s;
    s.piece = min(int(hash21(float2(seed, 3.7)) * 8.0), 7);
    int pick = hash21(float2(seed, 11.3)) < 0.5 ? 0 : 1;
    s.mask = ldShape(s.piece, ldPocketTurns[s.piece * 2 + pick]);
    int span = ldColumns - ldWidth(s.mask);
    s.column = min(int(hash21(float2(seed, 23.9)) * float(span + 1)), span);
    s.rows = ldHeight(s.mask);
    return s;
}

// Rotation and column a normalized pointer position gives a piece. Left to
// right covers every column the piece fits; top to bottom turns it twice round.
static LdPlace ldPlaceFor(int piece, float2 pad) {
    float2 q = clamp(pad, 0.0, 1.0);
    LdPlace place;
    place.mask = ldShape(piece, int(floor(q.y * 8.0 + 0.5)));
    int span = ldColumns - ldWidth(place.mask);
    place.column = clamp(int(floor(q.x * float(span) + 0.5)), 0, span);
    return place;
}

// Depth of a piece's top row once it rests on the slab, in rows below the
// stack line (negative above it). A slab column is open down to the number of
// pocket cells it holds.
static int ldRest(int mask, int column, LdSlab slab) {
    int rest = 8;
    for (int j = 0; j < 4; ++j) {
        int bottom = ldColumnBottom(mask, j);
        if (bottom < 0) continue;
        int local = column + j - slab.column;
        int open = (local >= 0 && local < 4) ? ldColumnCount(slab.mask, local) : 0;
        rest = min(rest, open - 1 - bottom);
    }
    return rest;
}

// Depth of a falling piece's top row: one row per step, with a short slide
// between rows, from the rim down to its resting depth.
static float ldFallDepth(float tau, float stepLength, int rest) {
    float x = max(tau, 0.0) / stepLength;
    return min(-ldAirRows + floor(x) + smoothstep(0.72, 1.0, fract(x)), float(rest));
}

// The autopilot's piece at tau seconds into a round: it starts at a hashed
// column and rotation, turns to fit, walks one column at a time and then drops.
static LdPilot ldAutopilot(LdSlab slab, float seed, float tau, float fall) {
    LdPilot pilot;
    pilot.dropTau = (0.64 + 0.12 * hash21(float2(seed, 71.9))) * fall;
    float turnTau = 0.14 * fall;
    float stepTau = 0.055 * fall;
    pilot.mask = tau < turnTau ? ldShape(slab.piece, int(hash21(float2(seed, 41.1)) * 4.0)) : slab.mask;
    int start = int(hash21(float2(seed, 57.7)) * float(ldColumns));
    int from = clamp(start, 0, ldColumns - ldWidth(slab.mask));
    int walk = abs(slab.column - from);
    // The walk ends a beat before the drop, however far it has to go.
    float walkTau = pilot.dropTau - 0.10 * fall - float(walk) * stepTau;
    int steps = clamp(int(floor((tau - walkTau) / stepTau)) + 1, 0, walk);
    pilot.column = tau < turnTau ? clamp(start, 0, ldColumns - ldWidth(pilot.mask))
                                 : from + (slab.column > from ? steps : -steps);
    return pilot;
}

// Signed distance to a piece's silhouette in cell units. u is measured from
// the top-left corner of the piece's bounding box, Y down. Exact outside.
static float ldPieceDistance(float2 u, int mask) {
    float best = 1e3;
    for (int i = 0; i < 16; ++i) {
        if (((mask >> i) & 1) == 0) continue;
        float2 e = abs(u - float2(float(i & 3), float(i >> 2)) - 0.5) - 0.5;
        best = min(best, length(max(e, 0.0)) + min(max(e.x, e.y), 0.0));
    }
    return best;
}

static float3 ldPieceTint(int piece) {
    return palette(0.13 + 0.095 * float((piece * 3) & 7));
}

// Set blocks take a cooler, quieter colour in two-cell runs.
static float3 ldStackTint(int index, int cx, int cy) {
    float run = float((cx + (cy & 1) + (index & 1)) >> 1) + 13.0 * float(cy);
    float h = hash21(float2(run, float(index & 4095) + 0.5));
    return mix(palette(0.24 + 0.50 * h), float3(0.14, 0.40, 1.0), 0.30);
}

// Signed distance to a block's rounded outline inside its cell (f is 0…1),
// scaled toward the cell centre by keep.
static float ldBlockDistance(float2 f, float keep) {
    float radius = 0.13 * keep;
    float2 e = abs(f - 0.5) - (0.445 * keep - radius);
    return length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - radius;
}

// One glass block drawn over col. f is the position inside its cell (0…1, Y
// up) and aa a pixel in cell units. level scales its light, alpha its
// coverage, shrink (0…1) pulls it toward its centre and flash whitens it.
static float3 ldBlock(float3 col, float2 f, float aa, float3 tint, float level, float alpha, float shrink, float flash) {
    float sd = ldBlockDistance(f, 1.0 - shrink);
    float fill = (1.0 - smoothstep(-aa, aa, sd)) * alpha;
    float rim = smoothstep(-0.17, -0.03, sd);
    float3 hot = mix(tint, float3(1.0), 0.22);
    float3 body = tint * tint * (0.10 + 0.30 * f.y) + hot * (0.85 * rim * rim);
    body += hot * 0.14 * smoothstep(0.60, 0.80, f.y) * (1.0 - smoothstep(-0.30, -0.19, sd));
    body = mix(body * level, float3(1.25, 1.30, 1.40), flash);
    return mix(col, body, fill * 0.94);
}

// p: centred, height-normalized, Y up. halfWidth is half the aspect ratio and
// pixelSize one pixel in p units; pixel is the raster position. pad and
// pressOrigin are normalized with the origin at the top left; a negative
// pressTime means no press yet.
static float3 ldScene(float2 p, float time, float halfWidth, float pixelSize, float2 pixel,
                      float2 pad, float2 pressOrigin, float pressTime) {
    // Backdrop ray first: its screen-space derivatives need uniform control flow.
    float sway = fmod(max(time, 0.0) * 0.05, ldTau);
    float3 ro = float3(1.8 * sin(sway), -1.0 + 0.6 * sin(2.0 * sway + 1.0), 17.0);
    float3 forward = normalize(float3(0.0, -1.5, -25.0) - ro);
    float3 right = normalize(cross(forward, float3(0.0, 1.0, 0.0)));
    float3 up = cross(right, forward);
    float3 ray = normalize(p.x * right + p.y * up + 1.1 * forward);
    float4 room = hdRoomHit(ro, ray, ldRoomHalf);
    float3 hit = ro + ray * room.w;
    float3 hitFootprint = fwidth(hit);

    // --- game state: identical for every pixel of a frame ---
    LdRound rd = ldRoundAt(time);
    LdSlab slab = ldSlabAt(rd.index);
    LdSlab next = ldSlabAt(rd.index + 1);
    float seed = float(rd.index & 4095);
    float tau = rd.tau;
    float fall = rd.duration - ldResolve;

    bool everPressed = pressTime >= 0.0 && time >= pressTime;
    LdRound pressRound = ldRoundAt(pressTime);
    bool pressedHere = everPressed && pressRound.index == rd.index;
    // The autopilot only takes over at the start of a round.
    bool manual = everPressed && (pressedHere || (time - tau) - pressTime < ldIdle);

    LdPlace place;
    float lockTau = -1.0;
    if (manual) {
        // A press after the deadline is too late for this round.
        bool held = pressedHere && pressRound.tau < fall;
        place = ldPlaceFor(slab.piece, held ? pressOrigin : pad);
        lockTau = held ? pressRound.tau : -1.0;
    } else {
        LdPilot pilot = ldAutopilot(slab, seed, tau, fall);
        place.mask = pilot.mask;
        place.column = pilot.column;
        lockTau = tau >= pilot.dropTau ? pilot.dropTau : -1.0;
    }
    bool locked = lockTau >= 0.0;
    int rest = ldRest(place.mask, place.column, slab);
    bool perfect = locked && place.mask == slab.mask && place.column == slab.column;
    float stepLength = 0.92 * fall / ldAirRows;
    float top = ldFallDepth(locked ? lockTau : min(tau, fall), stepLength, rest);
    float landed = locked ? tau - lockTau - ldDrop : -1.0;
    if (locked) top = mix(top, float(rest), smoothstep(0.0, 1.0, (tau - lockTau) / ldDrop));
    float clearAge = perfect ? landed : -1.0;
    float lateAge = tau - fall;
    float slabReveal = 1.0 - smoothstep(0.0, 0.5, lateAge);
    float pieceReveal = locked ? slabReveal : 1.0 - smoothstep(0.0, 0.25, lateAge);
    float rise = float(slab.rows) * smoothstep(rd.duration - ldRise, rd.duration, tau);
    float3 pieceTint = ldPieceTint(slab.piece);
    float clearGlow = clearAge >= 0.0 ? exp(-clearAge * 3.0) : 0.0;

    // --- backdrop: a grid room receding behind the well ---
    float2 wallUV = abs(room.x) > 0.5 ? hit.yz : (abs(room.y) > 0.5 ? hit.xz : hit.xy);
    float2 wallFP = abs(room.x) > 0.5 ? hitFootprint.yz : (abs(room.y) > 0.5 ? hitFootprint.xz : hitFootprint.xy);
    float gridFine = hdGridLine(wallUV, 1.0, 0.035, wallFP);
    float gridCoarse = hdGridLine(wallUV, 5.0, 0.09, wallFP);
    float reach = 0.16 + 0.84 * exp(-max(room.w - 8.0, 0.0) / 14.0);
    float sweepZ = mix(17.0, -34.0, saturate(clearAge / 0.8));
    float pulse = clearGlow * (0.5 + 2.2 * exp(-(hit.z - sweepZ) * (hit.z - sweepZ) / 40.0));
    float3 gridTint = mix(float3(0.035, 0.24, 1.0), mix(pieceTint, float3(1.0), 0.3), 0.6 * clearGlow);
    float3 col = float3(0.0009, 0.0011, 0.0030) + gridTint * (0.085 * gridFine + 0.36 * gridCoarse) * reach * (1.0 + pulse);

    // --- well ---
    float fit = min(1.0, halfWidth / 0.52);
    float2 q = p / fit;
    float aaScene = 1.5 * pixelSize / fit;
    float aa = aaScene / ldCell;
    float2 wellHalf = 0.5 * float2(float(ldColumns), ldStackRows + ldAirRows) * ldCell;
    float2 g = (q + wellHalf) / ldCell;       // columns from the left, rows from the floor
    float depth = ldStackRows - g.y;          // rows below the stack line
    float2 wellEdge = abs(q) - wellHalf;
    float wellSD = length(max(wellEdge, 0.0)) + min(max(wellEdge.x, wellEdge.y), 0.0);
    float inside = 1.0 - smoothstep(-aaScene, aaScene, wellSD);
    col = mix(col, col * 0.20 + float3(0.0, 0.0028, 0.0095), inside);

    float lineY = -wellHalf.y + ldStackRows * ldCell;
    float slabY = lineY - 0.5 * float(slab.rows) * ldCell;

    if (wellSD < aaScene) {
        float3 well = col;
        int cx = clamp(int(g.x), 0, ldColumns - 1);
        float fx = fract(g.x);

        // Faint lattice in the air, and the lane under an unlocked piece.
        float2 cellEdge = 0.5 - abs(fract(g) - 0.5);
        float lattice = 1.0 - smoothstep(0.012, 0.012 + aa, min(cellEdge.x, cellEdge.y));
        float air = smoothstep(0.0, 0.3, -depth);
        well += float3(0.02, 0.10, 0.30) * 0.16 * lattice * air;
        float2 u = float2(g.x - float(place.column), depth - top);
        if (!locked && lateAge < 0.0) {
            int lane = cx - place.column;
            bool below = lane >= 0 && lane < 4 && ldColumnBottom(place.mask, lane) >= 0;
            if (below && depth < 0.0 && u.y > 0.0) well += pieceTint * 0.030;
        }

        // The stack below the current slab, found slab by slab down from the top.
        float low = depth - (float(slab.rows) - rise);
        if (low >= 0.0) {
            int row = int(low), above = 0;
            for (int j = 1; j <= 7; ++j) {
                LdSlab under = ldSlabAt(rd.index + j);
                if (row < above + under.rows) {
                    int cy = row - above;
                    if (!ldBit(under.mask, cx - under.column, cy)) {
                        float dim = 0.62 - 0.05 * low;
                        well = ldBlock(well, float2(fx, 1.0 - fract(low)), aa, ldStackTint(rd.index + j, cx, cy), dim, 1.0, 0.0, 0.0);
                    }
                    break;
                }
                above += under.rows;
            }
        } else if (depth >= 0.0) {
            // The current slab: cleared outward from the pocket, or derezzed.
            int cy = int(depth);
            if (ldBit(slab.mask, cx - slab.column, cy)) {
                well += pieceTint * (0.034 + 0.018 * sin(ldTau * fract(time * 0.7))) * slabReveal * (1.0 - step(0.0, clearAge));
            } else {
                float3 tint = ldStackTint(rd.index, cx, cy);
                float2 f = float2(fx, 1.0 - fract(depth));
                if (perfect) {
                    float away = abs(float(cx) + 0.5 - float(slab.column) - 0.5 * float(ldWidth(slab.mask)));
                    float gone = smoothstep(0.08, 0.38, clearAge - 0.01 * away);
                    float flash = clearAge >= 0.0 ? exp(-clearAge * 7.0) : 0.0;
                    well = ldBlock(well, f, aa, tint, 0.9, 1.0 - step(0.999, gone), gone, flash);
                } else {
                    float n = 0.55 * hash21(float2(float(cx), float(cy) + seed)) + 0.45 * noise2(g * 6.0 + seed);
                    float2 burn = hdDissolve(n, slabReveal, 0.22);
                    well = ldBlock(well, f, aa, tint, 0.9, burn.x, 0.0, 0.0);
                    float covered = 1.0 - smoothstep(-aa, aa, ldBlockDistance(f, 1.0));
                    well += (locked ? ldWrong : float3(0.25, 0.45, 0.9)) * 0.9 * burn.y * covered;
                }
            }
        }

        // Where the piece would land.
        if (!locked && lateAge < 0.0) {
            float gd = ldPieceDistance(float2(u.x, depth - float(rest)), place.mask);
            float outline = smoothstep(-aa, 0.0, gd) * (1.0 - smoothstep(0.06, 0.06 + aa, gd));
            float dash = 0.55 + 0.45 * sin(ldTau * fract(time * 1.3));
            well += pieceTint * (0.85 * outline * dash + 0.028 * step(gd, 0.0));
        }

        // The piece itself.
        float pd = ldPieceDistance(u, place.mask);
        bool wrong = locked && !perfect;
        float alarm = wrong ? 0.80 + 0.20 * sin(ldTau * fract(time * 3.0)) : 0.0;
        float3 tint = mix(pieceTint, ldWrong, alarm);
        if (pd > 0.0) {
            float halo = clearAge >= 0.0 ? 0.0 : 0.26 * exp(-pd * 3.4) * pieceReveal;
            well += tint * halo;
        } else if (ldBit(place.mask, int(floor(u.x)), int(floor(u.y)))) {
            float2 f = float2(fract(u.x), 1.0 - fract(u.y));
            if (perfect) {
                float gone = smoothstep(0.08, 0.38, clearAge);
                float flash = clearAge >= 0.0 ? exp(-clearAge * 7.0) : 0.0;
                well = ldBlock(well, f, aa, tint, 1.15, 1.0 - step(0.999, gone), gone, flash);
            } else {
                float n = 0.55 * hash21(floor(u) + seed + 7.0) + 0.45 * noise2(g * 6.0 + seed + 31.0);
                float2 burn = hdDissolve(n, pieceReveal, 0.22);
                // An unlocked piece shimmers until a press makes it solid.
                float shimmer = locked ? 1.15 : 0.78 + 0.10 * sin(ldTau * fract(time * 2.2) + 9.0 * g.y);
                float strike = locked ? exp(-max(landed, 0.0) * 9.0) * step(0.0, landed) : 0.0;
                well = ldBlock(well, f, aa, tint, shimmer, burn.x, 0.0, 0.6 * strike);
                float covered = 1.0 - smoothstep(-aa, aa, ldBlockDistance(f, 1.0));
                well += (locked ? ldWrong : pieceTint) * 0.9 * burn.y * covered;
            }
        }
        col = mix(col, well, inside);
    }

    // --- light from a cleared slab: a streak across the room and a few sparks ---
    if (clearAge >= 0.0 && clearAge < 1.2) {
        float3 light = mix(pieceTint, float3(1.0), 0.55);
        float sy = (q.y - slabY) / (0.5 * float(slab.rows) * ldCell + 0.012);
        float streak = exp(-sy * sy * 1.6) * exp(-max(abs(q.x) - wellHalf.x, 0.0) * 4.5) * exp(-clearAge * 5.0);
        col += light * 1.1 * streak;
        float sparks = 0.0;
        for (int i = 0; i < 14; ++i) {
            float h1 = hash21(float2(float(i), seed + 0.3));
            float h2 = hash21(float2(float(i) + 31.0, seed + 0.3));
            float h3 = hash21(float2(float(i) + 67.0, seed + 0.3));
            float2 from = float2((2.0 * h1 - 1.0) * wellHalf.x, slabY);
            float2 pos = from + float2((h3 - 0.5) * 0.9, 0.22 + 0.55 * h2) * clearAge + float2(0.0, -0.75) * clearAge * clearAge;
            float2 d = q - pos;
            float fade = 1.0 - smoothstep(0.25, 0.75 + 0.4 * h3, clearAge);
            sparks += fade * exp(-dot(d, d) / (0.000018 + 0.00003 * h2));
        }
        col += light * 1.4 * sparks;
    }

    // --- frame, timer and side panels ---
    float frame = 1.0 - smoothstep(0.0018, 0.0018 + aaScene, abs(wellSD - 0.0035));
    col += float3(0.08, 0.50, 1.0) * (0.85 * frame + 0.10 * exp(-abs(wellSD) * 70.0)) * (1.0 + 1.5 * clearGlow);

    // Time left to drop, along the left edge.
    float remaining = saturate(1.0 - tau / fall);
    float2 bar = float2(q.x + wellHalf.x + 0.020, q.y);
    float barMask = (1.0 - smoothstep(0.0035, 0.0035 + aaScene, abs(bar.x)))
                  * (1.0 - smoothstep(wellHalf.y - aaScene, wellHalf.y, abs(bar.y)));
    float filled = 1.0 - smoothstep(-aaScene, aaScene, bar.y + wellHalf.y - 2.0 * wellHalf.y * remaining);
    float3 barTint = mix(float3(1.0, 0.36, 0.05), float3(0.10, 0.65, 1.0), smoothstep(0.12, 0.38, remaining));
    col += barMask * mix(float3(0.01, 0.03, 0.07), barTint * 0.85, filled);

    // Tempo: one pip per block of the wave, the current one lit.
    for (int i = 0; i < 4; ++i) {
        float2 d = abs(q - float2(-wellHalf.x - 0.062, wellHalf.y - 0.022 - 0.034 * float(i)));
        float pip = 1.0 - smoothstep(0.0, aaScene, d.x + d.y - 0.011);
        float3 lit = i == 2 ? float3(1.0, 0.25, 0.75) : float3(0.15, 0.70, 1.0);
        col += pip * (i == rd.block ? lit * 0.85 : float3(0.012, 0.035, 0.085));
    }

    // Next piece.
    float2 panel = float2(wellHalf.x + 0.118, wellHalf.y - 0.100);
    float2 pe = abs(q - panel) - 0.078;
    float panelSD = length(max(pe, 0.0)) + min(max(pe.x, pe.y), 0.0) - 0.012;
    col = mix(col, col * 0.25 + float3(0.0, 0.0025, 0.008), 1.0 - smoothstep(-aaScene, aaScene, panelSD));
    col += float3(0.08, 0.50, 1.0) * 0.55 * (1.0 - smoothstep(0.0012, 0.0012 + aaScene, abs(panelSD)));
    if (panelSD < 0.0) {
        float nextCell = 0.036;
        int nextMask = ldShape(next.piece, 0);
        float2 nu = float2((q.x - panel.x) / nextCell + 0.5 * float(ldWidth(nextMask)),
                           (panel.y - q.y) / nextCell + 0.5 * float(ldHeight(nextMask)));
        if (nu.x >= 0.0 && nu.y >= 0.0 && ldBit(nextMask, int(nu.x), int(nu.y))) {
            col = ldBlock(col, float2(fract(nu.x), 1.0 - fract(nu.y)), aaScene / nextCell, ldPieceTint(next.piece), 0.85, 1.0, 0.0, 0.0);
        }
    }

    // Pointer marker on the rim, hidden until the remote has been used.
    bool touched = everPressed || any(abs(pad - 0.5) > 1e-4);
    if (touched) {
        LdPlace aim = ldPlaceFor(lateAge >= 0.0 ? next.piece : slab.piece, pad);
        float aimWidth = float(ldWidth(aim.mask)) * ldCell;
        float2 md = abs(q - float2(-wellHalf.x + float(aim.column) * ldCell + 0.5 * aimWidth, wellHalf.y + 0.016))
                  - float2(0.5 * aimWidth - 0.004, 0.0028);
        float marker = 1.0 - smoothstep(0.0, aaScene, max(md.x, md.y));
        col += marker * (manual ? float3(0.85, 0.95, 1.0) * 0.8 : float3(0.30, 0.45, 0.70) * 0.45);
    }

    // Play/Pause glyph while the autopilot has the remote.
    if (!manual) {
        float2 c = q - float2(panel.x, panel.y - 0.135);
        float beat = 0.30 + 0.30 * (0.5 + 0.5 * sin(ldTau * fract(time / 1.8)));
        float2 t = c + float2(0.020, 0.0);
        float triangle = max(-t.x - 0.012, 0.8944 * (abs(t.y) - 0.5 * (0.012 - t.x)));
        float2 b = abs(float2(abs(c.x - 0.020) - 0.007, c.y)) - float2(0.0032, 0.014);
        float bars = max(b.x, b.y);
        col += float3(0.55, 0.80, 1.0) * beat * (1.0 - smoothstep(0.0, aaScene, min(triangle, bars)));
    }

    // --- finish ---
    float2 v = p / float2(max(halfWidth, 0.1), 0.5);
    col *= 1.0 - 0.34 * smoothstep(0.45, 1.45, length(v));
    col = 1.0 - exp(-col * 1.25);
    float grain = hash21(pixel + fract(time) * 97.0) - 0.5;
    col += grain * (2.0 / 255.0) * sqrt(max(col, 1e-4));
    return col;
}

// The standard fragment wrapper supplies the autopilot scene to older renderers.
float3 shade(float2 p, float time, float2 pixel) {
    float pixelSize = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * pixelSize - p.x, 0.1);
    return ldScene(p, time, halfWidth, pixelSize, pixel, float2(0.5), float2(0.5), -1.0);
}

fragment float4 fragmentShaderWithInput(RasterData in [[stage_in]],
                                       constant ShaderUniforms &u [[buffer(0)]],
                                       constant ShaderInteractionUniforms &input [[buffer(1)]]) {
    float2 resolution = max(u.resolution, float2(1.0));
    float2 p = (in.position.xy - resolution * 0.5) / resolution.y;
    p.y = -p.y;
    float3 color = ldScene(p, u.time, 0.5 * resolution.x / resolution.y, 1.0 / resolution.y, in.position.xy,
                           input.position, input.rippleOrigin, input.rippleStartTime);
    return float4(clamp(color, 0.0, 1.0), 1.0);
}
