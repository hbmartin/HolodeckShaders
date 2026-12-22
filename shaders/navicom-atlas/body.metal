// Navicom Atlas — original Holodeck navigation display.
// Grid coverage adapted from the repository's original grid-lines recipe.
// Planets, routes, bitmap lettering and instrument graphics are original work.
// Single pass: navigation and selection are automatic, with no input or textures.

constant uint navFont[36] = {23530u, 15083u, 25166u, 15211u, 29391u, 4815u, 27470u, 23533u, 29847u, 11044u, 23277u, 29257u, 23549u, 24573u, 11114u, 4843u, 19818u, 23275u, 14478u, 9367u, 31597u, 11117u, 24557u, 23213u, 9389u, 29351u, 31599u, 29850u, 29347u, 14499u, 18925u, 14543u, 31694u, 9383u, 31727u, 14831u};
constant int navWords[6][12] = {
    {78, 65, 86, 32, 65, 84, 76, 65, 83, 32, 32, 32},
    {83, 69, 67, 84, 79, 82, 32, 48, 55, 32, 32, 32},
    {82, 79, 85, 84, 69, 32, 32, 32, 32, 32, 32, 32},
    {76, 79, 67, 75, 32, 32, 32, 32, 32, 32, 32, 32},
    {86, 69, 67, 84, 79, 82, 32, 32, 32, 32, 32, 32},
    {76, 73, 78, 75, 32, 65, 67, 84, 73, 86, 69, 32}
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
    if (col<0 || col>=12 || x<0 || x>=3 || y<0 || y>=5) return 0.0;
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
constant float2 navNodes[7] = {
    float2(-.61,-.16),float2(-.45,.16),float2(-.24,-.025),float2(-.07,.22),
    float2(.15,.075),float2(.29,-.20),float2(-.19,-.25)
};
float3 shade(float2 p, float time, float2 pixel) {
    float px = max(fwidth(p.y),0.00001);
    float aspect = max(2.0*(pixel.x*px-p.x),0.5);
    float fit = min(1.0,aspect/1.7777778);
    float2 q=p/fit;
    float aa=px/fit;
    float t=fmod(time,720.0);
    float3 green=float3(.18,.80,.50);
    float3 amber=float3(1.0,.47,.095);
    float3 dim=float3(.020,.095,.068);
    float3 color=float3(.002,.008,.007);
    // Screen face and two nested panel boundaries.
    float face=1.0-smoothstep(0.0,aa,navBox(q,float2(.81,.44)));
    color+=face*float3(.003,.012,.010);
    color+=green*navInk(navBox(q,float2(.81,.44)),aa)*.5;
    color+=green*navInk(navBox(q-float2(-.195,-.015),float2(.565,.325)),aa)*.26;
    color+=green*navInk(navBox(q-float2(.585,-.015),float2(.175,.325)),aa)*.26;
    color+=amber*navLabel(q-float2(-.755,.409),0,.006,aa)*.8;
    color+=green*navLabel(q-float2(.46,.398),1,.004,aa)*.7;
    color+=green*navInk(navSegment(q,float2(-.76,.355),float2(.76,.355)),aa)*.35;
    color+=green*navLabel(q-float2(-.755,-.38),5,.003,aa)*.6;
    // Slow chart drift underneath fixed instruments.
    float2 drift=float2(.012*sin(t*.09),.008*cos(t*.075));
    float2 w=q+drift;
    float chart=(1.0-smoothstep(0.0,aa,navBox(q-float2(-.195,-.015),float2(.563,.323))));
    float2 fp=float2(aa);
    float grid=hdGridLine(w,.08,.0006,fp)*.32 + hdGridLine(w,.32,.001,fp)*.36;
    float3 map=dim*grid;
    // Sparse chart stars, stable in the same coordinate system as the planets.
    float2 cell=floor(w*53.0), local=fract(w*53.0)-.5;
    float seed=fract(sin(dot(cell,float2(17.21,93.17)))*1731.13);
    float star=1.0-smoothstep(.0005,.0005+aa,length(local/53.0));
    map+=green*star*step(.94,seed)*.35;
    // Route graph with travelling pulses and a dim parallel branch.
    for(int i=0;i<7;++i) {
        int next=(i+1)%7;
        float2 a=navNodes[i], b=navNodes[next];
        float2 v=b-a;
        float along=clamp(dot(w-a,v)/dot(v,v),0.0,1.0);
        float d=navSegment(w,a,b);
        float dash=step(.32,fract(along*length(v)*80.0-t*.15));
        map+=amber*navInk(d,aa)*(.25+.2*dash);
        float2 traveler=mix(a,b,fract(t*.075+float(i)*.17));
        map+=amber*exp(-length(w-traveler)*650.0)*1.6;
    }
    map+=green*navInk(navSegment(w,navNodes[2],navNodes[6]),aa)*.20;
    // Large wireframe worlds occlude routes behind their dark discs.
    for(int i=0;i<7;++i) {
        float r=i==2?.067:(i==4?.043:.023+float(i%3)*.006);
        float2 v=w-navNodes[i];
        float d=length(v);
        float disk=1.0-smoothstep(r-aa,r+aa,d);
        map=mix(map,float3(.003,.014,.012),disk*.96);
        float meridian=navInk(length(float2(v.x/.44,v.y))-r,aa)*.65;
        float latitude=navInk(length(float2(v.x,v.y/.35))-r,aa)*.65;
        float center=navInk(v.x,aa)*.2+navInk(v.y,aa)*.2;
        float3 tint=i==2?amber:green;
        map+=tint*(navInk(d-r,aa)+disk*(meridian+latitude+center))*.8;
        // Orbital tracks surrounding the two dominant worlds.
        if(i==2 || i==4) {
            float angle=.35+.08*sin(t*.1);
            float2 o=float2(v.x*cos(angle)-v.y*sin(angle),v.x*sin(angle)+v.y*cos(angle));
            map+=tint*navInk(length(float2(o.x,o.y/.44))-r*1.65,aa)*.32;
        }
        map+=green*navDigit(v-float2(r+.013,-r-.008),i+1,.006,aa)*.4;
    }
    // Selection progresses smoothly along the navigation route every nine seconds.
    float phase=t/9.0;
    int active=int(floor(phase))%7;
    float glide=smoothstep(.78,1.0,fract(phase));
    float2 target=mix(navNodes[active],navNodes[(active+1)%7],glide);
    float2 ret=w-target;
    float reach=.094;
    float corners=navInk(navBox(ret,float2(reach)),aa)*step(.065,max(abs(ret.x),abs(ret.y)))
                 *step(.061,min(abs(ret.x),abs(ret.y)));
    map+=amber*corners*.9;
    float axis=navInk(ret.x,aa)+navInk(ret.y,aa);
    map+=amber*axis*step(.10,length(ret))*.10;
    float scanY=.31-.64*fract(t*.045);
    map+=green*exp(-abs(q.y-scanY)*170.0)*.10;
    color+=map*chart;
    // Right-hand instrument strip: orbit scope, selected world, coordinate data.
    float2 scope=q-float2(.585,.18);
    float rad=length(scope);
    float scopeLines=navInk(rad-.115,aa)+navInk(rad-.077,aa)*.25;
    scopeLines+=(navInk(scope.x,aa)+navInk(scope.y,aa))*.20*step(rad,.12);
    float a=t*.35;
    float2 beam=float2(cos(a),sin(a))*.112;
    scopeLines+=navInk(navSegment(scope,float2(0),beam),aa)*.55;
    color+=green*scopeLines*.65;
    color+=amber*exp(-length(scope-float2(.046,.053))*900.0);
    color+=green*navLabel(q-float2(.444,.037),2,.0038,aa)*.65;
    color+=amber*navDigit(q-float2(.704,.027),active+1,.013,aa);
    color+=green*navLabel(q-float2(.444,-.037),4,.0032,aa)*.65;
    for(int row=0;row<3;++row) {
        float y=-.105-float(row)*.055;
        float readout=abs(target[row%2])*1000.0+float(row)*137.0;
        int number=int(readout);
        for(int j=0;j<4;++j) {
            int divisor=j==0?1000:(j==1?100:(j==2?10:1));
            int digit=(number/divisor)%10;
            color+=green*navDigit(q-float2(.465+float(j)*.043,y),digit,.013,aa)*.55;
        }
        color+=green*navInk(navSegment(q,float2(.444,y-.023),float2(.728,y-.023)),aa)*.15;
    }
    color+=amber*navLabel(q-float2(.444,-.283),3,.004,aa)*(.65+.12*sin(t*2.0));
    // Bottom telemetry bars and frame calibration ticks.
    for(int i=0;i<28;++i) {
        float x=-.15+float(i)*.033;
        float height=.003+.01*(.5+.5*sin(float(i)*2.3+t*.6));
        color+=green*navInk(navSegment(q,float2(x,-.405),float2(x,-.405+height)),aa)*.48;
    }
    float ticks=step(.83,fract((q.x+.76)*50.0));
    color+=green*navInk(q.y+.351,aa)*ticks*step(abs(q.x),.76)*.35;
    // Subtle single-pass phosphor: no temporal buffers or postprocessing.
    float scan=.91+.09*cos(pixel.y*3.14159265);
    color*=scan*(.97+.03*sin(t*13.0));
    return color;
}
