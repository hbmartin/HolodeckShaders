// Thanksgiving Parade — original Holodeck artwork and animation.
// A storybook route tracker for the Macy's Thanksgiving Day Parade in New York:
// a skyline opening, an oblique map of the 2.5-mile route from 77th Street to
// Herald Square, and street-level vignettes at the six official milestones.
// One cycle lasts 60 seconds. Three cycles show all six vignettes, two per cycle.
// The map is an illustration: avenues are evenly spaced, distances along the
// route are scaled to the official 2.5 miles, and every balloon and float is an
// original design, not a likeness of a real parade character.
// Original bitmap lettering, analytic shapes and time-only choreography.
// No textures, external fonts, audio, input, previous frames or additional passes.

// Seven rows per glyph, top row first, drawn for this scene.
// A-Z, 0-9, then . ' & : - (long dash) (bullet) , ( )
constant ushort tpFont[322] = {
 14,17,17,31,17,17,17, 30,17,17,30,17,17,30, 14,17,16,16,16,17,14, 30,17,17,17,17,17,30,
 31,16,16,30,16,16,31, 31,16,16,30,16,16,16, 14,17,16,23,17,17,15, 17,17,17,31,17,17,17,
 14,4,4,4,4,4,14, 7,2,2,2,18,18,12, 17,18,20,24,20,18,17, 16,16,16,16,16,16,31,
 17,27,21,21,17,17,17, 17,25,25,21,19,19,17, 14,17,17,17,17,17,14, 30,17,17,30,16,16,16,
 14,17,17,17,21,18,13, 30,17,17,30,20,18,17, 15,16,16,14,1,1,30, 31,4,4,4,4,4,4,
 17,17,17,17,17,17,14, 17,17,17,17,17,10,4, 17,17,17,21,21,21,10, 17,17,10,4,10,17,17,
 17,17,10,4,4,4,4, 31,1,2,4,8,16,31, 14,17,19,21,25,17,14, 4,12,4,4,4,4,14,
 14,17,1,2,4,8,31, 14,17,1,6,1,17,14, 2,6,10,18,31,2,2, 31,16,30,1,1,17,14,
 6,8,16,30,17,17,14, 31,1,2,4,8,8,8, 14,17,17,14,17,17,14, 14,17,17,15,1,2,12,
 0,0,0,0,0,12,12, 6,6,4,8,0,0,0, 12,18,20,8,21,18,13, 0,12,12,0,12,12,0,
 0,0,0,14,0,0,0, 0,0,0,31,0,0,0, 0,0,14,14,14,0,0, 0,0,0,0,12,12,8,
 2,4,8,8,8,4,2, 8,4,2,2,2,4,8
};
#define TP_N(s) (int(sizeof(s))-1)

constant char tpTitle[] = "THE MACY'S THANKSGIVING DAY PARADE";
constant char tpSubtitle[] = "THE 2.5-MILE JOURNEY FROM 77TH STREET TO HERALD SQUARE";
// Milestone badges: title, landmark line and the short pin label.
constant char tpT0[] = "START: 77TH ST & CENTRAL PARK WEST";
constant char tpS0[] = "MUSEUM OF NATURAL HISTORY _ BALLOON STEP-OFF";
constant char tpL0[] = "77TH ST";
constant char tpT1[] = "72ND ST & CENTRAL PARK WEST";
constant char tpS1[] = "THE DAKOTA & PARK-SIDE CROWDS";
constant char tpL1[] = "72ND ST";
constant char tpT2[] = "COLUMBUS CIRCLE (59TH ST)";
constant char tpS2[] = "THE GRAND TURN & MERCHANTS' GATE";
constant char tpL2[] = "COLUMBUS CIRCLE";
constant char tpT3[] = "6TH AVENUE & 50TH ST";
constant char tpS3[] = "RADIO CITY MUSIC HALL & ROCKEFELLER CENTER";
constant char tpL3[] = "50TH ST";
constant char tpT4[] = "6TH AVENUE & 42ND ST";
constant char tpS4[] = "BRYANT PARK & THE NEW YORK PUBLIC LIBRARY";
constant char tpL4[] = "42ND ST";
constant char tpT5[] = "FINISH: 34TH ST & MACY'S HERALD SQUARE";
constant char tpS5[] = "THE PERFORMANCE AREA _ SANTA'S GRAND FINALE";
constant char tpL5[] = "HERALD SQUARE";
// Readout pieces for the position bar.
constant char tpHudLead[] = "CURRENT POSITION: ";
constant char tpOnCPW[] = "CENTRAL PARK WEST AT ";
constant char tpOn6th[] = "6TH AVENUE AT ";
constant char tpSt[] = " ST";
constant char tpAtCircle[] = "COLUMBUS CIRCLE AT 59TH ST";
constant char tpAtCPS[] = "CENTRAL PARK SOUTH (59TH ST)";
constant char tpAt34[] = "34TH ST AT BROADWAY";
constant char tpAtMacys[] = "MACY'S HERALD SQUARE";
constant char tpDot[] = " * ";
constant char tpMiles[] = " MILES TRAVELED";
// Map lettering and signs.
constant char tpPark[] = "CENTRAL PARK";
constant char tpRiver[] = "HUDSON RIVER";
constant char tpWest[] = "UPPER WEST SIDE";
constant char tpMid[] = "MIDTOWN";
constant char tpMacys[] = "MACY'S";
constant char tpRadio[] = "RADIOCITY";
constant char tpHall[] = "RADIO CITY MUSIC HALL";

// Map space is (miles east of Central Park West, miles south of 77th Street).
// The oblique projection puts Central Park West on the left and sends Midtown
// toward the lower right. tpMapA is one mile south, tpMapE one mile east.
constant float2 tpMapO = float2(-0.690, 0.215);
constant float2 tpMapA = float2(0.548, -0.244);
constant float2 tpMapE = float2(0.493, 0.630);
// Route corners with cumulative miles, and the six milestones.
constant float2 tpVert[5] = {
    float2(0.0,0.0), float2(0.0,0.9), float2(0.3,0.9), float2(0.3,2.15), float2(0.25,2.15)
};
constant float tpVertMile[5] = {0.0, 0.9, 1.2, 2.45, 2.5};
constant float2 tpStop[6] = {
    float2(0.0,0.0), float2(0.0,0.25), float2(0.0,0.9),
    float2(0.3,1.35), float2(0.3,1.75), float2(0.25,2.15)
};
constant float tpMile[6] = {0.0, 0.25, 0.9, 1.65, 2.05, 2.5};
// Pins stand on the landmarks beside the route, so the marker never hides them.
constant float2 tpPinAt[6] = {
    float2(-0.065,-0.02), float2(-0.06,0.225), float2(-0.09,0.95),
    float2(0.375,1.325), float2(0.375,1.80), float2(0.196,2.125)
};
// Badge centres on screen, chosen to stay clear of the route.
constant float2 tpBadgeAt[6] = {
    float2(-0.435,0.405), float2(-0.330,0.330), float2(-0.330,-0.190),
    float2(0.360,0.250), float2(0.455,0.205), float2(0.385,-0.315)
};
constant float2 tpLabelOff[6] = {
    float2(-0.020,0.076), float2(-0.100,0.036), float2(-0.143,0.036),
    float2(0.100,0.040), float2(0.100,0.040), float2(-0.150,0.034)
};

// ---- Shape helpers. Distances are in the caller's units, negative inside. ----
float tpBox(float2 p,float2 halfSize,float radius) {
    float2 q=abs(p)-halfSize+radius;
    return length(max(q,0.0))+min(max(q.x,q.y),0.0)-radius;
}
float tpR(float2 p,float cx,float cy,float hx,float hy) {
    float2 q=abs(p-float2(cx,cy))-float2(hx,hy);
    return max(q.x,q.y);
}
float tpSeg(float2 p,float2 a,float2 b) {
    float2 pa=p-a, ba=b-a;
    return length(pa-ba*saturate(dot(pa,ba)/dot(ba,ba)));
}
float tpEll(float2 p,float2 r) { return (length(p/r)-1.0)*min(r.x,r.y); }
float tpTri(float2 p,float2 a,float2 b,float2 c) {
    float2 e0=b-a, e1=c-b, e2=a-c;
    float s=sign(e0.x*(c.y-a.y)-e0.y*(c.x-a.x));
    float d0=-s*(e0.x*(p.y-a.y)-e0.y*(p.x-a.x))/length(e0);
    float d1=-s*(e1.x*(p.y-b.y)-e1.y*(p.x-b.x))/length(e1);
    float d2=-s*(e2.x*(p.y-c.y)-e2.y*(p.x-c.x))/length(e2);
    return max(d0,max(d1,d2));
}
// Doorway or window with a round head. c is the centre of the square part.
float tpArch(float2 p,float2 c,float halfWidth,float halfHeight) {
    return min(tpR(p,c.x,c.y,halfWidth,halfHeight),length(p-float2(c.x,c.y+halfHeight))-halfWidth);
}
// Five-pointed star with one tip up; r is the tip radius.
float tpStar(float2 p,float r) {
    float a=atan2(p.x,p.y);
    a=fmod(a+6.9115038,1.2566371)-0.6283185;
    float2 q=length(p)*float2(cos(a),abs(sin(a)));
    float2 tip=float2(r,0.0), inner=0.42*r*float2(0.809,0.588);
    float2 e=inner-tip;
    return dot(q-tip,normalize(float2(e.y,-e.x)));
}
// Coverage of the inside of a distance, one pixel wide.
float tpInk(float d,float aa) { return saturate(0.5-d/aa); }
void tpPut(thread float3 &col,float3 c,float a) { col=mix(col,c,saturate(a)); }
float tpEase(float x) { x=saturate(x); return x*x*(3.0-2.0*x); }
float3 tpLeaf(float h) {
    return h<0.30?float3(0.97,0.74,0.22):(h<0.56?float3(0.94,0.52,0.15):
          (h<0.74?float3(0.80,0.28,0.15):(h<0.90?float3(0.58,0.60,0.24):float3(0.31,0.46,0.25))));
}
float3 tpCoat(float h) {
    return h<0.18?float3(0.82,0.21,0.17):(h<0.36?float3(0.94,0.71,0.22):(h<0.52?float3(0.19,0.52,0.56):
          (h<0.68?float3(0.17,0.24,0.48):(h<0.82?float3(0.96,0.91,0.81):
          (h<0.92?float3(0.91,0.49,0.16):float3(0.50,0.25,0.44))))));
}

// ---- Lettering. All text functions return a coverage mask. ----
int tpGlyph(int ch) {
    if(ch>=65 && ch<=90) return ch-65;
    if(ch>=48 && ch<=57) return ch-22;
    switch(ch) {
        case 46: return 36; case 39: return 37; case 38: return 38; case 58: return 39;
        case 45: return 40; case 95: return 41; case 42: return 42; case 44: return 43;
        case 40: return 44; case 41: return 45;
    }
    return -1;
}
float tpBit(int glyph,int column,int row) {
    if(glyph<0 || column<0 || column>4 || row<0 || row>6) return 0.0;
    return float((uint(tpFont[glyph*7+row])>>uint(4-column))&1u);
}
float tpCell(constant char *s,int count,int ix,int iy) {
    if(ix<0 || ix>=count*6) return 0.0;
    return tpBit(tpGlyph(int(s[ix/6])),ix%6,iy);
}
// Bilinear blend of four neighbouring cells, thresholded so strokes join on
// diagonals. A lower weight gives a heavier stroke.
float tpBlend(float a,float b,float c,float d,float2 f,float cellPixels,float weight) {
    float v=mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    float w=min(clamp(0.55*cellPixels,0.03,0.40),weight-0.02);
    return smoothstep(weight-w,weight+w,v);
}
// Text starting at left, vertically centred there. scale is one glyph cell.
float tpTextL(float2 p,float2 left,constant char *s,int count,float scale,float aa,float weight) {
    float2 q=(p-left)/scale+float2(0.0,3.5);
    q.y=7.0-q.y;
    if(q.x<-0.6 || q.x>float(count)*6.0-0.4 || q.y<-0.6 || q.y>7.6) return 0.0;
    float2 g=q-0.5, f=fract(g);
    int ix=int(floor(g.x)), iy=int(floor(g.y));
    return tpBlend(tpCell(s,count,ix,iy),tpCell(s,count,ix+1,iy),
                   tpCell(s,count,ix,iy+1),tpCell(s,count,ix+1,iy+1),f,aa/scale,weight);
}
float tpText(float2 p,float2 centre,constant char *s,int count,float scale,float aa,float weight) {
    return tpTextL(p,centre-float2((float(count)*6.0-1.0)*0.5*scale,0.0),s,count,scale,aa,weight);
}
float tpQuadCell(int4 glyphs,int ix,int iy) {
    if(ix<0 || ix>23) return 0.0;
    return tpBit(glyphs[ix/6],ix%6,iy);
}
// Up to four glyph indices starting at left, for numbers that change.
float tpGlyphs(float2 p,float2 left,int4 glyphs,float scale,float aa,float weight) {
    float2 q=(p-left)/scale+float2(0.0,3.5);
    q.y=7.0-q.y;
    if(q.x<-0.6 || q.x>23.6 || q.y<-0.6 || q.y>7.6) return 0.0;
    float2 g=q-0.5, f=fract(g);
    int ix=int(floor(g.x)), iy=int(floor(g.y));
    return tpBlend(tpQuadCell(glyphs,ix,iy),tpQuadCell(glyphs,ix+1,iy),
                   tpQuadCell(glyphs,ix,iy+1),tpQuadCell(glyphs,ix+1,iy+1),f,aa/scale,weight);
}
// Character count of a milestone line: 0 title, 1 landmark, 2 pin label.
int tpStopLen(int k,int line) {
    switch(k*3+line) {
        case 0: return TP_N(tpT0); case 1: return TP_N(tpS0); case 2: return TP_N(tpL0);
        case 3: return TP_N(tpT1); case 4: return TP_N(tpS1); case 5: return TP_N(tpL1);
        case 6: return TP_N(tpT2); case 7: return TP_N(tpS2); case 8: return TP_N(tpL2);
        case 9: return TP_N(tpT3); case 10: return TP_N(tpS3); case 11: return TP_N(tpL3);
        case 12: return TP_N(tpT4); case 13: return TP_N(tpS4); case 14: return TP_N(tpL4);
        case 15: return TP_N(tpT5); case 16: return TP_N(tpS5);
    }
    return TP_N(tpL5);
}
float tpStopText(int k,int line,float2 p,float2 c,float scale,float aa,float w) {
    switch(k*3+line) {
        case 0: return tpText(p,c,tpT0,TP_N(tpT0),scale,aa,w);
        case 1: return tpText(p,c,tpS0,TP_N(tpS0),scale,aa,w);
        case 2: return tpText(p,c,tpL0,TP_N(tpL0),scale,aa,w);
        case 3: return tpText(p,c,tpT1,TP_N(tpT1),scale,aa,w);
        case 4: return tpText(p,c,tpS1,TP_N(tpS1),scale,aa,w);
        case 5: return tpText(p,c,tpL1,TP_N(tpL1),scale,aa,w);
        case 6: return tpText(p,c,tpT2,TP_N(tpT2),scale,aa,w);
        case 7: return tpText(p,c,tpS2,TP_N(tpS2),scale,aa,w);
        case 8: return tpText(p,c,tpL2,TP_N(tpL2),scale,aa,w);
        case 9: return tpText(p,c,tpT3,TP_N(tpT3),scale,aa,w);
        case 10: return tpText(p,c,tpS3,TP_N(tpS3),scale,aa,w);
        case 11: return tpText(p,c,tpL3,TP_N(tpL3),scale,aa,w);
        case 12: return tpText(p,c,tpT4,TP_N(tpT4),scale,aa,w);
        case 13: return tpText(p,c,tpS4,TP_N(tpS4),scale,aa,w);
        case 14: return tpText(p,c,tpL4,TP_N(tpL4),scale,aa,w);
        case 15: return tpText(p,c,tpT5,TP_N(tpT5),scale,aa,w);
        case 16: return tpText(p,c,tpS5,TP_N(tpS5),scale,aa,w);
    }
    return tpText(p,c,tpL5,TP_N(tpL5),scale,aa,w);
}

// ---- Schedule. v is the cycle variant: milestones v and v+3 open a vignette. ----
float tpArrive(int k,int v) {
    return 8.0+9.6*tpMile[k]+1.5*float(k)+7.5*(float(k>v)+float(k>v+3));
}
float tpDwell(int k,int v) { return (k==v || k==v+3)?9.0:1.5; }
// Map position after m miles along the route.
float2 tpRoute(float m) {
    m=clamp(m,0.0,2.5);
    if(m<0.9) return float2(0.0,m);
    if(m<1.2) return float2(m-0.9,0.9);
    if(m<2.45) return float2(0.3,m-0.3);
    return float2(0.3-(m-2.45),2.15);
}
float2 tpProj(float2 m) { return tpMapO+m.x*tpMapE+m.y*tpMapA; }
float2 tpUnprojDelta(float2 d) {
    float det=tpMapE.x*tpMapA.y-tpMapA.x*tpMapE.y;
    return float2(d.x*tpMapA.y-tpMapA.x*d.y,tpMapE.x*d.y-d.x*tpMapE.y)/det;
}

// ---- Parade people, balloons and floats. Each paints onto col. ----
// A small person in unit space: feet at the origin, about 1.3 tall with a hat.
// kind: 0 walker, 1 horn player, 2 drummer, 3 balloon handler, 4 cheerleader,
// 5 clown, 6 drum major.
void tpFigure(thread float3 &col,float2 q,float aa,float ph,float h,float3 coat,float3 trim,int kind) {
    if(abs(q.x)>0.48 || q.y<-0.06 || q.y>1.50) return;
    float sw=sin(ph);
    q.y-=0.035*abs(cos(ph));
    float3 skin=mix(float3(0.96,0.78,0.62),float3(0.55,0.36,0.24),step(0.62,fract(h*4.7)));
    bool band=kind==1 || kind==2 || kind==6;
    float3 legs=band?float3(0.97,0.95,0.90):(kind==5?trim:float3(0.17,0.19,0.32));
    float dl=min(tpSeg(q,float2(-0.045,0.42),float2(-0.045-0.17*sw,0.04)),
                 tpSeg(q,float2(0.045,0.42),float2(0.045+0.17*sw,0.04)))-0.048;
    tpPut(col,legs,tpInk(dl,aa));
    tpPut(col,float3(0.12,0.10,0.14),tpInk(min(tpSeg(q,float2(-0.045-0.17*sw,0.02),float2(0.03-0.17*sw,0.02)),
                 tpSeg(q,float2(0.045+0.17*sw,0.02),float2(0.12+0.17*sw,0.02)))-0.03,aa));
    if(kind==4) tpPut(col,trim,tpInk(tpTri(q,float2(-0.17,0.40),float2(0.17,0.40),float2(0.0,0.62)),aa));
    tpPut(col,coat,tpInk(tpBox(q-float2(0.0,0.61),float2(0.118,0.195),0.05),aa));
    if(band) tpPut(col,trim,tpInk(tpSeg(q,float2(-0.085,0.76),float2(0.085,0.47))-0.022,aa));
    if(kind==5) tpPut(col,float3(0.97,0.95,0.90),tpInk(tpEll(q-float2(0.0,0.79),float2(0.15,0.045)),aa));
    // Arms and what they carry.
    if(kind==1) {
        tpPut(col,coat,tpInk(tpSeg(q,float2(0.05,0.74),float2(0.19,0.69))-0.04,aa));
        tpPut(col,float3(0.98,0.80,0.30),tpInk(tpTri(q,float2(0.12,0.71),float2(0.36,0.83),float2(0.36,0.59)),aa));
    } else if(kind==2) {
        tpPut(col,float3(0.98,0.96,0.92),tpInk(length(q-float2(0.20,0.50))-0.16,aa));
        tpPut(col,trim,tpInk(abs(length(q-float2(0.20,0.50))-0.16)-0.022,aa));
        tpPut(col,coat,tpInk(tpSeg(q,float2(0.03,0.74),float2(0.16,0.62+0.06*sw))-0.036,aa));
    } else if(kind==3) {
        tpPut(col,coat,tpInk(tpSeg(q,float2(0.06,0.74),float2(0.16,1.04))-0.038,aa));
    } else if(kind==4) {
        float2 up=float2(0.24,1.02+0.07*sw);
        tpPut(col,skin,tpInk(min(tpSeg(q,float2(0.08,0.74),up),tpSeg(q,float2(-0.08,0.74),float2(-up.x,2.04-up.y)))-0.032,aa));
        tpPut(col,trim,tpInk(min(length(q-up),length(q-float2(-up.x,2.04-up.y)))-0.10,aa));
    } else if(kind==5) {
        tpPut(col,coat,tpInk(min(tpSeg(q,float2(0.08,0.72),float2(0.27,0.80+0.05*sw)),
                                 tpSeg(q,float2(-0.08,0.72),float2(-0.27,0.80-0.05*sw)))-0.038,aa));
        for(int i=0;i<3;++i) {
            float a=ph*0.5+float(i)*2.0944;
            tpPut(col,tpCoat(fract(h+0.31*float(i))),tpInk(length(q-float2(0.20*cos(a),1.22+0.13*sin(a)))-0.045,aa));
        }
    } else if(kind==6) {
        tpPut(col,coat,tpInk(tpSeg(q,float2(0.06,0.74),float2(0.18,1.00))-0.038,aa));
        tpPut(col,float3(0.98,0.82,0.32),tpInk(tpSeg(q,float2(0.15,0.86),float2(0.23,1.36))-0.016,aa));
        tpPut(col,float3(1.0,0.97,0.86),tpInk(length(q-float2(0.23,1.37))-0.04,aa));
    } else {
        tpPut(col,coat,tpInk(tpSeg(q,float2(0.07,0.74),float2(0.10+0.12*sw,0.50))-0.038,aa));
    }
    tpPut(col,skin,tpInk(length(q-float2(0.0,0.905))-0.098,aa));
    // Hats.
    if(band) {
        tpPut(col,coat*0.8,tpInk(tpBox(q-float2(0.0,1.075),float2(0.082,0.085),0.02),aa));
        tpPut(col,float3(0.10,0.10,0.14),tpInk(tpR(q,0.02,0.99,0.105,0.014),aa));
        tpPut(col,trim,tpInk(tpEll(q-float2(0.0,1.23),float2(0.045,0.075)),aa));
    } else if(kind==5) {
        tpPut(col,trim,tpInk(tpTri(q,float2(-0.09,0.98),float2(0.09,0.98),float2(0.0,1.26)),aa));
        tpPut(col,float3(0.90,0.16,0.14),tpInk(length(q-float2(0.03,0.895))-0.03,aa));
    } else if(kind==4) {
        tpPut(col,float3(0.36,0.22,0.12),tpInk(max(length(q-float2(0.0,0.93))-0.105,0.93-q.y),aa));
        tpPut(col,float3(0.36,0.22,0.12),tpInk(length(q-float2(-0.11,0.93))-0.05,aa));
    } else {
        tpPut(col,trim,tpInk(max(length(q-float2(0.0,0.93))-0.105,0.94-q.y),aa));
    }
}
// Soft inflated shading for a balloon colour. d is the shape distance.
float3 tpPuff(float3 c,float2 u,float d) {
    float lightSide=saturate(1.0-length(u-float2(-0.32,0.40))*0.62);
    return c*(0.80+0.34*lightSide)*mix(0.78,1.0,saturate(-d*5.0));
}
// The turkey used for the lead float and the skyline balloon. Unit space,
// about two units wide, facing left.
void tpTurkey(thread float3 &col,float2 u,float aa) {
    if(abs(u.x)>1.35 || u.y<-1.0 || u.y>1.35) return;
    // Tail fan.
    float2 f=u-float2(0.18,-0.10);
    float ang=atan2(f.y,f.x);
    float rim=1.0+0.055*abs(sin(ang*9.0));
    float df=max(length(f)-rim,-0.45-f.y);
    float band=length(f);
    float3 feather=fract(ang*1.4324+0.5)<0.5?float3(0.92,0.50,0.15):float3(0.80,0.27,0.14);
    feather=mix(feather,float3(0.45,0.25,0.12),step(0.60,band)*step(band,0.70));
    feather=mix(feather,float3(0.98,0.83,0.42),step(0.84,band));
    feather*=0.90+0.14*cos(ang*18.0);
    tpPut(col,feather,tpInk(df,aa));
    // Body, wing and breast.
    float db=tpEll(u-float2(-0.05,-0.30),float2(0.58,0.52));
    tpPut(col,tpPuff(float3(0.52,0.31,0.15),u,db),tpInk(db,aa));
    tpPut(col,float3(0.66,0.42,0.20),tpInk(tpEll(u-float2(-0.28,-0.36),float2(0.26,0.30)),aa));
    float dw=tpEll(u-float2(0.16,-0.28),float2(0.30,0.22));
    tpPut(col,float3(0.38,0.22,0.11),tpInk(dw,aa));
    tpPut(col,float3(0.60,0.36,0.16),tpInk(abs(dw+0.09)-0.018,aa)*step(u.x,0.3));
    // Neck, head, beak, wattle and eye.
    tpPut(col,float3(0.58,0.35,0.17),tpInk(tpSeg(u,float2(-0.40,-0.05),float2(-0.55,0.34))-0.13,aa));
    tpPut(col,float3(0.64,0.39,0.19),tpInk(length(u-float2(-0.56,0.40))-0.21,aa));
    tpPut(col,float3(0.98,0.76,0.24),tpInk(tpTri(u,float2(-0.74,0.46),float2(-0.74,0.32),float2(-0.96,0.36)),aa));
    tpPut(col,float3(0.86,0.16,0.14),tpInk(tpEll(u-float2(-0.72,0.22),float2(0.055,0.12)),aa));
    tpPut(col,float3(1.0),tpInk(length(u-float2(-0.62,0.46))-0.06,aa));
    tpPut(col,float3(0.08,0.06,0.08),tpInk(length(u-float2(-0.635,0.455))-0.03,aa));
    // Pilgrim hat with a buckle.
    tpPut(col,float3(0.11,0.11,0.15),tpInk(min(tpR(u,-0.54,0.74,0.14,0.13),tpR(u,-0.54,0.615,0.25,0.028)),aa));
    tpPut(col,float3(0.98,0.80,0.30),tpInk(tpR(u,-0.54,0.68,0.14,0.032),aa));
    tpPut(col,float3(0.11,0.11,0.15),tpInk(tpR(u,-0.54,0.68,0.035,0.016),aa));
    // Feet.
    tpPut(col,float3(0.95,0.60,0.18),tpInk(min(tpSeg(u,float2(-0.18,-0.78),float2(-0.24,-0.98)),
                                               tpSeg(u,float2(0.10,-0.78),float2(0.06,-0.98)))-0.035,aa));
}
// Giant balloons in unit space, radius about one.
// kind: 0 star, 1 bear, 2 three stars, 3 turkey.
void tpBalloon(thread float3 &col,float2 u,float aa,int kind,float3 tint) {
    if(dot(u,u)>2.6) return;
    if(kind==3) { tpTurkey(col,u*1.15,aa*1.15); return; }
    if(kind==0) {
        float d=tpStar(u,1.0)-0.07;
        tpPut(col,tpPuff(tint,u,d),tpInk(d,aa));
        tpPut(col,float3(1.0,0.97,0.90),0.55*tpInk(tpEll(u-float2(-0.20,0.28),float2(0.10,0.05)),aa));
        return;
    }
    if(kind==2) {
        float d0=tpStar(u-float2(0.0,0.42),0.62)-0.05;
        float d1=tpStar(u-float2(-0.55,-0.30),0.58)-0.05;
        float d2=tpStar(u-float2(0.55,-0.34),0.58)-0.05;
        tpPut(col,tpPuff(float3(0.22,0.42,0.80),u,d0),tpInk(d0,aa));
        tpPut(col,tpPuff(float3(0.86,0.20,0.17),u+float2(0.5,0.3),d1),tpInk(d1,aa));
        tpPut(col,tpPuff(float3(0.98,0.74,0.22),u-float2(0.5,-0.3),d2),tpInk(d2,aa));
        return;
    }
    // Bear with a scarf.
    float3 fur=float3(0.80,0.54,0.25), light=float3(0.95,0.80,0.56);
    float dears=min(length(u-float2(-0.40,0.86)),length(u-float2(0.40,0.86)))-0.20;
    tpPut(col,tpPuff(fur,u,dears),tpInk(dears,aa));
    tpPut(col,light,tpInk(dears+0.10,aa));
    float dlimb=min(min(tpEll(u-float2(-0.62,-0.22),float2(0.20,0.30)),tpEll(u-float2(0.62,-0.22),float2(0.20,0.30))),
                    min(length(u-float2(-0.30,-0.92)),length(u-float2(0.30,-0.92)))-0.23);
    tpPut(col,tpPuff(fur*0.92,u,dlimb),tpInk(dlimb,aa));
    float dbody=tpEll(u-float2(0.0,-0.36),float2(0.55,0.58));
    tpPut(col,tpPuff(fur,u,dbody),tpInk(dbody,aa));
    tpPut(col,light,tpInk(tpEll(u-float2(0.0,-0.42),float2(0.32,0.36)),aa));
    float dhead=length(u-float2(0.0,0.44))-0.50;
    tpPut(col,tpPuff(fur,u,dhead),tpInk(dhead,aa));
    tpPut(col,light,tpInk(tpEll(u-float2(0.0,0.32),float2(0.24,0.19)),aa));
    tpPut(col,float3(0.16,0.10,0.08),tpInk(min(tpEll(u-float2(0.0,0.39),float2(0.075,0.05)),
          min(length(u-float2(-0.19,0.56)),length(u-float2(0.19,0.56)))-0.045),aa));
    tpPut(col,float3(0.84,0.18,0.16),tpInk(min(tpBox(u-float2(0.0,0.02),float2(0.40,0.085),0.06),
          tpBox(u-float2(0.24,-0.20),float2(0.085,0.20),0.05)),aa));
}
// Float platform: origin at the centre of its base, top deck at y = 0.6.
void tpFloatBase(thread float3 &col,float2 u,float aa,float halfWidth,float3 a,float3 b) {
    if(abs(u.x)>halfWidth+0.1 || u.y<-0.25 || u.y>0.75) return;
    float fringe=0.06*cos(u.x*18.0);
    float d=max(abs(u.x)-halfWidth,max(u.y-0.6,-0.12+fringe-u.y));
    float3 c=mix(a,b,step(0.5,fract(u.x*2.2)));
    c=mix(c,a*0.72,step(u.y,0.02+fringe));
    tpPut(col,c,tpInk(d,aa));
    tpPut(col,float3(0.99,0.84,0.36),tpInk(tpR(u,0.0,0.57,halfWidth,0.035),aa));
    tpPut(col,float3(0.16,0.15,0.20),0.5*tpInk(tpEll(u-float2(0.0,-0.15),float2(halfWidth,0.05)),aa));
}
// Sleigh, driver and two reindeer on a snowy float. Unit space, origin at the
// centre of the float base; wave is a slow phase.
void tpSleigh(thread float3 &col,float2 u,float aa,float wave) {
    if(abs(u.x)>2.3 || u.y<-0.3 || u.y>2.6) return;
    tpFloatBase(col,u,aa,2.05,float3(0.96,0.97,1.0),float3(0.84,0.90,0.98));
    float2 s=u-float2(-1.05,0.62);
    // Gift sack, sleigh body and runner.
    tpPut(col,float3(0.18,0.50,0.30),tpInk(length(s-float2(-0.42,0.62))-0.30,aa));
    float dbody=min(tpBox(s-float2(0.0,0.36),float2(0.62,0.22),0.16),tpBox(s-float2(-0.52,0.66),float2(0.11,0.34),0.08));
    dbody=min(dbody,abs(length(s-float2(0.62,0.66))-0.17)-0.05);
    tpPut(col,float3(0.80,0.12,0.12),tpInk(dbody,aa));
    tpPut(col,float3(0.99,0.82,0.32),tpInk(min(tpSeg(s,float2(-0.60,0.06),float2(0.74,0.06)),
          min(tpSeg(s,float2(-0.4,0.06),float2(-0.4,0.16)),tpSeg(s,float2(0.4,0.06),float2(0.4,0.16))))-0.025,aa));
    tpPut(col,float3(0.99,0.82,0.32),tpInk(tpR(s,0.0,0.56,0.5,0.022),aa));
    // Driver in red with a white beard, waving.
    tpPut(col,float3(0.82,0.12,0.12),tpInk(length(s-float2(0.0,0.86))-0.27,aa));
    tpPut(col,float3(0.10,0.10,0.12),tpInk(tpR(s,0.0,0.78,0.27,0.032)+max(0.0,length(s-float2(0.0,0.86))-0.27),aa));
    float2 hand=float2(0.42,1.30+0.07*sin(wave));
    tpPut(col,float3(0.82,0.12,0.12),tpInk(tpSeg(s,float2(0.18,0.98),hand)-0.065,aa));
    tpPut(col,float3(1.0),tpInk(length(s-hand)-0.075,aa));
    tpPut(col,float3(0.96,0.78,0.66),tpInk(length(s-float2(0.03,1.24))-0.15,aa));
    tpPut(col,float3(1.0),tpInk(max(length(s-float2(0.05,1.19))-0.17,s.y-1.22),aa));
    tpPut(col,float3(0.82,0.12,0.12),tpInk(tpTri(s,float2(-0.13,1.33),float2(0.17,1.33),float2(-0.10,1.62)),aa));
    tpPut(col,float3(1.0),tpInk(min(tpBox(s-float2(0.02,1.33),float2(0.17,0.035),0.03),length(s-float2(-0.10,1.62))-0.055),aa));
    // Reindeer.
    for(int i=0;i<2;++i) {
        float2 r=u-float2(0.42+0.95*float(i),0.62+0.05*abs(sin(wave*2.0+float(i)*1.6)));
        float3 hide=float3(0.56,0.36,0.20);
        float stride=0.10*sin(wave*4.0+float(i)*1.6);
        tpPut(col,hide*0.8,tpInk(min(min(tpSeg(r,float2(-0.20,0.42),float2(-0.26-stride,0.0)),tpSeg(r,float2(-0.12,0.42),float2(-0.10+stride,0.0))),
              min(tpSeg(r,float2(0.16,0.42),float2(0.12-stride,0.0)),tpSeg(r,float2(0.24,0.42),float2(0.30+stride,0.0))))-0.035,aa));
        tpPut(col,hide,tpInk(tpEll(r-float2(0.02,0.50),float2(0.33,0.17)),aa));
        tpPut(col,hide,tpInk(tpSeg(r,float2(0.26,0.56),float2(0.40,0.84))-0.075,aa));
        tpPut(col,hide*1.08,tpInk(tpEll(r-float2(0.46,0.88),float2(0.15,0.10)),aa));
        tpPut(col,float3(0.80,0.66,0.40),tpInk(min(min(tpSeg(r,float2(0.38,0.96),float2(0.30,1.22)),tpSeg(r,float2(0.33,1.10),float2(0.22,1.16))),
              min(tpSeg(r,float2(0.44,0.97),float2(0.48,1.24)),tpSeg(r,float2(0.46,1.12),float2(0.57,1.18))))-0.022,aa));
        tpPut(col,i==1?float3(0.92,0.14,0.12):float3(0.12,0.09,0.08),tpInk(length(r-float2(0.60,0.88))-0.04,aa));
        tpPut(col,float3(0.08,0.06,0.06),tpInk(length(r-float2(0.48,0.92))-0.022,aa));
        tpPut(col,float3(0.82,0.12,0.12),tpInk(tpR(r,0.20,0.56,0.035,0.15),aa));
    }
    tpPut(col,float3(0.99,0.82,0.32),tpInk(tpSeg(u,float2(-0.30,1.10),float2(1.60,1.14))-0.012,aa));
}
// Falling confetti, two layers. amount is the share of cells that hold a piece.
void tpConfetti(thread float3 &col,float2 q,float t,float aa,float amount) {
    for(int layer=0;layer<2;++layer) {
        float sc=10.0+6.0*float(layer);
        float2 g=float2(q.x*sc+0.35*sin(t*0.5+q.y*3.0+float(layer)),q.y*sc+t*(1.0+0.45*float(layer)));
        float2 id=floor(g), f=fract(g)-0.5;
        float h=hash21(id+float(layer)*37.0);
        if(h>amount) continue;
        float hh=fract(h*91.7);
        float2 d=f-(float2(fract(hh*11.3),fract(hh*23.7))-0.5)*0.55;
        float a=t*(1.5+2.5*hh)+hh*6.28;
        float2 r=float2(d.x*cos(a)+d.y*sin(a),d.y*cos(a)-d.x*sin(a));
        float flip=0.25+0.75*abs(cos(t*(2.0+3.0*hh)+hh*9.0));
        float dd=max(abs(r.x)-0.085,abs(r.y)-0.042*flip);
        tpPut(col,tpCoat(fract(hh*5.9))*1.08,tpInk(dd,aa*sc));
    }
}
// One row of spectators in cells along x. y0 is the shoulder line, sp the spacing.
void tpCrowdRow(thread float3 &col,float2 q,float aa,float t,float y0,float sp,float seed,float dark) {
    if(abs(q.y-y0)>sp*1.6) return;
    float g=q.x/sp+seed*7.31;
    float id=floor(g);
    float2 f=float2((fract(g)-0.5)*sp,q.y-y0);
    float h=hash21(float2(id,seed*31.0+3.0));
    f.y-=0.10*sp*sin(t*(1.4+2.2*h)+h*40.0);
    float3 shade=float3(0.10,0.12,0.24);
    float3 coat=mix(tpCoat(h),shade,dark);
    float3 skin=mix(mix(float3(0.96,0.78,0.62),float3(0.55,0.36,0.24),step(0.62,fract(h*4.7))),shade,dark);
    if(fract(h*3.7)>0.66) {
        float w=0.22*sin(t*5.0+h*20.0);
        tpPut(col,coat,tpInk(tpSeg(f,float2(0.28*sp,-0.05*sp),float2((0.40+w)*sp,0.78*sp))-0.07*sp,aa));
        tpPut(col,skin,tpInk(length(f-float2((0.40+w)*sp,0.82*sp))-0.09*sp,aa));
    }
    tpPut(col,coat,tpInk(tpBox(f-float2(0.0,-0.42*sp),float2(0.40*sp,0.62*sp),0.20*sp),aa));
    tpPut(col,skin,tpInk(length(f-float2(0.0,0.40*sp))-0.27*sp,aa));
    if(fract(h*5.3)>0.42)
        tpPut(col,mix(tpCoat(fract(h*9.1)),shade,dark),tpInk(max(length(f-float2(0.0,0.45*sp))-0.30*sp,0.47*sp-f.y),aa));
}
// Window grid inside a rectangle. Returns float2(coverage, per-window hash).
float2 tpWin(float2 q,float2 c,float2 hs,float2 n,float2 fill,float aa) {
    float2 u=(q-c+hs)/(2.0*hs);
    if(u.x<0.0 || u.x>1.0 || u.y<0.0 || u.y>1.0) return float2(0.0);
    float2 g=u*n;
    float2 f=abs(fract(g)-0.5), cell=2.0*hs/n;
    float d=max((f.x-0.5*fill.x)*cell.x,(f.y-0.5*fill.y)*cell.y);
    return float2(tpInk(d,aa),hash21(floor(g)+c*91.0+3.0));
}
// A street tree: trunk and an autumn crown of three rounds. c is the crown centre.
void tpTree(thread float3 &col,float2 q,float aa,float2 c,float r,float seed) {
    if(abs(q.x-c.x)>r*1.8 || q.y>c.y+r*1.6) return;
    tpPut(col,float3(0.36,0.24,0.16),tpInk(tpR(q,c.x,c.y-r*1.4,r*0.10,r*1.4),aa));
    for(int i=0;i<3;++i) {
        float h=hash21(float2(seed,float(i)));
        float2 o=c+r*float2((float(i)-1.0)*0.62,i==1?0.45:-0.05);
        float2 d=q-o;
        tpPut(col,tpLeaf(fract(h+seed*0.37))*(0.86+0.26*saturate(0.5+(d.y-d.x)/r)),tpInk(length(d)-r*(0.72+0.16*h),aa));
    }
}

// ---- Vignette backdrops. Ground line is y = -0.13 in vignette space. ----
// Plain neighbours on both sides of a landmark that spans x0..x1.
void tpNeighbours(thread float3 &col,float2 q,float aa,float x0,float x1,float seed,float tall) {
    if((q.x>x0 && q.x<x1) || q.y<-0.135) return;
    float w=0.168;
    float g=q.x/w+seed;
    float id=floor(g), fx=(fract(g)-0.5)*w;
    float h=hash21(float2(id,seed*13.0+1.0));
    float top=-0.13+0.17+tall*0.26*h+0.07*fract(h*7.0);
    float3 wall=h<0.35?float3(0.72,0.36,0.26):(h<0.70?float3(0.60,0.40,0.30):float3(0.86,0.72,0.54));
    float d=max(abs(fx)-w*0.475,q.y-top);
    tpPut(col,wall,tpInk(d,aa));
    tpPut(col,wall*1.18,tpInk(max(abs(fx)-w*0.49,abs(q.y-top+0.008)-0.008),aa));
    float2 u=float2(fx+w*0.42,q.y+0.13);
    float2 cell=float2(w*0.21,0.052);
    float2 wi=floor(u/cell), wf=abs(fract(u/cell)-0.5);
    if(u.x>0.0 && wi.x<4.0 && u.y>0.03 && u.y<top+0.13-0.035) {
        float hw=hash21(wi+float2(id*5.0,seed));
        float dw=max((wf.x-0.27)*cell.x,(wf.y-0.33)*cell.y);
        float3 glass=hw>0.55?float3(1.0,0.84,0.48):float3(0.27,0.30,0.44);
        tpPut(col,glass,tpInk(dw,aa));
        // A neighbour waving from a lit window.
        if(hw>0.86) tpPut(col,float3(0.94,0.76,0.60),tpInk(length((fract(u/cell)-float2(0.5,0.42))*cell)-0.0065,aa));
    }
}
// 0: American Museum of Natural History, the turreted 77th Street front.
void tpMuseum(thread float3 &col,float2 q,float aa) {
    float3 stone=float3(0.82,0.58,0.50), dark=float3(0.34,0.24,0.30), slate=float3(0.33,0.32,0.43);
    tpPut(col,stone,tpInk(tpR(q,-0.15,0.01,0.43,0.14),aa));
    tpPut(col,slate,tpInk(tpR(q,-0.15,0.166,0.43,0.020),aa));
    float2 w=tpWin(q,float2(-0.15,0.035),float2(0.415,0.095),float2(20.0,3.0),float2(0.46,0.64),aa);
    tpPut(col,mix(dark,float3(1.0,0.84,0.48),step(0.70,w.y)),w.x);
    for(int i=0;i<2;++i) {
        float x=-0.15+(i==0?-0.31:0.31);
        tpPut(col,stone*1.07,tpInk(tpR(q,x,0.045,0.052,0.175),aa));
        tpPut(col,slate,tpInk(tpTri(q,float2(x-0.066,0.22),float2(x+0.066,0.22),float2(x,0.36)),aa));
        float2 ww=tpWin(q,float2(x,0.06),float2(0.032,0.125),float2(2.0,4.0),float2(0.46,0.6),aa);
        tpPut(col,dark,ww.x);
    }
    tpPut(col,stone*1.12,tpInk(tpR(q,-0.15,0.05,0.108,0.18),aa));
    tpPut(col,slate,tpInk(tpTri(q,float2(-0.275,0.23),float2(-0.025,0.23),float2(-0.15,0.305)),aa));
    tpPut(col,dark,tpInk(tpArch(q,float2(-0.15,-0.075),0.042,0.055),aa));
    tpPut(col,float3(1.0,0.84,0.48),tpInk(tpArch(q,float2(-0.15,-0.085),0.026,0.045),aa));
    for(int i=0;i<3;++i) tpPut(col,dark,tpInk(tpArch(q,float2(-0.15+0.055*float(i-1),0.115),0.016,0.03),aa));
    tpPut(col,float3(0.93,0.88,0.78),tpInk(tpR(q,-0.15,-0.122,0.15,0.008),aa));
    // Parade banners on the towers.
    tpPut(col,float3(0.93,0.47,0.14),tpInk(tpR(q,-0.46,0.0,0.014,0.07),aa));
    tpPut(col,float3(0.93,0.47,0.14),tpInk(tpR(q,0.16,0.0,0.014,0.07),aa));
}
// 1: The Dakota, with its gables, chimneys and dormers.
void tpDakota(thread float3 &col,float2 q,float aa) {
    float3 brick=float3(0.86,0.69,0.42), dark=float3(0.30,0.24,0.24), roof=float3(0.27,0.36,0.33);
    tpPut(col,float3(0.60,0.32,0.24),tpInk(min(tpR(q,-0.36,0.25,0.016,0.10),min(tpR(q,-0.08,0.25,0.016,0.10),tpR(q,0.17,0.25,0.016,0.085))),aa));
    tpPut(col,roof,tpInk(tpR(q,-0.15,0.215,0.40,0.035),aa));
    tpPut(col,brick,tpInk(tpR(q,-0.15,0.025,0.40,0.155),aa));
    tpPut(col,brick*0.86,tpInk(min(abs(q.y-0.075),abs(q.y+0.02))-0.004+max(0.0,abs(q.x+0.15)-0.40),aa));
    for(int i=0;i<3;++i) {
        float x=-0.43+0.28*float(i);
        tpPut(col,brick*1.06,tpInk(tpR(q,x,0.06,0.07,0.19),aa));
        tpPut(col,brick*1.06,tpInk(tpTri(q,float2(x-0.085,0.25),float2(x+0.085,0.25),float2(x,0.385)),aa));
        tpPut(col,roof,tpInk(abs(tpTri(q,float2(x-0.085,0.25),float2(x+0.085,0.25),float2(x,0.385))+0.004)-0.006,aa)*step(0.25,q.y));
        tpPut(col,dark,tpInk(tpArch(q,float2(x,0.275),0.016,0.022),aa));
        float2 wg=tpWin(q,float2(x,0.07),float2(0.05,0.15),float2(2.0,5.0),float2(0.5,0.62),aa);
        tpPut(col,mix(dark,float3(1.0,0.84,0.48),step(0.62,wg.y)),wg.x);
    }
    for(int i=0;i<2;++i) {
        float x=-0.29+0.28*float(i);
        float2 wg=tpWin(q,float2(x,0.07),float2(0.055,0.15),float2(3.0,5.0),float2(0.46,0.62),aa);
        tpPut(col,mix(dark,float3(1.0,0.84,0.48),step(0.66,wg.y)),wg.x);
        tpPut(col,brick*1.08,tpInk(tpTri(q,float2(x-0.03,0.215),float2(x+0.03,0.215),float2(x,0.27)),aa));
    }
    tpPut(col,dark,tpInk(tpArch(q,float2(-0.15,-0.085),0.035,0.045),aa));
    tpPut(col,float3(0.10,0.10,0.13),tpInk(tpR(q,-0.15,-0.127,0.42,0.005),aa));
}
// 2: Columbus Circle: glass towers, the column and its statue, and the gate monument.
void tpCircle(thread float3 &col,float2 q,float aa,float t) {
    float3 glass=float3(0.50,0.67,0.82);
    for(int i=0;i<2;++i) {
        float x=-0.47+0.25*float(i);
        float d=tpR(q,x,0.13,0.085,0.26);
        tpPut(col,glass*(i==0?1.0:0.92),tpInk(d,aa));
        tpPut(col,glass*1.18,tpInk(max(d,min(abs(fract(q.y*26.0)-0.5)/26.0-0.004,abs(fract(q.x*42.0)-0.5)/42.0-0.002)),aa));
        tpPut(col,float3(1.0,0.93,0.78),0.30*tpInk(max(d,abs(q.x-x+0.05)-0.02),aa));
    }
    tpPut(col,glass*0.78,tpInk(tpR(q,-0.345,-0.045,0.24,0.085),aa));
    float2 wb=tpWin(q,float2(-0.345,-0.045),float2(0.23,0.075),float2(16.0,4.0),float2(0.6,0.55),aa);
    tpPut(col,mix(glass*1.15,float3(1.0,0.86,0.52),step(0.72,wb.y)),wb.x);
    // Bronze tower and the steel globe.
    tpPut(col,float3(0.42,0.31,0.22),tpInk(tpR(q,0.20,0.10,0.07,0.23),aa));
    float2 wt=tpWin(q,float2(0.20,0.10),float2(0.06,0.22),float2(5.0,16.0),float2(0.55,0.5),aa);
    tpPut(col,float3(0.90,0.72,0.38),wt.x*0.8);
    float dg=length(q-float2(0.20,-0.085))-0.04;
    tpPut(col,float3(0.74,0.78,0.84),tpInk(abs(dg)-0.003,aa));
    tpPut(col,float3(0.74,0.78,0.84),tpInk(max(dg,min(abs(q.y+0.085)-0.002,abs(tpEll(q-float2(0.20,-0.085),float2(0.018,0.04)))-0.002)),aa));
    // Column, statue and fountain.
    tpPut(col,float3(0.50,0.70,0.86),tpInk(tpEll(q-float2(-0.06,-0.118),float2(0.12,0.014)),aa));
    tpPut(col,float3(0.84,0.82,0.78),tpInk(min(tpR(q,-0.06,-0.105,0.045,0.014),tpR(q,-0.06,-0.08,0.026,0.014)),aa));
    tpPut(col,float3(0.90,0.88,0.84),tpInk(tpR(q,-0.06,0.035,0.011,0.105),aa));
    tpPut(col,float3(0.52,0.44,0.34),tpInk(min(tpR(q,-0.06,0.0,0.02,0.004),min(tpR(q,-0.06,0.045,0.02,0.004),tpR(q,-0.06,0.09,0.02,0.004))),aa));
    tpPut(col,float3(0.90,0.88,0.84),tpInk(tpR(q,-0.06,0.144,0.02,0.005),aa));
    tpPut(col,float3(0.97,0.96,0.93),tpInk(min(tpBox(q-float2(-0.06,0.172),float2(0.009,0.024),0.006),length(q-float2(-0.06,0.205))-0.009),aa));
    for(int i=0;i<4;++i) {
        float x=-0.06+0.045*(float(i)-1.5);
        float jet=0.018+0.006*sin(t*2.0+float(i)*1.7);
        tpPut(col,float3(0.86,0.94,1.0),0.8*tpInk(tpEll(q-float2(x,-0.105+jet),float2(0.004,jet)),aa));
    }
    // Merchants' Gate monument at the park corner.
    tpPut(col,float3(0.86,0.83,0.76),tpInk(min(tpR(q,0.42,-0.03,0.03,0.10),tpR(q,0.42,-0.115,0.06,0.015)),aa));
    tpPut(col,float3(0.98,0.80,0.30),tpInk(min(tpEll(q-float2(0.42,0.086),float2(0.03,0.014)),tpEll(q-float2(0.42,0.108),float2(0.012,0.02))),aa));
}
// 3: Radio City Music Hall with its marquee and blade sign.
void tpRadioCity(thread float3 &col,float2 q,float aa,float t) {
    float3 lime=float3(0.88,0.83,0.73), dark=float3(0.30,0.30,0.40);
    // The slab tower of Rockefeller Center behind.
    tpPut(col,lime*0.90,tpInk(min(tpR(q,-0.43,0.17,0.075,0.30),min(tpR(q,-0.43,0.08,0.11,0.21),tpR(q,-0.43,0.0,0.14,0.13))),aa));
    tpPut(col,dark,0.55*tpInk(max(tpR(q,-0.43,0.15,0.13,0.27),abs(fract(q.x*55.0)-0.5)/55.0-0.004)+max(0.0,min(tpR(q,-0.43,0.17,0.075,0.30),min(tpR(q,-0.43,0.08,0.11,0.21),tpR(q,-0.43,0.0,0.14,0.13)))),aa));
    tpPut(col,lime,tpInk(tpR(q,-0.02,0.035,0.31,0.165),aa));
    float2 w=tpWin(q,float2(-0.02,0.07),float2(0.29,0.11),float2(15.0,1.0),float2(0.34,1.0),aa);
    tpPut(col,mix(dark,float3(1.0,0.86,0.52),0.55*step(0.5,w.y)),w.x);
    tpPut(col,lime*1.07,tpInk(tpR(q,-0.02,0.192,0.31,0.008),aa));
    // Marquee with neon lines and running bulbs.
    float dm=tpR(q,-0.02,-0.075,0.335,0.026);
    tpPut(col,float3(0.10,0.12,0.26),tpInk(dm,aa));
    tpPut(col,float3(1.0,0.30,0.24),tpInk(max(dm+0.003,abs(q.y+0.054)-0.0028),aa));
    tpPut(col,float3(0.35,0.62,1.0),tpInk(max(dm+0.003,abs(q.y+0.096)-0.0028),aa));
    float bulbs=fract(q.x*38.0)-0.5;
    float lit=0.55+0.45*sin(floor(q.x*38.0)*2.1-t*6.0);
    tpPut(col,float3(1.0,0.90,0.55)*lit,tpInk(max(dm,length(float2(bulbs/38.0,q.y+0.105))-0.0035),aa));
    tpPut(col,float3(1.0,0.86,0.46),tpText(q,float2(-0.02,-0.075),tpHall,TP_N(tpHall),0.0031,aa,0.42));
    tpPut(col,float3(1.0,0.90,0.60),tpInk(tpR(q,-0.02,-0.118,0.30,0.012),aa));
    // Blade sign: one letter per row.
    float ds=tpBox(q-float2(0.318,0.105),float2(0.027,0.205),0.012);
    tpPut(col,float3(0.11,0.12,0.26),tpInk(ds,aa));
    tpPut(col,float3(1.0,0.30,0.24),tpInk(abs(ds+0.006)-0.0022,aa));
    float row=floor((0.292-q.y)/0.042);
    if(row>=0.0 && row<9.0)
        tpPut(col,float3(1.0,0.56,0.30)*(0.86+0.14*sin(t*3.0+row)),
              tpText(q,float2(0.318,0.271-0.042*row),tpRadio+int(row),1,0.0046,aa,0.40));
}
// 4: The New York Public Library beyond the trees of Bryant Park.
void tpLibrary(thread float3 &col,float2 q,float aa) {
    float3 marble=float3(0.94,0.92,0.86), dark=float3(0.32,0.33,0.44);
    tpPut(col,marble*0.93,tpInk(tpR(q,-0.12,0.0,0.40,0.13),aa));
    tpPut(col,float3(0.50,0.56,0.58),tpInk(tpR(q,-0.12,0.14,0.40,0.012),aa));
    for(int i=0;i<2;++i) {
        float x=-0.12+(i==0?-0.265:0.265);
        for(int j=0;j<4;++j) tpPut(col,dark,tpInk(tpArch(q,float2(x+0.06*(float(j)-1.5),-0.015),0.016,0.05),aa));
    }
    tpPut(col,marble,tpInk(tpR(q,-0.12,0.025,0.135,0.155),aa));
    tpPut(col,marble*1.04,tpInk(tpR(q,-0.12,0.195,0.145,0.02),aa));
    tpPut(col,marble*0.90,tpInk(tpR(q,-0.12,0.156,0.14,0.006),aa));
    for(int i=0;i<3;++i) tpPut(col,dark,tpInk(tpArch(q,float2(-0.12+0.078*float(i-1),-0.035),0.023,0.075),aa));
    for(int i=0;i<4;++i) {
        float x=-0.12+0.078*(float(i)-1.5);
        tpPut(col,marble*1.05,tpInk(tpR(q,x,0.015,0.0085,0.135),aa));
        tpPut(col,marble*0.88,tpInk(tpR(q,x+0.006,0.015,0.0025,0.135),aa));
    }
    for(int i=0;i<3;++i) tpPut(col,marble*(0.99-0.04*float(i)),tpInk(tpR(q,-0.12,-0.106-0.008*float(i),0.19+0.015*float(i),0.004),aa));
    // The two lions on their plinths.
    for(int i=0;i<2;++i) {
        float x=-0.12+(i==0?-0.20:0.20), s=i==0?1.0:-1.0;
        tpPut(col,marble*0.96,tpInk(tpR(q,x,-0.108,0.03,0.014),aa));
        tpPut(col,float3(0.88,0.80,0.64),tpInk(min(tpEll(q-float2(x,-0.085),float2(0.026,0.012)),length(q-float2(x+0.02*s,-0.072))-0.012),aa));
    }
}
// 5: The department store on Herald Square, with its sign, star and awnings.
void tpStore(thread float3 &col,float2 q,float aa,float t) {
    float3 brick=float3(0.66,0.33,0.25), trim=float3(0.93,0.87,0.74), dark=float3(0.26,0.22,0.30);
    tpPut(col,brick,tpInk(tpR(q,-0.12,0.065,0.46,0.195),aa));
    tpPut(col,trim,tpInk(min(tpR(q,-0.12,0.262,0.47,0.012),tpR(q,-0.12,-0.035,0.46,0.006)),aa));
    float2 w=tpWin(q,float2(-0.12,0.075),float2(0.44,0.10),float2(17.0,3.0),float2(0.52,0.66),aa);
    tpPut(col,mix(dark,float3(1.0,0.85,0.50),step(0.45,w.y)),w.x);
    // Garland with lights along the cornice.
    float sag=0.238+0.012*abs(sin(q.x*26.0));
    tpPut(col,float3(0.16,0.42,0.24),tpInk(max(abs(q.y-sag)-0.006,abs(q.x+0.12)-0.46),aa));
    float lights=fract(q.x*52.0)-0.5;
    tpPut(col,mix(float3(1.0,0.84,0.40),float3(0.95,0.25,0.20),step(0.5,fract(floor(q.x*52.0)*0.5)))*(0.75+0.25*sin(t*4.0+floor(q.x*52.0))),
          tpInk(max(length(float2(lights/52.0,q.y-sag))-0.004,abs(q.x+0.12)-0.46),aa));
    // Sign board with the star.
    tpPut(col,trim,tpInk(tpBox(q-float2(-0.12,0.185),float2(0.25,0.042),0.012),aa));
    tpPut(col,float3(0.84,0.12,0.12),tpInk(tpStar(q-float2(-0.315,0.186),0.034),aa));
    tpPut(col,float3(0.84,0.12,0.12),tpText(q,float2(-0.08,0.185),tpMacys,TP_N(tpMacys),0.0096,aa,0.36));
    // Shop windows and red awnings.
    float2 sw=tpWin(q,float2(-0.12,-0.09),float2(0.44,0.035),float2(9.0,1.0),float2(0.72,1.0),aa);
    tpPut(col,float3(1.0,0.88,0.58),sw.x);
    float scallop=0.008*abs(sin(q.x*64.0));
    tpPut(col,float3(0.84,0.12,0.12),tpInk(max(abs(q.x+0.12)-0.45,max(q.y+0.045,-0.075+scallop-q.y)),aa));
    tpPut(col,float3(0.97,0.94,0.88),tpInk(max(abs(q.x+0.12)-0.45,max(abs(q.y+0.062)-0.003,0.0)),aa)*0.8);
}

// Street-level celebration for milestone k. q is screen space, tv the time
// since the parade marker arrived there. Returns a full colour.
float3 tpVignette(float2 q,float aa,float t,float tv,int k) {
    float fk=float(k);
    // Morning sky, thin cloud and hazy towers.
    float3 col=mix(float3(1.0,0.90,0.74),float3(0.55,0.76,0.94),smoothstep(-0.10,0.50,q.y));
    if(q.y>-0.14) {
        col=mix(col,float3(1.0,0.97,0.92),0.55*smoothstep(0.52,0.80,fbm(float2(q.x*2.0+t*0.012+fk*3.0,q.y*6.0))));
        float g=q.x/0.075+fk*3.7;
        float h=hash21(float2(floor(g),7.0+fk));
        float top=-0.13+0.20+0.34*h*h;
        float d=max((abs(fract(g)-0.5)-0.40-0.08*fract(h*5.0))*0.075,q.y-top);
        tpPut(col,mix(float3(0.64,0.73,0.88),float3(1.0,0.90,0.76),saturate(0.35-q.y)),0.62*tpInk(d,aa));
        // Landmark and its neighbours.
        float x0=-0.60, x1=0.30;
        if(k==2) { x0=-0.59; x1=0.50; } else if(k==3) { x0=-0.58; x1=0.35; }
        else if(k==4) { x0=-0.89; x1=0.89; } else if(k==5) { x0=-0.59; x1=0.35; }
        tpNeighbours(col,q,aa,x0,x1,fk*1.7+0.3,k>=2?1.0:0.35);
        switch(k) {
            case 0: tpMuseum(col,q,aa); break;
            case 1: tpDakota(col,q,aa); break;
            case 2: tpCircle(col,q,aa,t); break;
            case 3: tpRadioCity(col,q,aa,t); break;
            case 4: tpLibrary(col,q,aa); break;
            default: tpStore(col,q,aa,t); break;
        }
        // Street trees: park sides get more of them.
        if(k==0 || k==1 || k==4) {
            for(int i=0;i<4;++i) {
                float x=(k==4?(i<2?-0.80+0.19*float(i):0.42+0.19*float(i-2)):0.40+0.15*float(i));
                tpTree(col,q,aa,float2(x,0.02+0.02*hash21(float2(float(i),fk))),0.058+0.012*hash21(float2(fk,float(i))),fk*5.0+float(i));
            }
        }
        if(k==2) { tpTree(col,q,aa,float2(0.56,0.0),0.06,3.0); tpTree(col,q,aa,float2(0.72,0.02),0.07,4.0); tpTree(col,q,aa,float2(0.86,0.0),0.06,5.0); }
        if(k==1) tpTree(col,q,aa,float2(-0.74,0.0),0.055,9.0);
    }
    // Pavement, far-side crowd behind a barricade, and bleachers at the turns and the finish.
    if(q.y<-0.03) {
        if(q.y<-0.128) col=float3(0.86,0.82,0.74);
        if((k==2 || k==5) && q.x>0.36 && q.x<0.89 && q.y>-0.14) {
            tpPut(col,float3(0.56,0.58,0.64),tpInk(tpR(q,0.625,-0.085,0.255,0.05),aa));
            for(int i=3;i>=0;--i) tpCrowdRow(col,q,aa,t,-0.050-0.026*float(i)+0.052,0.026,5.0+float(i),0.0);
        }
        tpCrowdRow(col,q,aa,t,-0.120,0.026,1.0+fk,0.0);
        tpCrowdRow(col,q,aa,t,-0.143,0.030,2.0+fk,0.0);
        tpPut(col,float3(0.22,0.38,0.72),tpInk(min(abs(q.y+0.160)-0.0045,max(abs(fract(q.x*9.0)-0.5)/9.0-0.003,abs(q.y+0.166)-0.012)),aa));
    }
    if(q.y<-0.172) {
        col=mix(float3(0.40,0.40,0.47),float3(0.33,0.33,0.41),saturate((-0.17-q.y)*4.0));
        col+=0.05*step(0.93,hash21(floor(q*float2(260.0,150.0))))*tpCoat(hash21(floor(q*float2(260.0,150.0))+3.0));
        if(k==5) {
            // The green carpet of the performance area with its star.
            float2 s=float2(q.x-0.05,(q.y+0.29)*2.6);
            tpPut(col,float3(0.16,0.46,0.30),tpInk(tpBox(float2(q.x-0.05,q.y+0.29),float2(0.60,0.085),0.03),aa));
            tpPut(col,float3(0.96,0.93,0.86),tpInk(tpStar(s,0.17)/2.6,aa));
        }
    }
    // The parade drifts right; positions are set for the middle of the visit.
    float X=q.x-0.028*(tv-4.5);
    float3 coat=k==0?float3(0.82,0.16,0.14):(k==1?float3(0.14,0.21,0.48):(k==2?float3(0.14,0.44,0.30):
               (k==3?float3(0.17,0.32,0.74):(k==4?float3(0.46,0.23,0.54):float3(0.84,0.14,0.14)))));
    float3 trim=(k==1 || k==5)?float3(0.97,0.95,0.90):float3(0.99,0.82,0.32);
    float bandEnd=k==3?-0.02:-0.36;
    float bx=0.60;
    float by=0.185+0.012*sin(t*0.9+fk);
    float bsway=0.010*sin(t*0.6+fk*2.0);
    float br=k==1?0.125:0.118;
    // Balloon tethers, then the balloon over the rooftops.
    if(q.y>-0.20 && abs(X-bx)<0.30) {
        float dt=1.0;
        for(int i=0;i<4;++i) {
            float hx=bx+0.105*(float(i)-1.5);
            dt=min(dt,tpSeg(float2(X,q.y),float2(hx+0.013,-0.150),float2(bx+bsway+0.03*(float(i)-1.5),by-br*0.75)));
        }
        tpPut(col,float3(0.95,0.93,0.88),0.85*tpInk(dt-0.0011,aa));
        int kind=k==1?1:(k==4?2:0);
        float3 tint=k==3?float3(0.99,0.76,0.22):(k==2?float3(0.24,0.44,0.82):float3(0.86,0.16,0.14));
        tpBalloon(col,(float2(X,q.y)-float2(bx+bsway,by))/br,aa/br,kind,tint);
    }
    if(q.y<-0.03 && q.y>-0.45) {
        // Float or troupe in the middle of the street.
        float2 fl=(float2(X,q.y)-float2(0.14,-0.265))/0.10;
        if(k==0) {
            tpFloatBase(col,fl,aa/0.10,1.55,float3(0.90,0.48,0.14),float3(0.98,0.80,0.34));
            tpTurkey(col,(fl-float2(0.0,1.42))/0.86,aa/0.086);
        } else if(k==5) {
            tpSleigh(col,fl*1.1,aa/0.091,t*1.4);
        } else if(k==2) {
            tpFloatBase(col,fl,aa/0.10,1.45,float3(0.20,0.48,0.32),float3(0.95,0.90,0.78));
            float da=length(fl-float2(0.0,1.28))-0.70+0.10*saturate(1.0-abs(fl.x)*3.0)*step(1.3,fl.y);
            tpPut(col,float3(0.36,0.24,0.14),tpInk(tpSeg(fl,float2(0.0,1.9),float2(0.08,2.16))-0.04,aa/0.10));
            tpPut(col,float3(0.30,0.56,0.26),tpInk(tpEll(fl-float2(0.26,2.10),float2(0.22,0.09)),aa/0.10));
            tpPut(col,tpPuff(float3(0.86,0.16,0.15),(fl-float2(0.0,1.28))/0.7,da/0.7),tpInk(da,aa/0.10));
        } else if(k==4) {
            tpFloatBase(col,fl,aa/0.10,1.50,float3(0.60,0.30,0.50),float3(0.98,0.80,0.34));
            for(int i=0;i<3;++i) {
                float2 c=float2(-0.85+0.85*float(i),i==1?1.22:0.98);
                float2 r=i==1?float2(0.68,0.56):float2(0.42,0.34);
                float dp=tpEll(fl-c,r);
                float3 pk=float3(0.94,0.50,0.14)*(0.90+0.10*cos((fl.x-c.x)/r.x*7.0));
                tpPut(col,float3(0.30,0.46,0.22),tpInk(tpR(fl,c.x,c.y+r.y,0.06,0.10),aa/0.10));
                tpPut(col,tpPuff(pk,(fl-c)/r.x,dp/r.x),tpInk(dp,aa/0.10));
            }
        } else {
            for(int i=0;i<5;++i) {
                float2 c=float2(-0.08+0.105*float(i),-0.235-0.05*float(i%2));
                float h=hash21(float2(float(i),fk+5.0));
                tpFigure(col,(float2(X,q.y)-c)/0.095,aa/0.095,t*5.0+float(i)*1.3,h,
                         k==1?tpCoat(fract(h*3.1)):coat,k==1?tpCoat(fract(h*7.7+0.3)):trim,k==1?5:4);
            }
        }
        // Balloon handlers.
        for(int i=0;i<4;++i) {
            float2 c=float2(bx+0.105*(float(i)-1.5),-0.245-0.025*float(i%2));
            tpFigure(col,(float2(X,q.y)-c)/0.090,aa/0.090,t*5.0+float(i),hash21(float2(float(i),fk)),
                     float3(0.95,0.62,0.18),float3(0.20,0.24,0.44),3);
        }
        // Marching band in three ranks, led by a drum major.
        for(int r=0;r<3;++r) {
            float feet=-0.212-0.047*float(r), sc=0.084+0.012*float(r), sp=0.080;
            float g=(X+0.86+0.022*float(r))/sp;
            float id=floor(g);
            if(id<0.0 || X>bandEnd || q.y<feet-0.01 || q.y>feet+sc*1.5) continue;
            float2 loc=float2((fract(g)-0.5)*sp,q.y-feet)/sc;
            int kind=(r==2 && fmod(id,3.0)==1.0)?2:1;
            tpFigure(col,loc,aa/sc,t*6.0+float(r)*3.14159,hash21(float2(id,float(r)+fk)),coat,trim,kind);
        }
        tpFigure(col,(float2(X,q.y)-float2(bandEnd+0.085,-0.262))/0.108,aa/0.108,t*6.0,0.3,coat,trim,6);
    }
    // Near-side spectators and falling confetti.
    tpCrowdRow(col,q,aa,t,-0.405,0.070,9.0+fk,0.45);
    tpConfetti(col,q,t,aa,0.34);
    return col;
}

// ---- Skyline opening. ----
// Strip of hash-height towers. Returns coverage; side is 0 on the sunlit left
// face and 1 on the shaded right, h the tower's hash.
float tpTowers(float2 p,float w,float base,float lo,float hi,float seed,float aa,thread float &side,thread float &h) {
    float g=p.x/w+seed;
    float f=fract(g)-0.5;
    h=hash21(float2(floor(g),seed*3.0+1.0));
    float top=base+lo+(hi-lo)*h*h;
    float halfW=0.30+0.19*fract(h*5.7);
    float crown=step(0.5,fract(h*9.1))*step(halfW*0.55,abs(f));
    top-=0.22*(top-base)*crown;
    side=step(-halfW*0.25,f);
    return tpInk(max((abs(f)-halfW)*w,p.y-top),aa);
}
// Suspension bridge silhouette. b is measured from the middle of the deck at
// water level and s scales it. Returns a distance.
float tpBridge(float2 b,float s) {
    b/=s;
    float ax=abs(b.x);
    float deck=max(abs(b.y-0.012)-0.0022,ax-0.20);
    float towers=max(abs(ax-0.085)-0.0048,max(b.y-0.070,-b.y));
    float mainCable=max(abs(b.y-(0.016+0.050*ax*ax/0.007225))-0.0012,ax-0.085);
    float sideCable=max(abs(b.y-(0.066-0.54*(ax-0.085)))-0.0012,max(0.085-ax,ax-0.185));
    return min(min(deck,towers),min(mainCable,sideCable))*s;
}
// Looking south over Central Park toward Midtown. u is seconds either side of
// the loop point and drives the slow pan. Returns a full colour.
float3 tpSkyline(float2 p,float aa,float t,float u) {
    float pan=0.0035*u;
    float3 col=mix(float3(1.0,0.88,0.69),float3(0.47,0.69,0.92),smoothstep(-0.06,0.46,p.y));
    col+=float3(1.0,0.72,0.36)*0.38*exp(-length((p-float2(-0.66,0.0))*float2(1.0,1.7))*3.6);
    if(p.y>-0.2) {
        float cl=fbm(float2(p.x*2.1+pan*2.0+t*0.006,p.y*7.0+2.0));
        col=mix(col,float3(1.0,0.96,0.90),0.62*smoothstep(0.50,0.80,cl)*smoothstep(-0.02,0.20,p.y));
        // Harbour haze, the far shore and downtown.
        float hz=-0.035;
        col=mix(col,float3(0.66,0.79,0.90),tpInk(p.y-hz,aa));
        float side=0.0, h=0.0;
        float far=tpTowers(float2(p.x+pan*0.5,p.y),0.021,hz-0.01,0.012,0.085,2.0,aa,side,h);
        far*=smoothstep(0.62,0.40,abs(p.x+pan*0.5-0.05));
        tpPut(col,mix(float3(0.70,0.77,0.89),float3(0.62,0.70,0.85),side),far);
        // Midtown in two depths.
        float back=tpTowers(float2(p.x+pan,p.y),0.047,-0.11,0.09,0.27,5.0,aa,side,h);
        tpPut(col,mix(float3(0.80,0.74,0.80),float3(0.54,0.59,0.76),side),back);
        float2 pm=float2(p.x+pan*1.3,p.y);
        // Empire State Building and the Chrysler Building.
        {
            float2 e=pm-float2(0.075,0.0);
            float de=min(min(max(abs(e.x)-0.050,e.y-0.105),max(abs(e.x)-0.036,e.y-0.185)),
                     min(min(max(abs(e.x)-0.025,e.y-0.228),max(abs(e.x)-0.013,e.y-0.250)),
                         min(max(abs(e.x)-0.0055,e.y-0.276),max(abs(e.x)-0.0016,e.y-0.315))));
            float3 c=mix(float3(0.96,0.86,0.72),float3(0.56,0.56,0.68),step(-0.006,e.x));
            c*=0.92+0.08*step(0.5,fract(e.x*210.0));
            tpPut(col,c,tpInk(de,aa));
            float2 c2=pm-float2(-0.335,0.0);
            float dc=min(min(max(abs(c2.x)-0.027,c2.y-0.135),max(abs(c2.x)-0.019,c2.y-0.165)),
                     min(tpTri(c2,float2(-0.019,0.16),float2(0.019,0.16),float2(0.0,0.246)),max(abs(c2.x)-0.0014,c2.y-0.292)));
            float3 cc=mix(float3(0.94,0.90,0.84),float3(0.58,0.64,0.78),step(-0.004,c2.x));
            cc=mix(cc,float3(0.40,0.46,0.62),step(0.165,c2.y)*step(0.5,fract((c2.y+abs(c2.x)*1.2)*52.0)));
            tpPut(col,cc,tpInk(dc,aa));
            // Two slender towers on the park's south edge.
            float dn=min(max(abs(pm.x+0.115)-0.0075,pm.y-0.262),max(abs(pm.x-0.275)-0.0085,pm.y-0.225));
            tpPut(col,mix(float3(0.92,0.90,0.90),float3(0.62,0.68,0.80),step(0.0,(pm.x<0.0?pm.x+0.115:pm.x-0.275))),tpInk(dn,aa));
        }
        float front=tpTowers(pm,0.058,-0.12,0.06,0.17,9.0,aa,side,h);
        float3 fc=mix(float3(0.80,0.60,0.52),float3(0.36,0.40,0.60),side);
        float2 wg=float2(pm.x*150.0,pm.y*105.0);
        fc=mix(fc,float3(1.0,0.86,0.52),0.55*step(0.60,hash21(floor(wg)+h*40.0))*step(abs(fract(wg.x)-0.5),0.28)*step(abs(fract(wg.y)-0.5),0.30));
        tpPut(col,fc,front);
        // Pale apartment houses along the edge of the park.
        float edge=tpTowers(float2(p.x+pan*1.6,p.y),0.071,-0.16,0.035,0.085,13.0,aa,side,h);
        tpPut(col,mix(float3(0.98,0.90,0.76),float3(0.74,0.68,0.66),side),edge);
        // East River on the left, crossed by two suspension bridges.
        if(p.x<-0.56 && p.y<hz+0.10) {
            float wl=smoothstep(-0.70,-0.78,p.x+(p.y-hz)*0.9)*step(p.y,hz);
            tpPut(col,float3(0.60,0.75,0.87),wl);
            col+=0.10*wl*step(0.86,noise2(float2(p.x*60.0,p.y*240.0-t*0.4)));
            tpPut(col,float3(0.66,0.71,0.83),smoothstep(-0.62,-0.70,p.x)*tpInk(tpBridge(float2(p.x+pan*0.6+0.735,p.y-hz+0.002),0.50),aa));
            tpPut(col,float3(0.50,0.40,0.42),tpInk(tpBridge(float2(p.x+pan*0.8+0.775,p.y-hz+0.016),1.15),aa));
        }
        // Hudson on the right with a little light on it.
        if(p.x>0.70 && p.y<hz) {
            float wm=smoothstep(0.70,0.78,p.x-(p.y-hz)*0.9);
            tpPut(col,float3(0.56,0.72,0.86),wm);
            col+=0.10*wm*step(0.86,noise2(float2(p.x*60.0,p.y*240.0+t*0.4)));
        }
    }
    // Central Park in autumn: rows of round crowns growing toward the viewer.
    if(p.y<-0.09) {
        if(p.y<-0.135) col=float3(0.40,0.42,0.20);
        for(int row=0;row<6;++row) {
            float fr=float(row);
            float y=-0.135-0.034*fr-0.012*fr*fr;
            float s=0.034+0.015*fr;
            if(row==3) {
                // The Lake, between the middle rows.
                float dl=tpEll(p-float2(0.20-pan*2.6,-0.272),float2(0.25,0.020));
                tpPut(col,float3(0.50,0.70,0.86),tpInk(dl,aa));
                col+=0.16*tpInk(dl,aa)*step(0.80,noise2(float2(p.x*70.0+t*0.5,p.y*300.0)));
            }
            if(p.y>y+s*1.2 || p.y<y-s*2.6) continue;
            for(int L=0;L<2;++L) {
                float g=(p.x+pan*(2.0+fr*0.7))/(s*1.25)+0.5*float(L)+fr*3.3;
                float id=floor(g);
                float h=hash21(float2(id,fr*7.0+float(L)*3.0));
                float2 d=float2((fract(g)-0.5)*s*1.25,p.y-(y+s*(0.5*h-0.6*float(L))));
                float r=s*(0.60+0.20*fract(h*13.0));
                float3 leaf=tpLeaf(fract(h*3.7+fr*0.11))*(0.80+0.34*saturate(0.5+(d.y-d.x*0.8)/r*0.6));
                leaf=mix(leaf,float3(1.0,0.90,0.76),0.20*saturate(1.0-fr*0.2));
                tpPut(col,leaf,tpInk(max(length(d)-r,-(p.y-y+s*2.4)),aa));
                if(p.y<y-s*0.2) tpPut(col,tpLeaf(fract(h*3.7+fr*0.11))*0.74,tpInk(abs(d.x)-s*0.62,aa)*step(d.y,0.0));
            }
        }
    }
    // Three giant balloons riding over the rooftops.
    for(int i=0;i<3;++i) {
        float2 c=i==0?float2(-0.50,0.115):(i==1?float2(0.515,0.170):float2(0.285,0.060));
        float r=i==0?0.088:(i==1?0.066:0.058);
        c+=float2(0.008*sin(t*0.45+float(i)*2.0)-pan*1.9,0.012*sin(t*0.8+float(i)*1.7));
        if(abs(p.x-c.x)>r*1.6 || p.y>c.y+r*1.5) continue;
        float dt=min(tpSeg(p,c+float2(-0.35*r,-0.7*r),float2(c.x-0.10*r,-0.15)),tpSeg(p,c+float2(0.35*r,-0.7*r),float2(c.x+0.10*r,-0.15)));
        tpPut(col,float3(0.96,0.94,0.90),0.8*tpInk(dt-0.0009,aa));
        tpBalloon(col,(p-c)/r,aa/r,i==0?3:(i==1?0:1),float3(0.86,0.16,0.14));
    }
    return col;
}

// ---- The route map. ----
// City block coverage at map position m; id receives the block index.
float tpBlock(float2 m,float aa,thread float2 &id) {
    float2 g=float2(m.x/0.15,m.y/0.05);
    id=floor(g);
    float2 f=fract(g);
    float n=77.0-floor(g.y+0.5);
    float wide=float(n==79.0 || n==72.0 || n==66.0 || n==59.0 || n==57.0 || n==50.0 || n==42.0 || n==34.0 || n==23.0);
    float de=(0.5-abs(f.x-0.5))*0.15-0.0095;
    float ds=(0.5-abs(f.y-0.5))*0.05-mix(0.0052,0.0090,wide);
    return saturate(de/(aa*1.25))*saturate(ds/(aa*1.7));
}
float3 tpRoof(float2 id,float south) {
    float h=hash21(id+11.0);
    float3 warm=h<0.30?float3(0.86,0.58,0.46):(h<0.58?float3(0.92,0.80,0.63):(h<0.82?float3(0.90,0.68,0.50):float3(0.80,0.74,0.68)));
    float3 cool=h<0.34?float3(0.62,0.68,0.80):(h<0.62?float3(0.84,0.80,0.76):(h<0.84?float3(0.89,0.71,0.59):float3(0.72,0.76,0.84)));
    return mix(warm,cool,south);
}
// Rectangle given in map miles; returns an approximate screen distance.
float tpPlot(float2 m,float2 lo,float2 hi) {
    return max(max(lo.x-m.x,m.x-hi.x)*0.8,max(lo.y-m.y,m.y-hi.y)*0.6);
}
// Text along a direction on the map: dir is the unit baseline.
float tpTextAlong(float2 p,float2 c,float2 dir,constant char *s,int count,float scale,float aa) {
    float2 q=float2(dot(p-c,dir),dot(p-c,float2(-dir.y,dir.x)));
    return tpText(q,float2(0.0),s,count,scale,aa,0.44);
}
// Illustrated map with the route, pins, badges and marker. miles is the
// distance covered; cur the latest milestone reached; quiet fades the badge
// while a vignette opens. Returns a full colour.
float3 tpMap(float2 p,float aa,float t,float tau,int v,float miles,int cur,float quiet) {
    float2 m=tpUnprojDelta(p-tpMapO);
    float3 ground=float3(0.96,0.91,0.79);
    float3 col=ground;
    float shore=-0.60-0.08*smoothstep(0.7,1.3,m.y);
    float dpark=max(max(0.011-m.x,m.x-0.439)*0.8,(m.y-0.889)*0.6);
    float south=saturate(smoothstep(0.80,1.00,m.y)+smoothstep(0.40,0.50,m.x));
    // Blocks: a wall face, then the roof drawn a little higher.
    if(dpark>-0.012 && m.x>shore+0.03) {
        float2 id=float2(0.0), idr=float2(0.0);
        float lift=0.0045+0.0035*south;
        float foot=tpBlock(m,aa,id);
        float roof=tpBlock(m+tpUnprojDelta(float2(0.0,-lift)),aa,idr);
        tpPut(col,tpRoof(id,south)*0.70,foot);
        float3 rc=tpRoof(idr,south);
        tpPut(col,rc,roof);
        // Broadway cuts across the grid.
        float2 cc=tpProj(float2(0.0,0.9));
        float dbw=min(tpSeg(p,cc,tpProj(float2(0.30,2.15))),min(tpSeg(p,cc,tpProj(float2(-0.414,0.0))),
                  tpSeg(p,tpProj(float2(0.30,2.15)),tpProj(float2(0.396,2.55)))))-0.0052;
        tpPut(col,ground,tpInk(dbw,aa));
        // Landmark plots.
        tpPut(col,float3(0.60,0.64,0.32),tpInk(tpPlot(m,float2(-0.140,-0.195),float2(-0.0095,-0.0052)),aa));
        tpPut(col,float3(0.84,0.56,0.46),tpInk(tpPlot(m,float2(-0.120,-0.165),float2(-0.025,-0.030)),aa));
        tpPut(col,float3(0.87,0.68,0.36),tpInk(tpPlot(m,float2(-0.075,0.2052),float2(-0.0095,0.2448)),aa));
        tpPut(col,float3(0.23,0.28,0.50),tpInk(tpPlot(m,float2(0.3095,1.3052),float2(0.375,1.3448)),aa));
        tpPut(col,float3(1.0,0.42,0.30),tpInk(abs(tpPlot(m,float2(0.3095,1.3052),float2(0.375,1.3448))+0.003)-0.0012,aa));
        tpPut(col,float3(0.62,0.66,0.33),tpInk(tpPlot(m,float2(0.3095,1.7590),float2(0.4405,1.8448)),aa));
        tpPut(col,float3(0.95,0.93,0.87),tpInk(tpPlot(m,float2(0.395,1.765),float2(0.4405,1.838)),aa));
        tpPut(col,float3(0.82,0.15,0.14),tpInk(tpPlot(m,float2(0.130,2.1052),float2(0.262,2.1448)),aa));
        tpPut(col,float3(0.98,0.95,0.88),tpInk(tpStar(p-tpProj(float2(0.196,2.125)),0.0095),aa));
        // Columbus Circle.
        float dci=length((p-cc)*float2(1.0,1.25))-0.021;
        tpPut(col,ground,tpInk(dci-0.006,aa));
        tpPut(col,float3(0.56,0.72,0.84),tpInk(dci,aa));
        tpPut(col,float3(0.95,0.93,0.88),tpInk(length(p-cc-float2(0.0,0.004))-0.0055,aa));
    }
    // Central Park.
    if(dpark<aa) {
        float3 park=float3(0.60,0.62,0.33);
        float lawn=tpInk(min(tpEll(p-tpProj(float2(0.105,0.47)),float2(0.040,0.022)),tpEll(p-tpProj(float2(0.23,-0.22)),float2(0.060,0.030))),aa);
        float wob=0.006*sin(p.x*70.0)+0.005*sin(p.y*90.0+1.0);
        float lake=tpInk(min(tpEll(p-tpProj(float2(0.21,0.15)),float2(0.062,0.022))+wob,
                         min(tpEll(p-tpProj(float2(0.36,0.83)),float2(0.022,0.011)),tpEll(p-tpProj(float2(0.25,-0.48)),float2(0.085,0.040))+wob)),aa);
        float keep=(1.0-lake)*(1.0-0.92*lawn);
        float3 pc=mix(park,float3(0.74,0.77,0.40),lawn);
        for(int L=0;L<2;++L) {
            float2 g=p*58.0+float(L)*float2(0.5,0.41);
            float2 id=floor(g), f=fract(g)-0.5;
            float h=hash21(id+float(L)*17.0);
            float2 d=f-(float2(fract(h*7.3),fract(h*13.1))-0.5)*0.20;
            float3 leaf=tpLeaf(fract(h*3.7))*(0.86+0.26*saturate(0.5+(d.y-d.x)*1.4));
            pc=mix(pc,leaf,keep*tpInk(length(d)-0.29-0.10*fract(h*29.0),aa*58.0));
        }
        pc=mix(pc,float3(0.52,0.72,0.86)+0.10*step(0.82,noise2(float2(p.x*90.0+t*0.3,p.y*260.0))),lake);
        pc=mix(pc,float3(0.80,0.74,0.58),tpInk(abs(dpark+0.004)-0.0012,aa));
        tpPut(col,pc,tpInk(dpark,aa));
        tpPut(col,float3(0.22,0.33,0.20),0.75*tpTextAlong(p,tpProj(float2(0.225,0.57)),normalize(tpMapA),tpPark,TP_N(tpPark),0.0050,aa)*tpInk(dpark,aa));
    }
    // Hudson River with a greenway and Midtown piers.
    if(m.x<shore+0.05) {
        float dr=(m.x-shore)*0.8;
        tpPut(col,float3(0.62,0.66,0.34),tpInk(dr-0.024,aa));
        float pier=step(1.0,m.y)*step(fract(m.y/0.10),0.34);
        float3 water=float3(0.47,0.66,0.80)+0.05*sin(p.y*180.0+3.0*sin(p.x*26.0+t*0.4));
        tpPut(col,water,tpInk(dr,aa));
        tpPut(col,float3(0.84,0.78,0.64),tpInk(max(-dr,max(dr+0.045,0.5-pier)),aa));
        tpPut(col,float3(0.96,0.98,1.0),0.75*tpTextAlong(p,float2(-0.755,-0.322),normalize(tpMapA),tpRiver,TP_N(tpRiver),0.0034,aa));
    }
    // District lettering.
    if(dpark>0.0) {
        tpPut(col,float3(0.36,0.26,0.24),0.55*tpTextAlong(p,tpProj(float2(-0.36,0.50)),normalize(tpMapA),tpWest,TP_N(tpWest),0.0040,aa));
        tpPut(col,float3(0.22,0.24,0.40),0.55*tpTextAlong(p,tpProj(float2(0.62,1.52)),normalize(tpMapA),tpMid,TP_N(tpMid),0.0046,aa));
        // The Empire State Building standing on its block at 34th and 5th.
        float2 e=p-tpProj(float2(0.43,2.13));
        float de=min(max(abs(e.x)-0.0085,max(e.y-0.040,-e.y)),min(max(abs(e.x)-0.0055,max(e.y-0.056,-e.y)),max(abs(e.x)-0.0012,max(e.y-0.076,-e.y))));
        tpPut(col,mix(float3(0.95,0.88,0.76),float3(0.56,0.58,0.70),step(0.0,e.x)),tpInk(de,aa));
    }

    // Route: the untravelled part is dotted, the travelled part a glowing ribbon.
    float2 best=float2(10.0,0.0);
    float2 a=tpProj(tpVert[0]);
    for(int i=1;i<5;++i) {
        float2 b=tpProj(tpVert[i]);
        float2 pa=p-a, ba=b-a;
        float hh=saturate(dot(pa,ba)/dot(ba,ba));
        float d=length(pa-ba*hh);
        if(d<best.x) best=float2(d,mix(tpVertMile[i-1],tpVertMile[i],hh));
        a=b;
    }
    if(best.x<0.06) {
        float done=saturate((miles-best.y)/0.004+0.5);
        float dash=step(0.45,fract(best.y*42.0));
        tpPut(col,float3(0.18,0.22,0.42),0.80*(1.0-done)*dash*tpInk(best.x-0.0026,aa));
        col+=float3(1.0,0.66,0.20)*0.42*done*exp(-best.x*95.0);
        float shimmer=0.88+0.12*sin(best.y*70.0-t*3.2);
        tpPut(col,float3(0.82,0.46,0.10),done*tpInk(best.x-0.0078,aa));
        tpPut(col,mix(float3(1.0,0.70,0.20),float3(1.0,0.90,0.52),saturate(1.0-best.x/0.005))*shimmer,done*tpInk(best.x-0.0058,aa));
    }

    // Pins, labels and the badge of the milestone just reached.
    float3 navy=float3(0.07,0.11,0.26), gold=float3(1.0,0.80,0.34), cream=float3(0.99,0.95,0.84);
    for(int k=0;k<6;++k) {
        float2 c=tpProj(tpPinAt[k]);
        if(abs(p.x-c.x)>0.36 || abs(p.y-c.y)>0.13) continue;
        float since=tau-tpArrive(k,v);
        float lit=saturate(since/0.35);
        float pop=1.0+(since>0.0?0.38*exp(-3.2*since)*sin(since*10.0):0.0);
        float2 q=(p-c)/pop;
        float2 head=float2(0.0,0.034);
        tpPut(col,float3(0.20,0.16,0.20),0.30*tpInk(tpEll(p-c,float2(0.012,0.005)),aa));
        if(since>0.0 && since<1.6) {
            float ring=abs(length((p-c)*float2(1.0,1.6))-0.05*since)-0.002;
            col+=gold*0.6*(1.0-since/1.6)*tpInk(ring,aa);
        }
        float hh=saturate(dot(q,head)/dot(head,head));
        float dpin=min(length(q-head)-0.0155,length(q-head*hh)-mix(0.0015,0.012,hh));
        float3 body=mix(float3(0.46,0.48,0.58),float3(0.84,0.17,0.14),lit);
        tpPut(col,navy,tpInk(dpin-0.0028,aa));
        tpPut(col,body,tpInk(dpin,aa));
        tpPut(col,cream,tpInk(length(q-head)-0.0098,aa));
        tpPut(col,mix(float3(0.62,0.64,0.72),float3(0.96,0.62,0.12),lit),tpInk(tpStar(q-head,0.0088),aa));
        // Short label once the parade has moved on.
        float after=saturate((since-tpDwell(k,v)-0.4)/0.5);
        if(after>0.0) {
            float2 lc=c+tpLabelOff[k];
            float hw=float(tpStopLen(k,2))*3.0*0.0031+0.010;
            float dl=tpBox(p-lc,float2(hw,0.0145),0.008);
            tpPut(col,navy,0.25*after*tpInk(dl-0.004,aa*3.0));
            tpPut(col,cream,after*tpInk(dl,aa));
            tpPut(col,navy,after*tpStopText(k,2,p,lc,0.0031,aa,0.42));
        }
    }
    if(cur>=0) {
        float since=tau-tpArrive(cur,v);
        float show=tpEase((since-0.15)/0.5)*(1.0-tpEase((since-tpDwell(cur,v)-0.3)/0.6))*(1.0-quiet);
        if(show>0.0) {
            float2 bc=tpBadgeAt[cur];
            float hw=max(float(tpStopLen(cur,0))*3.0*0.0040,float(tpStopLen(cur,1))*3.0*0.0030)+0.026;
            float2 q=(p-bc)/mix(0.86,1.0,show)+bc;
            float2 c=tpProj(tpPinAt[cur])+float2(0.0,0.034);
            float2 edge=bc+clamp(c-bc,float2(-hw,-0.046),float2(hw,0.046));
            tpPut(col,navy,0.85*show*tpInk(tpSeg(p,c,edge)-0.0016,aa));
            float db=tpBox(q-bc,float2(hw,0.046),0.014);
            tpPut(col,float3(0.10,0.08,0.14),0.28*show*tpInk(tpBox(q-bc-float2(0.004,-0.006),float2(hw,0.046),0.014),aa*6.0));
            tpPut(col,navy,show*tpInk(db,aa));
            tpPut(col,gold,show*tpInk(abs(db+0.005)-0.0011,aa));
            tpPut(col,gold,show*tpStopText(cur,0,q,bc+float2(0.0,0.014),0.0040,aa,0.38));
            tpPut(col,cream,show*tpStopText(cur,1,q,bc+float2(0.0,-0.021),0.0030,aa,0.42));
        }
    }

    // The parade marker: a drum major on a pool of light, with confetti.
    float2 mp=tpProj(tpRoute(miles));
    float2 dmk=p-mp;
    if(abs(dmk.x)<0.16 && dmk.y>-0.08 && dmk.y<0.20) {
        col+=float3(1.0,0.74,0.26)*0.70*exp(-length(dmk*float2(1.0,1.7))*34.0);
        for(int i=0;i<10;++i) {
            float h=hash21(float2(float(i),4.0));
            float life=fract(t/2.6+h);
            float ang=6.2831853*fract(h*7.7)+life;
            float2 c=float2(cos(ang)*(0.018+0.070*life),0.030+0.105*life-0.150*life*life+0.01*sin(t*2.0+h*9.0));
            float2 d=dmk-c;
            float ca=cos(t*3.0+h*20.0), sa=sin(t*3.0+h*20.0);
            float2 r=float2(d.x*ca+d.y*sa,d.y*ca-d.x*sa);
            tpPut(col,tpCoat(fract(h*5.3))*1.08,(1.0-life)*tpInk(max(abs(r.x)-0.0042,abs(r.y)-0.0022),aa));
        }
        tpPut(col,navy,0.30*tpInk(tpEll(dmk,float2(0.014,0.006)),aa));
        tpFigure(col,dmk/0.064,aa/0.064,t*6.0,0.2,float3(0.84,0.16,0.14),float3(0.99,0.82,0.32),6);
    }
    return col;
}

// ---- Position bar. ----
// Place name for the current mile. Returns coverage; adv receives its width.
float tpPlace(float2 p,float2 left,float m,float scale,float aa,thread float &adv) {
    float cw=6.0*scale, w=0.42;
    if(m>=2.4995) { adv=cw*float(TP_N(tpAtMacys)); return tpTextL(p,left,tpAtMacys,TP_N(tpAtMacys),scale,aa,w); }
    if(m>=2.45) { adv=cw*float(TP_N(tpAt34)); return tpTextL(p,left,tpAt34,TP_N(tpAt34),scale,aa,w); }
    if(m>0.9005 && m<1.1995) { adv=cw*float(TP_N(tpAtCPS)); return tpTextL(p,left,tpAtCPS,TP_N(tpAtCPS),scale,aa,w); }
    if(abs(m-0.9)<=0.0005) { adv=cw*float(TP_N(tpAtCircle)); return tpTextL(p,left,tpAtCircle,TP_N(tpAtCircle),scale,aa,w); }
    bool west=m<0.9;
    int n=west?77-int(floor(m*20.0+0.5)):59-int(floor((m-1.2)*20.0+0.5));
    int ones=n%10;
    int4 glyphs=int4(26+n/10,26+ones,ones==1?18:(ones==2?13:(ones==3?17:19)),ones==1?19:((ones==2 || ones==3)?3:7));
    int lead=west?TP_N(tpOnCPW):TP_N(tpOn6th);
    float ink=west?tpTextL(p,left,tpOnCPW,lead,scale,aa,w):tpTextL(p,left,tpOn6th,lead,scale,aa,w);
    ink+=tpGlyphs(p,left+float2(cw*float(lead),0.0),glyphs,scale,aa,w);
    ink+=tpTextL(p,left+float2(cw*float(lead+4),0.0),tpSt,TP_N(tpSt),scale,aa,w);
    adv=cw*float(lead+7);
    return ink;
}
void tpHud(thread float3 &col,float2 p,float aa,float tau,float miles,float alpha) {
    if(p.y>-0.395 || alpha<=0.0) return;
    float3 navy=float3(0.06,0.09,0.22), gold=float3(1.0,0.80,0.34), cream=float3(0.99,0.95,0.84);
    tpPut(col,navy,0.90*alpha*tpInk(p.y+0.404,aa));
    tpPut(col,gold,alpha*tpInk(abs(p.y+0.404)-0.0012,aa));
    float scale=0.0031, cw=6.0*scale, y=-0.437;
    float2 left=float2(-0.835,y);
    float ink=tpTextL(p,left,tpHudLead,TP_N(tpHudLead),scale,aa,0.42);
    tpPut(col,gold,alpha*ink);
    left.x+=cw*float(TP_N(tpHudLead));
    float adv=0.0;
    float white=tpPlace(p,left,miles,scale,aa,adv);
    left.x+=adv;
    tpPut(col,gold,alpha*tpTextL(p,left,tpDot,TP_N(tpDot),scale,aa,0.42));
    left.x+=cw*float(TP_N(tpDot));
    int tenths=int(floor(miles*10.0+0.01));
    white+=tpGlyphs(p,left,int4(26+tenths/10,36,26+tenths%10,-1),scale,aa,0.42);
    left.x+=cw*3.0;
    white+=tpTextL(p,left,tpMiles,TP_N(tpMiles),scale,aa,0.42);
    tpPut(col,cream,alpha*white);
    // Progress track with milestone ticks and an arrow at the head.
    float xa=-0.835, xb=0.700, ty=-0.474;
    float xp=mix(xa,xb,miles/2.5);
    float dtrack=max(abs(p.y-ty)-0.0013,max(xa-p.x,p.x-xb));
    tpPut(col,cream,0.30*alpha*tpInk(dtrack,aa));
    tpPut(col,gold,alpha*tpInk(max(abs(p.y-ty)-0.0020,max(xa-p.x,p.x-xp)),aa));
    for(int k=0;k<6;++k) {
        float x=mix(xa,xb,tpMile[k]/2.5);
        float reached=step(tpMile[k],miles+0.0005);
        tpPut(col,navy,alpha*tpInk(length(p-float2(x,ty))-0.0062,aa));
        tpPut(col,mix(cream*0.62,gold,reached),alpha*tpInk(length(p-float2(x,ty))-0.0044,aa));
    }
    tpPut(col,cream,alpha*tpInk(tpTri(p,float2(xp+0.004,ty+0.0085),float2(xp+0.004,ty-0.0085),float2(xp+0.019,ty)),aa));
    // Loop timer ring with a compass arrow for the direction of travel.
    float2 rc=float2(0.800,-0.449);
    float2 d=p-rc;
    float rr=length(d);
    if(rr<0.04) {
        tpPut(col,cream,0.26*alpha*tpInk(abs(rr-0.026)-0.0018,aa));
        float ang=atan2(d.x,d.y);
        ang=ang<0.0?ang+6.2831853:ang;
        tpPut(col,gold,alpha*step(ang,6.2831853*tau/60.0)*tpInk(abs(rr-0.026)-0.0022,aa));
        float2 ahead=tpProj(tpRoute(miles+0.04))-tpProj(tpRoute(miles-0.04));
        float2 dir=normalize(ahead+float2(1e-5,0.0));
        float2 q=float2(dot(d,dir),dot(d,float2(-dir.y,dir.x)));
        float darrow=min(tpTri(q,float2(0.004,0.0085),float2(0.004,-0.0085),float2(0.017,0.0)),tpR(q,-0.004,0.0,0.009,0.0026));
        tpPut(col,cream,alpha*tpInk(darrow,aa));
    }
}

float3 shade(float2 p,float time,float2 pixel) {
    float aa=max(fwidth(p.y),0.0002);
    // Fit the 16:9 composition on narrower displays; the scenes extend past it.
    float halfWidth=max(pixel.x*aa-p.x,0.1);
    float fit=min(1.0,halfWidth/0.889);
    p/=fit; aa/=fit;
    float t=max(time,0.0);
    float tau=fmod(t,60.0);
    int v=int(fmod(floor(t/60.0),3.0));
    // 0 over the skyline, 1 over the map.
    float K=tpEase((tau-5.6)/2.8)*(1.0-tpEase((tau-56.6)/3.2));

    // Where the parade is, and which milestone it reached last.
    float miles=0.0;
    int cur=-1;
    for(int k=0;k<6;++k) {
        float arrive=tpArrive(k,v);
        if(tau>=arrive) cur=k;
        if(k<5) {
            float span=tpMile[k+1]-tpMile[k];
            miles+=span*tpEase((tau-arrive-tpDwell(k,v))/(9.6*span));
        }
    }
    // The vignette window opens from the pin, holds, and closes again.
    int vs=tau<tpArrive(v+3,v)-0.5?v:v+3;
    float tv=tau-tpArrive(vs,v);
    float open=tpEase((tv-0.6)/1.8)*(1.0-tpEase((tv-7.3)/1.6));
    float2 pin=tpProj(tpPinAt[vs])+float2(0.0,0.034);

    float3 col=float3(0.0);
    float radius=2.2*open*open;
    float dwin=length(p-pin*(1.0-open))-radius;
    if(open>0.0 && dwin<0.0) {
        float s=mix(0.34,1.0,open);
        col=tpVignette((p-pin*(1.0-open))/s,aa/s,t,tv,vs);
    } else {
        // The camera tilts down: the skyline leaves upward and the map follows
        // it in from below, joined across the park's nearest trees.
        float sky=p.y-1.5*K;
        float onMap=K>=1.0?1.0:smoothstep(-0.50,-0.84,sky);
        if(onMap<1.0) {
            float u=tau<30.0?tau:tau-60.0;
            col=tpSkyline(float2(p.x,sky),aa,t,u);
            // Title card.
            float card=smoothstep(0.6,2.0,tau)*(1.0-smoothstep(4.7,5.7,tau));
            if(card>0.0 && p.y>0.27) {
                float3 navy=float3(0.07,0.11,0.26), gold=float3(1.0,0.80,0.34);
                float2 c=float2(0.0,0.385+0.012*(1.0-card));
                float db=tpBox(p-c,float2(0.685,0.082),0.020);
                tpPut(col,navy,0.88*card*tpInk(db,aa));
                tpPut(col,gold,card*tpInk(min(abs(db+0.007)-0.0013,abs(db+0.013)-0.0006),aa));
                tpPut(col,gold,card*tpInk(min(tpStar(p-c-float2(-0.640,0.022),0.017),tpStar(p-c-float2(0.640,0.022),0.017)),aa));
                tpPut(col,float3(0.02,0.03,0.10),0.6*card*tpText(p,c+float2(0.003,0.019),tpTitle,TP_N(tpTitle),0.0058,aa,0.36));
                tpPut(col,float3(1.0,0.86,0.46),card*tpText(p,c+float2(0.0,0.022),tpTitle,TP_N(tpTitle),0.0058,aa,0.36));
                tpPut(col,float3(0.99,0.95,0.84),card*tpText(p,c+float2(0.0,-0.036),tpSubtitle,TP_N(tpSubtitle),0.0035,aa,0.42));
            }
        }
        if(onMap>0.0) {
            // The map pulls back from the start, and leans in while a vignette opens.
            float2 start=tpProj(tpStop[0]);
            float zk=mix(1.7,1.0,K);
            float2 pm=(float2(p.x,p.y+0.9*(1.0-K))-mix(float2(-0.2,0.0),start,K))/zk+start;
            float z=1.0+0.55*open;
            pm=(pm-pin)/z+pin;
            float3 map=tpMap(pm,aa/(zk*z),t,tau,v,miles,cur,smoothstep(0.0,0.3,open));
            col=mix(col,map,onMap);
        }
        if(open>0.0) {
            // Gilt frame of the opening window and its soft shadow.
            col*=1.0-0.35*open*exp(-max(dwin,0.0)*18.0);
            tpPut(col,float3(1.0,0.80,0.34),tpInk(dwin-0.006-0.006*open,aa));
            tpPut(col,float3(0.99,0.95,0.84),tpInk(abs(dwin-0.003-0.003*open)-0.0010,aa));
        }
    }
    if(open>0.0 && dwin<0.0) {
        // Caption ribbon over the vignette.
        float show=tpEase((open-0.75)/0.25);
        float3 navy=float3(0.07,0.11,0.26), gold=float3(1.0,0.80,0.34);
        float2 c=float2(0.0,0.418);
        if(show>0.0 && p.y>0.34) {
            float hw=max(float(tpStopLen(vs,0))*3.0*0.0044,float(tpStopLen(vs,1))*3.0*0.0031)+0.030;
            float db=tpBox(p-c,float2(hw,0.050),0.016);
            tpPut(col,navy,0.90*show*tpInk(db,aa));
            tpPut(col,gold,show*tpInk(abs(db+0.006)-0.0011,aa));
            tpPut(col,gold,show*tpStopText(vs,0,p,c+float2(0.0,0.016),0.0044,aa,0.38));
            tpPut(col,float3(0.99,0.95,0.84),show*tpStopText(vs,1,p,c+float2(0.0,-0.022),0.0031,aa,0.42));
        }
    }
    tpHud(col,p,aa,tau,miles,smoothstep(0.55,1.0,K));
    // Storybook finish: a soft warm vignette. Colours are composed for display
    // and converted once, because the target encodes linear values as sRGB.
    col*=1.0-0.16*dot(p*float2(0.62,1.0),p*float2(0.62,1.0));
    col=saturate(col);
    return col*col*(col*0.305+0.695);
}
