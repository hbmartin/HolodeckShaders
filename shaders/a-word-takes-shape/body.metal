// A Word Takes Shape — original Holodeck artwork and animation.
// Original hand-drawn bitmap alphabet, analytic curves and time-only choreography.
// A simplified explainer of next-word prediction, not a model inference: the
// percentages are illustrative, the plain-English layer names are a teaching
// device, and word-sized blocks stand in for tokens (real tokens may split words).
// No textures, external fonts, audio, previous frames or additional passes.

// Seven rows per glyph, drawn expressly for this scene. Top row first.
// A–Z, then 0–9, then . & % [ ] ? ( ) - :
constant ushort awAlphabet[322] = {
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
 17,17,10,4,4,4,4, 31,1,2,4,8,16,31,
 14,17,19,21,25,17,14, 4,12,4,4,4,4,14,
 14,17,1,2,4,8,31, 14,17,1,6,1,17,14,
 2,6,10,18,31,2,2, 31,16,30,1,1,17,14,
 6,8,16,30,17,17,14, 31,1,2,4,8,8,8,
 14,17,17,14,17,17,14, 14,17,17,15,1,2,12,
 0,0,0,0,0,12,12, 12,18,20,8,21,18,13,
 24,25,2,4,8,19,3, 14,8,8,8,8,8,14,
 14,2,2,2,2,2,14, 14,17,1,2,4,0,4,
 6,8,8,8,8,8,6, 12,2,2,2,2,2,12,
 0,0,0,14,0,0,0, 0,12,12,0,12,12,0
};
constant char awTitle[] = "HOW GENERATIVE AI PREDICTS THE NEXT WORD";
constant char awSteps[] = "1. INPUT TOKENS2. CONTEXT & ATTENTION3. NEURAL NETWORK4. PROBABILITY PREDICTION";
constant int awStepAt[4] = {0,15,37,54};
constant int awStepLen[4] = {15,22,17,25};
constant float awStepX[4] = {-0.6655,-0.266,0.149,0.5875};
constant float awStepHalf[4] = {0.135,0.1895,0.1505,0.213};
constant char awHeads[] = "INPUT PROMPTNEURAL NETWORK (PATTERN MATCHING)NEXT-WORD PREDICTIONS";
constant char awWords[] = "THECATSATONTHE";
constant int awWordAt[5] = {0,3,6,9,11};
constant int awWordLen[5] = {3,3,3,2,3};
constant char awAsk[] = "[?]";
constant char awNoteA[] = "ATTENTION LINKS";
constant char awNoteB[] = "WORDS & CONTEXT";
constant char awInfoA[] = "INPUT IS SPLIT INTO TOKENS";
constant char awInfoB[] = "AND ANALYZED FOR MEANING";
constant char awLayerA[] = "WORDGRAMMARCONTEXTPATTERNOUTPUT";
constant int awLayerAAt[5] = {0,4,11,18,25};
constant int awLayerALen[5] = {4,7,7,7,6};
constant char awLayerB[] = "MEANINGS& SYNTAXLINKINGSYNTHESISSCORING";
constant int awLayerBAt[5] = {0,8,16,23,32};
constant int awLayerBLen[5] = {8,8,7,9,7};
constant char awChoices[] = "MATRUGBEDFLOOR";
constant int awChoiceAt[4] = {0,3,6,9};
constant int awChoiceLen[4] = {3,3,3,5};
constant float awPercent[4] = {84.0,11.0,4.0,1.0};
constant char awBadge[] = "CHOSEN NEXT WORD";
constant char awLead[] = "THE MODEL PREDICTS THE MOST LIKELY NEXT WORD";
constant char awPrompt[] = "THE CAT SAT ON THE";
constant char awSlotAsk[] = "[ ? ]";
constant char awSlotMat[] = "[ MAT ]";

// Attention arcs above the sentence: source x, target x and height.
constant float awArcA[4] = {-0.725,-0.639,-0.651,-0.741};
constant float awArcB[4] = {-0.663,-0.575,-0.497,-0.481};
constant float awArcH[4] = {0.036,0.036,0.078,0.118};

// The winning route: [?] -> one node in each of five layers -> MAT.
constant int awRoute[5] = {2,2,3,5,2};
constant float2 awWay[7] = {
 float2(-0.360,0.0), float2(-0.250,0.0), float2(-0.125,0.056), float2(0.0,0.0),
 float2(0.125,-0.112), float2(0.250,0.0), float2(0.385,0.135)
};

int awGlyph(int ch) {
    if(ch>=65 && ch<=90) return ch-65;
    if(ch>=48 && ch<=57) return ch-22;
    switch(ch) {
        case 46: return 36; case 38: return 37; case 37: return 38; case 91: return 39;
        case 93: return 40; case 63: return 41; case 40: return 42; case 41: return 43;
        case 45: return 44; case 58: return 45;
    }
    return -1;
}
float awBit(int glyph,int column,int row) {
    if(glyph<0 || column<0 || column>4 || row<0 || row>6) return 0.0;
    return float((uint(awAlphabet[glyph*7+row])>>uint(4-column))&1u);
}
float awCell(constant char *s,int count,int ix,int iy) {
    if(ix<0 || ix>=count*6) return 0.0;
    return awBit(awGlyph(int(s[ix/6])),ix%6,iy);
}
// Bilinear blend of four neighbouring cells, thresholded so strokes join on
// diagonals. A lower weight gives a heavier stroke. Returns a coverage mask.
float awBlend(float a,float b,float c,float d,float2 f,float cellPixels,float weight) {
    float v=mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    float w=min(clamp(0.55*cellPixels,0.03,0.40),weight-0.02);
    return smoothstep(weight-w,weight+w,v);
}
// Centred text mask. scale is the size of one glyph cell in p units.
float awText(float2 p,float2 center,constant char *s,int count,float scale,float aa,float weight) {
    float2 q=(p-center)/scale+float2((float(count)*6.0-1.0)*0.5,3.5);
    q.y=7.0-q.y;
    if(q.x<-0.6 || q.x>float(count)*6.0-0.4 || q.y<-0.6 || q.y>7.6) return 0.0;
    float2 g=q-0.5, f=fract(g);
    int ix=int(floor(g.x)), iy=int(floor(g.y));
    return awBlend(awCell(s,count,ix,iy),awCell(s,count,ix+1,iy),
                   awCell(s,count,ix,iy+1),awCell(s,count,ix+1,iy+1),f,aa/scale,weight);
}
float awTripleCell(int3 glyphs,int ix,int iy) {
    if(ix<0 || ix>17) return 0.0;
    return awBit(glyphs[ix/6],ix%6,iy);
}
// Three left-aligned glyph indices, used for the counting percentages.
float awTriple(float2 p,float2 left,int3 glyphs,float scale,float aa) {
    float2 q=(p-left)/scale+float2(0.0,3.5);
    q.y=7.0-q.y;
    if(q.x<-0.6 || q.x>17.6 || q.y<-0.6 || q.y>7.6) return 0.0;
    float2 g=q-0.5, f=fract(g);
    int ix=int(floor(g.x)), iy=int(floor(g.y));
    return awBlend(awTripleCell(glyphs,ix,iy),awTripleCell(glyphs,ix+1,iy),
                   awTripleCell(glyphs,ix,iy+1),awTripleCell(glyphs,ix+1,iy+1),f,aa/scale,0.42);
}
float awBox(float2 p,float2 halfSize,float radius) {
    float2 q=abs(p)-halfSize+radius;
    return length(max(q,0.0))+min(max(q.x,q.y),0.0)-radius;
}
float awSeg(float2 p,float2 a,float2 b) {
    float2 pa=p-a, ba=b-a;
    return length(pa-ba*saturate(dot(pa,ba)/dot(ba,ba)));
}
// Shaft with an open chevron head at b. Returns a distance.
float awArrow(float2 p,float2 a,float2 b,float head) {
    float2 dir=normalize(b-a), side=float2(-dir.y,dir.x);
    float d=min(awSeg(p,a,b),awSeg(p,b,b-dir*head+side*head*0.6));
    return min(d,awSeg(p,b,b-dir*head-side*head*0.6));
}
float awInk(float d,float aa) { return 1.0-smoothstep(-aa,aa,d); }
float awGlow(float d,float aa) {
    return 0.65*awInk(abs(d)-0.0008,aa)+0.18*exp(-abs(d)*180.0);
}
float awWindow(float t,float a,float b,float c,float d) {
    return smoothstep(a,b,t)*(1.0-smoothstep(c,d,t));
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

float3 shade(float2 p,float time,float2 pixel) {
    float aa=max(fwidth(p.y),0.0002);
    // Fit the whole diagram on narrower displays while preserving its proportions.
    float halfWidth=max(pixel.x*aa-p.x,0.1);
    float fit=min(1.0,halfWidth/0.875);
    p/=fit; aa/=fit;
    float t=fmod(max(time,0.0),32.0);
    float3 teal=float3(0.36,0.80,0.88), gold=float3(1.0,0.78,0.36);
    float3 pearl=float3(0.80,0.89,0.92), slate=float3(0.016,0.034,0.052);
    float3 col=float3(0.008,0.016,0.028);
    col+=float3(0.010,0.026,0.040)*exp(-dot(p*float2(0.8,1.5),p*float2(0.8,1.5))*2.2);

    // One 32-second story. Everything that changes fades before the loop point.
    float live=1.0-smoothstep(29.5,31.5,t);
    float ask=smoothstep(4.6,5.2,t)*live;
    float beat=0.76+0.24*sin(3.14159265*t);
    // Position of the signal along awWay: one unit per hop, pausing at the
    // output layer while the candidates are scored.
    float idx=saturate(t-11.0)+saturate((t-12.0)/1.5)+saturate((t-13.5)/1.5)
             +saturate((t-15.0)/1.5)+saturate((t-16.5)/1.5)+saturate((t-21.5)/1.5);
    float fill=smoothstep(19.2,21.4,t);
    float chosen=smoothstep(22.9,23.6,t)*live;
    float result=smoothstep(23.6,24.4,t)*live;

    // Title and the four-step pipeline; the current step is lit.
    if(p.y>0.30) {
        col+=mix(teal,pearl,0.45)*awText(p,float2(0.0,0.437),awTitle,40,0.0046,aa,0.36);
        for(int k=0;k<4;++k) {
            float2 c=float2(awStepX[k],0.352);
            float on=k==0?awWindow(t,0.5,1.5,5.5,6.5):(k==1?awWindow(t,5.5,6.5,10.0,11.0):
                    (k==2?awWindow(t,10.0,11.0,18.0,19.0):awWindow(t,18.0,19.0,29.0,30.5)));
            float d=awBox(p-c,float2(awStepHalf[k],0.022),0.008);
            col=mix(col,slate,0.75*awInk(d,aa));
            col+=teal*((0.30+0.60*on)*awGlow(d,aa)+0.05*on*awInk(d,aa));
            col+=mix(pearl,float3(1.0),0.3*on)*(0.58+0.42*on)*awText(p,c,awSteps+awStepAt[k],awStepLen[k],0.0026,aa,0.45);
            if(k<3) {
                float2 a=float2(c.x+awStepHalf[k]+0.012,c.y);
                float2 b=float2(awStepX[k+1]-awStepHalf[k+1]-0.012,c.y);
                col+=teal*0.55*awInk(awArrow(p,a,b,0.011)-0.0011,aa);
            }
        }
    }
    if(p.y>0.25 && p.y<0.295) {
        float3 head=mix(teal,pearl,0.55)*0.85;
        col+=head*awText(p,float2(-0.61,0.272),awHeads,12,0.0026,aa,0.42);
        col+=head*awText(p,float2(0.0,0.272),awHeads+12,33,0.0026,aa,0.42);
        col+=head*awText(p,float2(0.6235,0.272),awHeads+45,21,0.0026,aa,0.42);
    }

    if(p.y>-0.25 && p.y<0.26) {
        // Input prompt: one left-to-right sentence that ends in the unknown word.
        if(p.x<-0.34) {
            for(int i=0;i<5;++i) {
                float begin=1.0+0.7*float(i), sweep=10.0+0.2*float(i);
                float show=smoothstep(begin,begin+0.5,t)*live;
                float flash=awWindow(t,begin,begin+0.15,begin+0.4,begin+1.1)
                           +awWindow(t,sweep,sweep+0.15,sweep+0.3,sweep+0.9);
                float2 c=float2(-0.815+0.082*float(i),0.0);
                float d=awBox(p-c,float2(0.035,0.027),0.008);
                col=mix(col,slate,0.8*show*awInk(d,aa));
                col+=teal*show*((0.50+0.50*flash)*awGlow(d,aa)+0.10*flash*awInk(d,aa));
                col+=pearl*show*(0.85+0.15*flash)*awText(p,c,awWords+awWordAt[i],awWordLen[i],0.0034,aa,0.45);
                col+=teal*show*0.35*awInk(awSeg(p,c+float2(0.0375,0.0),c+float2(0.0445,0.0))-0.0008,aa);
            }
            col+=mix(teal,pearl,0.35)*ask*beat*awText(p,float2(-0.405,0.0),awAsk,3,0.0044,aa,0.42);
            // Attention arcs sit above the words; a pulse runs from source to target.
            if(p.y>0.02 && p.y<0.19) for(int k=0;k<4;++k) {
                float begin=6.0+0.7*float(k);
                float grow=smoothstep(begin,begin+1.3,t);
                float2 r=float2(0.5*(awArcB[k]-awArcA[k]),awArcH[k]);
                float2 q=p-float2(0.5*(awArcA[k]+awArcB[k]),0.031);
                float2 e=q/r;
                float f=length(e);
                float d=abs(f-1.0)*f/max(length(e/r),0.0001);
                float along=atan2(max(e.y,0.0),-e.x)/3.14159265;
                float mask=smoothstep(-aa,aa,q.y)*(1.0-smoothstep(grow*1.05-0.03,grow*1.05,along));
                float pulse=exp(-pow((along-fract((t-begin)*0.5))/0.10,2.0))*(0.45+0.55*awWindow(t,6.0,6.5,10.5,11.5));
                col+=teal*live*mask*(0.55+0.85*pulse)*awGlow(d,aa);
                float2 tip=float2(awArcB[k],0.030);
                float headDistance=min(awSeg(p,tip,tip+float2(-0.0055,0.010)),awSeg(p,tip,tip+float2(0.0055,0.010)));
                col+=teal*live*smoothstep(0.85,1.0,grow)*0.75*awInk(headDistance-0.0010,aa);
            }
            float note=smoothstep(8.8,9.8,t)*live;
            col+=pearl*0.75*note*(awText(p,float2(-0.455,0.214),awNoteA,15,0.0021,aa,0.45)
                                 +awText(p,float2(-0.455,0.190),awNoteB,15,0.0021,aa,0.45));
            col+=teal*0.50*note*awInk(awArrow(p,float2(-0.538,0.174),float2(-0.553,0.146),0.009)-0.0008,aa);
            col+=pearl*0.50*(awText(p,float2(-0.61,-0.072),awInfoA,26,0.0021,aa,0.45)
                            +awText(p,float2(-0.61,-0.097),awInfoB,24,0.0021,aa,0.45));
        }

        // Network panel and its dense faint mesh. For each node on the left of
        // a gap only the nearest of its outgoing lines is evaluated.
        if(abs(p.x)<0.33) {
            float d=awBox(p,float2(0.295,0.205),0.012);
            col+=teal*(0.014*awInk(d,aa)+0.22*awGlow(d,aa));
            if(abs(p.x)<0.25 && abs(p.y)<0.18) {
                float gf=clamp((p.x+0.25)/0.125,0.0,3.999);
                int g=int(gf);
                float u=max(gf-float(g),0.002);
                int na=g==0?5:7, nb=g==3?5:7;
                float mesh=0.0;
                for(int a=0;a<na;++a) {
                    float ya=(0.5*float(na-1)-float(a))*0.056;
                    float want=ya+(p.y-ya)/u;
                    float b=clamp(round(0.5*float(nb-1)-want/0.056),0.0,float(nb-1));
                    float yb=(0.5*float(nb-1)-b)*0.056;
                    float line=abs(p.y-mix(ya,yb,u))*0.125/length(float2(0.125,yb-ya));
                    mesh+=awInk(line-0.0005,aa);
                }
                col+=teal*0.12*min(mesh,2.5);
            }
        }

        // One continuous bright pathway from the prompt, through a node in
        // every layer, to the winning word. It stays lit once drawn.
        if(p.x>-0.40 && p.x<0.43 && p.y>-0.17 && p.y<0.20) {
            col+=teal*0.40*ask*awInk(awArrow(p,float2(-0.356,0.0),float2(-0.266,0.0),0.010)-0.0009,aa);
            float d=1.0;
            for(int k=0;k<6;++k) d=min(d,awThread(p,awWay[k],awWay[k+1]));
            int hop=min(int(idx),5);
            float2 head=awOnThread(awWay[hop],awWay[hop+1],idx-float(hop));
            float started=step(0.001,idx)*live;
            float lit=(1.0-smoothstep(head.x-0.006,head.x+0.002,p.x))*started;
            float flow=0.80+0.45*pow(0.5+0.5*sin(60.0*p.x-9.0*t),3.0);
            float3 hue=mix(teal,gold,smoothstep(-0.36,-0.25,p.x));
            col+=hue*lit*flow*(0.95*awInk(d-0.0022,aa)+0.40*exp(-d*85.0));
            col+=float3(1.0,0.95,0.82)*lit*0.30*awInk(d-0.0008,aa);
            float2 hq=p-head;
            float moving=started*(1.0-smoothstep(5.9,6.0,idx));
            col+=mix(teal,gold,smoothstep(-0.36,-0.25,head.x))*moving
                *(1.1*exp(-dot(hq,hq)/0.00010)+0.25*exp(-dot(hq,hq)/0.0009));
            float2 tip=awWay[6];
            float headDistance=min(awSeg(p,tip,tip+float2(-0.013,0.008)),awSeg(p,tip,tip+float2(-0.013,-0.008)));
            col+=gold*smoothstep(5.9,6.0,idx)*live*awInk(headDistance-0.0020,aa);
        }

        // Nodes. Those on the route turn gold as the signal reaches them.
        if(abs(p.x)<0.29 && abs(p.y)<0.20) {
            float lf=clamp(round((p.x+0.25)/0.125),0.0,4.0);
            int l=int(lf);
            float rows=(l==0||l==4)?5.0:7.0;
            float rf=clamp(round(0.5*(rows-1.0)-p.y/0.056),0.0,rows-1.0);
            float2 c=float2(-0.25+lf*0.125,(0.5*(rows-1.0)-rf)*0.056);
            float d=length(p-c)-0.0105;
            col=mix(col,slate,awInk(d,aa));
            col+=teal*0.42*awGlow(d,aa);
            float2 rq=p-float2(c.x,(0.5*(rows-1.0)-float(awRoute[l]))*0.056);
            float rd=length(rq)-0.0105;
            float lit=smoothstep(lf+0.85,lf+1.0,idx)*live;
            col=mix(col,gold*0.55,lit*awInk(rd,aa));
            col+=gold*lit*(0.90*awGlow(rd,aa)+0.30*exp(-max(rd,0.0)*max(rd,0.0)/0.0003));
            col+=float3(1.0,0.96,0.85)*lit*0.55*exp(-dot(rq,rq)/0.00004);
        }

        // Next-word predictions: four candidates, segmented bars and percentages.
        if(p.x>0.24) {
            for(int j=0;j<4;++j) {
                float y=0.135-0.09*float(j);
                float show=smoothstep(18.2+0.25*float(j),18.9+0.25*float(j),t)*live;
                float win=float(j==0)*chosen;
                float keep=j==0?1.0:1.0-0.62*chosen;
                float3 hue=mix(teal,gold,win);
                if(j>0) col+=teal*show*keep*0.30*awGlow(awThread(p,float2(0.262,0.0),float2(0.398,y)),aa);
                float d=awBox(p-float2(0.455,y),float2(0.055,0.027),0.008);
                col=mix(col,slate,0.8*awInk(d,aa));
                col+=hue*keep*((0.20+0.50*show+0.30*win)*awGlow(d,aa)+0.06*win*awInk(d,aa));
                col+=mix(pearl,gold,win)*show*keep*awText(p,float2(0.455,y),awChoices+awChoiceAt[j],awChoiceLen[j],0.0033,aa,0.42);
                float frame=awBox(p-float2(0.64,y),float2(0.115,0.021),0.005);
                col=mix(col,slate,0.8*awInk(frame,aa));
                col+=hue*keep*(0.16+0.22*show)*awGlow(frame,aa);
                float sx=(p.x-0.532)/0.0216;
                float segment=awInk(max(abs(fract(sx)-0.5)*0.0216-0.0088,abs(p.y-y)-0.0135),aa)
                             *step(0.0,sx)*step(sx,10.0);
                // Each segment is a tenth; the last one reached is lit in proportion.
                float filled=saturate(awPercent[j]*0.1*fill-floor(sx));
                col+=segment*keep*(float3(0.045,0.095,0.135)*(0.6+0.4*show)+hue*show*filled*0.95);
                int value=int(floor(awPercent[j]*fill+0.5));
                int3 glyphs=value>9?int3(26+value/10,26+value%10,38):int3(26+value,38,-1);
                col+=mix(pearl,gold,win)*show*keep*awTriple(p,float2(0.775,y),glyphs,0.0038,aa);
            }
            // The winner: warm frame and badge; the runners-up dim above.
            float frame=awBox(p-float2(0.6235,0.135),float2(0.2385,0.043),0.012);
            col+=gold*chosen*(0.95*awGlow(frame,aa)+0.035*awInk(frame,aa)+0.22*exp(-abs(frame)*70.0));
            float badge=awBox(p-float2(0.56,0.178),float2(0.130,0.0145),0.007);
            col=mix(col,float3(0.050,0.040,0.020),chosen*awInk(badge,aa));
            col+=gold*chosen*(0.80*awGlow(badge,aa)+awText(p,float2(0.56,0.178),awBadge,16,0.0024,aa,0.42));
        }
    }

    // Plain-English stage names; each lights while the signal is in its layer.
    if(p.y>-0.275 && p.y<-0.21 && abs(p.x)<0.32) {
        float lf=clamp(round((p.x+0.25)/0.125),0.0,4.0);
        int l=int(lf);
        float on=smoothstep(lf+0.5,lf+1.0,idx)*(1.0-smoothstep(lf+1.5,lf+2.0,idx))*live;
        float x=-0.25+0.125*lf;
        col+=mix(pearl,gold,on)*(0.62+0.38*on)
            *(awText(p,float2(x,-0.2320),awLayerA+awLayerAAt[l],awLayerALen[l],0.0021,aa,0.45)
             +awText(p,float2(x,-0.2555),awLayerB+awLayerBAt[l],awLayerBLen[l],0.0021,aa,0.45));
    }

    // Output bar: the sentence waits on [ ? ], then completes with the chosen word.
    if(p.y<-0.29) {
        float d=awBox(p-float2(0.0,-0.38),float2(0.42,0.052),0.014);
        col=mix(col,float3(0.014,0.034,0.056),0.85*awInk(d,aa));
        col+=mix(teal,gold,0.35*result)*0.50*awGlow(d,aa);
        col+=pearl*0.62*awText(p,float2(0.0,-0.357),awLead,44,0.0025,aa,0.45);
        col+=pearl*(0.62+0.38*result)*awText(p,float2(-0.1008,-0.402),awPrompt,18,0.0042,aa,0.40);
        float2 sq=(p-float2(0.2394,-0.402))*float2(1.0,2.6);
        col+=gold*0.16*awWindow(t,23.6,24.0,24.5,26.0)*exp(-dot(sq,sq)/0.006);
        col+=gold*result*awText(p,float2(0.2394,-0.402),awSlotMat,7,0.0042,aa,0.36);
        col+=teal*(1.0-result)*beat*awText(p,float2(0.2394,-0.402),awSlotAsk,5,0.0042,aa,0.40);
    }
    col*=1.0-0.22*smoothstep(0.45,1.10,length(p*float2(0.8,1.0)));
    return clamp(col,0.0,1.0);
}
