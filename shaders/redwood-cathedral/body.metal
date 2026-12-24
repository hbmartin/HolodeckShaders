// Redwood Cathedral — original Holodeck scene. No external code or images.
// Analytic redwoods and crowns, procedural bark and ferns. Light scattering
// adapts the original Holodeck god-rays recipe; noise uses canonical common.
// Screen-space shafts are a depth-weighted approximation of volumetric light.

// Original Holodeck implementation, snippets/god-rays/code.metal.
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

float rwCrown(float3 ro, float3 rd, float3 center, float3 radius) {
    float3 q=(ro-center)/radius, v=rd/radius;
    float a=dot(v,v), b=dot(q,v), c=dot(q,q)-1.0;
    float d=b*b-a*c;
    if(d<0.0) return -1.0;
    return (-b-sqrt(d))/a;
}

// Analytic finite cone: redwoods taper slowly with height.
float rwTrunk(float3 ro, float3 rd, float2 center, float radius, float height) {
    float2 q=ro.xz-center;
    float taper=radius*0.022, r=radius-taper*ro.y;
    float a=dot(rd.xz,rd.xz)-taper*taper*rd.y*rd.y;
    float b=dot(q,rd.xz)+r*taper*rd.y;
    float c=dot(q,q)-r*r, d=b*b-a*c;
    if(d<0.0 || a<1e-6) return -1.0;
    float hit=(-b-sqrt(d))/a;
    float y=ro.y+rd.y*hit;
    return y>=0.0 && y<=height ? hit : -1.0;
}

float rwBranch(float3 ro, float3 rd, float3 a, float3 b, float radius) {
    float3 axis=b-a;
    float len=length(axis);
    axis/=len;
    float3 q=ro-a;
    float dv=dot(rd,axis), qv=dot(q,axis);
    float aa=1.0-dv*dv, bb=dot(rd,q)-dv*qv;
    float cc=dot(q,q)-qv*qv-radius*radius;
    float disc=bb*bb-aa*cc;
    if(disc<0.0 || aa<1e-5) return -1.0;
    float h=(-bb-sqrt(disc))/aa, along=qv+h*dv;
    return along>0.0 && along<len ? h : -1.0;
}

// Curving fern rachis with paired, tapering pinnae.
float rwFrond(float2 p, float2 base, float2 tip, float aa) {
    float2 v=tip-base;
    float len=length(v);
    float2 u=v/len, side=float2(-u.y,u.x), q=p-base;
    float s=dot(q,u)/len;
    if(s<0.0 || s>1.0) return 0.0;
    float across=dot(q,side)-0.10*len*sin(s*3.141593);
    float width=0.19*len*pow(max(sin(s*3.141593),0.0),0.7)*(1.0-0.45*s);
    float cell=s*18.0-abs(across)/max(width,0.001)*0.65;
    float teeth=abs(fract(cell)-0.5)*len/18.0;
    float leaflet=max(abs(across)-width,teeth-0.0028*(1.0-s));
    float stem=abs(across)-0.0011*(1.0-0.65*s);
    return 1.0-smoothstep(-aa,aa,min(leaflet,stem));
}

float3 shade(float2 p, float time, float2 pixel) {
    float phase=6.2831853*fract(time/180.0);
    float breeze=6.2831853*fract(time/24.0);
    float aa=max(fwidth(p.y),0.0001);
    float3 ro=float3(0.12*sin(phase),2.1,-3.0);
    float3 rd=normalize(float3(p.x+0.006*sin(phase),p.y+0.235,0.94));
    float3 sun=normalize(float3(0.42,0.78,0.44));
    float nearest=160.0;
    float3 normal=float3(0,1,0), local=float3(0);
    float seed=0.0, barkRadius=1.0;
    int material=0;
    if(rd.y < -0.001) {
        float ground=-ro.y/rd.y;
        if(ground<nearest) { nearest=ground; material=1; }
    }
    for(int i=0;i<44;++i) {
        float fi=float(i), row=floor(fi/4.0), col=fmod(fi,4.0);
        float h=hash21(float2(fi,17.3)), h2=hash21(float2(fi,61.9));
        float2 center=float2((col-1.5)*5.8+(h-0.5)*3.0,3.0+row*4.7+h2*3.0);
        if(i==1) center=float2(-3.4,2.8);
        if(i==2) center=float2(4.5,5.2);
        float radius=0.68+0.75*h;
        if(i==1 || i==2) radius=1.42;
        float height=23.0+12.0*h2;
        // Conservative broad phase, restricted to the still-visible ray segment.
        // Every trunk/branch lies within this box; crowns include their full
        // +/-0.10 sway and +/-4.5% needle flutter. rd.z is always positive.
        // Bounds are deliberately padded: no geometry or detail is simplified.
        float entry=max(0.0,(center.y-2.8-ro.z)/rd.z);
        float exit=min(nearest,(center.y+2.8-ro.z)/rd.z);
        if(entry>exit) continue;
        float2 rayStart=ro.xy+rd.xy*entry;
        float2 rayEnd=ro.xy+rd.xy*exit;
        float2 rayMin=min(rayStart,rayEnd), rayMax=max(rayStart,rayEnd);
        if(rayMax.x<center.x-5.5 || rayMin.x>center.x+5.5 ||
           rayMax.y < -0.01 || rayMin.y>height+0.01) continue;
        float hit=rwTrunk(ro,rd,center,radius,height);
        if(hit>0.0 && hit<nearest) {
            nearest=hit; material=2; seed=fi; barkRadius=radius;
            local=ro+rd*hit-float3(center.x,0,center.y);
            normal=normalize(float3(local.x,radius*0.022,local.z));
        }
        // The lowest crown is above height-9.83; branches are higher still.
        // Keep the original near-to-far tests and tie order inside this bound.
        if(rayMax.y<height-9.9) continue;
        for(int j=0;j<3;++j) {
            float fj=float(j), side=j==1 ? -1.0 : 1.0;
            float y=height-8.0+fj*3.0;
            float3 crown=float3(center.x+side*(1.3+0.5*h),y,center.y);
            crown.x+=0.10*sin(breeze+fi+fj)*smoothstep(10.0,35.0,y);
            float3 radii=float3(3.2-0.55*fj,1.45+0.3*h,2.6-0.3*fj);
            // Fine needle-like scallops break up otherwise smooth crown edges.
            float flutter=0.045*sin(rd.x*230.0+fi)*sin(rd.y*270.0+fj);
            float ct=rwCrown(ro,rd,crown,radii*(1.0+flutter));
            if(ct>0.0 && ct<nearest) {
                nearest=ct; material=3; seed=fi+fj*0.31;
                local=ro+rd*ct;
                normal=normalize((local-crown)/(radii*radii));
            }
            float3 root=float3(center.x,y-0.7,center.y);
            float bt=rwBranch(ro,rd,root,crown+float3(side*0.7,-0.5,0),0.12-0.025*fj);
            if(bt>0.0 && bt<nearest) {
                nearest=bt; material=4; seed=fi;
                local=ro+rd*bt; normal=float3(0,0.5,-0.86);
            }
        }
    }
    float3 pos=ro+rd*nearest;
    float skyGlow=pow(max(dot(rd,sun),0.0),8.0);
    float3 fog=mix(float3(0.15,0.23,0.135),float3(0.72,0.60,0.32),skyGlow);
    float3 color=fog;
    if(material==1) {
        float grain=fbm(pos.xz*2.2);
        float moss=smoothstep(0.35,0.65,noise2(pos.xz*0.7));
        float path=exp(-pow((pos.x-0.8*sin(pos.z*0.09))/1.8,2.0));
        float3 duff=mix(float3(0.055,0.025,0.012),float3(0.12,0.067,0.024),grain);
        color=mix(duff,float3(0.035,0.09,0.018)*(0.6+grain),moss*(1.0-0.85*path));
        float dapples=smoothstep(0.51,0.7,fbm(pos.xz*0.40+0.035*float2(sin(breeze),cos(breeze))));
        color*=0.8+3.8*dapples;
        float needles=pow(noise2(pos.xz*float2(19,100)),12.0);
        color+=float3(0.19,0.12,0.025)*needles/(1.0+nearest*0.07);
    } else if(material==2) {
        float theta=atan2(local.x,local.z);
        float2 uv=float2(theta*barkRadius,local.y);
        float broad=noise2(uv*float2(6.0,0.30)+seed);
        float ridges=noise2(float2(uv.x*32.0+2.0*broad,uv.y*0.8)+seed);
        float fiber=noise2(uv*float2(125.0,5.0));
        float furrow=smoothstep(0.25,0.62,ridges);
        color=mix(float3(0.038,0.012,0.006),float3(0.29,0.095,0.035),furrow);
        color*=0.65+0.5*broad+0.25*fiber;
        float moss=smoothstep(0.50,0.70,noise2(uv*3.0))*exp(-local.y*0.35);
        color=mix(color,float3(0.055,0.095,0.02),moss*0.7);
        float light=max(dot(normal,sun),0.0);
        color*=0.38+1.6*light;
        color+=float3(0.17,0.09,0.028)*pow(1.0-max(dot(normal,-rd),0.0),4.0)*light;
    } else if(material==3) {
        float fleck=noise2(local.xy*7.0+local.z*2.3);
        float fine=noise2(local.xz*28.0+local.y*3.0);
        float lit=max(dot(normal,sun),0.0);
        color=mix(float3(0.009,0.032,0.012),float3(0.075,0.17,0.027),fleck);
        color*=0.45+1.4*lit+0.45*fine;
        color+=float3(0.13,0.19,0.035)*pow(max(dot(rd,sun),0.0),4.0)*lit*fleck;
    } else if(material==4) {
        color=float3(0.075,0.032,0.012)*(0.6+0.6*noise2(local.xy*9.0));
    }
    float haze=1.0-exp(-nearest*0.031);
    color=mix(color,fog,haze*0.82);
    float rays=hdGodRays(p,float2(0.37,0.78),time);
    float2 d=p-float2(0.37,0.78);
    float angular=d.x/max(-d.y,0.05);
    float hero=exp(-pow((angular+0.48)/0.035,2.0));
    hero+=0.6*exp(-pow((angular+0.13)/0.024,2.0));
    hero+=0.45*exp(-pow((angular+0.80)/0.045,2.0));
    float veil=(0.08+0.36*rays+0.23*hero)*haze;
    veil*=0.75+0.25*sin(breeze*0.25+angular*5.0);
    color+=float3(0.92,0.70,0.33)*veil;
    for(int i=0;i<9;++i) {
        float fi=float(i);
        float2 base=float2(-0.95+fi*0.235,-0.56-0.05*hash21(float2(fi,3)));
        float size=0.18+0.13*hash21(float2(fi,8));
        // All five curved fronds fit inside this padded square, including
        // pinnae, stems and the original screen-space antialiasing footprint.
        if(any(abs(p-base)>float2(1.1*size+0.002+aa))) continue;
        float fern=0.0;
        for(int j=0;j<5;++j) {
            float angle=(float(j)-2.0)*0.48+0.025*sin(breeze+fi);
            float2 tip=base+size*float2(sin(angle),cos(angle));
            fern=max(fern,rwFrond(p,base,tip,aa));
        }
        float3 green=mix(float3(0.009,0.035,0.012),float3(0.065,0.14,0.028),saturate((p.y+0.55)*3.0));
        color=mix(color,green,fern*0.96);
    }
    float2 dust=p*float2(80,60);
    float dustPhase=6.2831853*fract(time/90.0);
    dust+=float2(1.8*sin(dustPhase),3.0*cos(dustPhase));
    float2 cell=floor(dust), off=fract(dust)-0.5;
    float mote=(1.0-smoothstep(0.025,0.10,length(off)))*step(0.985,hash21(cell));
    color+=float3(0.6,0.43,0.17)*mote*(0.3+rays);
    color*=1.0-0.20*smoothstep(0.2,1.1,length(p*float2(0.75,1.0)));
    color=color/(1.0+0.55*color);
    return max(color+(hash21(pixel)-0.5)/600.0,0.0);
}
