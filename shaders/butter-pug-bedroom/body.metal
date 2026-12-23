// Butter Believe It — original Holodeck vector illustration and animation.
// Orthographic isometric cutaway, authored analytic shapes; no external assets.
// Melting and cartoon gas are looping single-pass illustrations, not fluid physics.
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
    // Pug beside the bay. Screen-space rounded forms retain a readable tiny face.
    float2 dog=bpProject(float3(.28,-.22,.04));
    float breathe=.002*sin(t*2.4);
    float3 fur=float3(.78,.58,.36),dark=float3(.21,.16,.13);
    bpOval(col,q,dog+float2(.012,-.003),float2(.105,.024),float3(.24,.26,.20),aa,.35);
    // Repeating puffs originate at the rump and drift towards the open side.
    for(int i=3;i>=0;i--) {
        float phase=fract(t*.25+float(i)*.25);
        float2 c=dog+float2(.075+.20*phase,.055+.16*phase+.008*sin(t*2.0+float(i)));
        float r=.017+.032*phase;
        float opacity=.70*(1.0-smoothstep(.68,1.0,phase))*smoothstep(0.0,.08,phase);
        for(int k=0;k<3;k++) {
            float a=float(k)*2.094;
            bpOval(col,q,c+r*.58*float2(cos(a),sin(a)),float2(r,r*.78),float3(.66,.80,.37),aa,opacity);
        }
        bpOval(col,q,c+float2(-r*.3,r*.25),float2(r*.45,r*.24),float3(.85,.91,.58),aa,opacity*.45);
    }
    bpOval(col,q,dog+float2(.012,.048+breathe),float2(.081,.049),fur,aa);
    // Curled cinnamon-roll tail at the puff source.
    float2 tail=dog+float2(.077,.079);
    bpOval(col,q,tail,float2(.024,.025),fur,aa);
    bpOval(col,q,tail+float2(-.002,.001),float2(.014,.015),dark,aa);
    bpOval(col,q,tail+float2(-.005,.002),float2(.009,.010),fur,aa);
    for(int i=0;i<3;i++) {
        bpOval(col,q,dog+float2(-.040+float(i)*.044,.014),float2(.014,.029),fur*.9,aa);
        bpOval(col,q,dog+float2(-.044+float(i)*.044,-.005),float2(.018,.010),fur,aa);
    }
    float2 head=dog+float2(-.052,.087+breathe);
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
    return col;
}
