// Launch Operations — original Holodeck mission-control display.
// Adapted from Navicom Atlas, retaining its original typography and vector helpers.
// Grid coverage adapted from the repository's original grid-lines recipe.
// Earth coastlines, launch vehicle, plots and instrument graphics are original work.
// Single pass: all telemetry and countdowns are illustrative simulations, no live data.
// No textures, audio, input, temporal buffers or external feeds.

constant uint navFont[36] = {23530u, 15083u, 25166u, 15211u, 29391u, 4815u, 27470u, 23533u, 29847u, 11044u, 23277u, 29257u, 23549u, 24573u, 11114u, 4843u, 19818u, 23275u, 14478u, 9367u, 31597u, 11117u, 24557u, 23213u, 9389u, 29351u, 31599u, 29850u, 29347u, 14499u, 18925u, 14543u, 31694u, 9383u, 31727u, 14831u};
constant int navWords[26][24] = {
    {78, 65, 83, 65, 32, 32, 70, 76, 73, 71, 72, 84, 32, 79, 80, 69, 82, 65, 84, 73, 79, 78, 83, 32},
    {77, 73, 83, 83, 73, 79, 78, 32, 32, 65, 82, 84, 69, 77, 73, 83, 32, 32, 32, 32, 32, 32, 32, 32},
    {84, 82, 65, 74, 69, 67, 84, 79, 82, 89, 32, 32, 76, 73, 86, 69, 32, 32, 32, 32, 32, 32, 32, 32},
    {84, 69, 82, 77, 73, 78, 65, 76, 32, 67, 79, 85, 78, 84, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {86, 69, 72, 73, 67, 76, 69, 32, 83, 89, 83, 84, 69, 77, 83, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {65, 76, 76, 32, 83, 84, 65, 84, 73, 79, 78, 83, 32, 71, 79, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {65, 76, 84, 73, 84, 85, 68, 69, 32, 75, 77, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {86, 69, 76, 79, 67, 73, 84, 89, 32, 77, 32, 83, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {68, 79, 87, 78, 82, 65, 78, 71, 69, 32, 75, 77, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {80, 82, 79, 80, 85, 76, 83, 73, 79, 78, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {71, 85, 73, 68, 65, 78, 67, 69, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {67, 79, 77, 77, 32, 76, 73, 78, 75, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {71, 82, 79, 85, 78, 68, 32, 84, 82, 65, 67, 75, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {65, 83, 67, 69, 78, 84, 32, 80, 82, 79, 70, 73, 76, 69, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {70, 76, 73, 71, 72, 84, 32, 68, 89, 78, 65, 77, 73, 67, 83, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {83, 32, 66, 65, 78, 68, 32, 32, 76, 79, 67, 75, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {78, 69, 84, 87, 79, 82, 75, 32, 32, 78, 79, 77, 73, 78, 65, 76, 32, 32, 32, 32, 32, 32, 32, 32},
    {84, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {76, 79, 88, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {70, 85, 69, 76, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {67, 65, 66, 73, 78, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {82, 65, 78, 71, 69, 32, 83, 65, 70, 69, 84, 89, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {79, 82, 66, 73, 84, 32, 73, 78, 83, 69, 82, 84, 73, 79, 78, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {76, 65, 85, 78, 67, 72, 32, 67, 79, 77, 80, 76, 69, 88, 32, 51, 57, 66, 32, 32, 32, 32, 32, 32},
    {85, 84, 67, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32, 32},
    {67, 79, 85, 78, 84, 68, 79, 87, 78, 32, 65, 67, 84, 73, 86, 69, 32, 32, 32, 32, 32, 32, 32, 32}
};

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

// Isotropic footprint convenience overload.
float hdGridLine(float2 coord, float spacing, float thickness, float footprint) {
    return hdGridLine(coord, spacing, thickness, float2(footprint));
}

// Analytic strokes return light with a soft halo, measured in chart units.
float navInk(float d, float aa) {
    return 0.78 * (1.0 - smoothstep(0.00055, 0.00055 + aa, abs(d)))
         + 0.18 * exp(-abs(d) * 390.0);
}
float navSegment(float2 p, float2 a, float2 b) {
    float2 v = b - a;
    return length(p - a - v * clamp(dot(p-a,v)/max(dot(v,v),1e-6),0.0,1.0));
}
float navBox(float2 p, float2 halfSize) {
    float2 d = abs(p)-halfSize;
    return length(max(d,0.0)) + min(max(d.x,d.y),0.0);
}
float navLabel(float2 p, int word, float s, float aa) {
    float2 uv = float2(p.x,-p.y)/s;
    int col = int(floor(uv.x/4.0));
    int y = int(floor(uv.y));
    int x = int(floor(uv.x))-col*4;
    if (col<0 || col>=24 || x<0 || x>=3 || y<0 || y>=5) return 0.0;
    int c = navWords[word][col];
    int glyph = c>=65 && c<=90 ? c-65 : (c>=48 && c<=57 ? c-48+26 : -1);
    if (glyph<0) return 0.0;
    float2 edge = min(fract(uv),1.0-fract(uv));
    return float((navFont[glyph] >> uint(y*3+x)) & 1u)
         * smoothstep(0.0,max(aa/s,0.04),min(edge.x,edge.y));
}
float navDigit(float2 p, int digit, float size, float aa) {
    // Seven-segment coordinate readouts; bits run clockwise from the top.
    const uint masks[10] = {63u,6u,91u,79u,102u,109u,125u,7u,127u,111u};
    const float2 a[7] = {float2(-.4,.8),float2(.4,.8),float2(.4,0),float2(-.4,-.8),float2(-.4,0),float2(-.4,.8),float2(-.4,0)};
    const float2 b[7] = {float2(.4,.8),float2(.4,0),float2(.4,-.8),float2(.4,-.8),float2(-.4,-.8),float2(-.4,0),float2(.4,0)};
    float d=10.0;
    for(int i=0;i<7;++i) if ((masks[clamp(digit,0,9)] & (1u<<uint(i)))!=0u)
        d=min(d,navSegment(p,a[i]*size,b[i]*size));
    return navInk(d,aa);
}
// Small instrument primitives; all distances use the fitted screen coordinates.
float navPanel(float2 p, float2 c, float2 h, float aa) {
    return navInk(navBox(p-c,h),aa);
}
float navNumber(float2 p, int value, int count, float size, float aa) {
    float result=0.0;
    int divisor=1;
    for(int i=0;i<count-1;++i) divisor*=10;
    for(int i=0;i<count;++i) {
        result+=navDigit(p-float2(float(i)*size*1.55,0),value/divisor%10,size,aa);
        divisor=max(divisor/10,1);
    }
    return result;
}
// Authored, deliberately simplified lon/lat outlines, in radians; no map assets.
constant float2 launchCoast[49] = {
    float2(-2.85,1.1),float2(-2.40,1.25),float2(-2.05,1.12),float2(-1.8,1.2),
    float2(-1.05,.93),float2(-.94,.72),float2(-1.3,.52),float2(-1.41,.42),
    float2(-1.38,.15),float2(-1.57,.29),float2(-1.9,.39),float2(-2.16,.65),float2(-2.85,1.1),
    float2(-1.38,.15),float2(-1.2,.12),float2(-1.05,.16),float2(-.8,.02),
    float2(-.62,-.13),float2(-.76,-.4),float2(-.94,-.62),float2(-1.18,-.94),
    float2(-1.28,-.72),float2(-1.32,-.34),float2(-1.38,.15),
    float2(-.92,1.03),float2(-.77,1.38),float2(-.36,1.3),float2(-.63,1.04),float2(-.92,1.03),
    float2(-.28,.62),float2(.05,.64),float2(.22,.53),float2(.6,.53),float2(.88,.2),
    float2(.72,-.02),float2(.58,-.12),float2(.4,-.57),float2(.21,-.6),float2(.08,-.25),
    float2(-.15,.03),float2(-.3,.3),float2(-.28,.62),
    float2(-.18,.65),float2(-.12,.9),float2(.23,1.18),float2(.5,1.03),
    float2(.73,1.15),float2(1.2,1.02),float2(1.6,.88)
};
float3 launchSphere(float2 ll, float turn) {
    float lon=ll.x+turn;
    return float3(cos(ll.y)*sin(lon),sin(ll.y),cos(ll.y)*cos(lon));
}
float2 launchOrbit(float a) {
    float2 e=float2(.405*cos(a),.115*sin(a));
    return float2(e.x*.94-e.y*.342,e.x*.342+e.y*.94);
}
float3 shade(float2 p, float time, float2 pixel) {
    float px=max(fwidth(p.y),1e-6);
    float aspect=max(2.0*(pixel.x*px-p.x),.1);
    float fit=min(1.0,aspect/1.7777778);
    float2 q=p/fit;
    float aa=px/fit;
    float t=fmod(max(time,0.0),120.0);
    float progress=t/120.0;
    float3 cyan=float3(.20,.70,.82), white=float3(.72,.88,.91);
    float3 amber=float3(1.0,.58,.18), green=float3(.27,.83,.59);
    float3 color=float3(.003,.009,.018);
    float face=1.0-smoothstep(0.0,aa,navBox(q,float2(.838,.46)));
    color+=face*float3(.004,.012,.023);
    color+=cyan*navPanel(q,float2(0),float2(.838,.46),aa)*.23;
    // Hierarchy: quiet rules, bright typography and reserved amber countdown.
    color+=white*navLabel(q-float2(-.80,.433),0,.0052,aa)*.95;
    color+=cyan*navLabel(q-float2(.452,.428),1,.0034,aa)*.7;
    color+=cyan*navInk(navSegment(q,float2(-.80,.385),float2(.80,.385)),aa)*.35;
    color+=cyan*navPanel(q,float2(-.263,.07),float2(.537,.284),aa)*.28;
    color+=cyan*navPanel(q,float2(.55,.257),float2(.25,.097),aa)*.28;
    color+=cyan*navPanel(q,float2(.55,-.043),float2(.25,.183),aa)*.28;
    color+=cyan*navLabel(q-float2(-.779,.334),2,.0032,aa)*.85;
    color+=white*navLabel(q-float2(-.779,-.185),23,.0025,aa)*.55;
    color+=green*navLabel(q-float2(-.065,-.185),15,.0025,aa)*.75;
    // Orbital projection with shaded ocean, geographic wire grid and coasts.
    float2 center=float2(-.305,.067);
    float2 v=q-center;
    float radius=.223;
    float r=length(v);
    float disk=1.0-smoothstep(radius-aa,radius+aa,r);
    float3 map=float3(.0);
    float chart=1.0-smoothstep(0.0,aa,navBox(q-float2(-.263,.07),float2(.535,.282)));
    float grid=hdGridLine(q,.05,.0004,aa);
    map+=cyan*grid*.055;
    float2 cell=floor(q*91.0);
    float2 local=(fract(q*91.0)-.5)/91.0;
    float seed=fract(sin(dot(cell,float2(73.31,19.17)))*1921.17);
    map+=cyan*(1.0-smoothstep(.00025,.00025+aa,length(local)))*step(.985,seed)*.25;
    // Rear half of the orbit passes behind Earth.
    float orbit=0.0;
    for(int i=0;i<64;++i) {
        float a=float(i)*6.2831853/64.0;
        float b=float(i+1)*6.2831853/64.0;
        orbit=max(orbit,navInk(navSegment(v,launchOrbit(a),launchOrbit(b)),aa));
    }
    map+=cyan*orbit*.3;
    float2 n=v/radius;
    float z=sqrt(max(0.0,1.0-dot(n,n)));
    float turn=1.30+.08*sin(t*.025);
    float lon=atan2(n.x,max(z,.0001));
    float lat=asin(clamp(n.y,-1.0,1.0));
    float geo=hdGridLine(float2(lon,lat),.261799,.004,float2(aa/radius/max(z,.14)));
    float light=saturate(dot(float3(n,z),normalize(float3(-.6,.5,1.0))));
    float3 ocean=float3(.005,.032,.057)+float3(.012,.065,.09)*light;
    map=mix(map,ocean+cyan*geo*.23,disk);
    float coast=0.0;
    for(int i=0;i<48;++i) {
        if(i==12 || i==23 || i==28 || i==41) continue;
        float3 a=launchSphere(launchCoast[i],turn);
        float3 b=launchSphere(launchCoast[i+1],turn);
        float visibility=smoothstep(-.015,.06,min(a.z,b.z));
        coast=max(coast,navInk(navSegment(v,a.xy*radius,b.xy*radius),aa)*visibility);
    }
    map+=cyan*coast*.86*disk;
    map+=cyan*navInk(r-radius,aa)*.85;
    map+=float3(.06,.28,.50)*exp(-abs(r-radius)*180.0)*.24;
    // Forward orbital arc and a travelling vehicle marker.
    float front=0.0;
    for(int i=32;i<64;++i) {
        float a=float(i)*6.2831853/64.0;
        float b=float(i+1)*6.2831853/64.0;
        front=max(front,navInk(navSegment(v,launchOrbit(a),launchOrbit(b)),aa));
    }
    map+=amber*front*.7;
    float angle=3.8+progress*3.9;
    float2 craft=launchOrbit(angle);
    float2 c=v-craft;
    float diamond=(abs(c.x)+abs(c.y))-.006;
    map+=white*navInk(diamond,aa)*.95;
    float target=navInk(navBox(c,float2(.024)),aa)*step(.017,min(abs(c.x),abs(c.y)));
    map+=amber*target*.8;
    // Tracking axes and calibrated ticks stay fixed as the globe drifts.
    map+=cyan*(navInk(v.x,aa)+navInk(v.y,aa))*.07;
    float ticks=step(.86,fract((q.x+.78)*40.0));
    map+=cyan*navInk(q.y+.151,aa)*ticks*step(abs(q.x+.263),.505)*.3;
    color+=map*chart;
    // Terminal count: a slow repeating two-minute preparation cycle.
    color+=cyan*navLabel(q-float2(.322,.333),3,.0033,aa)*.8;
    int remaining=120-int(floor(t));
    int minutes=remaining/60, seconds=remaining%60;
    color+=amber*navLabel(q-float2(.325,.282),17,.0065,aa);
    color+=amber*navInk(navSegment(q,float2(.355,.264),float2(.373,.264)),aa)*.8;
    color+=amber*navNumber(q-float2(.405,.258),minutes,2,.024,aa);
    color+=amber*navNumber(q-float2(.526,.258),seconds,2,.024,aa);
    color+=amber*(navInk(length(q-float2(.492,.268))-.0012,aa)+navInk(length(q-float2(.492,.247))-.0012,aa))*.8;
    color+=green*navLabel(q-float2(.325,.196),5,.0033,aa)*.85;
    color+=green*(1.0-smoothstep(.003,.0045,length(q-float2(.768,.184))));
    // Vehicle schematic and subsystem readiness strip.
    color+=cyan*navLabel(q-float2(.322,.118),4,.0032,aa)*.85;
    float2 rocket=q-float2(.399,-.06);
    float body=navBox(rocket,float2(.017,.091));
    float nose=navSegment(rocket,float2(-.017,.091),float2(0,.123));
    nose=min(nose,navSegment(rocket,float2(0,.123),float2(.017,.091)));
    float ship=navInk(body,aa)+navInk(nose,aa);
    ship+=navInk(navBox(rocket-float2(-.028,-.025),float2(.008,.058)),aa)*.7;
    ship+=navInk(navBox(rocket-float2(.028,-.025),float2(.008,.058)),aa)*.7;
    ship+=navInk(rocket.y-.052,aa)*step(abs(rocket.x),.017)*.6;
    ship+=navInk(rocket.y+.035,aa)*step(abs(rocket.x),.017)*.6;
    color+=white*ship*.72;
    color+=amber*navInk(navSegment(rocket,float2(-.012,-.101),float2(.012,-.101)),aa)*.7;
    for(int row=0;row<5;++row) {
        float y=.063-float(row)*.052;
        int word=row==0?9:(row==1?10:(row==2?11:(row==3?20:21)));
        color+=white*navLabel(q-float2(.478,y),word,.0026,aa)*.65;
        float bar=1.0-smoothstep(0.0,aa,navBox(q-float2(.614,y-.024),float2(.135,.002)));
        color+=cyan*bar*.16;
        float filled=step(q.x,.482+.267*(.90+.04*sin(t*.11+float(row))));
        color+=green*bar*filled*.62;
        color+=green*(1.0-smoothstep(.002,.0035,length(q-float2(.772,y-.007))));
    }
    // Three independent live instruments along the bottom wall.
    for(int panel=0;panel<3;++panel) {
        float x=-.80+float(panel)*.54;
        color+=cyan*navPanel(q,float2(x+.26,-.324),float2(.26,.082),aa)*.25;
        int label=panel==0?6:(panel==1?7:8);
        color+=cyan*navLabel(q-float2(x+.018,-.258),label,.0028,aa)*.8;
        int readout=int((panel==0?124.0:(panel==1?7820.0:1826.0))+(panel==0?progress*44.0:progress*190.0));
        color+=white*navNumber(q-float2(x+.025,-.307),readout,4,.011,aa)*.9;
        // Strip chart with a scrolling deterministic signal; no history buffer.
        float2 graph=q-float2(x+.322,-.34);
        float clip=1.0-smoothstep(0.0,aa,navBox(graph,float2(.17,.044)));
        float plotGrid=hdGridLine(graph,.022,.00035,aa);
        float signal=.018*sin(graph.x*49.0+t*.6+float(panel)*1.9)+.006*sin(graph.x*151.0-t*.8);
        signal+=.006*sin(graph.x*24.0+t*.25);
        float slope=.018*49.0*cos(graph.x*49.0+t*.6+float(panel)*1.9)+.006*151.0*cos(graph.x*151.0-t*.8)+.006*24.0*cos(graph.x*24.0+t*.25);
        float trace=navInk((graph.y-signal)/sqrt(1.0+slope*slope),aa);
        color+=clip*(cyan*plotGrid*.10+(panel==1?amber:green)*trace*.7);
        color+=cyan*navLabel(q-float2(x+.018,-.366),panel==0?12:(panel==1?13:14),.0021,aa)*.55;
    }
    color+=green*navLabel(q-float2(-.80,-.428),16,.0027,aa)*.75;
    color+=cyan*navLabel(q-float2(-.16,-.428),25,.0027,aa)*.6;
    color+=cyan*navLabel(q-float2(.54,-.428),24,.0027,aa)*.7;
    color+=white*navNumber(q-float2(.605,-.435),143200+int(floor(t)),6,.0055,aa)*.6;
    // Restrained display texture, no distracting flicker or postprocessing.
    color*=.97+.03*cos(pixel.y*3.14159265);
    return color;
}
