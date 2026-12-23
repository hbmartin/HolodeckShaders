// Butter Believe It — original Holodeck vector illustration and animation.
// Orthographic isometric cutaway, authored analytic shapes; no external assets.
// Melting and cartoon pooping are looping single-pass illustrations, not physics.
float2 bpProject(float3 v) { return float2(.8660254*(v.x-v.y), .5*(v.x+v.y)+v.z-.20); }
float bpCross(float2 a,float2 b) { return a.x*b.y-a.y*b.x; }
float bpEdge(float2 p,float2 a,float2 b) { return bpCross(b-a,p-a)/max(length(b-a),1e-5); }
float bpQuad(float2 p,float2 a,float2 b,float2 c,float2 d,float aa) {
    float s=bpCross(b-a,c-b)>0.0?1.0:-1.0;
    float dist=min(min(s*bpEdge(p,a,b),s*bpEdge(p,b,c)),min(s*bpEdge(p,c,d),s*bpEdge(p,d,a)));
    return smoothstep(-aa,aa,dist);
}
void bpFace(thread float3 &col,float2 p,float3 a,float3 b,float3 c,float3 d,float3 ink,float aa) {
    col=mix(col,ink,bpQuad(p,bpProject(a),bpProject(b),bpProject(c),bpProject(d),aa));
}
void bpBox(thread float3 &col,float2 p,float3 lo,float3 hi,float3 ink,float aa) {
    bpFace(col,p,float3(lo.x,lo.y,lo.z),float3(hi.x,lo.y,lo.z),float3(hi.x,lo.y,hi.z),float3(lo.x,lo.y,hi.z),ink*.70,aa);
    bpFace(col,p,float3(lo.x,lo.y,lo.z),float3(lo.x,hi.y,lo.z),float3(lo.x,hi.y,hi.z),float3(lo.x,lo.y,hi.z),ink*.84,aa);
    bpFace(col,p,float3(lo.x,lo.y,hi.z),float3(hi.x,lo.y,hi.z),float3(hi.x,hi.y,hi.z),float3(lo.x,hi.y,hi.z),ink,aa);
}
void bpOval(thread float3 &col,float2 p,float2 center,float2 radii,float3 ink,float aa,float opacity=1.0) {
    float d=(length((p-center)/radii)-1.0)*min(radii.x,radii.y);
    col=mix(col,ink,(1.0-smoothstep(-aa,aa,d))*opacity);
}
void bpStroke(thread float3 &col,float2 p,float2 a,float2 b,float width,float3 ink,float aa) {
    float2 v=b-a;
    float d=length(p-a-v*clamp(dot(p-a,v)/max(dot(v,v),1e-7),0.0,1.0));
    col=mix(col,ink,1.0-smoothstep(width-aa,width+aa,d));
}
float3 shade(float2 p,float time,float2 pixel) {
    float aa=max(fwidth(p.y),.0001)*1.50;
    float aspect=max(2.0*(pixel.x*fwidth(p.y)-p.x),.1);
    float fit=min(1.0,aspect/1.35);
    float2 q=p*1.50/fit+float2(0,.035); aa/=fit;
    float t=fmod(max(time,0.0),240.0);
    float3 col=mix(float3(.12,.24,.29),float3(.27,.43,.44),smoothstep(-.7,.7,q.y));
    col+=.025*exp(-dot(q-float2(0,.08),q-float2(0,.08))*3.0);
    float3 cream=float3(.96,.86,.68), teal=float3(.39,.67,.63), wood=float3(.69,.40,.23);
    // Floating diorama plinth and warm plank floor.
    bpOval(col,q,float2(0,-.57),float2(.69,.09),float3(.08,.19,.22),aa,.45);
    bpBox(col,q,float3(-.43,-.43,-.045),float3(.43,.43,0),wood,aa);
    for(int i=0;i<11;i++) {
        float x=-.42+float(i)*.078;
        bpFace(col,q,float3(x,-.42,.001),float3(x+.075,-.42,.001),float3(x+.075,.42,.001),float3(x,.42,.001),mix(float3(.78,.56,.36),float3(.89,.68,.46),.5+.5*sin(float(i)*4.1)),aa);
        for(int j=0;j<3;j++) {
            float y=-.36+float(j)*.29+ .07*sin(float(i)*2.0);
            bpStroke(col,q,bpProject(float3(x,y,.003)),bpProject(float3(x+.072,y,.003)),.0009,wood,aa);
        }
    }
    // Two cutaway walls, cap rails and skirting.
    bpFace(col,q,float3(-.43,.43,0),float3(.43,.43,0),float3(.43,.43,.49),float3(-.43,.43,.49),float3(.68,.81,.72),aa);
    bpFace(col,q,float3(.43,-.43,0),float3(.43,.43,0),float3(.43,.43,.49),float3(.43,-.43,.49),float3(.46,.68,.63),aa);
    for(int i=0;i<14;i++) {
        float x=-.40+float(i)*.06;
        bpStroke(col,q,bpProject(float3(x,.429,.025)),bpProject(float3(x,.429,.48)),.001,float3(.61,.76,.67),aa);
    }
    bpBox(col,q,float3(-.43,.411,0),float3(.43,.43,.027),cream,aa);
    bpBox(col,q,float3(.411,-.43,0),float3(.43,.43,.027),cream,aa);
    bpStroke(col,q,bpProject(float3(-.43,.43,.49)),bpProject(float3(.43,.43,.49)),.006,cream,aa);
    bpStroke(col,q,bpProject(float3(.43,-.43,.49)),bpProject(float3(.43,.43,.49)),.006,cream,aa);
    // Three glazed facets form the projecting bay window on the right wall.
    float3 w[4]={float3(.421,-.32,.19),float3(.48,-.24,.19),float3(.48,.10,.19),float3(.421,.19,.19)};
    for(int i=0;i<3;i++) {
        float3 a=w[i],b=w[i+1],c=b+float3(0,0,.235),d=a+float3(0,0,.235);
        bpFace(col,q,a,b,c,d,float3(.48+.05*float(i),.80,.86),aa);
        // Distant blue hills and a band of pale sky in each pane.
        bpFace(col,q,a,b,b+float3(0,0,.045),a+float3(0,0,.065),float3(.35,.64,.68),aa);
        bpStroke(col,q,bpProject(a),bpProject(d),.0075,cream,aa);
        bpStroke(col,q,bpProject(d),bpProject(c),.0075,cream,aa);
        bpStroke(col,q,bpProject(a+float3(0,0,.11)),bpProject(b+float3(0,0,.11)),.004,cream,aa);
        bpStroke(col,q,bpProject(a+float3(0,0,.18)),bpProject(b+float3(0,0,.205)),.002,float3(.82,.95,.93),aa);
    }
    bpStroke(col,q,bpProject(w[3]),bpProject(w[3]+float3(0,0,.235)),.0075,cream,aa);
    bpBox(col,q,float3(.37,-.34,.173),float3(.49,.20,.19),cream,aa);
    // Coral curtains, gathered away from the bay.
    for(int side=0;side<2;side++) for(int i=0;i<4;i++) {
        float y=(side==0?-.35:.17)+float(i)*.012;
        bpStroke(col,q,bpProject(float3(.406,y,.43)),bpProject(float3(.406,y+.012*sin(t*.8+float(i)),.19)),.009,float3(.83+.025*float(i),.39+.025*float(i),.29),aa);
    }
    // Wall picture: a little fried-egg still life.
    bpBox(col,q,float3(-.31,.408,.24),float3(-.09,.426,.405),wood,aa);
    bpFace(col,q,float3(-.296,.405,.254),float3(-.104,.405,.254),float3(-.104,.405,.391),float3(-.296,.405,.391),cream,aa);
    float2 picture=bpProject(float3(-.20,.402,.322));
    bpOval(col,q,picture,float2(.049,.029),float3(1,.97,.83),aa);
    bpOval(col,q,picture+float2(.004,.004),float2(.017,.018),float3(1,.63,.08),aa);
    // Rug beneath the bed, with a woven border.
    bpFace(col,q,float3(-.35,-.36,.008),float3(.29,-.36,.008),float3(.29,.30,.008),float3(-.35,.30,.008),float3(.86,.57,.43),aa);
    for(int i=0;i<13;i++) {
        float x=-.33+float(i)*.048;
        bpStroke(col,q,bpProject(float3(x,-.39,.009)),bpProject(float3(x,-.35,.009)),.002,cream,aa);
    }
    // Walnut legs, headboard, mattress, coral quilt and two cream pillows.
    for(int i=0;i<2;i++) for(int j=0;j<2;j++) {
        float x=-.28+float(i)*.32,y=-.27+float(j)*.49;
        bpBox(col,q,float3(x,y,.01),float3(x+.035,y+.035,.10),wood*.65,aa);
    }
    bpBox(col,q,float3(-.31,.22,.04),float3(.105,.255,.29),wood,aa);
    bpBox(col,q,float3(-.32,-.31,.07),float3(.12,.24,.115),wood,aa);
    bpBox(col,q,float3(-.315,-.305,.115),float3(.115,.235,.155),cream,aa);
    bpBox(col,q,float3(-.32,-.31,.145),float3(.12,.12,.173),float3(.87,.36,.37),aa);
    for(int i=0;i<7;i++) {
        float y=-.29+float(i)*.063;
        bpStroke(col,q,bpProject(float3(-.317,y,.174)),bpProject(float3(.118,y,.174)),.0014,float3(1,.65,.56),aa);
    }
    for(int i=0;i<5;i++) {
        float x=-.30+float(i)*.10;
        bpStroke(col,q,bpProject(float3(x,-.306,.174)),bpProject(float3(x,.12,.174)),.0012,float3(.98,.56,.50),aa);
    }
    bpBox(col,q,float3(-.29,.13,.155),float3(-.12,.219,.193),float3(1,.94,.78),aa);
    bpBox(col,q,float3(-.09,.13,.155),float3(.08,.219,.193),float3(1,.94,.78),aa);
    // Glossy puddle spreads over the quilt and drips off the near edge.
    float2 melt=bpProject(float3(-.09,-.09,.178));
    for(int i=0;i<9;i++) {
        float a=float(i)*2.39996;
        float2 c=melt+float2(.105*cos(a),.045*sin(a));
        bpOval(col,q,c,float2(.066+.003*sin(t*.7+a),.027),float3(.99,.69,.09),aa);
        bpOval(col,q,c+float2(-.006,.008),float2(.044,.007),float3(1,.85,.26),aa,.7);
    }
    float3 butter=float3(1,.82,.24);
    for(int i=0;i<4;i++) {
        float x=-.25+float(i)*.10;
        float2 a=bpProject(float3(x,-.311,.174));
        float reach=.025+.045*(.5+.5*sin(t*.8+float(i)*1.7));
        bpStroke(col,q,a,a-float2(0,reach),.009,butter,aa);
        bpOval(col,q,a-float2(0,reach),float2(.011,.013),butter,aa);
    }
    // The absurdly large butter stick occupies almost the entire mattress.
    float sag=.006*sin(t*.7);
    bpBox(col,q,float3(-.24,-.19,.188),float3(.025,.085,.31+sag),butter,aa);
    bpStroke(col,q,bpProject(float3(-.225,-.176,.312+sag)),bpProject(float3(.01,-.176,.312+sag)),.003,float3(1,.95,.58),aa);
    for(int i=0;i<3;i++) {
        float y=-.13+float(i)*.072;
        bpStroke(col,q,bpProject(float3(-.238,y,.311+sag)),bpProject(float3(.023,y,.311+sag)),.0018,float3(.91,.66,.13),aa);
    }
    // Butter slowly sliding down the front face.
    for(int i=0;i<3;i++) {
        float2 a=bpProject(float3(-.20+float(i)*.08,-.192,.295+sag));
        bpStroke(col,q,a,a-float2(0,.035+.015*sin(t*.8+float(i))),.006,float3(1,.86,.32),aa);
    }
    // Tiny bedside table and glowing apricot lamp.
    bpBox(col,q,float3(-.405,.20,.015),float3(-.33,.32,.17),wood,aa);
    float2 lamp=bpProject(float3(-.37,.26,.17));
    bpOval(col,q,lamp,float2(.032,.010),cream,aa);
    bpStroke(col,q,lamp,lamp+float2(0,.06),.003,cream,aa);
    col=mix(col,float3(1,.81,.42),bpQuad(q,lamp+float2(-.042,.055),lamp+float2(.042,.055),lamp+float2(.023,.105),lamp+float2(-.023,.105),aa));
    // The pug now squats ON the butter; all contact points ride its melting top.
    float2 dog=bpProject(float3(-.14,.006,.316+sag));
    float effort=.5+.5*sin(t*2.4);
    float breathe=.002*sin(t*2.4);
    float3 fur=float3(.78,.58,.36),dark=float3(.21,.16,.13);
    bpOval(col,q,dog+float2(.006,-.003),float2(.087,.016),float3(.58,.40,.10),aa,.28);
    float2 pile=dog+float2(.125,.002);
    // Small translucent odor wisps rise from the pile, leaving the gag readable.
    for(int i=0;i<3;i++) {
        float phase=fract(t*.20+float(i)/3.0);
        float opacity=.30*sin(phase*3.14159265);
        float2 c=pile+float2(.012+.030*phase+.006*sin(t+float(i)),.057+.095*phase);
        bpOval(col,q,c,float2(.012+.010*phase,.020+.012*phase),float3(.66,.80,.37),aa,opacity);
    }
    // Raised rump and bent hind leg make a squat silhouette instead of a sit.
    bpOval(col,q,dog+float2(.012,.064+breathe),float2(.078,.044),fur,aa);
    float2 tail=dog+float2(.077,.106+breathe);
    bpOval(col,q,tail,float2(.024,.025),fur,aa);
    bpOval(col,q,tail+float2(-.002,.001),float2(.014,.015),dark,aa);
    bpOval(col,q,tail+float2(-.005,.002),float2(.009,.010),fur,aa);
    // Two straight forelegs and a folded rear haunch, with paws on the butter.
    for(int i=0;i<2;i++) {
        float x=-.047+float(i)*.025;
        bpStroke(col,q,dog+float2(x,.055),dog+float2(x-.004,.008),.010,fur*.90,aa);
        bpOval(col,q,dog+float2(x-.009,.001),float2(.017,.009),fur,aa);
    }
    bpOval(col,q,dog+float2(.055,.043+breathe),float2(.026,.030),fur*.88,aa);
    bpStroke(col,q,dog+float2(.062,.033),dog+float2(.037,.012),.011,fur*.9,aa);
    bpOval(col,q,dog+float2(.031,.002),float2(.022,.010),fur,aa);
    float2 head=dog+float2(-.052,.099+breathe);
    bpOval(col,q,head,float2(.047,.052),fur*1.12,aa);
    bpOval(col,q,head+float2(-.039,.022),float2(.018,.030),dark,aa);
    bpOval(col,q,head+float2(.036,.024),float2(.017,.028),dark,aa);
    bpOval(col,q,head+float2(0,-.015),float2(.035,.025),dark,aa);
    for(int i=0;i<2;i++) {
        float x=i==0?-.023:.020;
        bpOval(col,q,head+float2(x,.007),float2(.013,.016),dark,aa);
        bpOval(col,q,head+float2(x,.010),float2(.007,.008),float3(.035,.028,.024),aa);
        bpOval(col,q,head+float2(x-.002,.014),float2(.0028),float3(1,.97,.85),aa);
        bpStroke(col,q,head+float2(x-.007,.031),head+float2(x+.005,.034),.002,fur*.63,aa);
    }
    bpOval(col,q,head+float2(-.002,-.012),float2(.011,.007),float3(.07,.052,.04),aa);
    bpStroke(col,q,head+float2(-.002,-.018),head+float2(-.002,-.026),.0015,float3(.08,.06,.05),aa);
    bpOval(col,q,head+float2(.005,-.030),float2(.006,.010),float3(.94,.43,.43),aa);
    // Teal collar with gold tag.
    bpStroke(col,q,head+float2(-.026,-.043),head+float2(.027,-.038),.005,float3(.12,.51,.50),aa);
    bpOval(col,q,head+float2(.002,-.046),float2(.006,.008),butter,aa);
    // A stylized three-coil brown poop sits visibly on the golden top surface.
    // One little pellet drops from the lifted rump each cycle; no simulation state.
    float drop=fract(t*.32);
    float falling=smoothstep(.05,.14,drop)*(1.0-smoothstep(.76,.91,drop));
    float2 pellet=dog+float2(.092+.030*drop,.068-.037*drop*drop);
    bpOval(col,q,pellet,float2(.008,.010),float3(.32,.15,.065),aa,falling);
    bpOval(col,q,pile+float2(.002,-.006),float2(.036,.010),float3(.55,.35,.09),aa,.35);
    float3 cocoa=float3(.36,.18,.085);
    bpOval(col,q,pile+float2(0,.006),float2(.032,.015),cocoa*.77,aa);
    bpOval(col,q,pile+float2(-.002,.010),float2(.029,.012),cocoa,aa);
    bpOval(col,q,pile+float2(.001,.024),float2(.023,.013),cocoa*.80,aa);
    bpOval(col,q,pile+float2(-.002,.027),float2(.021,.010),cocoa*1.12,aa);
    bpOval(col,q,pile+float2(.002,.039),float2(.014,.011),cocoa*.92,aa);
    bpStroke(col,q,pile+float2(.003,.042),pile+float2(.010,.052+.001*effort),.007,cocoa,aa);
    bpStroke(col,q,pile+float2(-.017,.013),pile+float2(-.006,.016),.0025,float3(.58,.33,.15),aa);
    bpStroke(col,q,pile+float2(-.011,.029),pile+float2(-.004,.032),.002,float3(.58,.33,.15),aa);
    return col;
}
