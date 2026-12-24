// Redwood Cathedral — original Holodeck scene. No external code or images.
// Analytic redwoods, crowns, rhododendrons and a nurse log; procedural bark,
// ferns, foxgloves, trilliums and wildflower drifts. Light scattering adapts
// the original Holodeck god-rays recipe; noise uses canonical common.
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

// Curving fern rachis with paired, tapering pinnae. Lengths share p's units.
float rwFrond(float2 p, float2 base, float2 tip, float aa) {
    float2 v=tip-base;
    float len=length(v);
    float2 u=v/len, side=float2(-u.y,u.x), q=p-base;
    float s=dot(q,u)/len;
    if(s<0.0 || s>1.0) return 0.0;
    float across=dot(q,side)-0.10*len*sin(s*3.141593);
    float width=0.19*len*pow(max(sin(s*3.141593),0.0),0.7)*(1.0-0.45*s);
    float reach=abs(across)/max(width,0.004*len);
    float cell=s*18.0-reach*0.65;
    float teeth=abs(fract(cell)-0.5)*len/18.0;
    float blade=0.021*len*(1.0-0.8*saturate(reach))*(1.0-0.5*s);
    // Once pinnae are closer than about two pixels, merge them into a
    // thinner solid blade instead of letting them alias.
    float merge=smoothstep(0.38,0.65,aa*18.0/len);
    float leaflet=max(abs(across)-width,mix(teeth-blade,-1.0,merge));
    float stem=abs(across)-0.0045*len*(1.0-0.65*s);
    return (1.0-smoothstep(-aa,aa,min(leaflet,stem)))*(1.0-0.35*merge);
}

// Rose-curve rosette: `lobes` petals or leaflets of radius R about the origin.
// Low `sharp` gives rounded heart lobes, higher values pointed ovals. Returns
// coverage in x and the 0..1 position across a lobe (1 on its midrib) in y.
float2 rwBloom(float2 q, float R, float lobes, float sharp, float turn, float aa) {
    float r=length(q);
    if(r>R+aa) return float2(0.0);
    float rib=abs(cos(0.5*lobes*(atan2(q.x,q.y)+turn)));
    float petal=R*(0.22+0.78*pow(rib,sharp));
    return float2(1.0-smoothstep(-aa,aa,r-petal),rib);
}

// Blossom over a three-part leaf whorl on a slender stem, tipped toward the
// viewer. q is in metres from the flower centre; `sharp` shapes the leaves.
// Returns unlit colour and coverage.
float4 rwWildflower(float2 q, float R, float lobes, float sharp, float seed, float aa, float3 petal) {
    if(abs(q.x)>2.6*R+aa || q.y>2.2*R+aa || q.y < -9.0*R) return float4(0.0);
    float turn=6.2831853*hash21(float2(seed,7.7));
    float3 col=float3(0.020,0.058,0.020);
    float bend=q.x-0.5*R*sin(q.y/R*0.35);
    float a=(1.0-smoothstep(-aa,aa,abs(bend)-0.06*R))*step(q.y,0.0);
    float2 lq=float2(q.x,(q.y+0.40*R)/0.72);
    float2 leaf=rwBloom(lq,2.4*R,3.0,sharp,turn+1.0472,aa);
    float reach=saturate(length(lq)/(2.4*R));
    float3 green=float3(0.012,0.050,0.017)*(0.55+1.1*reach);
    green*=0.75+0.55*smoothstep(0.90,1.0,leaf.y);
    col=mix(col,green,leaf.x);
    a=max(a,leaf.x);
    float2 fq=float2(q.x,q.y/0.86);
    float2 bloom=rwBloom(fq,R,lobes,0.9,turn,aa);
    float r=length(fq)/R;
    float3 pc=petal*(0.50+0.50*smoothstep(0.1,0.95,r))*(0.80+0.20*bloom.y);
    pc=mix(float3(0.50,0.36,0.06),pc,smoothstep(0.13,0.25,r));
    col=mix(col,pc,bloom.x);
    return float4(col,max(a,bloom.x));
}

// Foxglove spire in metres: x across the stalk, y up from the root. Bells
// alternate sides, shrink toward the tip and end in green buds.
float4 rwFoxglove(float2 q, float height, float lean, float aa) {
    float s=q.y/height;
    if(s<0.0 || s>1.03) return float4(0.0);
    float dx=q.x-lean*s*s;
    if(abs(dx)>0.13*height+aa) return float4(0.0);
    float3 col=float3(0.030,0.075,0.022);
    float a=(1.0-smoothstep(-aa,aa,abs(dx)-0.007*height*(1.35-s)))*step(s,1.0);
    float start=0.40, pitch=0.045;
    float n0=floor((s-start)/pitch);
    for(int k=1;k>=-1;--k) {
        float n=n0+float(k);
        if(n<0.0 || n>12.0) continue;
        float along=n/12.0;
        float size=height*mix(0.050,0.017,along);
        float sideSign=fmod(n,2.0)<0.5 ? -1.0 : 1.0;
        float2 c=float2(sideSign*size*0.85,height*(start+(n+0.5)*pitch)-0.35*size);
        float2 e=float2(dx,q.y)-c;
        float2 axis=float2(sideSign*0.5547,-0.8321);
        float l=dot(e,axis)/size, w=(e.x*axis.y-e.y*axis.x)/size;
        float mouth=saturate(l*0.5+0.5);
        float d=length(float2(l,w/mix(0.40,0.66,mouth)))-1.0;
        float bell=1.0-smoothstep(-aa/size,aa/size,d);
        float3 pink=mix(float3(0.36,0.035,0.17),float3(0.74,0.30,0.46),mouth*mouth);
        pink=mix(pink,float3(0.10,0.17,0.05),smoothstep(0.72,1.0,along));
        col=mix(col,pink,bell);
        a=max(a,bell);
    }
    return float4(col,a);
}

// World-space light cookie: drifting canopy gaps that pool sun on the floor.
float rwPool(float2 xz, float2 wind) {
    return smoothstep(0.51,0.70,fbm(xz*0.40+wind));
}

// Aerial perspective: fade toward the mist and add in-scattered shaft light.
float3 rwAir(float3 c, float t, float3 fog, float3 veil) {
    float haze=1.0-exp(-t*0.031);
    return mix(c,fog,haze*0.82)+veil*haze*min(1.6*haze,1.0);
}

float3 shade(float2 p, float time, float2 pixel) {
    float phase=6.2831853*fract(time/180.0);
    float breeze=6.2831853*fract(time/24.0);
    float aa=max(fwidth(p.y),0.0001);
    // Slow elliptical crane drift so near flora slides against the far grove.
    float3 ro=float3(0.32*sin(phase),2.1+0.05*sin(2.0*phase),-3.0-0.3*cos(phase));
    float3 ray=float3(p.x+0.006*sin(phase),p.y+0.235,0.94);
    float3 rd=normalize(ray);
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
    // Rhododendron understory: leafy ellipsoids. Every shrub tops out below
    // 2.6 m and stands at least 11 m ahead, so steeper rays skip the loop.
    if(rd.y<0.06*rd.z) {
        float slant=rd.x/rd.z;
        for(int i=0;i<7;++i) {
            float fi=float(i);
            float h=hash21(float2(fi,41.7)), h2=hash21(float2(fi,93.1));
            float side=fmod(fi,2.0)<0.5 ? -1.0 : 1.0;
            float z=10.0+fi*2.8+2.0*h2;
            float3 c=float3(0.8*sin(z*0.09)+side*(2.3+2.2*h),0.75+0.35*h2,z);
            float3 radii=float3(1.5+0.6*h,1.0+0.4*h2,1.2);
            // Padded sideways reject: where the ray crosses the shrub's depth
            // it must pass within the scalloped width plus its slanted depth.
            if(abs(ro.x+slant*(z-ro.z)-c.x)>1.07*(radii.x+1.2*abs(slant))) continue;
            // Leafy scallops ride with the shrub rather than the screen.
            float2 rel=rd.xy-normalize(c-ro).xy;
            float flutter=0.06*sin(rel.x*310.0+fi*2.0)*sin(rel.y*350.0+fi);
            float st=rwCrown(ro,rd,c,radii*(1.0+flutter));
            if(st>0.0 && st<nearest) {
                nearest=st; material=5; seed=fi;
                local=ro+rd*st-c;
                normal=normalize(local/(radii*radii));
            }
        }
    }
    // Mossy nurse log lying across the trail; its near end hides behind the
    // left hero trunk and its far end sinks into a fern clump.
    // It lies wholly below the camera, so only descending rays test it.
    float3 logA=float3(-6.8,0.42,6.6), logB=float3(-0.4,0.34,8.6);
    float3 logAxis=normalize(logB-logA);
    float lt=rd.y<0.0 ? rwBranch(ro,rd,logA,logB,0.52) : -1.0;
    if(lt>0.0 && lt<nearest) {
        nearest=lt; material=6;
        local=ro+rd*lt-logA;
        normal=normalize(local-logAxis*dot(local,logAxis));
    }
    float3 pos=ro+rd*nearest;
    float2 wind=0.035*float2(sin(breeze),cos(breeze));
    float skyGlow=pow(max(dot(rd,sun),0.0),6.0);
    float3 sunCol=float3(1.0,0.76,0.44);
    float3 ambient=float3(0.20,0.27,0.24);
    float3 fog=mix(float3(0.075,0.155,0.125),float3(1.05,0.78,0.40),skyGlow);
    float3 color=fog*1.3;
    if(material==1) {
        float grain=fbm(pos.xz*2.2);
        float moss=smoothstep(0.35,0.65,noise2(pos.xz*0.7));
        float path=exp(-pow((pos.x-0.8*sin(pos.z*0.09))/1.8,2.0));
        float3 duff=mix(float3(0.055,0.025,0.012),float3(0.12,0.067,0.024),grain);
        color=mix(duff,float3(0.035,0.09,0.018)*(0.6+grain),moss*(1.0-0.85*path));
        // Redwood sorrel carpets the shade beside the trail.
        float sorrel=smoothstep(0.40,0.60,noise2(pos.xz*0.45+7.3))*(1.0-0.9*path);
        float leaves=noise2(pos.xz*float2(9.0,24.0)+3.0);
        color=mix(color,float3(0.028,0.105,0.024)*(0.5+leaves),sorrel*0.85);
        float dapples=rwPool(pos.xz,wind);
        float3 floorLight=float3(0.60,0.70,0.68)+float3(4.6,3.9,2.8)*dapples;
        color*=floorLight;
        float needles=pow(noise2(pos.xz*float2(19,100)),12.0);
        color+=float3(0.19,0.12,0.025)*needles*(1.0-0.8*sorrel)/(1.0+nearest*0.07);
        // Wildflower drifts: ground-anchored blossoms, sheared and stretched
        // along the view so they stay round at this grazing angle. Each sits
        // within its own 0.6 m cell or the next one toward or away from us.
        float drift=smoothstep(0.36,0.60,noise2(pos.xz*0.33+21.0))*(1.0-0.8*path);
        float close=1.0-smoothstep(15.0,24.0,nearest);
        if(drift*close>0.01) {
            float2 gc=floor(pos.xz/0.6);
            float shear=rd.x/rd.z, squash=-rd.y/rd.z;
            float aaG=aa*nearest*rd.z/0.94;
            for(int k=-1;k<=1;++k) {
                float2 c=gc+float2(0.0,float(k));
                float hc=hash21(c+3.7);
                if(hc>0.62*drift) continue;
                float2 jitter=float2(hash21(c+9.1),hash21(c+17.3))-0.5;
                float2 ctr=(c+0.5+float2(0.3,0.6)*jitter)*0.6;
                float2 dv=pos.xz-ctr;
                float r=0.045+0.035*hash21(c+27.9);
                float2 face=float2(dv.x-dv.y*shear,dv.y*squash);
                float dd=length(face);
                if(dd>1.3*r+aaG) continue;
                // Five soft petals once a blossom spans enough pixels to show them.
                float lobes=0.16*saturate(r/(4.0*aaG)-0.5);
                dd*=1.0+lobes*cos(5.0*atan2(face.x,face.y)+hc*40.0);
                float m=(1.0-smoothstep(r-aaG,r+aaG,dd))*close;
                float kind=noise2(ctr*0.13+40.0)+0.30*(hash21(c+51.0)-0.5);
                float3 petal=kind<0.40 ? float3(0.93,0.94,0.86) :
                             (kind<0.56 ? float3(0.95,0.45,0.66) :
                             (kind<0.70 ? float3(0.56,0.42,0.95) : float3(0.98,0.80,0.24)));
                petal=mix(float3(0.85,0.62,0.10),petal,smoothstep(0.2*r,0.5*r,dd));
                color=mix(color,petal*(0.15+0.20*floorLight)*(0.8+0.4*hc),m);
            }
        }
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
        // Sun flecks slip through the canopy and wrap onto the bark.
        float2 fuv=float2(theta*1.3+seed,local.y*0.16)+wind;
        float fleck=smoothstep(0.52,0.72,0.65*noise2(fuv)+0.35*noise2(fuv*2.3+5.7));
        float wrap=saturate(0.40+0.60*dot(normal,sun));
        float contact=0.45+0.55*smoothstep(0.0,1.6,local.y);
        color*=float3(0.13,0.16,0.17)*contact+sunCol*(1.7*light+1.25*fleck*wrap);
        color+=float3(0.26,0.13,0.04)*pow(1.0-max(dot(normal,-rd),0.0),4.0)*(0.25+light);
    } else if(material==3) {
        float fleck=noise2(local.xy*7.0+local.z*2.3);
        float fine=noise2(local.xz*28.0+local.y*3.0);
        float lit=max(dot(normal,sun),0.0);
        color=mix(float3(0.009,0.032,0.012),float3(0.075,0.17,0.027),fleck);
        color*=0.38+1.4*lit+0.45*fine;
        color+=float3(0.13,0.19,0.035)*pow(max(dot(rd,sun),0.0),4.0)*lit*fleck;
        // Backlit needles glow along the crown silhouettes.
        float edge=pow(1.0-abs(dot(normal,rd)),3.0);
        color+=float3(0.34,0.36,0.07)*edge*skyGlow*(0.4+fleck);
    } else if(material==4) {
        color=float3(0.075,0.032,0.012)*(0.6+0.6*noise2(local.xy*9.0));
    } else if(material==5) {
        float leaf=noise2(local.xy*11.0+seed*13.0);
        float clump=noise2(local.xy*2.6+seed*5.0);
        color=mix(float3(0.010,0.036,0.014),float3(0.050,0.125,0.030),leaf)*(0.6+0.8*clump);
        // Blossom trusses: one rounded five-lobed cluster per surface cell.
        float2 b=local.xy*2.7+seed*5.3;
        float2 cell=floor(b);
        float hb=hash21(cell+seed);
        float2 off=fract(b)-0.5-0.22*(float2(hash21(cell+4.1),hash21(cell+11.9))-0.5);
        float rr=length(off);
        float lobed=rr*(1.0+0.07*cos(5.0*atan2(off.x,off.y)+hb*6.0))*(0.85+0.5*hash21(cell+23.0));
        float truss=(1.0-smoothstep(0.24,0.33,lobed))*step(0.34,hb)*smoothstep(-0.55,0.10,normal.y);
        float3 bloom=mix(float3(0.62,0.36,0.44),float3(0.46,0.075,0.21),smoothstep(0.02,0.30,rr));
        bloom=mix(bloom,bloom.rbg*float3(0.9,1.6,1.25),step(0.5,fmod(seed,3.0))*0.55);
        color=mix(color,bloom,truss);
        float lit=max(dot(normal,sun),0.0);
        float pool=rwPool(pos.xz,wind);
        color*=ambient*2.3+sunCol*(1.4*lit+1.9*pool*saturate(0.45+0.55*normal.y));
        color+=float3(0.20,0.24,0.05)*pow(1.0-abs(dot(normal,rd)),3.0)*(0.15+pool);
    } else if(material==6) {
        float along=dot(local,logAxis);
        float ang=atan2(normal.y,normal.x*logAxis.z-normal.z*logAxis.x);
        float fibre=noise2(float2(along*1.2,ang*9.0));
        float3 bark=mix(float3(0.030,0.014,0.008),float3(0.17,0.075,0.035),fibre);
        float mossy=smoothstep(0.10,0.70,normal.y+0.6*(noise2(float2(along*1.6,ang*2.0)+9.0)-0.5));
        float tuft=noise2(float2(along*5.0,ang*3.0));
        color=mix(bark,float3(0.040,0.11,0.022)*(0.6+0.7*tuft),mossy);
        float pool=rwPool(pos.xz,wind);
        color*=ambient*2.2*(0.50+0.50*saturate(normal.y+0.6))
              +sunCol*(1.2*max(dot(normal,sun),0.0)+1.3*pool*saturate(normal.y));
    }
    // Shafts: the god-rays recipe sharpened inside broad soft beams, thinned
    // by slow mist and fading with distance from the canopy gap.
    float2 source=float2(0.37,0.78);
    float rays=hdGodRays(p,source,time);
    float2 d=p-source;
    float angular=d.x/max(-d.y,0.05);
    float slow=6.2831853*fract(time/600.0);
    float sweep=6.2831853*fract(time/96.0);
    float2 swirl=float2(cos(slow),sin(slow));
    float beams=smoothstep(0.30,0.72,noise2(float2(angular*3.4+4.0,1.7)+0.6*swirl));
    float hero=exp(-pow((angular+0.48)/0.035,2.0));
    hero+=0.6*exp(-pow((angular+0.13)/0.024,2.0));
    hero+=0.45*exp(-pow((angular+0.80)/0.045,2.0));
    float2 muv=p*float2(2.4,1.5)+0.9*swirl+3.0;
    float mist=0.55+0.9*(0.65*noise2(muv)+0.35*noise2(muv*2.2+5.7));
    float shaft=(0.24*rays*(0.4+0.6*beams)+0.46*beams+0.44*hero)*exp(-0.5*length(d));
    shaft*=mist*(0.75+0.25*sin(sweep+angular*5.0));
    float3 veil=float3(0.98,0.72,0.34)*(0.06+shaft);
    color=rwAir(color,nearest,fog,veil);
    // Understory billboards facing the camera, far to near within each group:
    // x, root (or blossom) height and z in metres, then size in metres.
    // Kinds: 0 sword fern, 1 foxglove, 2 trillium, 3 pink sorrel bloom.
    const float4 flora[32]={
        float4(-0.3,0.0,8.3,1.00),float4(2.6,0.0,10.5,0.80),float4(-2.2,0.0,7.4,0.90),
        float4(3.4,0.0,7.6,1.00),float4(-4.4,0.0,6.6,1.10),float4(1.6,0.0,6.0,0.90),
        float4(0.9,0.0,5.2,0.75),
        float4(1.9,0.0,10.0,1.50),float4(-1.7,0.0,8.0,1.60),float4(-1.3,0.0,7.9,1.25),
        float4(2.5,0.0,7.0,1.45),
        float4(0.5,0.22,5.6,0.055),float4(-0.2,0.20,5.2,0.055),float4(1.0,0.20,5.0,0.05),
        float4(-1.2,0.22,6.2,0.055),
        float4(-3.40,0.50,0.9,1.35),float4(-1.95,0.45,0.9,1.10),float4(2.81,0.35,1.4,1.25),
        float4(4.02,0.50,1.4,1.40),float4(0.70,0.10,1.4,0.90),
        float4(-2.61,0.96,0.9,1.70),float4(-2.99,0.75,0.85,1.45),float4(-2.28,0.74,0.8,1.30),
        float4(3.51,0.85,1.35,1.60),float4(3.05,0.72,1.3,1.30),
        float4(-1.37,1.415,0.9,0.075),float4(-0.91,1.23,0.85,0.07),float4(1.97,1.28,1.4,0.075),
        float4(2.34,1.09,1.35,0.07),
        float4(-1.66,1.19,0.8,0.05),float4(1.54,1.07,1.3,0.05),float4(-0.55,1.13,0.8,0.045)};
    const float floraKind[32]={0,0,0,0,0,0,0, 1,1,1,1, 2,2,2,2, 0,0,0,0,0, 1,1,1,1,1, 2,2,2,2, 3,3,3};
    float sunlit=smoothstep(0.10,0.80,shaft);
    // Padded height tiers at the closest, lowest point of the camera drift:
    // only the five foreground spires rise above eye level, the rest of the
    // foreground stays under a shallow slope, and the far group lies below
    // the horizon. Steeper rays skip the plants they cannot reach.
    if(ray.y<0.19) {
        int first=ray.y<0.0 ? 0 : (ray.y<0.03 ? 15 : 20);
        int last=ray.y<0.03 ? 32 : 25;
        for(int i=first;i<last;++i) {
            float4 f=flora[i];
            float size=f.w, kind=floraKind[i];
            float dz=f.z-ro.z, scale=dz/0.94;
            float2 q=float2(ro.x+ray.x*scale-f.x,ro.y+ray.y*scale-f.y);
            // Pixel footprint in metres, opened up for a soft-focus foreground.
            float soft=aa*scale*(1.0+saturate((7.5-dz)/3.0));
            // Per-kind box holding every frond, bell, leaf and stem with its
            // sway, lean and antialiasing footprint.
            float3 box=kind<0.5 ? float3(1.2,-0.25,1.12) :
                       (kind<1.5 ? float3(0.23,0.0,1.03) : float3(2.9,-9.0,2.2));
            if(abs(q.x)>box.x*size+soft || q.y<box.y*size-soft || q.y>box.z*size+soft) continue;
            float tb=dz/rd.z;
            if(tb>nearest) continue;
            float fi=float(i);
            float sway=sin(breeze+fi*1.7);
            float4 plant=float4(0.0);
            if(kind<0.5) {
                float fern=0.0;
                for(int j=0;j<6;++j) {
                    float fj=float(j);
                    float angle=(fj-2.5)*0.40+0.03*sway+0.12*(hash21(float2(fi,fj))-0.5);
                    float len=size*(0.80+0.20*hash21(float2(fj,fi+5.0)));
                    fern=max(fern,rwFrond(q,float2(0.0),len*float2(sin(angle),cos(angle)),soft));
                }
                float3 green=mix(float3(0.010,0.036,0.013),float3(0.070,0.16,0.030),saturate(q.y/size));
                plant=float4(green,fern*0.97);
            } else if(kind<1.5) {
                plant=rwFoxglove(q,size,0.14*size*(hash21(float2(fi,2.0))-0.5)+0.015*sway,soft);
            } else if(kind<2.5) {
                plant=rwWildflower(q-float2(0.012*sway,0.0),size,3.0,0.85,fi,soft,float3(0.50,0.51,0.45));
            } else {
                plant=rwWildflower(q-float2(0.012*sway,0.0),size,5.0,0.45,fi,soft,float3(0.52,0.19,0.31));
            }
            if(plant.w<=0.0) continue;
            float3 lit=plant.rgb*(float3(0.85,0.98,0.95)+sunCol*2.8*sunlit);
            color=mix(color,rwAir(lit,tb,fog,veil),plant.w);
        }
    }
    // Pollen: fine motes plus a sparse layer of large soft specks near the lens.
    float2 dust=p*float2(80,60);
    float dustPhase=6.2831853*fract(time/90.0);
    dust+=float2(1.8*sin(dustPhase),3.0*cos(dustPhase));
    float2 cell=floor(dust), off=fract(dust)-0.5;
    float mote=(1.0-smoothstep(0.025,0.10,length(off)))*step(0.985,hash21(cell));
    color+=float3(0.6,0.43,0.17)*mote*(0.3+rays);
    float2 big=p*float2(14.0,11.0)+float2(0.9*cos(dustPhase),0.6*sin(dustPhase));
    float2 bigCell=floor(big);
    float2 bigOff=fract(big)-0.5-0.5*(float2(hash21(bigCell+1.3),hash21(bigCell+8.1))-0.5);
    float speck=(1.0-smoothstep(0.04,0.15,length(bigOff)))*step(0.90,hash21(bigCell));
    color+=float3(0.55,0.42,0.20)*speck*shaft*0.35;
    // Filmic finish: sun bloom, vignette, soft shoulder, contrast and split tone.
    color+=float3(1.0,0.70,0.36)*0.16*exp(-1.6*dot(d,d));
    color*=1.0-0.40*smoothstep(0.25,1.05,length(p*float2(0.72,1.0)));
    color=1.0-exp(-1.2*color);
    color=mix(color,color*color*(3.0-2.0*color),0.55);
    float luma=dot(color,float3(0.2126,0.7152,0.0722));
    color*=mix(float3(0.90,1.0,1.06),float3(1.06,1.0,0.90),smoothstep(0.05,0.60,luma));
    return max(color+(hash21(pixel)-0.5)/600.0,0.0);
}
