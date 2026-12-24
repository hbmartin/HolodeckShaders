// A Word Takes Shape — original Holodeck artwork and animation.
// Original hand-drawn bitmap alphabet, analytic curves and time-only choreography.
// A simplified visual metaphor for next-word generation, not a model inference.
// Word-sized blocks stand in for tokens (real token boundaries may split words).
// No textures, external fonts, audio, previous frames or additional passes.

// Seven rows per letter, drawn expressly for this scene. Top row first.
constant ushort awAlphabet[182] = {
 14,17,17,31,17,17,17, 30,17,17,30,17,17,30,
 14,17,16,16,16,17,14, 30,17,17,17,17,17,30,
 31,16,16,30,16,16,31, 31,16,16,30,16,16,16,
 14,17,16,23,17,17,15, 17,17,17,31,17,17,17,
 14,4,4,4,4,4,14, 7,2,2,2,18,18,12,
 17,18,20,24,20,18,17, 16,16,16,16,16,16,31,
 17,27,21,21,17,17,17, 17,25,25,21,19,19,17,
 14,17,17,17,17,17,14, 30,17,17,30,16,16,16,
 14,17,17,17,21,18,13, 30,17,17,30,20,18,17,
 15,16,16,14,1,1,30, 31,4,4,4,4,4,4,
 17,17,17,17,17,17,14, 17,17,17,17,17,10,4,
 17,17,17,21,21,21,10, 17,17,10,4,10,17,17,
 17,17,10,4,4,4,4, 31,1,2,4,8,16,31
};
constant char awTitle[] = "A WORD TAKES SHAPE";
constant char awPrompt[] = "THE CAT SAT ON THE";
constant char awWords[] = "THECATSATON THE"; // five fixed three-character slots
constant char awChoices[] = "MATRUGBED";
constant char awCaption0[] = "WORDS BECOME PIECES";
constant char awCaption1[] = "PIECES CONNECT";
constant char awCaption2[] = "PATTERNS SHAPE A CHOICE";
constant char awCaption3[] = "ONE WORD JOINS THE SENTENCE";

float awText(float2 p, float2 center, constant char *s, int count, float scale, float aa) {
    float2 q = (p-center)/scale + float2((float(count)*6.0-1.0)*0.5,3.5);
    q.y = 7.0-q.y;
    if (q.x<0.0 || q.x>=float(count)*6.0 || q.y<0.0 || q.y>=7.0) return 0.0;
    int ix=int(floor(q.x)), row=int(floor(q.y));
    int letter=int(s[ix/6])-65;
    if(letter<0 || letter>25 || ix%6>4) return 0.0;
    uint bits=uint(awAlphabet[letter*7+row]);
    if(((bits>>uint(4-ix%6))&1u)==0u) return 0.0;
    float2 cell=abs(fract(q)-0.5)-0.47;
    return 1.0-smoothstep(-aa/scale,aa/scale,max(cell.x,cell.y));
}
float awBox(float2 p,float2 halfSize,float radius) {
    float2 q=abs(p)-halfSize+radius;
    return length(max(q,0.0))+min(max(q.x,q.y),0.0)-radius;
}
float awInk(float d,float aa) { return 1.0-smoothstep(-aa,aa,d); }
float awGlow(float d,float aa) {
    return 0.65*awInk(abs(d)-0.0008,aa)+0.18*exp(-abs(d)*180.0);
}
float awWindow(float t,float a,float b,float c,float d) {
    return smoothstep(a,b,t)*(1.0-smoothstep(c,d,t));
}
float2 awNode(int layer,int row) {
    return float2(-0.23+float(layer)*0.18,0.20-float(row)*(0.40/3.0));
}
// Smooth horizontal thread; returns approximate perpendicular distance.
float awThread(float2 p,float2 a,float2 b) {
    float u=clamp((p.x-a.x)/(b.x-a.x),0.0,1.0);
    float h=u*u*(3.0-2.0*u);
    float y=mix(a.y,b.y,h);
    float slope=(b.y-a.y)*6.0*u*(1.0-u)/(b.x-a.x);
    return length(float2(max(max(a.x-p.x,p.x-b.x),0.0),(p.y-y)/sqrt(1.0+slope*slope)));
}
float2 awOnThread(float2 a,float2 b,float u) {
    u=saturate(u);return float2(mix(a.x,b.x,u),mix(a.y,b.y,u*u*(3.0-2.0*u)));
}
int awRoute(int layer) { return (layer&1)==0 ? 2:1; }

float3 shade(float2 p,float time,float2 pixel) {
    float aa=max(fwidth(p.y),0.0002);
    // Fit the whole diagram on narrower displays while preserving its proportions.
    float halfWidth=max(pixel.x*aa-p.x,0.1);
    float fit=min(1.0,halfWidth/0.87);
    p/=fit; aa/=fit;
    float t=fmod(max(time,0.0),32.0);
    float breath=0.5+0.5*cos(6.2831853*t/32.0);
    float3 teal=float3(0.36,0.78,0.78), gold=float3(0.98,0.76,0.45);
    float3 pearl=float3(0.78,0.86,0.84);
    float3 col=float3(0.009,0.018,0.027);
    col+=float3(0.009,0.027,0.030)*exp(-dot(p*float2(0.9,1.8),p*float2(0.9,1.8))*3.0)*(0.85+0.15*breath);
    col+=pearl*0.40*awText(p,float2(0.0,0.365),awTitle,18,0.0038,aa);

    float split=smoothstep(3.0,6.0,t)*(1.0-smoothstep(29.0,32.0,t));
    float relation=awWindow(t,6.0,8.0,26.0,29.0);
    float process=awWindow(t,10.0,12.0,25.0,29.0);
    float choose=smoothstep(20.0,23.0,t)*(1.0-smoothstep(28.0,31.0,t));
    float result=awWindow(t,23.0,25.0,28.0,31.0);

    // The phrase begins on one line. Words drift apart into five glass pieces.
    for(int i=0;i<5;++i) {
        float2 start=float2(-0.79+float(i)*0.106,0.0);
        float2 end=float2(-0.65,0.20-float(i)*0.10);
        float2 c=mix(start,end,split);
        float d=awBox(p-c,float2(0.046,0.029),0.011);
        float3 tint=mix(teal,pearl,0.10*float(i));
        col+=tint*split*(0.024*awInk(d,aa)+0.42*awGlow(d,aa));
        col+=pearl*0.80*awText(p,c,awWords+i*3,3,0.0043,aa);
        // Dim threads carry the separate pieces toward the first layer.
        float2 target=awNode(0,i%4);
        float path=awThread(p,c+float2(0.05,0.0),target);
        col+=teal*split*0.055*awGlow(path,aa);
        float flight=saturate((t-10.0-float(i)*0.27)/2.1);
        float2 spark=awOnThread(c+float2(0.05,0.0),target,flight);
        float active=awWindow(t,10.0+float(i)*0.27,10.4+float(i)*0.27,12.0+float(i)*0.27,12.5+float(i)*0.27);
        col+=teal*active*0.6*exp(-dot(p-spark,p-spark)/0.00008);
    }
    // Two delicate relationship arcs: CAT / SAT, and SAT / ON.
    for(int k=0;k<2;++k) {
        float cy=0.05-float(k)*0.10;
        float2 q=p-float2(-0.65,cy);
        float angle=atan2(q.y,q.x);
        float2 e=q/float2(0.13+float(k)*0.028,0.05);
        float d=abs(length(e)-1.0)*0.05;
        float mask=smoothstep(-0.015,0.01,q.x);
        float pulse=0.4+0.6*exp(-pow((angle-1.4*sin(6.2831853*(t-7.0)/6.0))*2.0,2.0));
        col+=teal*relation*mask*pulse*0.48*awGlow(d,aa);
    }

    // Four sparse layers. Only two connections leave each node, and a single
    // selected route carries the bright pulse; the network never lights wholesale.
    for(int l=0;l<3;++l) {
        for(int r=0;r<4;++r) {
            for(int branch=0;branch<2;++branch) {
                int next=branch==0?r:3-r;
                float2 a=awNode(l,r), b=awNode(l+1,next);
                float d=awThread(p,a,b);
                bool selected=r==awRoute(l)&&next==awRoute(l+1);
                col+=teal*(0.040+0.08*process*float(selected))*awGlow(d,aa);
                if(selected) {
                    float u=(t-13.0-float(l)*1.65)/1.65;
                    float gate=awWindow(u,-0.2,0.0,1.0,1.2);
                    float2 pt=awOnThread(a,b,u);
                    col+=mix(teal,gold,float(l)/3.0)*gate*0.85*exp(-dot(p-pt,p-pt)/0.00007);
                }
            }
        }
    }
    for(int l=0;l<4;++l) for(int r=0;r<4;++r) {
        float2 c=awNode(l,r);
        float age=t-(13.0+float(l)*1.65);
        float activity=float(r==awRoute(l))*awWindow(age,-0.6,0.0,0.6,1.6);
        float d=length(p-c)-0.011;
        col=mix(col,float3(0.012,0.029,0.039),awInk(d,aa));
        col+=mix(teal,gold,float(l)/4.0)*((0.22+0.68*activity)*awGlow(d,aa)+0.34*activity*awInk(d,aa));
    }

    // Possible next words have different visual weight; no numbers or jargon.
    for(int j=0;j<3;++j) {
        float2 c=float2(0.64,0.14-float(j)*0.14);
        float2 a=awNode(3,awRoute(3)),b=c-float2(0.07,0.0);
        float weight=j==0?1.0:(j==1?0.48:0.25);
        float visible=process*(1.0-choose*(j==0?0.0:0.80));
        col+=mix(teal,gold,choose)*visible*weight*0.28*awGlow(awThread(p,a,b),aa);
        float u=(t-18.0)/2.0;
        float2 spark=awOnThread(a,b,u);
        col+=gold*weight*awWindow(u,-0.1,0.0,1.0,1.2)*0.70*exp(-dot(p-spark,p-spark)/0.00009);
        float d=awBox(p-c,float2(0.060,0.033),0.012);
        float3 tint=mix(teal,gold,choose*float(j==0));
        col+=tint*visible*weight*((0.30+0.48*choose*float(j==0))*awGlow(d,aa)+0.045*awInk(d,aa));
        col+=mix(pearl,gold,choose*float(j==0))*visible*(0.38+0.45*weight)*awText(p,c,awChoices+3*j,3,0.0053,aa);
    }
    // A word leaves the possibilities and becomes the sentence's new ending.
    float travel=smoothstep(23.0,25.0,t);
    float2 mat=mix(float2(0.64,0.14),float2(0.228,-0.295),travel);
    float moving=awWindow(t,22.7,23.1,24.7,25.1);
    col+=gold*moving*awText(p,mat,awChoices,3,0.0053,aa);
    col+=pearl*result*0.78*awText(p,float2(-0.048,-0.295),awPrompt,18,0.004,aa);
    col+=gold*result*0.95*awText(p,float2(0.228,-0.295),awChoices,3,0.004,aa);

    // Plain-language captions describe the metaphor without technical notation.
    col+=pearl*0.42*awWindow(t,0.0,1.0,5.5,7.0)*awText(p,float2(0,-0.395),awCaption0,19,0.0029,aa);
    col+=pearl*0.42*awWindow(t,6.5,8.0,10.5,12.0)*awText(p,float2(0,-0.395),awCaption1,14,0.0029,aa);
    col+=pearl*0.42*awWindow(t,11.5,13.0,20.0,21.5)*awText(p,float2(0,-0.395),awCaption2,23,0.0029,aa);
    col+=pearl*0.42*awWindow(t,21.0,22.5,28.0,30.0)*awText(p,float2(0,-0.395),awCaption3,27,0.0029,aa);
    col*=1.0-0.22*smoothstep(0.40,1.05,length(p*float2(0.8,1.0)));
    return clamp(col,0.0,1.0);
}
