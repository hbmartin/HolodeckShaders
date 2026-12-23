// Beagle Brew — original Holodeck café illustration and animation.
// Character and shape helpers adapted from Holodeck's Wagging Workday.
// Changes: tricolor beagles, café aprons, new interior, procedural beverages,
// paired serving choreography and independently scheduled, varying orders.
// Canonical noise/hash are linked through shared/common.metal (Hoskins MIT).

constant float wwTau = 6.2831853;
struct WwDog {
    float3 fur;         // main coat
    float3 trim;        // muzzle, paws and tail tip
    float3 outfit;      // bib and straps
    float2 handL;
    float2 handR;
    float pointedEars;  // 0 floppy, 1 pointed
    float hat;          // 0 hard hat, 1 straw hat, 2 toque
    float patch;        // 1 adds a dark eye patch and dark ears
    float tailSide;     // -1 left, 1 right
    float seed;
};

// Coverage of a shape from its signed distance (negative inside).
static float wwFill(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

static float wwBoxD(float2 p, float2 center, float2 extent, float radius) {
    float2 d = abs(p - center) - extent + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

static float wwSegD(float2 p, float2 a, float2 b) {
    float2 v = b - a, w = p - a;
    return length(w - v * clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0));
}

// Capsule whose radius runs from ra at a to rb at b.
static float wwTaperD(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 v = b - a, w = p - a;
    float t = clamp(dot(w, v) / max(dot(v, v), 1e-7), 0.0, 1.0);
    return length(w - v * t) - mix(ra, rb, t);
}

// First-order distance to an ellipse: its implicit value over the gradient.
static float wwEllD(float2 p, float2 center, float2 radii) {
    float2 e = (p - center) / radii;
    float k = length(e);
    float g = length(e / radii);
    return g > 1e-4 ? (k - 1.0) * k / g : -min(radii.x, radii.y);
}

// Rounded union of two distances; k is the width of the fillet.
static float wwBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float2 wwTurn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Lays a flat colour over col with a soft darker rim just inside its edge.
static float3 wwPaint(float3 col, float3 c, float d, float aa) {
    return mix(col, c * (0.74 + 0.26 * smoothstep(0.0, 0.04, -d)), wwFill(d, aa));
}

static float3 wwDog(float3 col, float2 m, float aa, float ph, WwDog dog) {
    if (abs(m.x) > 0.8 || m.y < -0.06 || m.y > 1.5) return col;
    float3 ink = float3(0.085, 0.04, 0.035);
    float3 spot = float3(0.16, 0.095, 0.075);
    float beat = sin(wwTau * (ph * 240.0 + dog.seed));
    float lift = 0.012 * beat;
    float2 b = m - float2(0.0, lift);
    float2 sm = float2(abs(m.x), m.y);

    // Wagging tail, behind everything else.
    float wag = sin(wwTau * (ph * 780.0 + dog.seed * 3.0));
    float2 t0 = float2(0.12 * dog.tailSide, 0.27 + lift);
    float a1 = 0.70 + 0.35 * wag, a2 = 1.00 + 0.80 * wag;
    float2 t1 = t0 + 0.15 * float2(dog.tailSide * cos(a1), sin(a1));
    float2 t2 = t1 + 0.15 * float2(dog.tailSide * cos(a2), sin(a2));
    float tail = wwBlend(wwTaperD(m, t0, t1, 0.055, 0.048), wwTaperD(m, t1, t2, 0.048, 0.036), 0.03);
    col = wwPaint(col, mix(dog.trim, dog.fur, smoothstep(0.05, 0.11, length(m - t2))), tail, aa);

    // Legs and paws; the feet stay planted while the body bobs.
    col = wwPaint(col, dog.fur, wwTaperD(sm, float2(0.095, 0.30 + lift), float2(0.115, 0.07), 0.085, 0.07), aa);
    col = wwPaint(col, dog.trim, wwEllD(sm, float2(0.13, 0.045), float2(0.095, 0.05)), aa);

    // Torso in a bib with two straps, a pocket and buttons.
    float torso = wwSegD(b, float2(0.0, 0.34), float2(0.0, 0.52)) - 0.165;
    col = wwPaint(col, dog.fur, torso, aa);
    float straps = max(abs(abs(b.x) - 0.088) - 0.025, 0.50 - b.y);
    col = wwPaint(col, dog.outfit, max(torso, min(b.y - 0.56, straps)), aa);
    float pocket = abs(wwBoxD(b, float2(0.0, 0.40), float2(0.058, 0.046), 0.016)) - 0.006;
    col = mix(col, dog.outfit * 0.55, wwFill(max(pocket, torso), aa));
    col = mix(col, float3(1.0, 0.86, 0.40), wwFill(length(float2(abs(b.x) - 0.088, b.y - 0.545)) - 0.017, aa));

    // Arms reach for whatever the paws hold.
    float arms = min(wwSegD(m, float2(-0.135, 0.60 + lift), dog.handL), wwSegD(m, float2(0.135, 0.60 + lift), dog.handR)) - 0.058;
    col = wwPaint(col, dog.fur, arms, aa);
    col = wwPaint(col, dog.trim, min(length(m - dog.handL), length(m - dog.handR)) - 0.066, aa);

    // Head, nodding about the neck; f is relative to its centre.
    float2 f = wwTurn(b - float2(0.0, 0.66), 0.07 * sin(wwTau * (ph * 120.0 + dog.seed * 1.7))) - float2(0.0, 0.19);
    float2 sf = float2(abs(f.x), f.y);
    if (dog.pointedEars > 0.5) {
        col = wwPaint(col, dog.fur * 0.85, wwTaperD(sf, float2(0.14, 0.08), float2(0.275, 0.275), 0.085, 0.022), aa);
        col = mix(col, float3(0.94, 0.48, 0.48), wwFill(wwTaperD(sf, float2(0.16, 0.11), float2(0.255, 0.245), 0.042, 0.008), aa));
    }
    float head = wwEllD(f, float2(0.0), float2(0.215, 0.195));
    col = wwPaint(col, dog.fur, head, aa);
    col = mix(col, spot, dog.patch * wwFill(max(wwEllD(f, float2(-0.098, 0.055), float2(0.088, 0.10)), head + 0.012), aa));
    col = wwPaint(col, dog.trim, wwEllD(f, float2(0.0, -0.07), float2(0.125, 0.095)), aa);

    float blaze = max(wwTaperD(f, float2(0.0, -0.02), float2(0.0, 0.18), 0.050, 0.023), head);
    col = wwPaint(col, dog.trim, blaze, aa);

    // Open smile with a panting tongue, nose, blinking eyes and rosy cheeks.
    float pant = sin(wwTau * (ph * 600.0 + dog.seed * 2.0));
    col = mix(col, ink, wwFill(wwSegD(f, float2(0.0, -0.04), float2(0.0, -0.095)) - 0.007, aa));
    col = mix(col, float3(0.32, 0.03, 0.05), wwFill(max(length(f - float2(0.0, -0.095)) - 0.064, f.y + 0.095), aa));
    float tongue = max(wwEllD(f, float2(0.0, -0.137 - 0.007 * pant), float2(0.034, 0.040 + 0.007 * pant)), f.y + 0.10);
    col = mix(col, float3(1.0, 0.34, 0.42), wwFill(tongue, aa));
    col = mix(col, float3(0.80, 0.16, 0.26), wwFill(max(abs(f.x) - 0.0045, tongue + 0.012), aa));
    col = mix(col, ink, wwFill(wwEllD(f, float2(0.0, -0.03), float2(0.046, 0.033)), aa));
    col = mix(col, float3(1.0), 0.7 * wwFill(wwEllD(f, float2(-0.012, -0.018), float2(0.016, 0.008)), aa));
    float open = 1.0 - 0.88 * smoothstep(0.985, 1.0, sin(wwTau * (ph * 53.0 + dog.seed)));
    col = mix(col, ink, wwFill(length(float2(sf.x - 0.092, (f.y - 0.052) / open)) - 0.031, aa));
    float shine = min(length(f - float2(0.082, 0.064)), length(f - float2(-0.102, 0.064))) - 0.011;
    col = mix(col, float3(1.0), wwFill(shine, aa) * step(0.5, open));
    col = mix(col, float3(1.0, 0.36, 0.40), 0.42 * wwFill(length(float2(sf.x - 0.152, f.y + 0.045)) - 0.034, aa * 3.0));

    // Floppy ears hang in front of the cheeks and swing with the bob.
    if (dog.pointedEars < 0.5) {
        float2 e = wwTurn(sf - float2(0.17, 0.13), -0.30 - 0.10 * beat);
        col = wwPaint(col, float3(0.26, 0.115, 0.055), wwEllD(e, float2(0.035, -0.13), float2(0.07, 0.15)), aa);
    }

    return col;
}

// All following shapes are original café props. Coordinates are local units.
static float3 bcCup(float3 col, float2 c, float kind, float t, float aa) {
    if (abs(c.x)>0.23 || c.y < -0.06 || c.y>0.58) return col;
    float iced = step(2.5, kind);
    float h = kind < 0.5 ? 0.15 : (iced > 0.5 ? 0.34 : 0.24);
    float3 ceramic = kind < 0.5 ? float3(0.93,0.42,0.21) : float3(0.96,0.89,0.70);
    if (iced < 0.5) {
        col=wwPaint(col,ceramic,abs(length((c-float2(0.13,h*0.57))/float2(0.75,1.0))-0.062)-0.018,aa);
        col=wwPaint(col,ceramic,wwBoxD(c,float2(0,h*0.5),float2(0.115,h*0.5),0.043),aa);
    } else {
        float glass=wwBoxD(c,float2(0,h*0.5),float2(0.102,h*0.5),0.023);
        col=wwPaint(col,float3(0.67,0.85,0.81),glass,aa);
        col=wwPaint(col,float3(0.46,0.24,0.11),max(glass+0.014,c.y-h+0.035),aa);
        for(int i=0;i<3;++i) {
            float2 k=wwTurn(c-float2(-0.042+float(i)*0.04,0.21+0.025*sin(float(i)*3.0)),0.3*float(i));
            col=mix(col,float3(0.91,0.96,0.88),0.68*wwFill(wwBoxD(k,float2(0),float2(0.027),0.008),aa));
        }
        col=wwPaint(col,float3(0.94,0.47,0.35),wwSegD(c,float2(0.045,0.19),float2(0.09,0.48))-0.01,aa);
        col=mix(col,float3(1),0.7*wwFill(wwBoxD(c,float2(-0.074,0.16),float2(0.008,0.11),0.006),aa));
    }
    if(iced<0.5) {
        col=wwPaint(col,float3(0.29,0.12,0.045),wwEllD(c,float2(0,h-0.015),float2(0.098,0.027)),aa);
        if(kind>0.5) {
            col=wwPaint(col,float3(1,0.96,0.82),wwEllD(c,float2(0,h-0.008),float2(0.079,0.023)),aa);
            float art=wwEllD(c,float2(0,h-0.006),float2(0.018,0.013));
            art=min(art,wwEllD(c,float2(-0.033,h-0.006),float2(0.017,0.010)));
            art=min(art,wwEllD(c,float2(0.033,h-0.006),float2(0.017,0.010)));
            col=mix(col,float3(0.56,0.27,0.11),wwFill(art,aa));
        }
        if(kind>1.5) {
            float stripe=max(abs(c.y-0.10)-0.024,abs(c.x)-0.097);
            col=mix(col,float3(0.72,0.45,0.23),wwFill(stripe,aa));
        }
        float rise=c.y-h-0.035;
        float fade=smoothstep(0.0,0.035,rise)*(1.0-smoothstep(0.18,0.31,rise));
        for(int i=0;i<2;++i) {
            float x=c.x+(float(i)-0.5)*0.07+0.018*sin(28.0*rise-t*1.3+float(i)*2.0);
            col=mix(col,float3(1,0.96,0.84),0.38*fade*wwFill(abs(x)-0.008,aa*2.0));
        }
    }
    return col;
}

constant uint bcTitle[11][7]={
 {30,17,17,30,17,17,30}, {31,16,16,30,16,16,31},
 {14,17,17,31,17,17,17}, {14,17,16,23,17,17,14},
 {16,16,16,16,16,16,31}, {31,16,16,30,16,16,31},
 {0,0,0,0,0,0,0}, {30,17,17,30,17,17,30},
 {30,17,17,30,20,18,17}, {31,16,16,30,16,16,31},
 {17,17,17,21,21,21,10}
};
// Original hand-lettered block sign: BEAGLE BREW.
static float3 bcSign(float3 col,float2 q,float aa) {
    col=wwPaint(col,float3(0.24,0.12,0.07),wwBoxD(q,float2(0,0.345),float2(0.36,0.079),0.02),aa);
    col=wwPaint(col,float3(0.085,0.25,0.22),wwBoxD(q,float2(0,0.345),float2(0.346,0.065),0.013),aa);
    float2 g=(q-float2(-0.294,0.376))/0.009;
    g.y=-g.y;
    int id=int(floor(g.x/6.5));
    int x=int(floor(g.x-float(id)*6.5)), y=int(floor(g.y));
    if(id>=0 && id<11 && x>=0 && x<5 && y>=0 && y<7) {
        uint bit=(bcTitle[id][y] >> uint(4-x)) & 1u;
        float2 f=fract(g)-0.5;
        col=mix(col,float3(1,0.84,0.51),float(bit)*wwFill(max(abs(f.x),abs(f.y))-0.45,aa/0.009));
    }
    return col;
}

static float3 bcRoom(float2 q,float t,float aa) {
    float3 col=mix(float3(0.82,0.64,0.40),float3(0.96,0.84,0.62),smoothstep(-0.1,0.5,q.y));
    // Painted wainscoting and a terracotta tiled floor.
    float panel=wwFill(q.y+0.09,aa);
    float3 green=float3(0.19,0.37,0.30)*(0.92+0.08*cos(q.x*70.0));
    col=mix(col,green,panel);
    col=wwPaint(col,float3(0.34,0.19,0.10),wwBoxD(q,float2(0,-0.08),float2(4,0.014),0.0),aa);
    if(q.y< -0.32) {
        float2 grid=float2(q.x*8.0+(floor(q.y*13.0)*0.5),q.y*13.0);
        float2 f=fract(grid);
        float grout=1.0-smoothstep(0.015,0.04,min(min(f.x,1.0-f.x),min(f.y,1.0-f.y)));
        col=mix(float3(0.67,0.38,0.23)*(0.93+0.1*hash21(floor(grid))),float3(0.82,0.62,0.43),grout);
    }
    for(int i=0;i<2;++i) {
        float side=i==0?-1.0:1.0;
        float2 w=q-float2(side*0.62,0.27);
        col=wwPaint(col,float3(0.39,0.22,0.12),wwBoxD(w,float2(0),float2(0.17,0.17),0.07),aa);
        float win=wwBoxD(w,float2(0),float2(0.15,0.15),0.06);
        float3 sky=mix(float3(0.81,0.88,0.65),float3(0.36,0.68,0.73),smoothstep(-0.15,0.15,w.y));
        sky+=0.07*sin(w.y*22.0+t*0.13);
        col=mix(col,sky,wwFill(win,aa));
        col=wwPaint(col,float3(0.91,0.75,0.49),max(win,min(abs(w.x)-0.007,abs(w.y)-0.007)),aa);
    }
    col=bcSign(col,q,aa);
    // Brass pendant lamps and warm pools of light.
    for(int i=0;i<3;++i) {
        float x=(float(i)-1.0)*0.42;
        float y=i==1?0.19:0.14;
        col=wwPaint(col,float3(0.25,0.16,0.09),wwSegD(q,float2(x,0.5),float2(x,y+0.06))-0.002,aa);
        float2 l=q-float2(x,y);
        float shade=max(abs(l.y)-0.027,abs(l.x)-(0.058-0.5*l.y));
        col=wwPaint(col,float3(0.81,0.49,0.13),shade,aa);
        col+=float3(0.12,0.075,0.025)*exp(-length(l*float2(1,1.5))*22.0);
        col=wwPaint(col,float3(1,0.87,0.47),wwEllD(l,float2(0,-0.026),float2(0.047,0.007)),aa);
    }
    // Back shelf, jars of beans and a copper espresso machine.
    col=wwPaint(col,float3(0.40,0.21,0.11),wwBoxD(q,float2(0,0.077),float2(0.80,0.012),0.006),aa);
    for(int i=0;i<4;++i) {
        float2 j=q-float2(-0.20+float(i)*0.13,0.10);
        col=wwPaint(col,float3(0.66,0.44,0.24),wwBoxD(j,float2(0,0.024),float2(0.032,0.03),0.008),aa);
        col=wwPaint(col,float3(0.22,0.13,0.07),wwBoxD(j,float2(0,0.054),float2(0.036,0.006),0.004),aa);
        col=wwPaint(col,float3(0.92,0.82,0.58),wwBoxD(j,float2(0,0.022),float2(0.021,0.012),0.003),aa);
    }
    float2 m=q-float2(-0.65,-0.03);
    col=wwPaint(col,float3(0.68,0.32,0.15),wwBoxD(m,float2(0,0.06),float2(0.105,0.065),0.018),aa);
    col=wwPaint(col,float3(0.12,0.18,0.17),wwBoxD(m,float2(0,0.013),float2(0.085,0.022),0.004),aa);
    col=wwPaint(col,float3(0.88,0.80,0.57),length(m-float2(-0.05,0.085))-0.021,aa);
    col=wwPaint(col,float3(0.20,0.28,0.25),wwSegD(m,float2(-0.05,0.085),float2(-0.043,0.096))-0.003,aa);
    col=wwPaint(col,float3(0.76,0.78,0.69),wwSegD(m,float2(0.04,0.05),float2(0.13,0.05))-0.009,aa);
    return col;
}

static float3 bcTable(float3 col,float2 q,float x,float aa) {
    float2 k=q-float2(x,-0.31);
    col=wwPaint(col,float3(0.22,0.15,0.10),wwSegD(k,float2(0,0.005),float2(0,0.13))-0.012,aa);
    col=wwPaint(col,float3(0.22,0.15,0.10),wwBoxD(k,float2(0,0.004),float2(0.085,0.009),0.009),aa);
    col=wwPaint(col,float3(0.60,0.32,0.14),wwEllD(k,float2(0,0.145),float2(0.135,0.025)),aa);
    col=wwPaint(col,float3(0.88,0.65,0.35),wwEllD(k,float2(0,0.153),float2(0.132,0.021)),aa);
    // Saucer and a little bone-shaped biscuit.
    col=wwPaint(col,float3(0.96,0.88,0.69),wwEllD(k,float2(-0.027,0.168),float2(0.046,0.008)),aa);
    float2 b=k-float2(0.072,0.172);
    float bone=min(wwSegD(b,float2(-0.015,0),float2(0.015,0))-0.006,length(float2(abs(b.x)-0.018,abs(b.y)-0.005))-0.008);
    return wwPaint(col,float3(0.78,0.45,0.18),bone,aa);
}

float3 shade(float2 p,float time,float2 pixel) {
    float px=max(fwidth(p.y),1e-5);
    float halfWidth=max(pixel.x*px-p.x,0.1);
    float fit=clamp(halfWidth/0.89,0.28,1.0);
    float2 q=p/fit;
    float aa=1.25*px/fit;
    // A long bounded time domain keeps phases stable at long uptime. Independent
    // 17/23 second orders, hashed drink choices and gestures avoid a short loop.
    float t=fmod(max(time,0.0),65536.0);
    float3 col=bcRoom(q,t,aa);
    for(int pair=0;pair<2;++pair) {
        float fi=float(pair), mid=pair==0?-0.39:0.39;
        float period=pair==0?17.0:23.0;
        float clock=t/period+fi*0.43;
        float order=floor(clock), phase=fract(clock);
        float choice=floor(4.0*hash21(float2(order,fi+31.0)));
        float flourish=hash21(float2(order,fi+63.0));
        float exchange=smoothstep(0.14,0.38,phase);
        float sip=smoothstep(0.51,0.60,phase)*(1.0-smoothstep(0.68+0.07*flourish,0.80,phase));
        float back=smoothstep(0.83,0.99,phase);
        float2 cup=mix(float2(mid-0.10,-0.12),float2(mid+0.105,-0.12),exchange);
        cup=mix(cup,float2(mid+0.14,-0.060),sip);
        cup=mix(cup,float2(mid-0.10,-0.12),back);
        // Four independently blinking beagles; the inner paws follow the drink.
        for(int who=0;who<2;++who) {
            float fw=float(who), x=mid+(fw-0.5)*0.35;
            float2 origin=float2(x,-0.31);
            float2 g=(q-origin)/0.34;
            float pa=aa/0.34;
            WwDog dog;
            dog.fur=mix(float3(0.73,0.39,0.15),float3(0.84,0.51,0.24),fw*0.55+fi*0.2);
            dog.trim=float3(1.0,0.94,0.81);
            dog.outfit=who==0?float3(0.10,0.35,0.29):float3(0.65,0.25+fi*0.16,0.18);
            float2 resting=float2(who==0?0.29:-0.29,0.50);
            float reach=who==0?(1.0-smoothstep(0.37,0.43,phase)+smoothstep(0.82,0.93,phase)):smoothstep(0.26,0.35,phase)*(1.0-smoothstep(0.86,0.96,phase));
            float2 inner=mix(resting,(cup-origin)/0.34+float2(who==0?-0.06:0.06,0.045),clamp(reach,0.0,1.0));
            dog.handL=who==0?float2(-0.02,0.75):inner;
            dog.handR=who==0?inner:float2(0.28,0.43+0.04*sin(t*0.73+fi));
            dog.pointedEars=0.0; dog.hat=3.0; dog.patch=0.0;
            dog.tailSide=who==0?-1.0:1.0;
            dog.seed=fi*0.47+fw*0.31;
            col=wwDog(col,g,pa,t/240.0,dog);
            // Black saddle shoulder patches make the tan/white coats tricolor.
            float bib=wwBoxD(g,float2(0,0.48),float2(0.13,0.10),0.03);
            col=mix(col,float3(0.13,0.085,0.065),0.65*wwFill(max(bib,0.105-abs(g.x)),pa));
        }
        col=bcTable(col,q,mid,aa);
        col=bcCup(col,(q-cup)/0.27,choice,t+fi*5.0,aa/0.27);
        // Milk pitcher tilts during preparation, on an independent schedule.
        float pour=smoothstep(0.02,0.05,phase)*(1.0-smoothstep(0.11,0.14,phase));
        float2 jug=float2(mid-0.15,-0.055);
        float2 k=wwTurn(q-jug,0.45*pour);
        col=wwPaint(col,float3(0.58,0.70,0.67),wwBoxD(k,float2(0),float2(0.026,0.033),0.007),aa);
        col=wwPaint(col,float3(0.73,0.83,0.77),abs(length(k-float2(-0.028,0.0))-0.017)-0.005,aa);
        if(pour>0.01) {
            float stream=wwSegD(q,jug+float2(0.025,0.014),cup+float2(0,0.06))-0.002;
            col=mix(col,float3(1,0.92,0.73),pour*wwFill(stream,aa));
        }
    }
    col*=0.98+0.035*noise2(q*180.0);
    col*=1.0-0.13*smoothstep(0.5,1.3,length(p/float2(halfWidth,0.65)));
    return col;
}
