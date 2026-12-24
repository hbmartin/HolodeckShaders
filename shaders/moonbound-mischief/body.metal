// Moonbound Mischief — original Holodeck scene, geometry and animation.
// Revised with a curved miniature moon, continuous impacts and a soft blob critter.
// Uses canonical common.metal value-noise/fbm helpers; their Hoskins MIT
// notice remains in the assembled source. No external geometry or images.
// World units are metres; +Y is up. Materials return linear light.
constant float mmTau = 6.28318530718;

float2 mmRotate(float2 p, float a) {
    float s=sin(a), c=cos(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float mmEll(float3 p,float3 r) {
    float k0=length(p/r),k1=length(p/(r*r));
    return k1>1e-5 ? k0*(k0-1.0)/k1 : -min(r.x,min(r.y,r.z));
}
float mmCapsule(float3 p,float3 a,float3 b,float r) {
    float3 v=b-a;return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0))-r;
}
float mmUnion(float a,float b,float k) {
    float h=clamp(.5+.5*(b-a)/k,0.0,1.0);return mix(b,a,h)-k*h*(1.0-h);
}
float2 mmNear(float2 a,float d,float mat) {return d<a.x?float2(d,mat):a;}

// A repeatable loping circuit: gentle lateral wandering, low-gravity bounce.
float3 mmCenter(float t) {
    return float3(.42*sin(mmTau*t/24.0), -.045+.23*(.5-.5*cos(mmTau*t/3.0)), .18*sin(mmTau*t/12.0));
}
// Time-only bounce and wobble are prepared once and reused for every query.
struct MMPose {
    float3 center;
    float2 yaw, roll;
    float squash, pulse;
};
float2 mmRotation(float a) { return float2(sin(a),cos(a)); }
float2 mmRotatePrepared(float2 p,float2 sc) {
    return float2(sc.y*p.x-sc.x*p.y,sc.x*p.x+sc.y*p.y);
}
MMPose mmPreparePose(float t) {
    MMPose pose;
    pose.center=mmCenter(t);
    pose.yaw=mmRotation(-.18-.17*sin(mmTau*t/12.0));
    pose.roll=mmRotation(.055*sin(mmTau*t/3.0));
    pose.squash=1.0+.075*cos(mmTau*t/3.0);
    pose.pulse=sin(mmTau*t/3.0);
    return pose;
}
float3 mmLocal(float3 p,thread const MMPose &pose) {
    p-=pose.center;
    p.xz=mmRotatePrepared(p.xz,pose.yaw);
    p.xy=mmRotatePrepared(p.xy,pose.roll);
    return p;
}
// A single soft pear-shaped creature, with three fused pseudopods.
// No separate head, muzzle, ears, tail or articulated quadruped anatomy.
// IDs: 1 pearl skin, 2 dark eye sockets, 4 cyan eyes.
float2 mmAnimal(float3 p,thread const MMPose &pose) {
    float3 q=mmLocal(p,pose);
    q.y=.68+(q.y-.68)/pose.squash;
    q.xz*=sqrt(pose.squash);
    float body=mmEll(q-float3(0,.64,0),float3(.59,.55,.46));
    body=mmUnion(body,mmEll(q-float3(-.07,.99,-.035),float3(.39,.40,.35)),.22);
    for(int i=0;i<3;i++) {
        float angle=mmTau*float(i)/3.0+.30;
        float3 nub=float3(.39*cos(angle),.17+.035*pose.pulse*cos(angle),.33*sin(angle));
        body=mmUnion(body,mmEll(q-nub,float3(.25,.18,.23)),.16);
    }
    // Small side lobes merge into the silhouette like soft jelly flippers.
    for(int i=0;i<2;i++) {
        float side=i==0?-1.0:1.0;
        body=mmUnion(body,mmEll(q-float3(side*.54,.64+.045*side*pose.pulse,0),
            float3(.18,.19,.21)),.14);
    }
    float2 d=float2(body*.85,1);
    // Both eyes share the same broad face, looking toward the camera (+Z).
    for(int i=0;i<2;i++) {
        float side=i==0?-1.0:1.0;
        float3 e=q-float3(side*.205,.94,.329);
        d=mmNear(d,mmEll(e,float3(.118,.139,.069))*.85,2);
        d=mmNear(d,mmEll(e-float3(0,.009,.051),float3(.075,.094,.032))*.85,4);
    }
    // A shallow curved smile engraved in the pearl, without a protruding nose.
    float2 smile=float2(q.x,q.y-.73-.45*q.x*q.x);
    float mouth=max(length(float2(smile.y,q.z-(.456-.7*q.x*q.x)))-.012,abs(q.x)-.12);
    if(mouth<d.x) d=float2(mouth,2);
    return d;
}

// Deliberately miniature lunar radius makes the curvature visible from nearby.
constant float mmMoonRadius=100.0;
constant float3 mmMoonCenter=float3(0,-100.10,0);
// Evaluate neighboring impacts so bowls cross lattice boundaries seamlessly.
// Identical world-space density and depth apply from foreground to horizon.
float mmCrater(float2 p,float scale,float seed) {
    float2 cell=floor(p/scale);
    float result=0.0;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
        float2 id=cell+float2(i,j);
        float2 local=p/scale-id-.5;
        if(max(abs(local.x),abs(local.y))>.71) continue;
        float h=hash21(id+seed);
        float2 offset=float2(hash21(id+seed+17.1),hash21(id+seed+83.7));
        float2 delta=p/scale-id-(.24+.52*offset);
        float radius=.21+.13*h;
        float r2=dot(delta,delta)/(radius*radius);
        if(r2>1.69) continue;
        float r=sqrt(r2);
        float bowl=-.080*pow(max(1.0-r2,0.0),2.0);
        float rim=.018*exp(-40.0*(r-1.0)*(r-1.0));
        result+=scale*(bowl+rim)*(1.0-smoothstep(1.12,1.30,r));
    }
    return result;
}
float mmRelief(float2 p) {
    return .028*noise2(p*2.3)+.040*noise2(p*.30)
        +mmCrater(p,3.8,19.0)+mmCrater(p+9.3,1.15,41.0);
}
float mmGround(float3 p) {
    float3 v=p-mmMoonCenter;
    float radius=length(v);
    float2 surface=v.xz*(mmMoonRadius/max(radius,.001));
    return radius-mmMoonRadius-mmRelief(surface);
}
float3 mmGroundNormal(float3 p,float eps) {
    return normalize(float3(
        mmGround(p+float3(eps,0,0))-mmGround(p-float3(eps,0,0)),
        mmGround(p+float3(0,eps,0))-mmGround(p-float3(0,eps,0)),
        mmGround(p+float3(0,0,eps))-mmGround(p-float3(0,0,eps))));
}
float mmShadow(float3 p,float3 l,thread const MMPose &pose) {
    float k=.018,shade=1.0;
    for(int i=0;i<28;i++) {
        float d=mmAnimal(p+l*k,pose).x;
        shade=min(shade,22.0*d/k);
        k+=clamp(d,.02,.25);
        if(d<.001 || k>3.3) break;
    }
    return clamp(shade,0.0,1.0);
}
// Original continuous 3D field built from canonical noise2 lattice slices.
// Sampling the rotating unit sphere avoids a longitude seam and pole stretch.
float mmEarthNoise(float3 p) {
    float z=floor(p.z),f=fract(p.z);
    f=f*f*(3.0-2.0*f);
    float2 step=float2(37.0,113.0);
    return mix(noise2(p.xy+step*z),noise2(p.xy+step*(z+1.0)),f);
}
float mmEarthFbm(float3 p) {
    float value=0.0,weight=.5;
    for(int i=0;i<5;i++) {
        value+=weight*mmEarthNoise(p);
        p=p.yzx*2.03+float3(5.7,9.2,13.1);
        weight*=.5;
    }
    return value;
}
// Approximate geography; each silhouette uses the shortest longitude arc.
float mmLandEllipse(float2 uv,float2 center,float2 radius) {
    float2 delta=uv-center;
    delta.x=atan2(sin(delta.x),cos(delta.x));
    return (length(delta/radius)-1.0)*min(radius.x,radius.y);
}
float mmLand(float2 uv,float3 sphere) {
    float d=mmLandEllipse(uv,float2(.22,.05),float2(.36,.51)); // Africa
    d=min(d,mmLandEllipse(uv,float2(.40,-.44),float2(.20,.27)));
    d=min(d,mmLandEllipse(uv,float2(.24,.76),float2(.54,.22))); // Europe
    d=min(d,mmLandEllipse(uv,float2(1.10,.76),float2(.86,.43))); // Asia
    d=min(d,mmLandEllipse(uv,float2(.99,.30),float2(.16,.31))); // India
    d=min(d,mmLandEllipse(uv,float2(-1.65,.72),float2(.58,.43))); // North America
    d=min(d,mmLandEllipse(uv,float2(-1.48,.30),float2(.24,.30)));
    d=min(d,mmLandEllipse(uv,float2(-1.10,-.39),float2(.24,.59))); // South America
    d=min(d,mmLandEllipse(uv,float2(-.73,1.18),float2(.21,.25))); // Greenland
    d=min(d,mmLandEllipse(uv,float2(2.14,-.46),float2(.36,.24))); // Australia
    d+=.045*(mmEarthFbm(sphere*17.0)-.46);
    return 1.0-smoothstep(-.012,.012,d);
}
float3 mmSky(float2 p,float2 pixel,float t) {
    float3 col=float3(.00015,.00025,.00055);
    // Stars remain understated to preserve a photographic sunlit exposure.
    float2 grid=p*360.0,cell=floor(grid);
    float rnd=hash21(cell+71.0);
    float star=exp(-length(fract(grid)-.5)*22.0)*step(.996,rnd);
    col+=star*float3(.14,.16,.19);
    float2 e=(p-float2(-.43,.335))/.105;
    float r2=dot(e,e), aa=max(fwidth(r2),.002);
    float halo=exp(-max(sqrt(r2)-1.0,0.0)*85.0);
    col+=float3(.009,.045,.095)*halo;
    if(r2<1.0+aa) {
        float3 n=float3(e,sqrt(max(1.0-r2,0.0)));
        float rot=mmTau*t/600.0;
        float3 w=n;w.xz=mmRotate(w.xz,rot+.4);
        float2 uv=float2(atan2(w.x,w.z),asin(clamp(w.y,-1.0,1.0)));
        float land=mmLand(uv,w);
        float terrain=mmEarthFbm(w*24.0);
        float dry=exp(-pow((uv.y-.38)/.24,2.0));
        float3 landColor=mix(float3(.055,.13,.075),float3(.36,.29,.16),dry);
        landColor*=.82+.42*terrain;
        float3 earth=mix(float3(.009,.045,.16),landColor,land);
        // Cloud density lives on the sphere, independent of the longitude map.
        // Small-scale breakup gives thin edges and billowing opaque cores,
        // without the former painted spiral distortion.
        float3 weather=w;
        weather.xz=mmRotate(weather.xz,.025*sin(rot));
        float3 cloudDomain=weather*float3(7.0,10.0,7.0)+float3(4.0,8.0,-3.0);
        float broad=mmEarthFbm(cloudDomain);
        float detail=mmEarthFbm(weather*47.0+float3(12.0,-7.0,3.0));
        float density=smoothstep(.44,.62,broad+.19*(detail-.48));
        float cirrus=.16*smoothstep(.52,.66,detail)*smoothstep(.35,.51,broad);
        float clouds=1.0-exp(-2.7*density-cirrus);
        float3 sunward=normalize(float3(-.65,.5,1));
        sunward.xz=mmRotate(sunward.xz,rot+.4);
        float overhead=mmEarthFbm(cloudDomain+sunward*.14);
        float cloudShade=clamp(.90+2.4*(broad-overhead),.70,1.06);
        earth*=1.0-.14*density;
        earth=mix(earth,float3(.83,.88,.91)*cloudShade,clouds);
        earth=mix(earth,float3(.83,.89,.92),smoothstep(.84,.97,abs(w.y)));
        float day=max(dot(n,normalize(float3(-.65,.5,1))),0.0);
        earth*=.035+1.5*day;
        earth+=float3(.025,.15,.38)*pow(1.0-n.z,3.0)*(.2+.8*day);
        col=mix(col,earth,1.0-smoothstep(1.0-aa,1.0+aa,r2));
    }
    return col;
}

float3 shade(float2 p,float time,float2 pixel) {
    float t=fmod(max(time,0.0),600.0);
    float3 ro=float3(3.1,1.75,5.5), target=float3(-.04,.65,0);
    float3 fw=normalize(target-ro),rt=normalize(cross(fw,float3(0,1,0))),up=cross(rt,fw);
    float3 rd=normalize(fw*1.55+rt*p.x+up*p.y);
    float3 col=mmSky(p,pixel,t);
    float groundT=1e20;
    // Resolve grazing contacts to a fraction of a pixel instead of demanding
    // sub-millimetre convergence at the distant silhouette.
    float rayFootprint=max(length(dfdx(rd)),length(dfdy(rd)));
    // Bound the entire displaced sphere, then march its radial relief field.
    // Missed rays remain space: there is no planar horizon or detail cutoff.
    float3 moonOC=ro-mmMoonCenter;
    float terrainB=dot(moonOC,rd);
    float bound=mmMoonRadius+.20;
    float terrainDisc=terrainB*terrainB-dot(moonOC,moonOC)+bound*bound;
    if(terrainDisc>0.0) {
        float dist=max(.01,-terrainB-sqrt(terrainDisc));
        float end=-terrainB+sqrt(terrainDisc);
        for(int i=0;i<192;i++) {
            if(dist>end) break;
            float h=mmGround(ro+rd*dist);
            if(h<max(.0008,.25*dist*rayFootprint)) { groundT=dist;break; }
            dist+=max(.0005,h*.68);
        }
        // Exhaustion is not a miss. Search the remaining outer-shell chord
        // for a sign bracket, including rays that never meet the inner globe.
        // The fixed samples are only used by unresolved near-tangent rays.
        if(groundT>1e19 && dist<end) {
            float lo=dist;
            float stepSize=(end-dist)/128.0;
            for(int j=1;j<=128;j++) {
                float hi=dist+stepSize*float(j);
                float h=mmGround(ro+rd*hi);
                if(h<max(.0008,.25*hi*rayFootprint)) {
                    for(int k=0;k<14;k++) {
                        float mid=.5*(lo+hi);
                        float tolerance=max(.0008,.25*mid*rayFootprint);
                        if(mmGround(ro+rd*mid)>tolerance) lo=mid; else hi=mid;
                    }
                    groundT=.5*(lo+hi);break;
                }
                lo=hi;
            }
        }
    }
    float3 center=mmCenter(t)+float3(-.12,.83,0);
    float3 oc=ro-center;float b=dot(oc,rd),disc=b*b-dot(oc,oc)+2.45;
    float hitT=1e20,mat=0;
    // Sky and remote terrain need no animal pose or distance queries.
    bool groundShadow=groundT<1e19 && length(ro+rd*groundT-center)<3.8;
    MMPose pose;
    if(disc>0.0 || groundShadow) pose=mmPreparePose(t);
    if(disc>0.0) {
        float begin=max(.0,-b-sqrt(disc)),end=min(groundT,-b+sqrt(disc));
        float dist=begin;
        for(int i=0;i<100;i++) {
            if(dist>end) break;
            float2 d=mmAnimal(ro+rd*dist,pose);
            if(d.x<.0012) {hitT=dist;mat=d.y;break;}
            dist+=max(d.x*.78,.0006);
        }
    }
    float3 light=normalize(float3(-.65,.9,.55));
    if(groundT<1e19 && groundT<hitT) {
        float3 x=ro+rd*groundT;
        float eps=max(.003,groundT*.0007);
        float3 n=mmGroundNormal(x,eps);
        float2 surface=(x-mmMoonCenter).xz*(mmMoonRadius/length(x-mmMoonCenter));
        float grain=noise2(surface*170.0),patch=fbm(surface*2.8);
        n=normalize(n+float3(noise2(surface*55.0)-.5,0,noise2(surface.yx*55.0+18.0)-.5)*.19/(1.0+groundT*.15));
        float3 base=mix(float3(.22,.225,.23),float3(.43,.415,.385),patch)*(.84+.28*grain);
        base=mix(base,float3(.31,.31,.30),smoothstep(12.0,60.0,groundT));
        float shadow=1.0;
        if(groundShadow) shadow=mmShadow(x+n*.012,light,pose);
        float diffuse=max(dot(n,light),0.0);
        float relief=clamp(.72+3.0*mmGround(x+light*.18),.22,1.0);
        float contact=1.0-.50*exp(-dot((x.xz-mmCenter(t).xz)/float2(.70,.43),(x.xz-mmCenter(t).xz)/float2(.70,.43)));
        col=base*(float3(.016,.024,.040)*contact+float3(1.65,1.54,1.35)*diffuse*shadow*relief);
    } else if(hitT<1e19) {
        float3 x=ro+rd*hitT;float e=.0018;
        float3 n=normalize(float3(mmAnimal(x+float3(e,0,0),pose).x-mmAnimal(x-float3(e,0,0),pose).x,
            mmAnimal(x+float3(0,e,0),pose).x-mmAnimal(x-float3(0,e,0),pose).x,
            mmAnimal(x+float3(0,0,e),pose).x-mmAnimal(x-float3(0,0,e),pose).x));
        float3 q=mmLocal(x,pose);
        float3 base=float3(.69,.73,.72);float rough=.30,metallic=.2;
        if(mat>1.5&&mat<2.5) {base=float3(.019,.027,.034);rough=.43;metallic=.4;}
        if(mat>2.5&&mat<3.5) {base=float3(.28,.34,.39);rough=.23;metallic=.85;}
        if(mat>4.5) {base=float3(.63,.36,.10);rough=.27;metallic=.78;}
        // Smooth pearl skin lets the changing blob silhouette carry the motion.
        if(mat<1.5) {rough=.38;metallic=.08;}
        base*=.96+.07*noise2(float2(q.x+q.z,q.y)*180.0);
        float ndl=max(dot(n,light),0.0),ndv=max(dot(n,-rd),.001);
        float3 halfway=normalize(light-rd);
        float ndh=max(dot(n,halfway),0.0),vdh=max(dot(-rd,halfway),0.0);
        float a2=pow(rough,4.0),den=ndh*ndh*(a2-1.0)+1.0;
        float distribution=a2/(3.14159*den*den);
        float k=(rough+1.0)*(rough+1.0)/8.0;
        float geom=ndl/(ndl*(1.0-k)+k)*ndv/(ndv*(1.0-k)+k);
        float3 f0=mix(float3(.04),base,metallic),f=f0+(1.0-f0)*pow(1.0-vdh,5.0);
        float shadow=mmShadow(x+n*.008,light,pose);
        float ao=clamp(mmAnimal(x+n*.08,pose).x/.08,.25,1.0);
        col=(base*(1.0-metallic)*ndl*.8+f*distribution*geom/max(4.0*ndv,.01))*float3(2.8,2.6,2.3)*shadow;
        col+=base*float3(.036,.062,.09)*ao+f0*.10*pow(1.0-ndv,3.0);
        col+=float3(.12,.22,.30)*pow(max(dot(reflect(rd,n),normalize(float3(-.5,.6,1))),0.0),35.0)*metallic;
        if(mat>3.5&&mat<4.5) col=float3(.025,.65,.92)*(.65+.35*ndv)+float3(.6)*pow(ndh,100.0);
    }
    // Filmic highlight roll-off, with subtle sensor dither. Linear sRGB output.
    col=max(col,0.0);col=col/(.72+col);
    col+=(hash21(pixel)-.5)/1400.0;
    return max(col,0.0);
}
