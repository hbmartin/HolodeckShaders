// MIT notice for Dave Hoskins, "Hash without Sine" (https://www.shadertoy.com/view/4djSRW):
// MIT License
//
// Copyright (c) 2014 David Hoskins.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// Waterhole Pals — original Holodeck split-level illustration and animation.
// The lens sits half in a savannah waterhole at golden hour. Above the line a
// spotted hyena waits on the bank under thorn trees and a snow-capped mountain;
// below it a pink axolotl wanders over caustic sand between water grass and
// lily stems. Once every 30 seconds the axolotl surfaces, the hyena bows to
// touch noses, then throws its head back and laughs while the axolotl rolls
// away in a burst of bubbles.
// Shape helpers and the heart are adapted from Holodeck's Wagging Workday, the
// birds from Saguaro Sunrise and the caustic net from Sunlit Shallows. Voronoi
// adapted from SwiftShaders (MIT, Copyright (c) 2024 Muhittin Camdali,
// https://github.com/muhittincamdali/SwiftShaders, commit 4acb3a91).
// Every animation is periodic over 1200 seconds, so wrapped time has no seam.
// Colours are authored display-referred and converted to linear at the end.

// Recipe: snippets/voronoi (MIT, adapted from SwiftShaders by Muhittin Camdali).
// MIT notice for swiftshaders (preserved from upstream):
// Copyright (c) 2024 Muhittin Camdali
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

float2 hdVoronoiHash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float2 hdVoronoiF1F2(float2 p, float phase, float jitter) {
    float2 ip = floor(p), fp = p - ip;
    float s = sin(phase) * 0.35 * jitter, c = cos(phase) * 0.35 * jitter;
    float f1 = 8.0, f2 = 8.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            float2 n = float2(float(x), float(y));
            float2 v = hdVoronoiHash22(ip + n) * 2.0 - 1.0;
            // Each feature point circles its cell center; the random vector v sets radius and start angle.
            float2 diff = n + 0.5 + float2(c * v.x - s * v.y, s * v.x + c * v.y) - fp;
            float d = dot(diff, diff);
            f2 = d < f1 ? f1 : min(f2, d);
            f1 = min(f1, d);
        }
    }
    return sqrt(float2(f1, f2));
}

// Recipe: snippets/god-rays (original).
float hdGodRays(float2 p, float2 source, float t) {
    float2 d = p - source;
    float k = d.x / max(-d.y, 1e-3);
    float a = 6.2831853 * fract(t * (1.0 / 600.0));
    float2 drift = 9.5 * float2(cos(a), sin(a));
    k += 0.035 * sin(7.0 * a);
    float n = 0.65 * noise2(float2(k * 9.0, 0.0) + drift) + 0.35 * noise2(float2(k * 23.0, 5.0) - 1.7 * drift);
    float shafts = smoothstep(0.42, 0.85, n);
    return shafts * shafts;
}

constant float wpTau = 6.2831853;
constant float wpWrap = 1200.0;      // every period below divides this, so wrapping time leaves no seam
constant float wpVisit = 30.0;       // seconds from one hello to the next
constant float wpLead = 4.0;         // story time shown at time 0
constant float wpHorizon = 0.165;    // where the plain meets the sky
constant float wpFloorEdge = -0.285; // far edge of the pond floor
constant float wpHyenaSize = 0.30;   // scene height of one hyena unit
constant float wpAxolotlSize = 0.27; // scene height of one axolotl unit
constant float2 wpSun = float2(0.44, 0.300);
constant float2 wpHyenaAt = float2(-0.24, 0.047);    // between the hyena's feet, on the bank
constant float2 wpMeet = float2(0.030, 0.012);       // the axolotl's head when it surfaces under the hyena's nose

struct WpStory {
    float bow;      // the hyena's nose down at the water
    float laugh;    // the hyena's head thrown back
    float roll;     // angle of the axolotl's happy roll
};

struct WpPose {
    float2 chest;   // centre of the hyena's ribcage
    float2 head;    // where the skull pivots on the neck
    float angle;    // the way the muzzle points
};

// Coverage of a shape from its signed distance (negative inside).
static float wpFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

static float wpSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Capsule whose radius runs from ra at a to rb at b.
static float wpTaperD(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 v = b - a, w = p - a;
    float t = clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
    return length(w - v * t) - mix(ra, rb, t);
}

// First-order distance to an ellipse: its implicit value over the gradient.
static float wpEllD(float2 p, float2 center, float2 radii) {
    float2 e = (p - center) / radii;
    float k = length(e);
    float g = length(e / radii);
    return g > 1e-4 ? (k - 1.0) * k / g : -min(radii.x, radii.y);
}

// Rounded union of two distances; k is the width of the fillet.
static float wpBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 wpTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Lays a flat colour over col with a soft darker rim just inside its edge.
static float3 wpPaint(float3 col, float3 c, float d, float aa) {
    return mix(col, c * (0.76 + 0.24 * smoothstep(0.0, 0.04, -d)), wpFill(d, aa));
}

// Adds display-referred light without clipping.
static float3 wpScreen(float3 base, float3 glow) {
    return 1.0 - (1.0 - base) * (1.0 - clamp(glow, 0.0, 1.0));
}

// 1 between a and b, easing in and out over fade.
static float wpPulse(float x, float a, float b, float fade) {
    return smoothstep(a, a + fade, x) * (1.0 - smoothstep(b - fade, b, x));
}

// Coverage of the heart curve (x² + y² − 1)³ = x² y³, about 2.3 units across.
static float wpHeart(float2 h, float aa) {
    float s = dot(h, h) - 1.0;
    float y3 = h.y * h.y * h.y;
    float f = s * s * s - h.x * h.x * y3;
    float2 g = float2(6.0 * h.x * s * s - 2.0 * h.x * y3,
                      6.0 * h.y * s * s - 3.0 * h.x * h.x * h.y * h.y);
    return wpFill(f / max(length(g), 1e-3), aa);
}

// Distance to the letters HA, one unit tall and about 1.5 wide.
static float wpHaD(float2 g) {
    float d = min(wpSegD(g, float2(0.0, 0.0), float2(0.0, 1.0)), wpSegD(g, float2(0.55, 0.0), float2(0.55, 1.0)));
    d = min(d, wpSegD(g, float2(0.0, 0.5), float2(0.55, 0.5)));
    d = min(d, min(wpSegD(g, float2(0.85, 0.0), float2(1.17, 1.0)), wpSegD(g, float2(1.17, 1.0), float2(1.49, 0.0))));
    return min(d, wpSegD(g, float2(0.97, 0.38), float2(1.37, 0.38)));
}

// The visit, by seconds into it: the axolotl surfaces, the hyena bows to touch
// noses, then laughs while the axolotl rolls away.
static WpStory wpStoryAt(float c) {
    WpStory s;
    s.bow = smoothstep(11.2, 12.9, c) * (1.0 - smoothstep(15.0, 16.2, c));
    s.laugh = smoothstep(16.0, 16.7, c) * (1.0 - smoothstep(19.6, 20.8, c));
    s.roll = wpTau * smoothstep(16.5, 18.9, c);
    return s;
}

// Centre of the axolotl's head at wrapped time t: a slow wander through the
// pond that gives way to the meeting place once a visit.
static float2 wpAxolotlAt(float t) {
    float c = fmod(t + wpLead, wpVisit);
    float2 roam = float2(0.42 * sin(wpTau * t / 60.0) + 0.10 * sin(wpTau * t / 24.0 + 1.0),
                         -0.190 + 0.055 * sin(wpTau * t / 40.0 + 0.6) + 0.016 * sin(wpTau * t / 8.0));
    float meet = smoothstep(7.5, 11.2, c) * (1.0 - smoothstep(19.0, 22.5, c));
    float peek = smoothstep(10.9, 12.3, c) * (1.0 - smoothstep(15.3, 16.1, c));
    return mix(roam, float2(wpMeet.x, mix(-0.105, wpMeet.y, peek)), meet);
}

// Height of the waterline at x. Rings spread from the meeting place when the
// axolotl surfaces, when the two touch noses and when it dives again.
static float wpWaterline(float x, float t, float c) {
    float a = wpTau * fract(t / 20.0);
    float y = 0.0040 * sin(x * 7.0 + a) + 0.0022 * sin(x * 17.0 - 2.0 * a + 1.3);
    float r = abs(x - wpMeet.x);
    for (int i = 0; i < 3; ++i) {
        float age = c - (i == 0 ? 11.75 : (i == 1 ? 12.95 : 15.75));
        if (age <= 0.0 || age > 6.0) continue;
        float front = 0.14 * age;
        y += 0.0050 * exp(-0.8 * age) * sin(70.0 * (r - front)) * (1.0 - smoothstep(front - 0.04, front + 0.03, r));
    }
    return y;
}

// Caustic net, adapted from Holodeck's Sunlit Shallows: two warped Voronoi edge
// networks (F2 - F1) with soft line profiles that never drop below a pixel.
static float wpCaustics(float2 q, float phase) {
    q += 0.30 * float2(sin(q.y * 1.3 + phase), sin(q.x * 1.1 - phase))
       + 0.18 * float2(sin(q.y * 2.9 - 2.0 * phase + 1.0), sin(q.x * 3.1 + 2.0 * phase));
    float2 a = hdVoronoiF1F2(q, phase, 0.9);
    float2 b = hdVoronoiF1F2(q * 1.37 + float2(3.7, 1.9), 1.3 - phase, 0.9);
    float ea = a.y - a.x, eb = b.y - b.x;
    float wa = max(0.05, fwidth(ea)), wb = max(0.05, fwidth(eb));
    float la = exp(-ea / wa) * (0.05 / wa), lb = exp(-eb / wb) * (0.05 / wb);
    return max(la, lb) + 0.6 * la * lb;
}

// Colour of open water by depth below the surface, brighter toward the sun.
static float3 wpWaterTone(float under, float x) {
    float3 w = mix(float3(0.38, 0.82, 0.74), float3(0.10, 0.54, 0.63), smoothstep(0.0, 0.17, under));
    w = mix(w, float3(0.035, 0.27, 0.43), smoothstep(0.10, 0.55, under));
    return w * (0.93 + 0.14 * exp(-(x - 0.45) * (x - 0.45) / 0.5));
}

// Seats a painted colour in the water: cooler, and hazier with depth.
static float3 wpWet(float3 c, float under, float x) {
    return mix(c * float3(0.74, 0.96, 0.98), wpWaterTone(under, x), 0.16 + 0.34 * smoothstep(0.0, 0.5, under));
}

static float wpBankTop(float x) {
    float dip = exp(-(x - 0.05) * (x - 0.05) / 0.012);        // trodden down where the hyena drinks
    return 0.052 + 0.009 * sin(x * 3.1 + 0.7) + 0.004 * sin(x * 8.3 + 2.0) - 0.014 * dip;
}

static float wpShore(float x) { return 0.017 + 0.003 * sin(x * 5.0 + 1.0); }

static float wpMountainY(float x) {
    float d = abs(x - 0.20);
    float h = 0.130 * (1.0 - smoothstep(0.10, 0.58, d));
    h = min(h, 0.100) + 0.2 * max(h - 0.100, 0.0);
    return wpHorizon + h + 0.007 * (noise2(float2(x * 13.0, 3.0)) - 0.5) * (1.0 - smoothstep(0.2, 0.6, d));
}

// Top of the sand at the front of the pond.
static float wpBedY(float x) {
    return -0.425 + 0.016 * sin(x * 2.6 + 1.0) + 0.010 * noise2(float2(x * 6.0, 43.0));
}

// An umbrella thorn one unit tall, rooted at the origin.
static float3 wpAcacia(float3 col, float2 l, float aa, float seed, float3 bark, float3 leafDark, float3 leafLit) {
    if (abs(l.x) > 0.78 || l.y < -0.03 || l.y > 1.10) return col;
    float lean = 0.16 * (seed - 0.5);
    float2 fork = float2(lean * 0.6, 0.46);
    float wood = wpTaperD(l, float2(-0.4 * lean, 0.0), fork, 0.050, 0.032);
    wood = min(wood, wpTaperD(l, fork, float2(lean - 0.34, 0.84), 0.030, 0.012));
    wood = min(wood, wpTaperD(l, fork, float2(lean + 0.36, 0.83), 0.030, 0.012));
    wood = min(wood, wpTaperD(l, fork + float2(0.03, 0.12), float2(lean + 0.05, 0.88), 0.020, 0.010));
    wood = min(wood, wpTaperD(l, float2(lean - 0.17, 0.65), float2(lean - 0.10, 0.86), 0.014, 0.008));
    col = mix(col, bark, wpFill(wood, aa));
    // Flat-bottomed crown with a lumpy top and a leafy edge.
    float2 c = l - float2(lean, 0.88);
    float crown = wpEllD(c, float2(0.0), float2(0.60, 0.13));
    crown = wpBlend(crown, wpEllD(c, float2(-0.28, 0.04), float2(0.26, 0.115)), 0.05);
    crown = wpBlend(crown, wpEllD(c, float2(0.27, 0.05), float2(0.28, 0.115)), 0.05);
    crown = max(crown, -(c.y + 0.05));
    crown += 0.018 * (noise2(l * 38.0 + seed * 31.0) - 0.5);
    float3 leaf = mix(leafDark, leafLit, smoothstep(-0.02, 0.10, c.y + 0.03 * noise2(l * 16.0)));
    return mix(col, leaf, wpFill(crown, aa));
}

// A loose skein of birds crossing the sky; returns coverage. Adapted from
// Holodeck's Saguaro Sunrise.
static float wpBirds(float2 p, float t, float aa) {
    float2 lead = float2(-1.45 + 2.9 * fract(t / 120.0 + 0.40), 0.340 + 0.015 * sin(wpTau * t / 40.0));
    if (abs(p.x - lead.x + 0.035) > 0.070 || abs(p.y - lead.y) > 0.05) return 0.0;
    float cover = 0.0;
    for (int i = 0; i < 5; ++i) {
        float fi = float(i), rank = ceil(fi * 0.5), flank = (i & 1) == 0 ? 1.0 : -1.0;
        float h = hash21(float2(fi, 97.0));
        float2 b = p - lead - float2(-0.030 * rank + 0.006 * (h - 0.5), flank * 0.014 * rank + 0.004 * sin(wpTau * t / 8.0 + fi * 2.1));
        float flap = sin(wpTau * t * (0.9 + 0.1 * floor(h * 4.0)) + fi * 1.9);
        float2 elbow = float2(0.0060, 0.0034 * flap + 0.0024), tip = float2(0.0120, 0.0050 * flap + 0.0010);
        b.x = abs(b.x);
        float d = min(wpSegD(b, float2(0.0), elbow), wpSegD(b, elbow, tip)) - 0.0012;
        cover = max(cover, wpFill(d, aa));
    }
    return cover;
}

// Everything above the water behind the hyena: golden-hour sky, a snow-capped
// mountain, the plain with its thorn trees and the bank of the waterhole.
static float3 wpLand(float2 q, float t, float aa, float wide) {
    float h = clamp((q.y - wpHorizon) / 0.38, 0.0, 1.0);
    float3 col = mix(float3(1.0, 0.83, 0.47), float3(0.99, 0.63, 0.43), smoothstep(0.0, 0.42, h));
    col = mix(col, float3(0.46, 0.60, 0.79), smoothstep(0.30, 1.0, h));
    float2 s = q - wpSun;
    float sr = length(s);
    col = wpScreen(col, float3(1.0, 0.78, 0.40) * (0.48 * exp(-sr * 3.4) + 0.45 * exp(-sr * 13.0)));
    col = mix(col, float3(1.0, 0.97, 0.80), wpFill(sr - 0.060, aa));

    // Long flat clouds, lit from below, drifting a whole number of laps per wrap.
    float span = 2.0 * wide + 1.0;
    for (int i = 0; i < 4; ++i) {
        float fi = float(i);
        float size = 0.105 + 0.045 * hash21(float2(fi, 4.0));
        float laps = 2.0 + fmod(fi, 2.0);
        float2 centre = float2((fract(0.16 + 0.27 * fi + laps * t / wpWrap) - 0.5) * span, 0.345 + 0.042 * fi - 0.05 * fmod(fi, 2.0));
        float2 cq = (q - centre) / size;
        if (abs(cq.x) > 2.5 || abs(cq.y) > 0.5) continue;
        float d = wpEllD(cq, float2(0.0), float2(2.2, 0.15));
        d = wpBlend(d, wpEllD(cq, float2(-0.7, 0.09), float2(0.9, 0.17)), 0.1);
        d = wpBlend(d, wpEllD(cq, float2(0.6, 0.07), float2(1.0, 0.15)), 0.1);
        float3 cloud = mix(float3(1.0, 0.87, 0.66), float3(0.93, 0.66, 0.62), smoothstep(-0.12, 0.16, cq.y));
        col = mix(col, cloud, 0.80 * wpFill(d * size, 0.010));
    }
    col = mix(col, float3(0.30, 0.20, 0.22), wpBirds(q, t, aa));

    // A snow-capped mountain, pale with distance, and low hills along the horizon.
    float my = wpMountainY(q.x);
    if (q.y < my + aa) {
        float rise = (q.y - wpHorizon) / 0.10;
        float3 rock = mix(float3(0.98, 0.76, 0.55), float3(0.70, 0.56, 0.69), smoothstep(-0.2, 0.9, rise));
        rock *= 0.96 + 0.08 * noise2(float2(q.x * 30.0 + q.y * 40.0, q.y * 30.0));
        float snowLine = wpHorizon + 0.084 + 0.012 * noise2(float2(q.x * 26.0, 7.0)) - 0.008 * noise2(float2(q.x * 70.0, 9.0));
        rock = mix(rock, float3(1.0, 0.94, 0.88), wpFill(snowLine - q.y, 1.5 * aa));
        col = mix(col, rock, wpFill(q.y - my, aa));
    }
    float hills = wpHorizon + 0.008 + 0.020 * noise2(float2(q.x * 2.1 + 5.0, 21.0)) + 0.005 * noise2(float2(q.x * 8.0, 23.0));
    col = mix(col, float3(0.78, 0.55, 0.44), wpFill(q.y - hills, aa));

    // The plain, with streaks of darker grass that bunch up toward the horizon.
    if (q.y < wpHorizon + aa) {
        float depth = max(wpHorizon - q.y, 0.0);
        float3 grass = mix(float3(0.97, 0.77, 0.41), float3(0.91, 0.64, 0.25), smoothstep(0.0, 0.11, depth));
        float z = 1.0 / (depth + 0.02);
        float v = 5.0 * log(depth + 0.02);
        grass *= 0.93 + 0.14 * noise2(float2(q.x * z * 0.8, v * 1.7));
        grass = mix(grass, float3(0.76, 0.52, 0.21), 0.40 * smoothstep(0.52, 0.80, noise2(float2(q.x * z * 0.30 + 3.0, v * 2.3 + 9.0))));
        col = mix(col, grass, wpFill(q.y - wpHorizon, aa));
    }

    // Thorn trees: a hashed line along the horizon, then three nearer ones.
    float spacing = 0.15;
    float id = floor(q.x / spacing);
    float h1 = hash21(float2(id, 14.0)), h2 = hash21(float2(id + 31.0, 15.0));
    if (h1 > 0.32) {
        float size = mix(0.034, 0.058, h2);
        float2 l = float2(q.x - (id + 0.5 + 0.5 * (fract(h1 * 9.7) - 0.5)) * spacing, q.y - wpHorizon + 0.006 + 0.012 * h2) / size;
        col = wpAcacia(col, l, aa / size, h2, float3(0.50, 0.33, 0.26), float3(0.54, 0.42, 0.25), float3(0.70, 0.56, 0.28));
    }
    float3 bark = float3(0.30, 0.18, 0.12);
    col = mix(col, col * float3(0.62, 0.52, 0.50), 0.7 * wpFill(wpEllD(q, float2(0.31, 0.128), float2(0.05, 0.004)), 2.0 * aa));
    col = wpAcacia(col, (q - float2(0.30, 0.128)) / 0.115, aa / 0.115, 0.80, bark * 1.3, float3(0.44, 0.40, 0.18), float3(0.70, 0.62, 0.24));
    col = mix(col, col * float3(0.62, 0.52, 0.50), 0.7 * wpFill(wpEllD(q, float2(-0.64, 0.100), float2(0.09, 0.006)), 2.0 * aa));
    col = wpAcacia(col, (q - float2(-0.66, 0.100)) / 0.215, aa / 0.215, 0.25, bark * 1.15, float3(0.38, 0.38, 0.15), float3(0.68, 0.62, 0.22));
    col = mix(col, col * float3(0.62, 0.52, 0.50), 0.7 * wpFill(wpEllD(q, float2(0.66, 0.082), float2(0.13, 0.008)), 2.0 * aa));
    col = wpAcacia(col, (q - float2(0.64, 0.082)) / 0.30, aa / 0.30, 0.62, bark, float3(0.33, 0.35, 0.13), float3(0.66, 0.62, 0.21));

    // The bank: an earth face with pebbles under a fringe of dry grass.
    float top = wpBankTop(q.x), shore = wpShore(q.x);
    if (q.y < top + 0.035) {
        float face = clamp((q.y - shore) / max(top - shore, 1e-3), 0.0, 1.0);
        float3 earth = mix(float3(0.45, 0.30, 0.19), float3(0.83, 0.63, 0.38), smoothstep(0.0, 0.85, face));
        earth *= 0.92 + 0.16 * noise2(q * float2(70.0, 160.0));
        float2 pg = q * float2(52.0, 150.0);
        float2 pid = floor(pg);
        float pebble = length((fract(pg) - 0.5 - 0.5 * (float2(hash21(pid + 5.0), hash21(pid + 17.0)) - 0.5)) / float2(52.0, 150.0) * float2(1.0, 1.6));
        earth = mix(earth, float3(0.60, 0.50, 0.42), step(0.70, hash21(pid + 29.0)) * wpFill(pebble - 0.0038, aa));
        float fringe = top + 0.004 + 0.018 * pow(noise2(float2(q.x * 150.0, 5.0)), 1.5);
        col = mix(col, float3(0.80, 0.63, 0.26) * (0.85 + 0.3 * noise2(float2(q.x * 260.0, 8.0))), wpFill(q.y - fringe, aa));
        col = mix(col, earth, wpFill(q.y - top, aa));
    }
    return col;
}

// What lies in front of the hyena's feet: tufts of grass on the bank and the
// strip of open water between the far shore and the lens.
static float3 wpShoreFront(float3 col, float2 q, float t, float aa) {
    if (q.y > 0.125) return col;
    float spacing = 0.085;
    float cell = floor(q.x / spacing);
    for (int i = -1; i <= 1; ++i) {
        float id = cell + float(i);
        float h = hash21(float2(id, 71.0));
        float cx = (id + 0.5 + 0.5 * (fract(h * 5.3) - 0.5)) * spacing;
        if (h < 0.30 || abs(cx - 0.06) < 0.13 || abs(q.x - cx) > 0.055) continue;   // none where the two meet
        float base = wpBankTop(cx) - 0.014;
        float gust = sin(wpTau * t / 5.0 + id * 1.7);
        for (int k = 0; k < 5; ++k) {
            float fk = float(k) - 2.0;
            float len = 0.030 + 0.034 * fract(h * (7.0 + float(k) * 3.1));
            float lean = fk * 0.24 + 0.10 * gust;
            float d = wpTaperD(q, float2(cx + fk * 0.004, base), float2(cx + fk * 0.004 + len * sin(lean), base + len * cos(lean)), 0.0036, 0.0006);
            col = mix(col, mix(float3(0.62, 0.52, 0.20), float3(0.90, 0.74, 0.32), fract(h * 3.0 + float(k) * 0.37)), wpFill(d, aa));
        }
    }
    float shore = wpShore(q.x);
    if (q.y < shore + aa) {
        float lie = clamp(q.y / max(shore, 1e-3), 0.0, 1.0);    // 0 at the lens, 1 at the far shore
        float a = wpTau * fract(t / 20.0);
        float3 strip = mix(float3(1.0, 0.86, 0.58), float3(0.50, 0.36, 0.24), smoothstep(0.35, 1.0, lie));
        strip += 0.10 * sin(q.x * 90.0 + 3.0 * a + 40.0 * lie) * (1.0 - lie);
        strip = wpScreen(strip, float3(1.0, 0.92, 0.70) * 0.5 * exp(-(q.x - wpSun.x) * (q.x - wpSun.x) / 0.02) * (1.0 - lie));
        col = mix(col, strip, wpFill(q.y - shore, aa));
    }
    return col;
}

// Open water behind the axolotl: the bright underside of the surface, the dim
// far bed, a sandy floor under a caustic net and shafts of sunlight.
static float3 wpPond(float2 q, float under, float t, float aa) {
    float3 water = wpWaterTone(under, q.x);
    float3 col = water;
    float a = wpTau * fract(t / 20.0);
    float shimmer = 0.5 + 0.5 * sin(q.x * 46.0 + 2.0 * a + 3.0 * sin(q.x * 13.0 - a));
    col = wpScreen(col, float3(0.75, 0.70, 0.45) * exp(-under * 50.0) * (0.30 + 0.70 * shimmer));

    // Far bed: mounds and weed, barely darker than the water in front of them.
    if (q.y < wpFloorEdge + 0.15) {
        float farY = wpFloorEdge + 0.022 + 0.032 * noise2(float2(q.x * 2.6 + 2.0, 11.0)) + 0.010 * noise2(float2(q.x * 9.0, 13.0));
        float weed = 0.075 * pow(noise2(float2(q.x * 55.0, 17.0)), 3.0) * smoothstep(0.35, 0.70, noise2(float2(q.x * 4.0, 19.0)));
        col = mix(col, water * float3(0.70, 0.86, 0.90), wpFill(q.y - farY - weed, 2.0 * aa));
    }

    // Sandy floor in perspective, fogged with distance; the sand lip hides the rest.
    if (q.y < wpFloorEdge && q.y > -0.455) {
        float drop = wpFloorEdge - q.y;
        float z = 0.11 / (drop + 0.012);
        float2 fq = float2(q.x * z, z) * 5.0;
        float clear = exp(-z * 0.42) * smoothstep(0.0, 0.02, drop);
        float3 sand = float3(0.72, 0.74, 0.52) * (0.88 + 0.14 * noise2(fq * 3.0));
        float slow = wpTau * fract(t / 240.0);
        float focus = 0.45 + 1.1 * noise2(fq * 0.45 + 3.0 * float2(cos(slow), sin(slow)));
        float net = min(wpCaustics(fq, a) * focus, 1.8);
        sand = wpScreen(sand, float3(0.95, 1.0, 0.72) * 0.55 * net);
        col = mix(col, sand, clear);
    }

    float rays = hdGodRays(q, float2(0.80, 1.5), t);
    return wpScreen(col, float3(0.62, 0.66, 0.40) * rays * exp(-under * 2.4) * smoothstep(0.0, 0.05, under));
}

// A small shoal crossing the middle distance, right to left, every 40 seconds.
static float3 wpShoal(float3 col, float2 q, float under, float t, float aa, float wide) {
    float2 lead = float2((0.5 - fract(t / 40.0 + 0.55)) * (2.0 * wide + 0.8), -0.150 + 0.028 * sin(wpTau * t / 20.0));
    if (abs(q.x - lead.x - 0.09) > 0.14 || abs(q.y - lead.y) > 0.065) return col;
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float h = hash21(float2(fi, 83.0));
        float2 at = lead + float2(0.034 * fi + 0.012 * (h - 0.5), 0.050 * (fract(h * 7.3) - 0.5) + 0.006 * sin(wpTau * t / 4.0 + fi * 2.0));
        float2 l = (q - at) / 0.019;                    // fish units: nose at -1, tail fin at +1.3
        l.y -= 0.20 * sin(wpTau * t * 2.0 + fi * 1.7) * l.x * smoothstep(-0.3, 1.2, l.x);
        float d = min(wpEllD(l, float2(-0.15, 0.0), float2(0.85, 0.36)), wpTaperD(l, float2(0.55, 0.0), float2(1.25, 0.0), 0.06, 0.34));
        float3 scale = mix(float3(0.98, 0.95, 0.78), float3(0.45, 0.68, 0.82), smoothstep(-0.20, 0.15, l.y));
        col = mix(col, wpWet(scale, under + 0.12, q.x), 0.90 * wpFill(d, aa / 0.019));
        col = mix(col, float3(0.05, 0.12, 0.16), 0.8 * wpFill(length(l - float2(-0.62, 0.06)) - 0.085, aa / 0.019));
    }
    return col;
}

// One row of swaying water grass rooted at base; returns coverage in x and
// the height along the blade in y.
static float2 wpWeed(float2 q, float base, float spacing, float tall, float t, float row, float aa) {
    float rise = q.y - base;
    if (rise < -0.012 || rise > tall * 1.05) return float2(0.0);
    float cell = floor(q.x / spacing);
    float2 best = float2(0.0);
    for (int i = -1; i <= 1; ++i) {
        float id = cell + float(i);
        float h1 = hash21(float2(id, row)), h2 = hash21(float2(id + 13.0, row + 7.0));
        if (h1 < 0.28) continue;
        float len = tall * (0.40 + 0.60 * h2);
        float u = clamp(rise / len, 0.0, 1.0);
        float sway = 0.55 * (h2 - 0.5) + 0.30 * sin(wpTau * t / 6.0 + id * 1.7 + u * 2.4);
        float cx = (id + 0.5 + 0.5 * (h1 - 0.5)) * spacing + spacing * sway * u * u;
        float d = max(abs(q.x - cx) - spacing * 0.17 * (1.0 - u * u), rise - len);
        float cover = wpFill(d, aa);
        if (cover > best.x) best = float2(cover, u);
    }
    return best;
}

// Feathery gill from a to b: distance to its stalk in x and to its frill in y.
static float2 wpGillD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    float len = max(length(v), 1e-4);
    float t = clamp(dot(w, v) / (len * len), 0.0, 1.0);
    float d = length(w - v * t);
    return float2(d - mix(0.030, 0.012, t), d - mix(0.052, 0.030, t) - 0.016 * cos(t * len * 78.0));
}

// The axolotl, facing the viewer; a is in axolotl units from the centre of
// its head and trail is the direction its body streams away in.
static float3 wpAxolotl(float3 col, float2 a, float aa, float t, float2 trail, float joy, float2 gaze) {
    if (wpSegD(a, float2(0.0), 1.15 * trail) > 0.50) return col;
    const float3 skin = float3(1.0, 0.75, 0.81), pale = float3(1.0, 0.89, 0.90);
    const float3 gill = float3(0.97, 0.38, 0.60), frill = float3(0.85, 0.21, 0.47);
    const float3 ink = float3(0.17, 0.08, 0.13);
    float beat = wpTau * t / 2.0;
    float2 side = float2(-trail.y, trail.x);
    float hang = smoothstep(0.55, 0.95, -trail.y);     // 1 when the body dangles below the head

    // Spine: a chain of tapers with a travelling wave, wrapped in a tail fin.
    float body = 1e3, fin = 1e3;
    float2 prev = 0.06 * trail, hip = prev;
    float rPrev = 0.130, finPrev = 0.0;
    for (int i = 1; i <= 7; ++i) {
        float s = float(i) / 7.0;
        float2 pt = trail * (0.06 + 1.05 * s) + side * (0.115 * s * sin(5.5 * s - beat));
        float r = mix(0.130, 0.024, smoothstep(0.20, 1.0, s));
        float finR = 0.062 * smoothstep(0.25, 0.55, s) * (1.0 - 0.6 * smoothstep(0.8, 1.0, s));
        body = min(body, wpTaperD(a, prev, pt, rPrev, r));
        if (i >= 3) fin = min(fin, wpTaperD(a, prev, pt, rPrev + finPrev, r + finR));
        if (i == 3) hip = pt;
        prev = pt; rPrev = r; finPrev = finR;
    }
    float paddle = sin(beat * 0.5);
    float2 legA = normalize(mix(float2(0.0, -1.0) + 0.35 * trail, -side, hang)) * 0.25 + 0.05 * paddle * trail;
    float2 legB = normalize(mix(float2(0.0, -1.0) - 0.30 * trail, side, hang)) * 0.25 - 0.05 * paddle * trail;
    col = wpPaint(col, skin * 0.84, wpTaperD(a, hip, hip + legA, 0.050, 0.030), aa);
    col = wpPaint(col, skin * 0.84, length(a - hip - legA) - 0.042, aa);
    col = mix(col, float3(1.0, 0.87, 0.91), 0.78 * wpFill(fin, aa));
    col = wpPaint(col, skin, body, aa);
    col = wpPaint(col, skin, wpTaperD(a, hip, hip + legB, 0.050, 0.030), aa);
    col = wpPaint(col, skin, length(a - hip - legB) - 0.042, aa);

    // Arms under the chin, waving gently.
    float2 sa = float2(abs(a.x), a.y);
    float wave = 0.02 * sin(beat * 0.5 + (a.x > 0.0 ? 0.0 : 2.0));
    float2 hand = float2(0.20 + wave, -0.255 - wave);
    col = wpPaint(col, skin, wpTaperD(sa, float2(0.10, -0.10), hand, 0.050, 0.032), aa);
    col = wpPaint(col, skin, length(sa - hand) - 0.042, aa);

    // Six feathery gills fanning out from behind the head.
    for (int i = 0; i < 6; ++i) {
        float sgn = i < 3 ? -1.0 : 1.0;
        float k = float(i % 3);
        float sway = 0.10 * sin(wpTau * t / 3.0 + k * 1.3 + sgn) + 0.22 * joy * sin(wpTau * t * 2.0 + k);
        float ang = 0.20 + 0.50 * k + sway;
        float2 root = float2(sgn * 0.15 * cos(ang * 0.8), 0.02 + 0.12 * sin(ang * 0.8));
        float2 gd = wpGillD(a, root, root + (0.25 - 0.02 * k) * float2(sgn * cos(ang), sin(ang)));
        col = wpPaint(col, frill, gd.y, aa);
        col = wpPaint(col, gill, gd.x, aa);
    }

    // Wide head, freckles, rosy cheeks, bead eyes and a smile.
    float head = wpEllD(a, float2(0.0), float2(0.215, 0.170));
    col = wpPaint(col, mix(skin, pale, smoothstep(0.03, -0.12, a.y)), head, aa);
    float freckles = min(min(length(a - float2(-0.035, 0.105)), length(a - float2(0.030, 0.118))), length(a - float2(0.005, 0.085))) - 0.0085;
    col = mix(col, float3(0.96, 0.58, 0.68), wpFill(freckles, aa));
    col = mix(col, float3(1.0, 0.48, 0.62), 0.50 * wpFill(max(length(float2(sa.x - 0.140, a.y + 0.045)) - 0.038, head + 0.01), 3.0 * aa));
    float2 eo = 0.011 * gaze;
    float squint = 1.0 - 0.55 * joy;
    float eyes = length(float2(abs(a.x - eo.x) - 0.108, (a.y - 0.028 - eo.y) / squint)) - 0.026;
    col = mix(col, ink, wpFill(eyes, aa));
    float shine = length(float2(abs(a.x - eo.x + 0.008) - 0.108, a.y - 0.037 - eo.y)) - 0.0085;
    col = mix(col, float3(1.0), wpFill(shine, aa) * (1.0 - joy));
    float2 mq = a - float2(0.0, 0.035);
    float smile = max(abs(length(mq) - 0.085) - 0.0065, mq.y + 0.062);
    col = mix(col, float3(0.62, 0.22, 0.34), wpFill(smile, aa));
    if (joy > 0.01) {
        float mouth = wpEllD(a, float2(0.0, -0.062), float2(0.046, 0.034) * joy);
        col = mix(col, float3(0.52, 0.14, 0.26), wpFill(mouth, aa));
        col = mix(col, float3(1.0, 0.50, 0.60), wpFill(max(wpEllD(a, float2(0.0, -0.082), float2(0.030, 0.018) * joy), mouth), aa));
    }
    return col;
}

// Knee of a two-bone leg from a to b with bones la and lb; bend picks the side.
static float2 wpKnee(float2 a, float2 b, float la, float lb, float bend) {
    float2 d = b - a;
    float full = max(length(d), 1e-4);
    float len = min(full, la + lb - 1e-3);
    float2 n = d / full;
    float along = (la * la - lb * lb + len * len) / (2.0 * len);
    float out = sqrt(max(la * la - along * along, 0.0));
    return a + n * along + bend * float2(-n.y, n.x) * out;
}

static float wpLegD(float2 m, float2 hip, float2 foot, float la, float lb, float3 radii) {
    float2 knee = wpKnee(hip, foot, la, lb, -1.0);
    return wpBlend(wpTaperD(m, hip, knee, radii.x, radii.y), wpTaperD(m, knee, foot, radii.y, radii.z), 0.035);
}

// Distance to hashed spots in coat coordinates.
static float wpSpotD(float2 uv, float seed) {
    float2 g = uv / 0.10;
    float2 id = floor(g);
    float h = hash21(id + seed);
    float2 o = 0.5 * (float2(fract(h * 7.3), fract(h * 13.7)) - 0.5);
    return h < 0.22 ? 1.0 : (length(fract(g) - 0.5 - o) - (0.17 + 0.17 * fract(h * 3.1))) * 0.10;
}

// Where the hyena holds its chest and head. interest tips the head toward
// the water while the axolotl is about.
static WpPose wpHyenaPose(float t, WpStory s, float interest) {
    WpPose pose;
    float breathe = sin(wpTau * t / 4.0);
    float chuckle = s.laugh * sin(wpTau * t * 4.0);
    pose.chest = mix(float2(0.24, 0.63), float2(0.33, 0.43), s.bow) + float2(0.0, 0.006 * breathe + 0.014 * chuckle);
    float2 up = float2(0.53, 0.93) + float2(0.012 * sin(wpTau * t / 12.0), 0.006 * breathe);
    float2 back = float2(0.47, 0.99) + float2(0.0, 0.018 * chuckle);
    pose.head = mix(mix(up, back, s.laugh), float2(0.69, 0.385), s.bow);
    float calm = -0.06 + 0.07 * sin(wpTau * t / 12.0 + 1.0) - 0.20 * interest;
    pose.angle = mix(mix(calm, 0.50 + 0.06 * chuckle, s.laugh), -0.95, s.bow);
    return pose;
}

// The spotted hyena in profile, facing right; m is in hyena units with its
// origin on the ground between the feet. gaze is where the eye looks.
static float3 wpHyena(float3 col, float2 m, float aa, float t, WpStory s, WpPose pose, float2 gaze) {
    if (m.x < -0.86 || m.x > 1.22 || m.y < -0.05 || m.y > 1.44) return col;
    const float3 fur = float3(0.88, 0.69, 0.41), pale = float3(0.97, 0.85, 0.62);
    const float3 dark = float3(0.31, 0.20, 0.13), spot = float3(0.43, 0.27, 0.15);
    const float3 mane = float3(0.55, 0.39, 0.22), ink = float3(0.11, 0.065, 0.055);
    float happy = max(s.bow, s.laugh);
    float breathe = sin(wpTau * t / 4.0);
    float2 rump = float2(-0.34, 0.50 + 0.005 * breathe);
    float2 chest = pose.chest;
    float reach = 0.10 * s.bow;                        // the forepaws slide out in the bow

    // Tail: two joints and a dark brush, swishing idly, raised and wagging when pleased.
    float wag = mix(sin(wpTau * t / 3.0), sin(wpTau * t * 2.5), happy);
    float2 t0 = rump + float2(-0.13, 0.06);
    float a1 = -2.00 - 1.55 * happy + 0.30 * wag, a2 = a1 - 0.25 + 0.35 * wag;
    float2 t1 = t0 + 0.14 * float2(cos(a1), sin(a1));
    float2 t2 = t1 + 0.13 * float2(cos(a2), sin(a2));
    col = wpPaint(col, fur * 0.90, wpBlend(wpTaperD(m, t0, t1, 0.046, 0.036), wpTaperD(m, t1, t2, 0.036, 0.030), 0.02), aa);
    col = wpPaint(col, ink, wpEllD(wpTurn(m - t2, -a2), float2(0.035, 0.0), float2(0.078, 0.050)), aa);

    // Far legs, in shadow.
    float sock = smoothstep(0.10, 0.30, m.y);
    float farLegs = min(wpLegD(m, rump + float2(0.08, -0.06), float2(-0.25, 0.040), 0.25, 0.25, float3(0.100, 0.056, 0.044)),
                        wpLegD(m, chest + float2(0.09, -0.09), float2(0.46 + reach, 0.040), 0.26, 0.26, float3(0.090, 0.056, 0.044)));
    col = wpPaint(col, mix(dark * 0.85, fur * 0.72, sock), farLegs, aa);
    float farPaws = min(wpEllD(m, float2(-0.210, 0.030), float2(0.076, 0.040)), wpEllD(m, float2(0.500 + reach, 0.030), float2(0.076, 0.040)));
    col = wpPaint(col, dark * 0.78, farPaws, aa);

    // Far ear, behind the skull. f is the head's own frame, muzzle along +x.
    float2 f = wpTurn(m - pose.head, -pose.angle);
    float flick = wpPulse(fract(t / 6.0), 0.50, 0.60, 0.04);
    col = wpPaint(col, fur * 0.70, wpEllD(wpTurn(f - float2(0.050, 0.130), 0.25 - 0.4 * flick), float2(0.0, 0.055), float2(0.066, 0.090)), aa);

    // Sloping torso and thick neck under a bristly mane.
    float2 axis = normalize(chest - rump);
    float span = length(chest - rump);
    float2 rel = m - rump;
    float u = dot(rel, axis), v = axis.x * rel.y - axis.y * rel.x;
    float torso = wpTaperD(m, rump, chest, 0.170, 0.215);
    float2 nape = chest + float2(0.08, 0.10);
    float2 neckAxis = normalize(pose.head - nape);
    float2 nrel = m - nape;
    float nu = dot(nrel, neckAxis), nv = neckAxis.x * nrel.y - neckAxis.y * nrel.x;
    float neck = wpTaperD(m, nape, pose.head, 0.155, 0.125);
    float body = wpBlend(torso, neck, 0.07);
    float backTuft = smoothstep(0.30 * span, 0.60 * span, u) * smoothstep(0.05, 0.15, v) * (0.5 + 0.5 * cos(u * 78.0));
    float neckTuft = smoothstep(0.02, 0.09, nv) * smoothstep(-0.10, 0.02, nu) * (0.5 + 0.5 * cos(nu * 78.0));
    col = wpPaint(col, mane, body - 0.032 * max(backTuft, neckTuft), aa);
    col = wpPaint(col, mix(fur, pale, smoothstep(0.0, -0.16, v) * (1.0 - smoothstep(span - 0.05, span + 0.12, u))), body, aa);
    float spots = max(wpSpotD(float2(u, v), 17.0), -min(v + 0.07, span + 0.10 - u));
    spots = min(spots, max(wpSpotD(float2(nu + 0.03, nv), 41.0), -min(nu - 0.06, length(pose.head - nape) - 0.07 - nu)));
    col = mix(col, spot, 0.85 * wpFill(max(spots, body + 0.020), aa));

    // Near legs with dark socks, and paws.
    float3 legFur = mix(dark, fur, sock);
    float hind = wpLegD(m, rump + float2(-0.03, -0.05), float2(-0.44, 0.040), 0.25, 0.25, float3(0.130, 0.064, 0.050));
    col = wpPaint(col, legFur, hind, aa);
    float thighSpots = min(min(wpEllD(m, rump + float2(-0.08, -0.03), float2(0.030, 0.024)), wpEllD(m, rump + float2(-0.02, -0.10), float2(0.026, 0.021))),
                           wpEllD(m, rump + float2(-0.11, -0.12), float2(0.024, 0.019)));
    col = mix(col, spot, 0.85 * wpFill(max(thighSpots, hind + 0.015), aa));
    col = wpPaint(col, legFur, wpLegD(m, chest + float2(0.0, -0.10), float2(0.33 + reach, 0.040), 0.26, 0.26, float3(0.108, 0.064, 0.050)), aa);
    float paws = min(wpEllD(m, float2(-0.400, 0.030), float2(0.084, 0.044)), wpEllD(m, float2(0.372 + reach, 0.030), float2(0.084, 0.044)));
    col = wpPaint(col, dark, paws, aa);

    // Mouth: a hinged lower jaw that drops for the laugh, with tongue and teeth.
    float open = s.laugh * (0.55 + 0.45 * abs(sin(wpTau * t * 2.0)));
    float2 hinge = float2(0.11, -0.085);
    float jawA = -0.80 * open;
    float2 jawDir = float2(cos(jawA), sin(jawA));
    float2 jawTip = hinge + 0.215 * jawDir;
    if (open > 0.01) {
        float2 lip = float2(0.325, -0.098);
        float2 mid = hinge + 0.72 * (0.5 * (lip + jawTip) - hinge);
        col = mix(col, float3(0.40, 0.09, 0.12), wpFill(wpTaperD(f, hinge, mid, 0.020, 0.40 * length(lip - jawTip)), aa));
        float2 tq = wpTurn(f - hinge - 0.125 * jawDir, -jawA) - float2(0.0, 0.034);
        col = wpPaint(col, float3(1.0, 0.45, 0.52), wpEllD(tq, float2(0.0), float2(0.078, 0.024)), aa);
        float teeth = wpSegD(f, float2(0.195, -0.126), float2(0.318, -0.106)) - 0.017;
        col = mix(col, float3(1.0, 0.97, 0.88) * (0.80 + 0.20 * smoothstep(-0.6, 0.2, cos(f.x * 190.0))), wpFill(teeth, aa));
    }
    col = wpPaint(col, mix(dark, pale, 0.38), wpTaperD(f, hinge + float2(0.0, -0.012), jawTip + float2(0.0, -0.004), 0.050, 0.032), aa);

    // Skull and dark muzzle, with a pale patch around the eye.
    float2 eye = float2(0.125, 0.062);
    float skull = wpEllD(f, float2(0.055, 0.020), float2(0.172, 0.152));
    float head = wpBlend(skull, wpTaperD(f, float2(0.15, -0.035), float2(0.31, -0.042), 0.094, 0.066), 0.05);
    float3 face = mix(fur, dark, smoothstep(0.17, 0.31, f.x));
    face = mix(face, pale, 0.65 * (1.0 - smoothstep(0.04, 0.10, length(f - eye))));
    col = wpPaint(col, face, head, aa);
    float curl = max(abs(length(f - float2(0.150, -0.078)) - 0.036) - 0.0060, max(f.x - 0.150, f.y + 0.078));
    col = mix(col, ink, (1.0 - open) * wpFill(max(curl, head + 0.004), aa));
    col = wpPaint(col, ink, wpEllD(f, float2(0.368, -0.012), float2(0.040, 0.035)), aa);
    col = mix(col, float3(1.0), 0.55 * wpFill(wpEllD(f, float2(0.362, 0.004), float2(0.015, 0.007)), aa));

    // Eye: follows the axolotl, blinks, and shuts into a happy arc for the laugh.
    float lid = (1.0 - 0.92 * wpPulse(fract(t / 5.0 + 0.3), 0.0, 0.05, 0.02)) * (1.0 - s.laugh);
    float white = wpEllD(f, eye, float2(0.043, 0.047 * max(lid, 0.02)));
    col = mix(col, ink, wpFill(white - 0.008, aa) * step(0.05, lid));
    col = mix(col, float3(1.0, 0.98, 0.93), wpFill(white, aa) * step(0.05, lid));
    float2 look = wpTurn(gaze, -pose.angle);
    float2 pupil = eye + 0.014 * look;
    col = mix(col, ink, wpFill(max(length(f - pupil) - 0.026, white + 0.002), aa) * step(0.05, lid));
    col = mix(col, float3(1.0), wpFill(max(length(f - pupil - float2(-0.008, 0.010)) - 0.008, white + 0.002), aa) * step(0.3, lid));
    float arc = max(abs(length(f - eye + float2(0.0, 0.020)) - 0.040) - 0.0075, eye.y - 0.012 - f.y);
    col = mix(col, ink, max(s.laugh, 1.0 - step(0.05, lid)) * wpFill(arc, aa));
    col = mix(col, dark, wpFill(wpSegD(f, eye + float2(-0.035, 0.068), eye + float2(0.035, 0.072 + 0.02 * happy)) - 0.0075, aa));

    // Near ear: round, with a pink hollow, flicking now and then.
    float2 e = wpTurn(f - float2(-0.030, 0.115), 0.30 - 0.5 * flick);
    col = wpPaint(col, fur * 0.92, wpEllD(e, float2(0.0, 0.068), float2(0.078, 0.100)), aa);
    return mix(col, float3(0.80, 0.50, 0.44), wpFill(wpEllD(e, float2(0.004, 0.066), float2(0.045, 0.066)), aa));
}

// Reeds at one edge of the pond, rooted in the bed and standing through the
// surface; returns coverage in x and the cattail heads in y.
static float2 wpReeds(float2 q, float cx, float t, float aa, float seed) {
    float2 cover = float2(0.0);
    if (abs(q.x - cx) > 0.17 || q.y > 0.37) return cover;
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float h = hash21(float2(fi, seed)), k = fract(h * 7.7);
        float top = 0.13 + 0.20 * h;
        float u = clamp((q.y + 0.47) / (top + 0.47), 0.0, 1.0);
        float lift = clamp(q.y / top, 0.0, 1.0);          // only the part in the air sways
        float x = cx + (fi - 2.5) * 0.036 + 0.014 * (k - 0.5) + 0.06 * (k - 0.5) * u * u
                + 0.016 * sin(wpTau * t / 5.0 + fi * 1.3) * lift * lift;
        cover.x = max(cover.x, wpFill(max(abs(q.x - x) - mix(0.0055, 0.0022, u), q.y - top), aa));
        if (h > 0.45) {
            float2 c = float2(q.x - x, q.y - top + 0.055);
            cover.y = max(cover.y, wpFill(length(float2(c.x, max(abs(c.y) - 0.022, 0.0))) - 0.0095, aa));
        }
    }
    return cover;
}

float3 shade(float2 p, float time, float2 pixel) {
    float px = max(fwidth(p.y), 1e-5);
    float halfWidth = max(pixel.x * px - p.x, 0.1);
    float fit = clamp(halfWidth / 0.62, 0.5, 1.0);      // shrinks the scene on displays narrower than 5:4
    float2 q = p / fit;
    float aa = 1.25 * px / fit;
    float wide = halfWidth / fit;
    float t = fmod(max(time, 0.0), wpWrap);
    float c = fmod(t + wpLead, wpVisit);
    WpStory story = wpStoryAt(c);

    // Both characters are placed once, so each can watch the other.
    float2 axo = wpAxolotlAt(t);
    float2 drift = (wpAxolotlAt(t + 0.25) - wpAxolotlAt(t - 0.25)) * 2.0;
    float interest = smoothstep(6.0, 9.5, c) * (1.0 - smoothstep(19.0, 23.0, c));
    WpPose pose = wpHyenaPose(t, story, interest);
    float2 hyenaEye = wpHyenaAt + wpHyenaSize * (pose.head + wpTurn(float2(0.125, 0.062), pose.angle));

    float wl = wpWaterline(q.x, t, c);
    float under = wl - q.y;
    float3 col;
    if (under < 0.0) {
        col = wpLand(q, t, aa, wide);
        float2 m = (q - wpHyenaAt) / wpHyenaSize;
        col = mix(col, col * float3(0.50, 0.40, 0.36), 0.60 * (1.0 - smoothstep(0.5, 1.0, length((m - float2(0.03, 0.0)) / float2(0.66, 0.05)))));
        col = wpHyena(col, m, aa / wpHyenaSize, t, story, pose, normalize(axo - hyenaEye));
        col = wpShoreFront(col, q, t, aa);
    } else {
        col = wpPond(q, under, t, aa);
        col = wpShoal(col, q, under, t, aa, wide);
        // Far row of water grass, then lily stems curving down to the bed.
        float2 weed = wpWeed(q, -0.335, 0.030, 0.085, t, 3.0, aa);
        col = mix(col, wpWet(mix(float3(0.10, 0.42, 0.26), float3(0.30, 0.62, 0.30), weed.y), under + 0.25, q.x), 0.85 * weed.x);
        for (int i = 0; i < 3; ++i) {
            float x0 = i == 0 ? 0.33 : (i == 1 ? 0.47 : -0.56);
            if (abs(q.x - x0 - (i == 2 ? -0.035 : 0.030)) > 0.05) continue;
            float u = clamp(under / 0.44, 0.0, 1.0);
            float x = x0 + (i == 2 ? -0.07 : 0.06) * u * u + 0.006 * sin(wpTau * t / 6.0 + u * 5.0 + float(i) * 2.0) * u * (1.0 - u) * 4.0;
            col = mix(col, wpWet(float3(0.30, 0.56, 0.28), under, q.x), wpFill(abs(q.x - x) - 0.0026, aa) * step(q.y, wl) * step(wpBedY(q.x) - 0.01, q.y));
        }
    }

    // Reeds stand through the surface at both edges of the frame.
    float2 reeds = max(wpReeds(q, -(wide - 0.085), t, aa, 3.0), wpReeds(q, wide - 0.075, t, aa, 9.0));
    if (reeds.x + reeds.y > 0.0) {
        float3 stalk = mix(float3(0.42, 0.46, 0.16), float3(0.70, 0.66, 0.26), smoothstep(0.0, 0.25, q.y));
        float3 head = float3(0.40, 0.22, 0.11);
        if (under > 0.0) { stalk = wpWet(float3(0.22, 0.46, 0.24), under, q.x); head = stalk; reeds.x *= 0.62; }
        col = mix(col, stalk, reeds.x);
        col = mix(col, head, reeds.y);
    }

    // The axolotl, nearest the lens: its body streams out behind the way it
    // swims and dangles when it stops to look up.
    float facing = mix(clamp(4.0 * cos(wpTau * t / 60.0), -1.0, 1.0), clamp(drift.x / 0.02, -1.0, 1.0), smoothstep(0.004, 0.012, abs(drift.x)));
    float dangle = smoothstep(10.0, 11.4, c) * (1.0 - smoothstep(19.2, 20.6, c));
    float2 trail = normalize(float2(-facing * (1.0 - dangle), -0.16 - 1.2 * dangle));
    float turn = story.roll + 0.22 * clamp(drift.x / 0.06, -1.0, 1.0) * (1.0 - dangle);
    float joy = wpPulse(c, 16.3, 19.6, 0.5);
    float2 middle = 0.55 * trail;                       // it rolls about the middle of its body
    float2 am = wpTurn(q - axo - wpAxolotlSize * middle, -turn) / wpAxolotlSize + middle;
    float2 view = wpTurn(normalize(hyenaEye - axo), -turn);
    float3 behind = col;
    col = wpAxolotl(col, am, aa / wpAxolotlSize, t, trail, joy, view);
    if (under > 0.0) col = mix(behind, col, 0.92);      // a little water between it and the lens

    if (under > 0.0) {
        // Front of the pond: a lip of sand, stones and tall water grass.
        float bed = wpBedY(q.x);
        for (int i = 0; i < 3 && q.y < -0.31; ++i) {
            float2 at = i == 0 ? float2(-0.40, 0.0) : (i == 1 ? float2(0.20, 0.0) : float2(0.62, 0.0));
            float2 size = i == 0 ? float2(0.085, 0.050) : (i == 1 ? float2(0.060, 0.036) : float2(0.105, 0.058));
            if (abs(q.x - at.x) > size.x + 0.02) continue;
            at.y = wpBedY(at.x) + 0.35 * size.y;
            float d = wpEllD(q, at, size) + 0.006 * (noise2(q * 40.0 + float(i) * 9.0) - 0.5);
            float3 stone = mix(float3(0.50, 0.50, 0.50), float3(0.86, 0.84, 0.74), smoothstep(-0.5, 0.9, (q.y - at.y) / size.y));
            stone = mix(stone, float3(0.42, 0.66, 0.30), smoothstep(0.35, 0.75, (q.y - at.y) / size.y + 0.5 * noise2(q * 25.0)) * 0.8);
            col = mix(col, wpWet(stone * (0.76 + 0.24 * smoothstep(0.0, 0.02, -d)), 0.0, q.x), wpFill(d, aa));
        }
        if (q.y < bed + aa) {
            float drop = bed - q.y;
            float3 sand = mix(float3(1.0, 0.93, 0.66), float3(0.84, 0.70, 0.46), smoothstep(0.0, 0.07, drop));
            sand *= 0.92 + 0.16 * noise2(q * float2(120.0, 160.0));
            float2 pg = q * float2(40.0, 60.0);
            float2 pid = floor(pg);
            float pebble = length((fract(pg) - 0.5 - 0.5 * (float2(hash21(pid + 5.0), hash21(pid + 17.0)) - 0.5)) / float2(40.0, 60.0));
            sand = mix(sand, mix(float3(0.50, 0.44, 0.38), float3(0.86, 0.80, 0.70), hash21(pid + 3.0)), step(0.66, hash21(pid + 29.0)) * wpFill(pebble - 0.0045, aa) * smoothstep(0.004, 0.012, drop));
            col = mix(col, mix(sand, wpWet(sand, 0.0, q.x), 0.55), wpFill(q.y - bed, aa));
        }
        float2 weed = wpWeed(q, wpBedY(q.x) - 0.008, 0.042, 0.19, t, 11.0, aa);
        col = mix(col, wpWet(mix(float3(0.12, 0.46, 0.22), float3(0.48, 0.78, 0.30), weed.y), under * 0.7, q.x), weed.x);

        // Bubbles: two slow strings from the bed, and a burst from the laughing axolotl.
        for (int i = 0; i < 14; ++i) {
            float fi = float(i);
            float2 at;
            float r;
            if (i < 8) {
                float vent = i < 4 ? -0.50 : 0.37;
                if (abs(q.x - vent) > 0.025) continue;
                float rise = fract(t / 8.0 + fi * 0.25 + (i < 4 ? 0.0 : 0.11));
                at = float2(vent + 0.012 * sin(rise * 19.0 + fi * 2.0), -0.43 + rise * 0.45);
                r = 0.0040 + 0.0030 * hash21(float2(fi, 51.0));
            } else {
                float age = c - 16.3 - 0.33 * (fi - 8.0);
                if (age <= 0.0 || age > 5.0 || abs(q.x - wpMeet.x) > 0.09) continue;
                float2 from = wpAxolotlAt(t - age);
                at = from + float2(0.014 * sin(age * 6.0 + fi * 2.3) + 0.010 * (fi - 10.5), 0.035 + 0.085 * age);
                r = 0.0050 + 0.0045 * hash21(float2(fi, 53.0));
            }
            if (at.y > wl - r) continue;
            float d = length(q - at);
            col = mix(col, float3(0.86, 1.0, 0.97), 0.22 * wpFill(d - r, aa));
            col = mix(col, float3(0.90, 1.0, 0.98), 0.85 * wpFill(abs(d - r) - 0.0011, aa));
            col = mix(col, float3(1.0), 0.9 * wpFill(length(q - at - r * float2(-0.35, 0.40)) - 0.22 * r, aa));
        }

        // Motes drifting on a lattice that repeats every 64 cells.
        float2 mq = q * 20.0 + 64.0 * fract(t / wpWrap * float2(2.0, -3.0));
        float2 mid = floor(mq);
        float2 mh = hdVoronoiHash22(mid - 64.0 * floor(mid / 64.0));
        float mote = smoothstep(0.075, 0.0, length(mq - mid - 0.2 - 0.6 * mh)) * step(0.80, mh.x * 0.6 + mh.y * 0.4 + 0.15);
        col += float3(0.30, 0.34, 0.26) * mote * smoothstep(0.0, 0.03, under);
    }

    // Lily pads float on the line, one with a lotus.
    for (int i = 0; i < 3; ++i) {
        float x0 = i == 0 ? 0.33 : (i == 1 ? 0.47 : -0.56);
        if (abs(q.x - x0) > 0.07 || abs(q.y) > 0.07) continue;
        float2 l = q - float2(x0, wpWaterline(x0, t, c));
        if (i == 1) {
            for (int k = 0; k < 5; ++k) {
                float lean = (float(k) - 2.0) * 0.42;
                float order = abs(float(k) - 2.0);
                float2 pq = wpTurn(l - float2(0.0, 0.004), -lean) - float2(0.0, 0.017);
                col = mix(col, mix(float3(1.0, 0.90, 0.93), float3(0.97, 0.50, 0.67), order * 0.5), wpFill(wpEllD(pq, float2(0.0), float2(0.0085, 0.019)), aa));
            }
        }
        float pad = wpEllD(l, float2(0.0, 0.0015), float2(0.050, 0.0058));
        col = mix(col, under > 0.0 ? float3(0.13, 0.36, 0.24) : float3(0.44, 0.62, 0.22), wpFill(pad, aa));
    }

    // The meniscus on the lens: a dark band under a bright line.
    float line = q.y - wl;
    col = mix(col, float3(0.05, 0.32, 0.38), 0.50 * wpFill(abs(line + 0.0040) - 0.0040, aa));
    col = mix(col, float3(0.93, 1.0, 0.97), 0.90 * wpFill(abs(line) - 0.0013, aa));

    if (under < 0.0) {
        // A heart rises from the kiss, and the laugh is spelled out.
        float2 kiss = wpHyenaAt + wpHyenaSize * float2(0.90, 0.06);     // the tip of the hyena's nose at the bottom of its bow
        float beat = c - 13.0;
        if (beat > 0.0 && beat < 3.6) {
            float size = 0.022 * smoothstep(0.0, 0.35, beat) * (1.0 + 0.10 * sin(wpTau * beat * 1.5));
            float2 hq = (q - kiss - float2(0.065 + 0.012 * sin(beat * 2.4), 0.045 + 0.055 * beat)) / max(size, 1e-4);
            col = mix(col, float3(1.0, 0.33, 0.47), (1.0 - smoothstep(2.6, 3.6, beat)) * wpHeart(hq, aa / max(size, 1e-4)));
        }
        float2 spark = (q - kiss) / 0.05;
        float flash = wpPulse(c, 12.85, 13.45, 0.2);
        float star = max(0.0, 1.0 - 9.0 * abs(spark.x) * abs(spark.y)) * (1.0 - smoothstep(0.3, 1.0, length(spark)));
        col = wpScreen(col, float3(1.0, 0.96, 0.75) * flash * star);
        for (int i = 0; i < 3; ++i) {
            float fi = float(i);
            float age = c - 16.7 - 0.85 * fi;
            if (age <= 0.0 || age > 1.9) continue;
            float size = 0.036 + 0.006 * fi;
            float2 from = wpHyenaAt + wpHyenaSize * float2(0.86, 1.13);
            float2 hq = wpTurn(q - from - float2(0.045 + 0.095 * fi + 0.015 * age, 0.012 * fi - 0.055 + 0.022 * age), 0.22 - 0.34 * fmod(fi, 2.0)) / (size * smoothstep(0.0, 0.25, age));
            float d = wpHaD(hq) * size;
            float fade = 1.0 - smoothstep(1.3, 1.9, age);
            col = mix(col, float3(0.42, 0.20, 0.12), fade * wpFill(d - 0.0084, aa));
            col = mix(col, float3(1.0, 0.96, 0.80), fade * wpFill(d - 0.0048, aa));
        }
    }

    // Soft vignette, a little paper grain and dither; then convert to linear.
    col *= 1.0 - 0.20 * smoothstep(0.55, 1.40, length(p / float2(halfWidth, 0.5)));
    col *= 0.975 + 0.05 * noise2(q * 150.0);
    col += (hash21(pixel) - 0.5) / 255.0;
    return pow(max(col, 0.0), float3(2.2));
}
