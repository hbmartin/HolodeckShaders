// Moonbound Mischief — original Holodeck scene, geometry and animation.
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
// Prepare time-only trigonometry once for all march, normal, AO and shadow
// queries at this pixel. Retain the original phases and rotation arithmetic.
struct MMPose {
    float3 center;
    float2 yaw, roll, head;
    float2 ear[2];
    float4 swing, lift, tailRise;
    float tailWag;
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
    pose.head=mmRotation(-.08*sin(mmTau*t/6.0));
    for(int i=0;i<2;i++) {
        float side=i==0?-1.0:1.0;
        pose.ear[i]=mmRotation(-.20+side*.12*sin(mmTau*t/4.0));
    }
    for(int i=0;i<4;i++) {
        float front=i<2?1.0:-1.0,side=(i%2)==0?1.0:-1.0;
        float phase=mmTau*t/3.0+front*1.2+side*.8;
        pose.swing[i]=sin(phase);
        pose.lift[i]=.045+.065*(.5+.5*cos(phase));
        float f=float(i+1)/4.0;
        pose.tailRise[i]=.68+.33*f+.09*sin(f*4.0+mmTau*t/3.0);
    }
    pose.tailWag=sin(mmTau*t/2.0);
    return pose;
}
float3 mmLocal(float3 p,thread const MMPose &pose) {
    p-=pose.center;
    p.xz=mmRotatePrepared(p.xz,pose.yaw);
    p.xy=mmRotatePrepared(p.xy,pose.roll);
    return p;
}
// IDs: 1 ceramic, 2 graphite joints, 3 titanium, 4 cyan optics, 5 gold.
float2 mmAnimal(float3 p,thread const MMPose &pose) {
    float3 q=mmLocal(p,pose);
    float2 d=float2(mmEll(q-float3(-.12,.66,0),float3(.53,.35,.30)),1);
    // Dark neck gasket, overlaid by the pearl shell of the big curious head.
    d=mmNear(d,mmEll(q-float3(.32,.89,.04),float3(.24,.25,.24)),2);
    float3 h=q-float3(.37,1.08,.08);
    h.xy=mmRotatePrepared(h.xy,pose.head);
    float skull=mmEll(h,float3(.33,.29,.29));
    float snout=mmEll(h-float3(.23,-.075,.10),float3(.24,.14,.22));
    d=mmNear(d,mmUnion(skull,snout,.08),1);
    // Long tapered sensor ears, capped in warm metal.
    for(int i=0;i<2;i++) {
        float side=i==0?-1.0:1.0;
        float3 e=h-float3(-.035,.23,side*.18);
        e.xy=mmRotatePrepared(e.xy,pose.ear[i]);
        d=mmNear(d,mmEll(e-float3(0,.17,0),float3(.105,.255,.075)),1);
        d=mmNear(d,mmEll(e-float3(.024,.19,.042),float3(.062,.173,.042)),3);
        d=mmNear(d,length(e-float3(.0,.402,0))-.047,5);
    }
    // Two recessed optical lenses. Forward is +X, nearer lens is +Z.
    for(int i=0;i<2;i++) {
        float side=i==0?-1.0:1.0;
        float3 e=h-float3(.175,.047,side*.235);
        e.xz=mmRotate(e.xz,side*.40);
        d=mmNear(d,mmEll(e,float3(.126,.116,.058)),3);
        d=mmNear(d,mmEll(e-float3(.0,0,side*.036),float3(.090,.080,.034)),2);
        d=mmNear(d,mmEll(e-float3(.018,.005,side*.060),float3(.047,.051,.015)),4);
    }
    d=mmNear(d,mmEll(h-float3(.441,-.055,.113),float3(.067,.054,.094)),2);
    // Four exposed articulated legs; outstretched paws paddle during each hop.
    for(int i=0;i<4;i++) {
        float front=i<2?1.0:-1.0,side=(i%2)==0?1.0:-1.0;
        float swing=pose.swing[i],lift=pose.lift[i];
        float3 hip=float3(front*.32-.09,.60,side*.23);
        float3 knee=hip+float3(-front*.10+.09*swing,-.24,side*.045);
        float3 foot=float3(hip.x+.17*swing,lift,side*.29);
        d=mmNear(d,length(q-hip)-.125,3);
        d=mmNear(d,mmCapsule(q,hip,knee,.083),1);
        d=mmNear(d,length(q-knee)-.084,2);
        d=mmNear(d,mmCapsule(q,knee,foot+float3(0,.045,0),.055),3);
        d=mmNear(d,mmEll(q-foot,float3(.15,.078,.105)),1);
        d=mmNear(d,mmEll(q-foot+float3(0,.047,0),float3(.13,.034,.095)),2);
    }
    // Segmented, wagging fox tail with a ceramic tip.
    float3 a=float3(-.52,.68,-.02);
    for(int i=0;i<4;i++) {
        float f=float(i+1)/4.0;
        float3 b=float3(-.52-.55*f,pose.tailRise[i],-.02+.19*f*pose.tailWag);
        d=mmNear(d,mmCapsule(q,a,b,.10-.052*f),i==3?1:3);
        d=mmNear(d,length(q-b)-(.094-.046*f),i==3?4:2);a=b;
    }
    // Small gilded energy pack on the back.
    d=mmNear(d,mmEll(q-float3(-.20,.982,-.025),float3(.24,.068,.19)),3);
    d=mmNear(d,mmEll(q-float3(-.20,1.025,.0),float3(.15,.03,.095)),5);
    return d;
}

// Isolated impact bowls have zero displacement outside their own cell.
float mmCrater(float2 p,float scale,float seed) {
    float2 cell=floor(p/scale),f=fract(p/scale)-.5;
    // These factors have exact zero support; avoid all bowl/rim work there.
    float edge=1.0-smoothstep(.34,.48,max(abs(f.x),abs(f.y)));
    if(edge==0.0) return 0.0;
    float h=hash21(cell+seed);
    float occupancy=smoothstep(.18,.35,h);
    if(occupancy==0.0) return 0.0;
    float2 offset=.16*float2(sin(h*39.0),cos(h*71.0));
    float r=length(f-offset)/(.20+.12*h);
    float bowl=-.085*(1.0-smoothstep(.0,1.0,r));
    // Broad, eroded rims; compact support keeps adjacent cells continuous.
    float rim=.014*exp(-18.0*(r-1.0)*(r-1.0));
    return scale*(bowl+rim)*edge*occupancy;
}
float mmGround(float2 p) {
    if(dot(p,p)>=784.0) return -.10;
    float relief=.035*noise2(p*2.3)+.065*noise2(p*.30)
        +mmCrater(p,3.8,19.0)+mmCrater(p+9.3,1.15,41.0)
        +.24*smoothstep(8.0,18.0,length(p))*noise2(p*.16);
    // Finite detail joins an exact distant plane, with no marching cutoff edge.
    return -.10+relief*(1.0-smoothstep(18.0,28.0,length(p)));
}
float3 mmGroundNormal(float2 p,float eps) {
    float a=mmGround(p-float2(eps,0)),b=mmGround(p+float2(eps,0));
    float c=mmGround(p-float2(0,eps)),d=mmGround(p+float2(0,eps));
    return normalize(float3(a-b,2.0*eps,c-d));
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
    float3 ro=float3(3.1,1.75,5.5), target=float3(-.04,.95,0);
    float3 fw=normalize(target-ro),rt=normalize(cross(fw,float3(0,1,0))),up=cross(rt,fw);
    float3 rd=normalize(fw*1.55+rt*p.x+up*p.y);
    float3 col=mmSky(p,pixel,t);
    float groundT=1e20;
    // An exact far plane guarantees continuous ground up to the horizon.
    // Ray marching only refines the finite relief region, never sky coverage.
    if(rd.y<0.0) groundT=(-.10-ro.y)/rd.y;
    float terrainB=dot(ro,rd);
    float terrainDisc=terrainB*terrainB-dot(ro,ro)+28.1*28.1;
    if(terrainDisc>0.0 && rd.y<0.0) {
        float dist=max(.1,-terrainB-sqrt(terrainDisc));
        // All relief is below y=.4; skip empty space above that slab.
        dist=max(dist,(.4-ro.y)/rd.y);
        float end=min(-terrainB+sqrt(terrainDisc),(-.55-ro.y)/rd.y);
        float previous=dist;
        for(int i=0;i<128;i++) {
            if(dist>end) break;
            float3 x=ro+rd*dist;float h=x.y-mmGround(x.xz);
            if(h<max(.001,.00012*dist)) {
                float lo=previous,hi=dist;
                // Refine crossed relief instead of shading an overshot sample.
                for(int j=0;j<7;j++) {
                    float mid=.5*(lo+hi);float3 v=ro+rd*mid;
                    if(v.y>mmGround(v.xz)) lo=mid; else hi=mid;
                }
                groundT=.5*(lo+hi);break;
            }
            previous=dist;
            dist+=max(.012,h*.85);
        }
        // A shallow ray may use its iteration allowance before convergence.
        // Bracket the remaining continuous heightfield against its lower slab.
        if(dist<=end && groundT>dist) {
            float3 v=ro+rd*end;
            if(v.y<=mmGround(v.xz)) {
                float lo=previous,hi=end;
                for(int j=0;j<16;j++) {
                    float mid=.5*(lo+hi);float3 w=ro+rd*mid;
                    if(w.y>mmGround(w.xz)) lo=mid; else hi=mid;
                }
                groundT=.5*(lo+hi);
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
        float3 n=mmGroundNormal(x.xz,eps);
        float grain=noise2(x.xz*170.0),patch=fbm(x.xz*2.8);
        n=normalize(n+float3(noise2(x.xz*55.0)-.5,0,noise2(x.zx*55.0+18.0)-.5)*.19/(1.0+groundT*.15));
        float3 base=mix(float3(.22,.225,.23),float3(.43,.415,.385),patch)*(.84+.28*grain);
        base=mix(base,float3(.31,.31,.30),smoothstep(12.0,60.0,groundT));
        float shadow=1.0;
        if(groundShadow) shadow=mmShadow(x+n*.012,light,pose);
        float diffuse=max(dot(n,light),0.0);
        float relief=clamp(.65+3.0*(x.y-mmGround(x.xz+light.xz*.18)),.16,1.0);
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
        float seam=pow(.5+.5*cos(q.x*52.0+q.y*7.0),24.0)*smoothstep(.85,.96,q.y);
        if(mat<1.5) base*=1.0-.21*seam;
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
