// Pup Rescue Bay — original Holodeck illustration and animation.
// Original analytic vector artwork; no external images or character assets.
// Uses the canonical common/fragment runtime. All distances are scene units.
constant float prTau = 6.283185307;
constant float3 prInk = float3(0.10,0.19,0.28);
constant float3 prWhite = float3(1.0,0.97,0.87);
constant float3 prRed = float3(0.91,0.16,0.16);
constant float3 prBlue = float3(0.10,0.35,0.77);
constant float3 prGold = float3(1.0,0.76,0.12);

static float prBox(float2 p,float2 c,float2 b,float r) {
    float2 d=abs(p-c)-b+r;
    return length(max(d,0.0))+min(max(d.x,d.y),0.0)-r;
}
static float prOval(float2 p,float2 c,float2 r) {
    float2 v=(p-c)/r;
    return (length(v)-1.0)*min(r.x,r.y);
}
static float prLine(float2 p,float2 a,float2 b,float r) {
    float2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/max(dot(v,v),0.000001),0.0,1.0))-r;
}
static float2 prRotate(float2 p,float a) {
    return float2(cos(a)*p.x-sin(a)*p.y,sin(a)*p.x+cos(a)*p.y);
}
static float3 prPaint(float3 c,float3 paint,float d,float aa) {
    c=mix(c,prInk,1.0-smoothstep(-aa,aa,d-0.0025));
    return mix(c,paint,1.0-smoothstep(-aa,aa,d));
}
static float3 prFlat(float3 c,float3 paint,float d,float aa) {
    return mix(c,paint,1.0-smoothstep(-aa,aa,d));
}
// Paw insignia: central pad and four toes. Coordinates in emblem units.
static float prPaw(float2 p) {
    float d=prOval(p,float2(0,-0.22),float2(0.43,0.34));
    d=min(d,prOval(prRotate(p-float2(-0.48,0.20),-0.5),float2(0),float2(0.19,0.25)));
    d=min(d,prOval(prRotate(p-float2(0.48,0.20),0.5),float2(0),float2(0.19,0.25)));
    d=min(d,prOval(p,float2(-0.19,0.48),float2(0.18,0.24)));
    return min(d,prOval(p,float2(0.19,0.48),float2(0.18,0.24)));
}
static float3 prCloud(float3 c,float2 p,float2 pos,float size,float aa) {
    float2 q=(p-pos)/size;
    float d=min(prBox(q,float2(0,0),float2(0.9,0.23),0.21),length(q-float2(-0.34,0.20))-0.38);
    d=min(d,length(q-float2(0.20,0.33))-0.49);
    return prFlat(c,float3(0.96,0.99,1.0),d*size,aa);
}
// Friendly front-facing pup; q in scene units, feet at y=0.
static float3 prPup(float3 c,float2 q,float t,int kind,float aa) {
    if(abs(q.x)>0.115 || q.y<-.015 || q.y>0.24) return c;
    float seed=float(kind)*1.7;
    float3 fur=kind==0?float3(0.64,0.35,0.15):kind==1?float3(0.97,0.92,0.80):float3(0.82,0.51,0.23);
    float3 gear=kind==0?prBlue:kind==1?prRed:prGold;
    float3 ear=kind==1?prInk:fur*0.66;
    float2 tail=float2(0.071+0.025*sin(t*7.0+seed),0.072+0.021*cos(t*7.0+seed));
    c=prPaint(c,fur,prLine(q,float2(0.035,0.046),tail,0.012),aa);
    c=prPaint(c,gear,prOval(q,float2(0,0.065),float2(0.043,0.055)),aa);
    c=prPaint(c,fur,prOval(q,float2(-0.037,0.052),float2(0.015,0.038)),aa);
    c=prPaint(c,fur,prOval(q,float2(0.037,0.052),float2(0.015,0.038)),aa);
    c=prPaint(c,prWhite,prOval(q,float2(-0.026,0.015),float2(0.023,0.015)),aa);
    c=prPaint(c,prWhite,prOval(q,float2(0.026,0.015),float2(0.023,0.015)),aa);
    c=prFlat(c,prWhite,prBox(q,float2(0,0.064),float2(0.005,0.032),0.001),aa);
    float bob=0.0025*sin(t*3.0+seed);
    float2 h=q-float2(0,0.151+bob);
    if(kind==0) {
        float2 e=float2(abs(h.x)-0.048,h.y-0.031);
        c=prPaint(c,ear,max(abs(e.x)-0.019+0.3*e.y,max(-e.y-0.022,e.y-0.043)),aa);
    } else {
        c=prPaint(c,ear,prOval(h,float2(-0.049,-0.003),float2(0.020,0.044)),aa);
        c=prPaint(c,ear,prOval(h,float2(0.049,-0.003),float2(0.020,0.044)),aa);
    }
    c=prPaint(c,fur,prOval(h,float2(0),float2(0.053,0.049)),aa);
    if(kind==1) c=prFlat(c,prInk,prOval(h,float2(-0.024,0.012),float2(0.018,0.023)),aa);
    c=prFlat(c,prWhite,prOval(h,float2(0,-0.019),float2(0.039,0.025)),aa);
    float blink=1.0-0.90*pow(max(0.0,sin(t*1.4+seed)),32.0);
    float2 eye=float2(abs(h.x)-0.021,(h.y-0.008)/blink);
    c=prFlat(c,prInk,prOval(eye,float2(0),float2(0.007,0.010)),aa);
    c=prFlat(c,float3(1),length(float2(abs(h.x-0.002)-0.021,h.y-0.012))-0.0026,aa);
    c=prPaint(c,prInk,prOval(h,float2(0,-0.014),float2(0.010,0.007)),aa);
    float mouth=max(abs(length(h-float2(0,-0.022))-0.015)-0.0018,h.y+0.025);
    c=prFlat(c,prInk,mouth,aa);
    c=prFlat(c,float3(1,0.45,0.48),prOval(h,float2(0,-0.038),float2(0.006,0.008)),aa);
    float hat=min(prBox(h,float2(0,0.042),float2(0.053,0.009),0.005),prBox(h,float2(0,0.059),float2(0.037,0.023),0.014));
    c=prPaint(c,gear,hat,aa);
    c=prFlat(c,prWhite,prPaw((h-float2(0,0.061))/0.014)*0.014,aa);
    c=prPaint(c,gear,length(q-float2(0,0.080))-0.012,aa);
    return prFlat(c,prWhite,prPaw((q-float2(0,0.080))/0.010)*0.010,aa);
}
// Toy-like rescue vehicles. Each remains parked, with softly cycling beacons.
static float3 prTruck(float3 c,float2 q,float t,bool fire,float aa) {
    if(abs(q.x)>0.20 || abs(q.y)>0.11) return c;
    float3 paint=fire?prRed:prBlue;
    c=prFlat(c,float3(0.19,0.39,0.27),prOval(q,float2(0,-0.063),float2(0.19,0.020)),aa);
    c=prPaint(c,paint,prBox(q,float2(-0.012,-0.006),float2(0.169,0.046),0.021),aa);
    c=prPaint(c,paint,prBox(q,float2(0.035,0.044),float2(0.077,0.045),0.026),aa);
    c=prPaint(c,float3(0.52,0.88,0.97),prBox(q,float2(0.038,0.049),float2(0.058,0.026),0.012),aa);
    c=prFlat(c,prWhite,prLine(q,float2(0.018,0.027),float2(0.018,0.073),0.003),aa);
    c=prFlat(c,prWhite,prBox(q,float2(0,-0.014),float2(0.16,0.007),0.002),aa);
    for(int j=0;j<2;j++) {
        float x=j==0?-.11:.108;
        c=prPaint(c,prInk,length(q-float2(x,-.052))-.032,aa);
        c=prFlat(c,float3(.77,.83,.85),length(q-float2(x,-.052))-.017,aa);
        c=prFlat(c,prInk,length(q-float2(x,-.052))-.006,aa);
    }
    c=prPaint(c,prWhite,prBox(q,float2(.168,-.022),float2(.018,.009),.004),aa);
    c=prFlat(c,prGold,prBox(q,float2(.158,.008),float2(.010,.014),.004),aa);
    c=prPaint(c,prWhite,length(q-float2(.05,-.01))-.021,aa);
    c=prFlat(c,paint,prPaw((q-float2(.05,-.01))/.023)*.023,aa);
    if(fire) {
        c=prPaint(c,float3(.88,.91,.89),prBox(q,float2(-.09,.060),float2(.082,.013),.004),aa);
        for(int j=0;j<6;j++) c=prFlat(c,prInk,prBox(q,float2(-.155+float(j)*.025,.060),float2(.002,.010),0),aa);
    }
    float pulse=.5+.5*sin(t*4.0);
    c=prPaint(c,mix(prRed,prGold,pulse),prBox(q,float2(.035,.094),float2(.027,.009),.006),aa);
    return c;
}
float3 shade(float2 p,float time,float2 pixel) {
    float t=fmod(max(time,0.0),120.0);
    float px=max(fwidth(p.y),0.00001);
    float halfWidth=max(pixel.x*px-p.x,0.1);
    float fit=min(1.0,halfWidth/0.88);
    float2 q=p/fit;
    float aa=px*1.15/fit;
    float3 c=mix(float3(.66,.90,.98),float3(.15,.62,.91),smoothstep(-.1,.5,q.y));
    c=prFlat(c,float3(1,.91,.47),length(q-float2(.65,.34))-.055,aa);
    for(int j=0;j<5;j++) {
        float f=float(j);
        float cx=fract(.13+f*.227+t/120.0)*2.6-1.3;
        c=prCloud(c,q,float2(cx,.29+.055*sin(f*3.0)),.065+.015*sin(f),aa);
    }
    // Distant headlands, water and a tiny lighthouse across the bay.
    float hills=-.06+.045*sin(q.x*4.0)+.02*sin(q.x*11.0);
    c=prFlat(c,float3(.34,.67,.54),q.y-hills,aa);
    c=prFlat(c,float3(.22,.69,.80),q.y+.108,aa);
    float waterMask=(1.0-smoothstep(-.11,-.105,q.y));
    float rip=pow(max(0.0,sin(q.y*230.0+sin(q.x*15.0+t*.5))),14.0);
    c=mix(c,float3(.66,.91,.92),.24*rip*waterMask);
    c=prPaint(c,prWhite,prBox(q,float2(.69,-.043),float2(.012,.060),.003),aa);
    c=prPaint(c,prRed,prBox(q,float2(.69,.012),float2(.020,.009),.003),aa);
    float lawn=-.19+.027*cos(q.x*3.0);
    c=prFlat(c,float3(.44,.73,.28),q.y-lawn,aa);
    c=prFlat(c,float3(.60,.81,.34),q.y+.25+.025*sin(q.x*5),aa);
    // Sweeping paved forecourt, with dashed road markings.
    float road=abs(q.y+.367+.035*sin(q.x*2.6))-.068;
    c=prPaint(c,float3(.52,.59,.61),road,aa);
    float dash=max(abs(fract((q.x+t*.005)*7.0)-.5)/7.0-.032,abs(q.y+.367+.035*sin(q.x*2.6))-.0025);
    c=prFlat(c,prWhite,dash,aa);
    // Trees frame the headquarters.
    for(int j=0;j<6;j++) {
        float x=-.81+float(j)*.326;
        if(abs(x)<.30) continue;
        float y=-.20+.015*cos(float(j));
        c=prPaint(c,float3(.48,.31,.15),prBox(q,float2(x,y+.025),float2(.008,.053),.002),aa);
        c=prPaint(c,float3(.18,.52,.29),prOval(q,float2(x,y+.092),float2(.051,.070)),aa);
        c=prFlat(c,float3(.35,.65,.31),length(q-float2(x-.012,y+.116))-.032,aa);
    }
    // Tower base, shaft, observation deck and broad red roof.
    c=prFlat(c,float3(.33,.54,.25),prOval(q,float2(-.10,-.23),float2(.24,.034)),aa);
    c=prPaint(c,float3(.83,.88,.85),prBox(q,float2(-.10,-.18),float2(.155,.048),.027),aa);
    c=prPaint(c,prBlue,prBox(q,float2(-.10,-.173),float2(.056,.038),.028),aa);
    c=prFlat(c,float3(.42,.77,.88),prBox(q,float2(-.10,-.162),float2(.003,.020),.001),aa);
    float shaft=max(abs(q.x+.10)-(.044+.039*clamp((.16-q.y)/.33,0.0,1.0)),max(-.17-q.y,q.y-.17));
    c=prPaint(c,float3(.98,.94,.76),shaft,aa);
    c=prFlat(c,prRed,max(shaft,abs(q.x+.10)-.013),aa);
    // Yellow slide curves around the right of the tower, then swoops down.
    float slide=100.0;
    float2 prev=float2(.035,.14);
    for(int j=1;j<=20;j++) {
        float u=float(j)/20.0;
        float2 next=float2(.035+.26*u+.055*sin(u*prTau),.14-.34*u);
        slide=min(slide,prLine(q,prev,next,.018)); prev=next;
    }
    c=prPaint(c,prGold,slide,aa);
    c=prFlat(c,float3(1,.91,.39),abs(slide+.013)-.002,aa);
    c=prPaint(c,prBlue,prBox(q,float2(-.10,.18),float2(.145,.059),.028),aa);
    c=prPaint(c,float3(.45,.85,.95),prBox(q,float2(-.10,.185),float2(.129,.044),.018),aa);
    for(int j=0;j<5;j++) c=prFlat(c,prWhite,prBox(q,float2(-.206+float(j)*.053,.185),float2(.004,.043),.001),aa);
    c=prFlat(c,float3(.79,.97,1),prLine(q,float2(-.213,.184),float2(-.173,.214),.006),aa);
    c=prPaint(c,prWhite,prBox(q,float2(-.10,.125),float2(.163,.012),.008),aa);
    float roof=max(abs(q.x+.10)*.38+q.y-.316,max(.235-q.y,abs(q.x+.10)-.179));
    c=prPaint(c,prRed,roof,aa);
    c=prPaint(c,prRed,prBox(q,float2(-.10,.236),float2(.18,.012),.009),aa);
    c=prPaint(c,prBlue,length(q-float2(-.10,.252))-.037,aa);
    c=prFlat(c,prWhite,prPaw((q-float2(-.10,.252))/.039)*.039,aa);
    c=prPaint(c,prWhite,prLine(q,float2(-.10,.315),float2(-.10,.363),.005),aa);
    c=prPaint(c,prGold,length(q-float2(-.10,.365))-.010,aa);
    // Rescue fleet and three pups arranged in front of the tower.
    c=prTruck(c,q-float2(-.54,-.255),t,true,aa);
    c=prTruck(c,q-float2(.53,-.255),t+2.0,false,aa);
    for(int j=0;j<3;j++) {
        float2 at=float2(-.22+float(j)*.16,-.405);
        c=prFlat(c,float3(.35,.42,.34),prOval(q,at+float2(0,.005),float2(.062,.012)),aa);
        c=prPup(c,q-at,t,j,aa);
    }
    // Pink helicopter hovering at the right. Rotor extent pulses to imply spin.
    float2 h=q-float2(.43+.033*sin(t*prTau/20.0),.235+.012*sin(t*prTau/5.0));
    c=prPaint(c,float3(.94,.31,.53),prLine(h,float2(-.055,.008),float2(-.15,.052),.012),aa);
    c=prPaint(c,float3(.94,.31,.53),prOval(h,float2(.012,0),float2(.076,.044)),aa);
    c=prPaint(c,float3(.56,.88,.97),prOval(h,float2(.045,.008),float2(.038,.028)),aa);
    c=prFlat(c,prWhite,prPaw((h-float2(-.012,-.001))/.026)*.026,aa);
    c=prPaint(c,prInk,prLine(h,float2(0,.04),float2(0,.072),.004),aa);
    c=prFlat(c,float3(.30,.41,.48),prOval(h,float2(0,.073),float2(.145,.004+.002*sin(t*35))),aa);
    c=prPaint(c,prWhite,prLine(h,float2(-.054,-.055),float2(.066,-.055),.004),aa);
    c=prFlat(c,prInk,min(prLine(h,float2(-.034,-.03),float2(-.034,-.055),.003),prLine(h,float2(.039,-.03),float2(.039,-.055),.003)),aa);
    c=prFlat(c,prGold,prLine(h,float2(-.15,.031),float2(-.15,.075),.004),aa);
    return pow(clamp(c,0.0,1.0),float3(2.2));
}
