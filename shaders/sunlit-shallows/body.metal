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
// Original Holodeck revision: naturalistic analytic shark that dives and swallows the potato man whole.
// Staged on a 24-second clock; no textures, interaction or persistent state.
float ssStory(float t) { return 24.0*fract(t/24.0); }
float2 ssPotatoCenter(float t) {
    float route=6.2831853*fract(t/36.0);
    return float2(0.17*sin(route)+0.18,-0.255);
}
float2 ssSharkCenter(float t) {
    float c=ssStory(t);
    // Glide in from the left (starting off screen at second 19 of the previous loop), always moving forward.
    float s=c<19.0 ? c+5.0 : c-19.0;
    float ease=max(0.0,1.0-s*0.1);
    float2 cruise=float2(-0.40-2.0*ease*ease,0.17+0.025*sin(c*0.5235988));
    float dive=smoothstep(4.0,9.0,c)*(1.0-smoothstep(12.0,16.0,c));
    // Arrive just short of the potato, then lunge onto it as the jaws open.
    float lunge=smoothstep(9.0,10.4,c);
    float2 intercept=ssPotatoCenter(t)+float2(-0.2475-0.075*(1.0-lunge),0.0576);
    float2 center=mix(cruise,intercept,dive);
    // Swim off to the right with the meal; the return trip starts off screen.
    if(c<19.0) center.x+=2.1*smoothstep(12.5,19.0,c);
    return center;
}
// The body pitches with the swim direction: nose down in the dive, nose up on the way out.
float ssSharkPitch(float t) {
    float2 v=(ssSharkCenter(t+0.2)-ssSharkCenter(t-0.2))*2.5;
    return clamp(0.75*atan2(v.y,abs(v.x)+0.16),-0.30,0.30);
}
float2 ssSharkLocal(float2 p, float t) {
    float pitch=ssSharkPitch(t);
    float2 d=(p-ssSharkCenter(t))/0.9;
    float sn=sin(pitch), cs=cos(pitch);
    return float2(d.x*cs+d.y*sn,d.y*cs-d.x*sn);
}
float2 ssSharkMouth(float t) {
    float pitch=ssSharkPitch(t);
    float sn=sin(pitch), cs=cos(pitch);
    float2 m=float2(0.275,-0.064);
    return ssSharkCenter(t)+0.9*float2(m.x*cs-m.y*sn,m.x*sn+m.y*cs);
}
float ssGape(float t) {
    float c=ssStory(t);
    return smoothstep(7.8,9.3,c)*(1.0-smoothstep(11.2,12.0,c));
}
// Jaw in profile: the lower jaw swings down from a hinge behind the mouth corner. `front` repaints
// only the parts that sit in front of whatever is inside the mouth.
void ssJaw(thread float3 &col, float2 q, float a, float gape, bool front) {
    float swing=0.62*gape;
    float2 hinge=float2(0.185,-0.046), upper=float2(0.326,-0.028);
    float2 tip=hinge+float2(0.122*cos(swing)+0.010*sin(swing),0.010*cos(swing)-0.122*sin(swing));
    float2 eu=normalize(upper-hinge), el=normalize(tip-hinge);
    float2 nu=float2(eu.y,-eu.x), nl=float2(-el.y,el.x);
    // Tapered lower jaw, rooted inside the throat and shaded like the belly.
    float2 ja=hinge+float2(0.012,-0.026), jb=tip+float2(-0.006,-0.010);
    float along=clamp(dot(q-ja,jb-ja)/dot(jb-ja,jb-ja),0.0,1.0);
    float jaw=length(q-ja-(jb-ja)*along)-mix(0.020,0.010,along);
    ssPaint(col,jaw,a,float3(0.44,0.49,0.45)*(0.75+1.5*clamp(q.y+0.2,0.0,0.2)));
    if(!front) {
        float cavity=ssTriangle(q,hinge,upper,tip);
        ssPaint(col,cavity,a,mix(float3(0.05,0.012,0.018),float3(0.21,0.06,0.065),smoothstep(0.19,0.32,q.x)));
        ssPaint(col,ssSegment(q,hinge,upper)-0.0035,a,float3(0.42,0.20,0.20));
    }
    ssPaint(col,ssSegment(q,hinge,tip)-0.0035,a,float3(0.40,0.19,0.19));
    float len=0.004+0.016*gape;
    for(int i=0;i<6;++i) {
        float f=0.34+0.115*float(i);
        float2 pu=mix(hinge,upper,f), pl=mix(hinge,tip,f*0.97);
        ssPaint(col,ssTriangle(q,pu-eu*0.0065,pu+eu*0.0065,pu+nu*len-eu*0.003),a,float3(0.88,0.89,0.80));
        ssPaint(col,ssTriangle(q,pl-el*0.0060,pl+el*0.0060,pl+nl*len*0.85-el*0.003),a,float3(0.80,0.83,0.74));
    }
}
float3 ssShark(float3 col, float2 p, float t, float aa) {
    float beat=6.2831853*fract(t/1.65);
    float gape=ssGape(t);
    float3 behind=col;
    float2 q=ssSharkLocal(p,t);
    float a=aa/0.9;
    if(abs(q.x)>0.64 || abs(q.y)>0.3) return col;
    // Lateral flex grows toward the tail; the broad head stays stable during the gulp.
    q.y-=0.032*sin(beat+q.x*7.0)*pow(clamp((0.18-q.x)/0.72,0.0,1.0),2.0);
    float3 slate=float3(0.16,0.235,0.26);
    float3 fin=slate*(0.85+0.20*q.y);
    // Heterocercal crescent tail: long upper lobe, smaller lower lobe, narrow peduncle.
    ssOval(col,q,float2(-0.31,0),float2(0.105,0.027),a,slate);
    float td=ssTriangle(q,float2(-0.36,0),float2(-0.53,0.185),float2(-0.47,0.008));
    td=min(td,ssTriangle(q,float2(-0.36,0),float2(-0.49,-0.12),float2(-0.465,0.015)));
    ssPaint(col,td,a,fin*0.87);
    // Swept first dorsal with a concave trailing edge; smaller second dorsal.
    float dorsal=ssTriangle(q,float2(-0.13,0.07),float2(-0.075,0.24),float2(0.065,0.09));
    dorsal=max(dorsal,-(length(q-float2(0.095,0.235))-0.15));
    ssPaint(col,dorsal,a,fin*(0.92+0.5*q.y));
    ssPaint(col,ssTriangle(q,float2(-0.255,0.025),float2(-0.235,0.082),float2(-0.17,0.038)),a,fin);
    ssPaint(col,ssTriangle(q,float2(0.025,-0.035),float2(-0.16,-0.15),float2(-0.055,-0.03)),a,fin*0.65);
    // Fusiform body profile: narrow tail, full shoulders, rounded conical snout.
    float u=(q.x-0.015)/0.335;
    float h=0.118*sqrt(max(0.0,1.0-u*u))*(0.45+0.55*smoothstep(-0.32,0.06,q.x));
    float mid=0.012*smoothstep(0.12,0.35,q.x);
    float body=max(abs(q.x-0.015)-0.335,abs(q.y-mid)-h);
    float ny=clamp((q.y-mid)/max(h,0.003),-1.0,1.0);
    float3 normal=normalize(float3(0.28*u,ny,sqrt(max(0.0,1.0-ny*ny))));
    float light=0.35+0.65*max(0.0,dot(normal,normalize(float3(-0.3,0.75,0.6))));
    float belly=1.0-smoothstep(-0.52,-0.12+0.06*sin(q.x*23.0),ny);
    float3 skin=mix(slate,float3(0.68,0.72,0.65),belly);
    float grain=noise2(q*340.0);
    skin*=light*(0.97+0.06*grain);
    float highlight=pow(max(0.0,dot(normal,normalize(float3(-0.25,0.5,1.0)))),26.0);
    skin+=float3(0.14,0.20,0.20)*highlight;
    // The same caustic net that lights the sand dapples the shark's back.
    float dapple=hdShallowsCaustics(q*float2(9.0,14.0)+float2(0.0,3.0),6.2831853*fract(t*0.35/6.2831853));
    skin+=float3(0.09,0.15,0.13)*min(dapple,1.5)*smoothstep(-0.25,0.7,ny);
    ssPaint(col,body,a,skin);
    // Five curved gill slits sit behind the eye, clipped to the body profile.
    for(int i=0;i<5;++i) {
        float x=0.11-float(i)*0.023;
        float slit=ssSegment(q,float2(x+0.004,0.045),float2(x-0.008,-0.043))-0.0018;
        slit=min(slit,ssSegment(q,float2(x-0.008,-0.043),float2(x-0.012,-0.056))-0.0014);
        ssPaint(col,max(slit,body),a,float3(0.055,0.095,0.10));
    }
    // Near pectoral fin sweeps back from the shoulder, with a lit leading ridge.
    float pec=ssTriangle(q,float2(0.055,-0.025),float2(-0.16,-0.202),float2(-0.078,-0.04));
    pec=max(pec,-(length(q-float2(-0.21,-0.015))-0.16));
    ssPaint(col,pec,a,slate*(0.78+0.4*(q.y+0.2)));
    ssPaint(col,ssSegment(q,float2(0.048,-0.03),float2(-0.15,-0.193))-0.001,a,slate*1.4);
    // Closed mouth line, cross-faded into the hinged open jaw.
    float open=smoothstep(0.0,0.12,gape);
    float3 shut=col;
    ssPaint(shut,ssSegment(q,float2(0.19,-0.048),float2(0.327,-0.031))-0.0015,a,float3(0.045,0.075,0.078));
    if(open>0.0) ssJaw(col,q,a,gape,false);
    col=mix(shut,col,open);
    ssOval(col,q,float2(0.246,0.033),float2(0.009,0.008),a,float3(0.025,0.036,0.038));
    ssOval(col,q,float2(0.244,0.036),float2(0.0023),a,float3(0.68,0.78,0.77));
    ssOval(col,q,float2(0.313,0.008),float2(0.004,0.002),a,float3(0.055,0.09,0.09));
    // A little water haze seats the shark in the scene.
    return mix(behind,col,0.9);
}
// Teeth and lower jaw repainted over the potato once it is inside the mouth.
float3 ssSharkJawFront(float3 col, float2 p, float t, float aa, float amount) {
    float gape=ssGape(t);
    if(amount<=0.0 || gape<=0.001) return col;
    float2 q=ssSharkLocal(p,t);
    if(q.x<0.12 || q.x>0.40 || abs(q.y+0.06)>0.13) return col;
    float3 front=col;
    ssJaw(front,q,aa/0.9,gape,true);
    return mix(col,front,0.9*amount*smoothstep(0.0,0.12,gape));
}
float3 ssPotato(float3 col, float2 p, float t, float aa) {
    float walk=6.2831853*fract(t/1.8);
    float c=ssStory(t);
    if(c>=11.0 && c<21.5) return col;
    float gulp=c<12.0 ? smoothstep(9.2,11.0,c) : 0.0;
    // After the shark leaves, a fresh potato sprouts from the sand, feet first.
    float sprout=c>=21.5 ? 1.0 : 0.0;
    float size=mix(1.0-gulp,smoothstep(21.5,23.5,c),sprout);
    if(size<0.015) return col;
    float2 home=ssPotatoCenter(t);
    home.y-=0.62*0.165*(1.0-size)*sprout;
    float2 center=mix(home,ssSharkMouth(t),gulp);
    float2 q=(p-center)/(0.62*size);
    float a=aa/(0.62*size);
    // Contact shadow stays on the sand while the torso bobs with each step.
    float shadow=exp(-dot((q-float2(0,-0.165))/float2(0.16,0.018),(q-float2(0,-0.165))/float2(0.16,0.018)));
    col*=1.0-0.42*shadow*(1.0-gulp);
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
    float story=ssStory(t);
    col=ssSharkJawFront(col,view,t,aa,smoothstep(9.9,10.5,story)*(1.0-step(12.2,story)));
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
