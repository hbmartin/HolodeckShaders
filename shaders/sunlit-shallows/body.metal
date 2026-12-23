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

// Sunlit Shallows: original Holodeck implementation; inspired by the Ghostty underwater/water shaders
// (no code copied). Voronoi adapted from SwiftShaders (MIT, Copyright (c) 2024 Muhittin Camdali,
// https://github.com/muhittincamdali/SwiftShaders, commit 4acb3a91).
// Every animation wraps on its own period (caustics 18 s, swell 40 s, focus 240 s, rays 600 s,
// marine snow 1280 s), so the scene stays precise at large times.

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

// Caustic net: union of two warped Voronoi edge networks (F2 - F1) with soft exponential line
// profiles; line width never drops below a pixel (fwidth), and sub-pixel lines fade instead of aliasing.
float hdShallowsCaustics(float2 q, float phase) {
    q += 0.30 * float2(sin(q.y * 1.3 + phase), sin(q.x * 1.1 - phase))
       + 0.18 * float2(sin(q.y * 2.9 - 2.0 * phase + 1.0), sin(q.x * 3.1 + 2.0 * phase));
    float2 a = hdVoronoiF1F2(q, phase, 0.9);
    float2 b = hdVoronoiF1F2(q * 1.37 + float2(3.7, 1.9), 1.3 - phase, 0.9);
    float ea = a.y - a.x, eb = b.y - b.x;
    float wa = max(0.05, fwidth(ea)), wb = max(0.05, fwidth(eb));
    float la = exp(-ea / wa) * (0.05 / wa), lb = exp(-eb / wb) * (0.05 / wb);
    return max(la, lb) + 0.6 * la * lb;
}

float3 shallowsBackground(float2 p, float t, float2 pixel) {
    const float loop = 6.2831853 / 0.35;                 // caustic phase loop (rad / speed)
    float phase = 6.2831853 * fract(t / loop);

    // Open water: dim blue depths below, bright green-cyan toward the surface.
    float up = smoothstep(-0.5, 0.5, p.y);
    float3 water = mix(float3(0.002, 0.016, 0.030), float3(0.010, 0.120, 0.150), up * up);
    water += float3(0.020, 0.110, 0.110) * smoothstep(0.15, 0.48, p.y);

    // Rippled surface seen from below: a bright plane receding toward the top edge.
    float swell = 6.2831853 * fract(t / 40.0);
    float ys = 0.405 + 0.010 * sin(p.x * 7.0 + swell) + 0.006 * sin(p.x * 17.0 - 2.0 * swell + 1.3);
    float aa = fwidth(p.y) * 1.5;
    float surface = smoothstep(ys - aa, ys + aa, p.y);
    float3 col = water;
    if (p.y > ys - 0.02) {
        float zs = 0.12 / max(p.y - 0.30, 0.02);
        float2 sq = float2(p.x * zs, zs) * 11.0;
        float rip = sin(sq.x * 1.7 + sin(sq.y * 1.3 + swell) * 1.5 + swell) * sin(sq.y * 2.3 - swell + sin(sq.x * 0.9));
        float glint = smoothstep(0.55, 1.0, rip);
        float3 sky = float3(0.22, 0.50, 0.50) * (0.8 + 0.25 * smoothstep(0.42, 0.5, p.y)) + float3(0.30, 0.45, 0.40) * glint;
        col = mix(water, sky, surface);
    }
    col += float3(0.25, 0.45, 0.42) * exp(-abs(p.y - ys) * 60.0) * (1.0 - surface * 0.5);   // bright edge

    // Sandy floor in perspective below the horizon, lit by caustics and fogged with distance.
    const float horizon = 0.04;
    if (p.y < horizon - 0.002) {
        float z = 0.22 / (horizon - p.y);
        float2 fq = float2(p.x * z, z) * 5.0;
        float fog = exp(-z * 0.55);
        float sand = 0.85 + 0.15 * noise2(fq * 3.0);
        float3 floorCol = float3(0.075, 0.090, 0.065) * sand;
        float slow = 6.2831853 * fract(t / 240.0);
        float focus = 0.45 + 1.1 * noise2(fq * 0.45 + 3.0 * float2(cos(slow), sin(slow)));
        float c = hdShallowsCaustics(fq, phase) * focus;
        floorCol += float3(0.22, 0.34, 0.26) * c;
        col = mix(col, floorCol, fog);
    }

    // Light shafts from above, strongest near the surface.
    float rays = hdGodRays(p, float2(0.25, 1.4), t);
    col += float3(0.10, 0.22, 0.20) * rays * smoothstep(-0.55, 0.42, p.y) * (1.0 - surface);

    // Marine snow: two layers slowly sinking and drifting on 64-cell periodic lattices (loop 1280 s).
    float snowPhase = fract(t / 1280.0);
    for (int i = 0; i < 2; ++i) {
        float layer = float(i);
        float2 q = p * (16.0 + 10.0 * layer) + 64.0 * fract(snowPhase * 4.0 * (1.0 + layer) * float2(1.0, 2.0)) + layer * 17.0;
        float2 cell = floor(q);
        float2 h = hdVoronoiHash22(cell - 64.0 * floor(cell / 64.0) + layer * 64.0);
        float2 o = 0.2 + 0.6 * h;
        float r = length(q - cell - o);
        float speck = smoothstep(0.07, 0.0, r) * step(0.82, h.x * 0.6 + h.y * 0.4 + 0.15);
        col += float3(0.10, 0.16, 0.15) * speck * (0.5 + 0.5 * up) * (1.0 - surface);
    }
    return col;
}


// Original Holodeck character additions: analytic, softly shaded cutout geometry.
// Runtime has no pointer input: an automatic camera drift approximates angle changes.
float ssSegment(float2 p, float2 a, float2 b) {
    float2 e = b-a;
    return length(p-a-e*clamp(dot(p-a,e)/max(dot(e,e),1e-8),0.0,1.0));
}
float ssTriangle(float2 p, float2 a, float2 b, float2 c) {
    float2 e0=b-a, e1=c-b, e2=a-c;
    float2 v0=p-a, v1=p-b, v2=p-c;
    float k0=e0.x*v0.y-e0.y*v0.x;
    float k1=e1.x*v1.y-e1.y*v1.x;
    float k2=e2.x*v2.y-e2.y*v2.x;
    bool inside=(k0>=0.0 && k1>=0.0 && k2>=0.0) || (k0<=0.0 && k1<=0.0 && k2<=0.0);
    return min(ssSegment(p,a,b),min(ssSegment(p,b,c),ssSegment(p,c,a)))*(inside?-1.0:1.0);
}
void ssPaint(thread float3 &col, float d, float aa, float3 ink) {
    col=mix(col,ink,1.0-smoothstep(-aa,aa,d));
}
void ssOval(thread float3 &col, float2 p, float2 center, float2 radius, float aa, float3 ink) {
    float2 q=(p-center)/radius;
    float d=(length(q)-1.0)*min(radius.x,radius.y);
    float z=sqrt(max(0.0,1.0-dot(q,q)));
    float light=0.62+0.30*z+0.16*clamp(q.y-q.x*0.4,-1.0,1.0);
    ssPaint(col,d,aa,ink*light);
}
float3 ssShark(float3 col, float2 p, float t, float aa) {
    float route=6.2831853*fract(t/28.0);
    float beat=6.2831853*fract(t/1.4);
    float2 center=float2(0.23*sin(route),0.17+0.035*sin(route*2.0));
    float2 q=(p-center)/0.62;
    // Foreshortening while turning at either end of a gentle oval swim route.
    float heading=cos(route);
    q.x/=copysign(max(abs(heading),0.23),heading);
    float a=aa/(0.62*max(abs(heading),0.23));
    q.y+=0.012*sin(q.x*10.0-beat);
    float tail=0.045*sin(beat);
    float3 blue=float3(0.24,0.43,0.48);
    ssPaint(col,ssTriangle(q,float2(-0.22,0),float2(-0.40,0.15+tail),float2(-0.35,-0.12+tail)),a,blue*0.75);
    ssPaint(col,ssTriangle(q,float2(-0.08,0.035),float2(-0.025,0.19),float2(0.075,0.035)),a,blue*0.85);
    ssPaint(col,ssTriangle(q,float2(-0.015,-0.02),float2(-0.13,-0.15),float2(0.13,-0.045)),a,blue*0.65);
    ssOval(col,q,float2(0,0),float2(0.27,0.078),a,blue);
    // Tapered snout, pale belly, swept near pectoral fin.
    ssPaint(col,ssTriangle(q,float2(0.14,0.06),float2(0.32,-0.018),float2(0.12,-0.064)),a,blue);
    float belly=ssTriangle(q,float2(-0.20,-0.034),float2(0.30,-0.022),float2(0.06,-0.073));
    ssPaint(col,belly,a,float3(0.58,0.69,0.64));
    ssPaint(col,ssTriangle(q,float2(0.015,-0.02),float2(-0.11,-0.135),float2(0.105,-0.04)),a,blue*0.87);
    for(int i=0;i<3;++i) {
        float x=0.09-float(i)*0.025;
        ssPaint(col,ssSegment(q,float2(x,0.018),float2(x-0.012,-0.03))-0.002,a,blue*0.35);
    }
    ssPaint(col,ssSegment(q,float2(0.20,-0.029),float2(0.278,-0.025))-0.002,a,float3(0.06,0.12,0.13));
    ssOval(col,q,float2(0.203,0.018),float2(0.009),a,float3(0.018,0.035,0.04));
    ssOval(col,q,float2(0.201,0.021),float2(0.0025),a,float3(0.9));
    return col;
}
float3 ssPotato(float3 col, float2 p, float t, float aa) {
    float walk=6.2831853*fract(t/1.8);
    float route=6.2831853*fract(t/36.0);
    float2 center=float2(0.17*sin(route)-0.06,-0.255);
    float2 q=(p-center)/0.62;
    float a=aa/0.62;
    // Contact shadow stays on the sand while the torso bobs with each step.
    float shadow=exp(-dot((q-float2(0,-0.165))/float2(0.16,0.018),(q-float2(0,-0.165))/float2(0.16,0.018)));
    col*=1.0-0.42*shadow;
    float bob=0.008*cos(2.0*walk);
    float2 b=q-float2(0,bob);
    float3 glove=float3(0.78,0.87,0.79), skin=float3(0.59,0.32,0.12);
    for(int i=0;i<2;++i) {
        float side=i==0?-1.0:1.0;
        float stride=sin(walk+float(i)*3.14159265);
        float2 hip=float2(side*0.045,-0.075);
        float2 foot=float2(side*0.063+0.028*stride,-0.146+0.020*max(0.0,cos(walk+float(i)*3.14159265)));
        ssPaint(col,ssSegment(b,hip,foot)-0.012,a,skin*0.85);
        ssOval(col,b,foot,float2(0.047,0.024),a,float3(0.08,0.25,0.58));
        float2 hand=float2(side*(0.135+0.009*stride),-0.005+side*0.024*sin(walk));
        ssPaint(col,ssSegment(b,float2(side*0.073,0.04),hand)-0.009,a,glove*0.7);
        ssOval(col,b,hand,float2(0.025,0.031),a,glove);
        ssOval(col,b,hand+float2(-side*0.018,0.006),float2(0.013,0.016),a,glove);
    }
    float2 body=b;
    body.x*=1.0+0.12*sin(b.y*17.0);
    float grain=0.96+0.04*noise2(body*250.0);
    ssOval(col,body,float2(0),float2(0.09,0.125),a,skin*grain);
    // Ears, white eyes and pupils, detachable orange nose, moustache and grin.
    for(int i=0;i<2;++i) {
        float side=i==0?-1.0:1.0;
        ssOval(col,b,float2(side*0.087,0.032),float2(0.018,0.032),a,float3(0.74,0.36,0.24));
        ssOval(col,b,float2(side*0.031,0.052),float2(0.024,0.033),a,float3(0.95,0.95,0.81));
        ssOval(col,b,float2(side*0.031+0.005,0.05),float2(0.010,0.016),a,float3(0.035,0.055,0.05));
        ssPaint(col,ssSegment(b,float2(side*0.013,0.093),float2(side*0.052,0.096))-0.006,a,float3(0.07,0.035,0.015));
    }
    ssOval(col,b,float2(0,-0.05),float2(0.040,0.023),a,float3(0.25,0.035,0.018));
    ssOval(col,b,float2(0,-0.041),float2(0.029,0.008),a,float3(0.95,0.88,0.65));
    ssOval(col,b,float2(-0.023,-0.014),float2(0.031,0.013),a,float3(0.085,0.041,0.015));
    ssOval(col,b,float2(0.023,-0.014),float2(0.031,0.013),a,float3(0.085,0.041,0.015));
    ssOval(col,b,float2(0,0.012),float2(0.029,0.031),a,float3(0.93,0.36,0.075));
    ssOval(col,b,float2(0,0.128),float2(0.062,0.047),a,float3(0.055,0.065,0.065));
    ssPaint(col,ssSegment(b,float2(-0.081,0.109),float2(0.081,0.109))-0.009,a,float3(0.055,0.065,0.065));
    return col;
}

float3 shade(float2 p, float t, float2 pixel) {
    // Template shade interface retained. Single-pass parallax camera approximation;
    // the uniform contract supplies time, resolution and no touch state.
    float camera=6.2831853*fract(t/48.0);
    float tilt=0.012*sin(camera);
    float2 view=float2(p.x*cos(tilt)-p.y*sin(tilt),p.x*sin(tilt)+p.y*cos(tilt));
    view=view*(1.0+0.018*sin(camera))+float2(0.018*sin(camera),0.008*cos(camera));
    float aa=max(length(fwidth(view)),0.0004);
    float3 col=shallowsBackground(view,t,pixel);
    col=ssShark(col,view,t,aa);
    col=ssPotato(col,view,t,aa);
    // Small air bubbles pass in front of the characters and catch the sun.
    for(int i=0;i<5;++i) {
        float fi=float(i);
        float rise=fract(t/7.0+fi*0.213);
        float2 pos=float2(0.23+0.018*sin(rise*9.0+fi),-0.3+rise*0.65);
        float r=0.004+fi*0.0007;
        float d=abs(length(view-pos)-r)-0.0007;
        ssPaint(col,d,aa,float3(0.33,0.61,0.59));
    }
    return col;
}
