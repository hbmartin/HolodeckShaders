// Bonk Boulevard — original Holodeck scene, character, geometry and animation.
// A shaggy tangerine giant stomps down a toy-town street, punts one car over
// the rooftops, flattens another, bonks his head on a low overpass, laughs it
// off and tiptoes underneath. Original analytic signed-distance artwork; no
// external images, models or character assets.
// Uses canonical common.metal hash21/noise2/fbm; their Hoskins MIT notice
// remains in the assembled source.
// World units are metres, +Y is up, the street runs along +X and the camera
// looks down -Z. Colours are linear light. The story loops every 20 seconds.
constant float bbTau = 6.28318530718;
constant float bbPi = 3.14159265359;
constant float bbLoop = 20.0;
constant float bbFocal = 1.3;
constant float bbStepLen = 1.95;       // metres per stomp
constant float bbStepTime = 0.72;      // seconds per stomp
constant float bbBonkTime = 7.2;       // the tenth footfall
constant float bbSneakTime = 14.3;
constant float bbSneakStep = 1.25;
constant float bbSneakStepTime = 0.46;
constant float bbStartX = -15.62;      // pelvis x at t = 0
constant float bbBonkX = 3.88;         // pelvis x when forehead meets fascia
constant float bbStandX = 2.905;       // pelvis x after staggering back
constant float bbBridgeX = 8.0;
constant float bbFacadeZ = -10.0;
constant float3 bbSun = float3(-0.47836, 0.76538, 0.43053);
constant float3 bbSunColor = float3(3.3, 2.9, 2.2);
constant float3 bbSkyColor = float3(0.30, 0.38, 0.54);
constant float3 bbBounce = float3(0.42, 0.33, 0.24);

static float2 bbSinCos(float a) { return float2(sin(a), cos(a)); }
static float2 bbRot(float2 v, float2 sc) { return float2(sc.y*v.x - sc.x*v.y, sc.x*v.x + sc.y*v.y); }
static float2 bbUnrot(float2 v, float2 sc) { return float2(sc.y*v.x + sc.x*v.y, sc.y*v.y - sc.x*v.x); }
static float bbEase(float x) { x = clamp(x, 0.0, 1.0); return x*x*(3.0 - 2.0*x); }
// Smooth pulse that starts at zero, peaks a tenth of the way in, then decays.
static float bbImpact(float x) { float k = max(x, 0.0)/0.1; return k*exp(1.0 - k); }
static float bbSmin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5*(b - a)/k, 0.0, 1.0);
    return mix(b, a, h) - k*h*(1.0 - h);
}
static float bbEll(float3 p, float3 r) {
    float k0 = length(p/r), k1 = length(p/(r*r));
    return k1 > 1e-5 ? k0*(k0 - 1.0)/k1 : -min(r.x, min(r.y, r.z));
}
static float bbCap(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 v = b - a;
    float h = clamp(dot(p - a, v)/dot(v, v), 0.0, 1.0);
    return length(p - a - v*h) - mix(ra, rb, h);
}
static float bbBox(float3 p, float3 b, float r) {
    float3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
static float bbSeg(float2 p, float2 a, float2 b) {
    float2 v = b - a;
    return length(p - a - v*clamp(dot(p - a, v)/dot(v, v), 0.0, 1.0));
}
// Continuous 3D value field blended from two canonical noise2 lattice slices.
static float bbNoise3(float3 p) {
    float z = floor(p.z), f = fract(p.z);
    f = f*f*(3.0 - 2.0*f);
    float2 o = float2(37.0, 113.0);
    return mix(noise2(p.xy + o*z), noise2(p.xy + o*(z + 1.0)), f);
}

// Monster pose, prepared once per pixel. Root space: +X is his left (away
// from the camera), +Z is forward along the street. Angles are (sin, cos).
struct BBPose {
    float3 root, hip, bound;
    float2 yaw, pitch, roll, headYaw, headPitch, headRoll;
    float squash, bulge;
    float3 knee[2], ankle[2], elbow[2], wrist[2], handDir[2], handSide[2];
    float mouth, mouthW, mouthH, mouthY, smile, lid, browIn, browOut;
    float2 gaze;
};
// Toy car: pos is the pivot, ax/ay/az are its forward, up and side axes.
struct BBCar {
    float3 pos, ax, ay, az, scale, paint, mid;
    float pivot, glow;
};
struct BBScene {
    BBPose m;
    BBCar car[5];
    float jolt, shake, crack;
};

static float3 bbRootSpace(float3 p, thread const BBPose &m) {
    float3 q = p - m.root;
    return float3(-q.z, q.y, q.x);
}
static float3 bbTorsoSpace(float3 q, thread const BBPose &m) {
    float3 u = q - m.hip;
    u.xz = bbUnrot(u.xz, m.yaw);
    u.yz = bbUnrot(u.yz, m.pitch);
    u.xy = bbUnrot(u.xy, m.roll);
    u.y /= m.squash;
    u.xz *= m.bulge;
    return u;
}
static float3 bbHeadSpace(float3 u, thread const BBPose &m) {
    float3 e = u - float3(0.0, 2.45, 0.1);
    e.xz = bbUnrot(e.xz, m.headYaw);
    e.yz = bbUnrot(e.yz, m.headPitch);
    e.xy = bbUnrot(e.xy, m.headRoll);
    return e;
}
static float3 bbTorsoToWorld(float3 u, thread const BBPose &m) {
    u.y *= m.squash;
    u.xz /= m.bulge;
    u.xy = bbRot(u.xy, m.roll);
    u.yz = bbRot(u.yz, m.pitch);
    u.xz = bbRot(u.xz, m.yaw);
    float3 q = u + m.hip;
    return m.root + float3(q.z, q.y, -q.x);
}
static float3 bbHeadToWorld(float3 e, thread const BBPose &m) {
    e.xy = bbRot(e.xy, m.headRoll);
    e.yz = bbRot(e.yz, m.headPitch);
    e.xz = bbRot(e.xz, m.headYaw);
    return bbTorsoToWorld(e + float3(0.0, 2.45, 0.1), m);
}

// Two-bone reach from a to c; the joint bends toward pole. c is clamped.
static void bbSolveLimb(float3 a, thread float3 &c, float3 pole, float l1, float l2, thread float3 &mid) {
    float3 v = c - a;
    float len = max(length(v), 1e-4);
    float reach = min(len, (l1 + l2)*0.995);
    float3 dir = v/len;
    c = a + dir*reach;
    float along = (l1*l1 - l2*l2 + reach*reach)/(2.0*reach);
    float off = sqrt(max(l1*l1 - along*along, 0.0));
    mid = a + dir*along + normalize(pole - dir*dot(pole, dir))*off;
}

// Footfall positions for the stomping walk and for the tiptoe sneak.
static float bbPlant(float k, bool sneak) {
    if (!sneak) return bbStartX + bbStepLen*(k + 0.5);
    return k < 0.5 ? bbStandX : bbStandX + bbSneakStep*(k + 0.5);
}
// World x and lift of one foot. Foot 0 (far side) lands on even counts; its
// sixth footfall comes down from a high step onto the red car.
static float2 bbFoot(float s, int i, bool sneak) {
    float fi = float(i);
    float k = fi + 2.0*floor((s - fi)*0.5);
    float w = clamp((s - k - 1.15)/0.85, 0.0, 1.0);
    float e = w*w*(3.0 - 2.0*w);
    bool far = !sneak && i == 0;
    float from = far && k == 6.0 ? 0.34 : 0.0, to = far && k == 4.0 ? 0.34 : 0.0;
    float lift = sneak ? 0.38 : (far && k == 4.0 ? 1.95 : 1.05);
    float arc = sin(bbPi*pow(w, sneak ? 1.0 : 1.3));
    return float2(mix(bbPlant(k, sneak), bbPlant(k + 2.0, sneak), e), mix(from, to, e) + lift*arc);
}

static void bbPreparePose(float t, thread BBPose &m) {
    float u = t - bbBonkTime, v = t - bbSneakTime;
    bool sneak = v >= 0.0;
    float hit = step(0.0, u), since = max(u, 0.0);
    float sn = max(v, 0.0)/bbSneakStepTime;
    sn -= 0.6*(1.0 - exp(-sn/0.6));
    float s = sneak ? sn : min(t/bbStepTime, 10.0);
    float rootX = sneak ? bbStandX + bbSneakStep*sn : bbStartX + bbStepLen*s;
    float2 foot[2] = { bbFoot(s, 0, sneak), bbFoot(s, 1, sneak) };
    if (!sneak && u > 0.0) {
        // Stagger: the leading foot steps back beside the other one.
        float back = 1.0 - pow(1.0 - clamp(u/0.55, 0.0, 1.0), 2.0);
        rootX = mix(bbBonkX, bbStandX, back) - 0.25*exp(-3.0*u)*sin(7.0*u);
        float w = clamp(u/0.5, 0.0, 1.0);
        foot[0] = float2(mix(bbPlant(10.0, false), bbStandX, bbEase(w)), 0.55*sin(bbPi*w));
    }
    float walk = 1.0 - smoothstep(0.0, 0.1, u);
    float daze = smoothstep(0.0, 0.08, u)*(1.0 - smoothstep(1.05, 1.55, u));
    float laugh = smoothstep(1.15, 1.7, u)*(1.0 - smoothstep(bbSneakTime - 1.0, bbSneakTime - 0.3, t));
    float crouch = smoothstep(bbSneakTime - 0.75, bbSneakTime + 0.15, t)*(1.0 - smoothstep(12.4, 14.4, rootX));
    float total = walk + daze + laugh + crouch;
    float idle = max(1.0 - total, 0.0);
    float norm = 1.0/max(total, 1.0);
    // Laugh rhythm: quick "ha" pulses grouped into breathy phrases.
    float lt = t - (bbBonkTime + 1.2);
    float phrase = 0.62 + 0.38*sin(bbTau*lt/1.85 - 0.9);
    float ha = sin(bbTau*4.3*lt);
    float haUp = laugh*phrase*(0.5 + 0.5*ha);
    float recoil = hit*exp(-2.8*since)*smoothstep(0.0, 0.05, u);
    float stride = sneak ? 0.35*(1.0 - exp(-sn)) : walk;
    float tau = fract(s);
    float thud = stride*bbImpact(tau);
    float hipY = 2.45 + stride*0.12*sin(bbPi*tau) - 0.22*thud - 1.45*crouch + 0.07*haUp - 0.12*recoil*cos(9.0*u);
    m.root = float3(rootX, 0.0, 0.0);
    m.hip = float3(0.24*stride*sin(bbPi*s), hipY, 0.0);
    m.bound = float3(rootX + 0.9*crouch, 0.5*hipY + 2.1, 0.0);
    m.yaw = bbSinCos(0.20*walk + 0.10*stride*cos(bbPi*s) + 0.30*daze + 0.62*laugh + 0.40*crouch + 0.25*idle);
    m.pitch = bbSinCos(0.07*walk + 0.05*thud - 0.30*recoil*cos(6.5*u) + laugh*(-0.20 + 0.06*ha*phrase) + 0.62*crouch);
    m.roll = bbSinCos(-0.06*stride*sin(bbPi*s) + 0.07*daze*sin(4.6*u) + 0.03*laugh*sin(1.9*lt));
    m.squash = 1.0 - 0.07*thud - 0.07*crouch - hit*0.09*exp(-9.0*since) + hit*0.05*exp(-3.5*since)*sin(13.0*since) + 0.05*haUp;
    m.bulge = sqrt(m.squash);
    m.headYaw = bbSinCos(walk*(0.24 + 0.10*sin(bbTau*t/3.3)) + 0.45*daze + 0.50*laugh + 0.62*crouch + 0.35*idle);
    m.headPitch = bbSinCos(walk*(0.05*sin(bbTau*s + 0.8) - 0.02) - 0.60*recoil*cos(7.5*u) - laugh*(0.36 + 0.10*haUp) - 0.40*crouch);
    m.headRoll = bbSinCos(0.16*daze*sin(5.2*u) + 0.05*laugh*sin(2.3*lt));
    float surprise = hit*exp(-4.0*since);
    m.mouth = clamp(0.16*walk + 0.5*surprise + 0.05*daze + laugh*(0.62 + 0.38*phrase*(0.5 + 0.5*ha)) + 0.10*crouch + 0.12*idle, 0.0, 1.0);
    m.mouthW = 1.0 - 0.45*surprise;
    m.mouthH = mix(0.045, 0.60, m.mouth);
    m.mouthY = 0.02 - 0.34*m.mouth;
    m.smile = mix(0.34, 0.12, m.mouth)*(1.0 - 0.8*surprise);
    float blink = pow(max(sin(t*1.7 + 0.6), 0.0), 40.0);
    m.lid = clamp(1.0 - blink - 0.5*daze - laugh - 0.1*crouch, 0.0, 1.0);
    m.gaze = walk*float2(-0.22, -0.05) + daze*0.28*float2(cos(9.0*u), sin(9.0*u)) + crouch*float2(-0.05, 0.42) + idle*float2(-0.3, 0.0);
    m.browIn = 0.14*daze - 0.03*walk + 0.10*laugh + 0.10*crouch;
    m.browOut = 0.10*laugh - 0.06*daze;
    for (int i = 0; i < 2; i++) {
        float side = i == 0 ? 1.0 : -1.0;
        float sw = -side*cos(bbPi*s)*stride;                 // arms swing against the legs
        float3 reach = float3(side*2.0, -0.32 + 0.28*sw*sw, 0.12 + 1.05*sw)*walk;
        reach += float3(side*2.0, -0.35, 0.15)*idle;
        reach += (i == 0 ? float3(0.62, 3.55 + 0.10*sin(11.0*u), 1.30) : float3(-2.1, 1.5 + 0.35*sin(6.0*u), 0.4))*daze;
        reach += float3(side*1.02, 0.86 + 0.08*haUp, 1.52)*laugh;
        reach += float3(side*0.78, 1.66 + 0.05*sin(bbTau*s), 1.50)*crouch;
        reach *= norm;
        float fold = (laugh + crouch)*norm;
        float3 pole = float3(side*(0.6 + 0.6*fold), 0.1 - 0.4*fold, -1.0 + 0.7*fold);
        bbSolveLimb(float3(side*1.5, 2.3, 0.0), reach, pole, 1.45, 1.40, m.elbow[i]);
        m.wrist[i] = reach;
        m.handDir[i] = normalize(reach - m.elbow[i]);
        m.handSide[i] = normalize(cross(m.handDir[i], float3(side, 0.0, 0.0)) + float3(0.0, 1e-4, 0.0));
        float3 ankle = float3(side*0.95, 0.40 + foot[i].y, foot[i].x - rootX);
        bbSolveLimb(m.hip + float3(side*0.95, 0.0, 0.0), ankle, float3(side*0.25, 0.0, 1.0), 1.18, 1.14, m.knee[i]);
        m.ankle[i] = ankle;
    }
}

// Distance and part id. 1 torso, 2 head, 3-8 arms and hands, 9-14 legs and
// feet (all fur); 20 ivory, 21/22 eyes, 23 nose, 24 mouth, 25 tongue, 26 brow.
// fine adds fingers, toes, claws and the face; shadows and occlusion skip it.
static float2 bbMonster(float3 p, thread const BBPose &m, bool fine) {
    float3 q = bbRootSpace(p, m);
    float3 u = bbTorsoSpace(q, m);
    float d = bbEll(u - float3(0.0, 0.95, 0.15), float3(1.75, 1.60, 1.55));
    d = bbSmin(d, bbEll(u - float3(0.0, 2.0, 0.0), float3(1.60, 1.50, 1.38)), 0.5);
    float id = 1.0, ivory = 1e9;
    for (int i = 0; i < 2; i++) {
        float side = i == 0 ? 1.0 : -1.0, fi = float(i);
        // Legs stay in root space so planted feet never slide.
        float thigh = bbCap(q, m.hip + float3(side*0.95, 0.0, 0.0), m.knee[i], 0.80, 0.62);
        float shin = bbCap(q, m.knee[i], m.ankle[i], 0.60, 0.50);
        float3 f = q - m.ankle[i];
        float foot = bbEll(f - float3(0.0, -0.04, 0.40), float3(0.62, 0.34, 0.92));
        if (fine && foot < 0.9) {
            float toes = min(length(f - float3(0.0, -0.13, 1.24)) - 0.26,
                             length(float3(abs(f.x) - 0.42, f.y + 0.14, f.z - 1.06)) - 0.24);
            foot = bbSmin(foot, toes, 0.12);
            ivory = min(ivory, min(bbEll(f - float3(0.0, -0.20, 1.50), float3(0.12, 0.10, 0.17)),
                                   bbEll(float3(abs(f.x) - 0.45, f.y + 0.21, f.z - 1.30), float3(0.12, 0.10, 0.17))));
        } else if (fine) {
            foot -= 0.45;
        }
        if (thigh < d) id = 9.0 + 2.0*fi;
        d = bbSmin(d, thigh, 0.35);
        if (shin < d) id = 10.0 + 2.0*fi;
        d = bbSmin(d, shin, 0.25);
        if (foot < d) id = 13.0 + fi;
        d = bbSmin(d, foot, 0.2);
        float upper = bbCap(u, float3(side*1.5, 2.3, 0.0), m.elbow[i], 0.58, 0.47);
        float fore = bbCap(u, m.elbow[i], m.wrist[i], 0.45, 0.56);
        float3 palm = m.wrist[i] + m.handDir[i]*0.32;
        float hand = length(u - palm) - 0.55;
        if (fine && hand < 0.9) {
            for (int j = 0; j < 3; j++) {
                float3 tip = palm + m.handDir[i]*0.68 + m.handSide[i]*(float(j) - 1.0)*0.36;
                hand = bbSmin(hand, bbCap(u, palm, tip, 0.22, 0.17), 0.1);
            }
        } else if (fine) {
            hand -= 0.35;
        }
        if (upper < d) id = 3.0 + 2.0*fi;
        d = bbSmin(d, upper, 0.35);
        if (fore < d) id = 4.0 + 2.0*fi;
        d = bbSmin(d, fore, 0.2);
        if (hand < d) id = 7.0 + fi;
        d = bbSmin(d, hand, 0.18);
    }
    float3 e = bbHeadSpace(u, m);
    float head = bbEll(e - float3(0.0, 0.60, 0.20), float3(1.32, 1.15, 1.20));
    head = bbSmin(head, bbEll(e - float3(0.0, 0.10 - 0.30*m.mouth, 0.52), float3(1.16, 0.74 + 0.12*m.mouth, 0.98)), 0.3);
    if (head < d) id = 2.0;
    d = bbSmin(d, head, 0.45);
    if (fine && head < 1.3) {
        // The mouth is carved only where the head is, never into the chest.
        float3 c = e - float3(0.0, m.mouthY, 1.22);
        c.y -= m.smile*c.x*c.x;
        float carve = max(bbEll(c, float3(0.84*m.mouthW, m.mouthH, 0.66)), head - 0.12);
        if (-carve > d - 0.02) id = 24.0;
        d = max(d, -carve);
        float3 es = float3(abs(e.x), e.y, e.z);
        float eye = length(es - float3(0.43, 0.95, 1.08)) - 0.37;
        if (eye < d) { d = eye; id = e.x > 0.0 ? 21.0 : 22.0; }
        float nose = bbEll(e - float3(0.0, 0.50, 1.50), float3(0.34, 0.25, 0.28));
        if (nose < d) { d = nose; id = 23.0; }
        float brow = bbCap(es, float3(0.14, 1.40 + m.browIn, 1.24), float3(0.82, 1.44 + m.browOut, 0.96), 0.13, 0.10);
        if (brow < d) { d = brow; id = 26.0; }
        float low = m.mouthY - m.mouthH;
        float horn = bbSmin(bbCap(es, float3(0.86, 1.36, -0.05), float3(1.20, 1.66, -0.05), 0.27, 0.19),
                            bbCap(es, float3(1.20, 1.66, -0.05), float3(1.26, 2.02, 0.02), 0.19, 0.05), 0.08);
        // Underbite fangs ride the lower lip; upper teeth show as the jaw drops.
        float fang = bbEll(float3(es.x - 0.34, e.y - (low + 0.16 + m.smile*0.116), e.z - 1.42), float3(0.13, 0.22, 0.11));
        ivory = min(ivory, min(horn, fang));
        if (m.mouth > 0.22) {
            float open = smoothstep(0.22, 0.5, m.mouth);
            float tongue = bbEll(e - float3(0.0, low + 0.10, 0.98), float3(0.46, 0.10 + 0.16*m.mouth, 0.52)*open);
            if (tongue < d) { d = tongue; id = 25.0; }
            float row = m.mouthY + m.mouthH - 0.10 + m.smile*e.x*e.x;
            ivory = min(ivory, bbBox(float3(e.x, e.y - row, e.z - 1.36), float3(0.50*m.mouthW, 0.11*open, 0.07), 0.05));
        }
    } else if (fine) {
        d = min(d, head - 0.6);
    }
    if (ivory < d) { d = ivory; id = 20.0; }
    return float2(d*0.8, id);
}

static float bbCarBody(float3 q) {
    float body = bbBox(q - float3(0.0, 0.68, 0.0), float3(2.12, 0.34, 0.90), 0.24);
    float3 c = q - float3(-0.18, 1.26, 0.0);
    float cabin = 1.22 - 0.42*clamp(c.y + 0.3, 0.0, 0.7);
    return bbSmin(body, bbBox(c, float3(cabin, 0.40, 0.78), 0.28), 0.10);
}
static float bbCarWheel(float3 q) {
    float3 w = float3(abs(q.x) - 1.34, q.y - 0.38, abs(q.z) - 0.86);
    return max(length(w.xy) - 0.38, abs(w.z) - 0.15) - 0.03;
}
static float3 bbCarSpace(float3 p, thread const BBCar &c) {
    float3 v = p - c.pos;
    return float3(dot(v, c.ax), dot(v, c.ay) + c.pivot, dot(v, c.az));
}
static float bbCarDist(float3 p, thread const BBCar &c) {
    float3 q = bbCarSpace(p, c);
    // Exact distance to the squashed bounding box keeps flattened cars cheap.
    float bound = bbBox(q - float3(0.0, 0.85*c.scale.y, 0.0), float3(2.2, 0.86, 1.06)*c.scale, 0.0);
    if (bound > 0.5) return bound;
    q /= c.scale;
    return max(min(bbCarBody(q), bbCarWheel(q))*min(c.scale.x, min(c.scale.y, c.scale.z)), bound);
}

// Overpass: deck, parapets and twin-column piers every 16 m. jolt lifts the
// deck for a few frames after the bonk.
static float bbBridge(float3 p, float jolt) {
    float3 q = float3(p.x - bbBridgeX, p.y, p.z - 20.0);
    float bound = bbBox(q - float3(0.0, 3.5, 0.0), float3(2.75, 3.65, 30.0), 0.0);
    if (bound > 0.6) return bound;
    q.y -= jolt;
    float deck = bbBox(q - float3(0.0, 5.45, 0.0), float3(2.6, 0.45, 30.0), 0.06);
    float rail = bbBox(float3(abs(q.x) - 2.42, q.y - 6.2, q.z), float3(0.17, 0.42, 30.0), 0.05);
    float zc = p.z - 9.6;
    zc -= 16.0*floor(zc/16.0 + 0.5);
    float column = max(length(float2(abs(q.x) - 1.5, zc)) - 0.42, p.y - 4.9);
    float cap = bbBox(float3(q.x, p.y - 4.72, zc), float3(2.35, 0.30, 0.62), 0.08);
    return min(min(deck, rail), min(column, cap));
}

// Whole solid scene: distance and id (monster ids, 40 bridge, 50+ cars).
// fur receives the monster's own distance for the silhouette fringe.
static float2 bbMap(float3 p, thread const BBScene &sc, bool fine, thread float &fur) {
    float2 res = float2(bbBridge(p, sc.jolt), 40.0);
    float clear = 1e9;
    for (int i = 0; i < 5; i++) {
        float3 v = p - sc.car[i].mid;
        float r2 = dot(v, v);
        if (r2 > 12.0) { clear = min(clear, r2); continue; }
        float d = bbCarDist(p, sc.car[i]);
        if (d < res.x) res = float2(d, 50.0 + float(i));
    }
    res.x = min(res.x, sqrt(clear) - 2.95);
    float e = length((p - sc.m.bound)/float3(3.6, 4.0, 3.6));
    fur = 1e9;
    if (e < 1.12) {
        float2 m = bbMonster(p, sc.m, fine);
        fur = m.x;
        if (m.x < res.x) res = m;
    } else {
        res.x = min(res.x, (e - 1.0)*3.6);
    }
    return res;
}
static float3 bbNormal(float3 x, float eps, thread const BBScene &sc) {
    float fur;
    float2 k = float2(1.0, -1.0);
    return normalize(k.xyy*bbMap(x + k.xyy*eps, sc, true, fur).x + k.yyx*bbMap(x + k.yyx*eps, sc, true, fur).x
                   + k.yxy*bbMap(x + k.yxy*eps, sc, true, fur).x + k.xxx*bbMap(x + k.xxx*eps, sc, true, fur).x);
}
static float3 bbMonsterNormal(float3 x, float eps, thread const BBPose &m, thread float &id) {
    float2 k = float2(1.0, -1.0);
    float2 last = bbMonster(x + k.xxx*eps, m, true);
    id = last.y;
    return normalize(k.xyy*bbMonster(x + k.xyy*eps, m, true).x + k.yyx*bbMonster(x + k.yyx*eps, m, true).x
                   + k.yxy*bbMonster(x + k.yxy*eps, m, true).x + k.xxx*last.x);
}
// Soft sun shadow. clearance receives the distance to the nearest solid at
// the start of the ray, which doubles as cheap contact occlusion.
static float bbShadow(float3 x, thread const BBScene &sc, thread float &clearance) {
    float res = 1.0, tt = 0.1;
    clearance = 1e9;
    for (int i = 0; i < 22; i++) {
        float3 p = x + bbSun*tt;
        if (p.y > 9.2) break;
        float fur;
        float d = bbMap(p, sc, false, fur).x;
        if (i == 0) clearance = d;
        res = min(res, 7.0*d/tt);
        if (res < 0.01) break;
        tt += clamp(d, 0.1, 4.0);
    }
    res = clamp(res, 0.0, 1.0);
    return res*res*(3.0 - 2.0*res);
}
static float bbOcclusion(float3 x, float3 n, thread const BBScene &sc) {
    float fur, occ = 0.0;
    occ += (0.15 - bbMap(x + n*0.15, sc, false, fur).x)*2.2;
    occ += (0.45 - bbMap(x + n*0.45, sc, false, fur).x)*0.9;
    occ += (1.00 - bbMap(x + n*1.00, sc, false, fur).x)*0.3;
    return clamp(1.0 - occ, 0.0, 1.0);
}

// Fur-space coordinates of a monster point: x/z wrap the part and +y points
// toward the strand roots. local receives torso or head coordinates.
static float3 bbBoneTex(float3 p, float3 a, float3 b) {
    float3 dir = normalize(b - a), v = p - a;
    float3 n1 = normalize(cross(dir, float3(1.0, 0.0, 0.0)) + float3(0.0, 1e-4, 0.0)), n2 = cross(dir, n1);
    return float3(dot(v, n1), -dot(v, dir), dot(v, n2));
}
static float3 bbFurTex(float3 p, float id, thread const BBPose &m, thread float3 &local) {
    float3 q = bbRootSpace(p, m), u = bbTorsoSpace(q, m);
    local = u;
    if (id < 1.5) return u;
    if (id < 2.5 || id > 19.5) { local = bbHeadSpace(u, m); return local + 9.0; }
    if (id < 8.5) {
        int i = (id < 4.5 || (id > 6.5 && id < 7.5)) ? 0 : 1;
        bool upper = id < 6.5 && fmod(id, 2.0) > 0.5;
        float3 sh = float3(i == 0 ? 1.5 : -1.5, 2.3, 0.0);
        return (upper ? bbBoneTex(u, sh, m.elbow[i]) : bbBoneTex(u, m.elbow[i], m.wrist[i]) + 4.0) + 17.0*float(i + 1);
    }
    int i = (id < 10.5 || (id > 12.5 && id < 13.5)) ? 0 : 1;
    bool thigh = id < 12.5 && fmod(id, 2.0) > 0.5;
    float3 hip = m.hip + float3(i == 0 ? 0.95 : -0.95, 0.0, 0.0);
    return (thigh ? bbBoneTex(q, hip, m.knee[i]) : bbBoneTex(q, m.knee[i], m.ankle[i]) + 4.0) + 31.0*float(i + 1);
}
// Shag: fine strands plus overlapping tufts that hang toward -tex.y. Returns
// strand height 0..1; tip runs from 0 at a tuft's root to 1 at its point.
static float bbFurField(float3 tex, thread float &tip) {
    float strand = bbNoise3(tex*float3(10.0, 1.5, 10.0));
    float fine = bbNoise3(tex*float3(27.0, 3.5, 27.0) + 5.0);
    float s = tex.y*2.1 + 2.6*noise2(tex.xz*1.7 + 3.0) + 0.9*noise2(tex.xz*4.6 + 9.0) + 0.4*strand;
    float row = floor(s);
    tip = (1.0 - (s - row))*(0.45 + 0.55*noise2(tex.xz*1.4 + float2(row*3.7, 1.0)));
    return 0.6*strand + 0.4*fine;
}
static float bbFurLength(float id, float3 local) {
    if (id < 1.5) return 0.36;
    if (id < 2.5) return mix(0.26, 0.09, smoothstep(0.3, 1.0, local.z));
    if (id < 6.5) return 0.34;
    if (id < 8.5) return 0.16;
    if (id < 12.5) return 0.32;
    if (id < 14.5) return 0.15;
    return id > 25.5 ? 0.08 : 0.0;
}
static float3 bbFurColor(float id, float3 tex, float3 local) {
    float3 coat = float3(0.86, 0.25, 0.035), cream = float3(0.95, 0.66, 0.30), spot = float3(0.03, 0.40, 0.40);
    if (id > 25.5) return float3(0.10, 0.03, 0.22);
    float patch = smoothstep(0.63, 0.70, bbNoise3(tex*float3(1.25, 1.25, 1.25) + 3.7));
    float3 c = coat;
    if (id < 1.5) {
        float belly = smoothstep(1.1, 0.88, length((local.xy - float2(0.0, 1.0))/float2(1.15, 1.35)))*smoothstep(0.25, 0.8, local.z);
        patch *= 1.0 - belly;
        c = mix(c, cream, belly);
    } else if (id < 2.5) {
        float muzzle = smoothstep(1.1, 0.85, length((local.xy - float2(0.0, -0.02))/float2(1.0, 0.62)))*smoothstep(0.75, 1.1, local.z);
        patch *= 1.0 - smoothstep(0.0, 0.6, local.z);
        c = mix(c, cream, muzzle);
    } else if (id > 6.5 && (id < 8.5 || id > 12.5)) {
        c = float3(0.50, 0.10, 0.03);
        patch = 0.0;
    }
    return mix(c, spot, patch);
}
static float3 bbFurLight(float3 alb, float3 n, float3 rd, float sh, float ao, float height) {
    float ndl = dot(n, bbSun);
    float wrap = clamp((ndl + 0.45)/1.45, 0.0, 1.0);
    float occ = ao*mix(0.5, 1.0, height);
    float3 c = alb*(bbSunColor*wrap*wrap*mix(0.18, 1.0, sh)*mix(0.7, 1.0, height)
                  + bbSkyColor*(0.6 + 0.4*n.y)*occ + bbBounce*(0.5 - 0.5*n.y)*occ);
    // Strands hang down the surface; a soft sheen follows them.
    float3 down = float3(0.0, -1.0, 0.0);
    float3 tangent = normalize(down - n*dot(down, n) + n*0.35);
    float th = dot(tangent, normalize(bbSun - rd));
    c += (alb*0.7 + 0.10)*float3(1.0, 0.9, 0.75)*pow(max(1.0 - th*th, 0.0), 22.0)*max(ndl + 0.3, 0.0)*0.6*sh*height;
    // Backlit fuzz at grazing angles.
    float rim = pow(1.0 - max(dot(n, -rd), 0.0), 2.6);
    return c + (alb + 0.07)*float3(1.25, 1.12, 0.95)*rim*(0.25 + 0.75*sh)*0.6;
}
static float3 bbGloss(float3 alb, float3 n, float3 rd, float sh, float ao, float shine) {
    float ndl = max(dot(n, bbSun), 0.0);
    float3 c = alb*(bbSunColor*ndl*sh + bbSkyColor*(0.6 + 0.4*n.y)*ao + bbBounce*(0.5 - 0.5*n.y)*ao);
    float3 hv = normalize(bbSun - rd);
    float fres = pow(1.0 - max(dot(n, -rd), 0.0), 4.0);
    c += shine*(bbSunColor*pow(max(dot(n, hv), 0.0), 90.0)*sh*1.4 + float3(0.45, 0.62, 0.90)*(0.04 + 0.5*fres)*smoothstep(-0.2, 0.5, reflect(rd, n).y)*ao);
    return c;
}
static float3 bbShadeMonster(float3 x, float3 n, float3 rd, float id, float sh, float ao, thread const BBPose &m, thread float &height) {
    float3 local;
    float3 tex = bbFurTex(x, id, m, local);
    height = 0.0;
    if (id < 19.5 || id > 25.5) {
        float len = bbFurLength(id, local), tip;
        float strand = bbFurField(tex, tip);
        float shag = clamp(len/0.3, 0.3, 1.0);
        float3 alb = bbFurColor(id, tex, local);
        float tone = smoothstep(0.10, 0.90, mix(strand, 0.52*strand + 0.48*tip, shag));
        height = tone;
        alb *= mix(1.0, mix(0.50, 1.24, tone), shag);
        if (id > 1.5 && id < 2.5) {
            // Darker lips around the carved mouth keep the grin readable.
            float3 c = local - float3(0.0, m.mouthY, 1.22);
            c.y -= m.smile*c.x*c.x;
            float lip = bbEll(c, float3(0.84*m.mouthW, m.mouthH, 0.66));
            alb *= mix(0.45, 1.0, smoothstep(0.02, 0.13, lip));
        }
        return bbFurLight(alb, n, rd, sh, ao, tone);
    }
    if (id < 20.5) {
        float3 ivory = float3(0.86, 0.78, 0.58)*mix(0.55, 1.0, smoothstep(1.3, 1.9, local.y + step(local.y, 1.2)));
        return bbGloss(ivory, n, rd, sh, ao, 0.5);
    }
    if (id < 22.5) {
        float side = id < 21.5 ? 1.0 : -1.0;
        float3 d = (local - float3(side*0.43, 0.95, 1.08))/0.37;
        float3 look = normalize(float3(side*0.10 + m.gaze.x, m.gaze.y, 1.0));
        float aim = dot(d, look);
        float3 alb = float3(0.90, 0.90, 0.86);
        alb = mix(alb, mix(float3(0.02, 0.30, 0.22), float3(0.10, 0.75, 0.45), smoothstep(0.80, 0.93, aim)), smoothstep(0.795, 0.815, aim));
        alb = mix(alb, float3(0.006), smoothstep(0.925, 0.94, aim));
        // Lids close toward an upward arc: a happy squint rather than a stare.
        float arc = 0.18 - 0.55*d.x*d.x;
        float top = mix(arc, 0.80 - 0.30*d.x*d.x, m.lid), bottom = mix(arc, -0.90, m.lid);
        float open = smoothstep(0.0, 0.05, top - d.y)*smoothstep(0.0, 0.05, d.y - bottom);
        float3 c = bbGloss(alb, n, rd, sh, ao, 1.0);
        c += float3(2.2)*smoothstep(0.965, 0.985, dot(d, normalize(look + float3(-0.30, 0.42, 0.15))));
        float3 lid = bbGloss(float3(0.60, 0.15, 0.04), n, rd, sh, ao, 0.15);
        lid *= mix(0.25, 1.0, smoothstep(0.0, 0.09, min(abs(d.y - top), abs(d.y - bottom))));
        return mix(lid, c, open);
    }
    if (id < 23.5) return bbGloss(float3(0.13, 0.06, 0.36), n, rd, sh, ao, 0.9);
    if (id < 24.5) return float3(0.16, 0.012, 0.03)*(0.25 + 0.75*sh)*mix(0.25, 1.0, smoothstep(0.7, 1.4, local.z));
    return bbGloss(float3(0.80, 0.20, 0.25), n, rd, sh*0.6, ao, 0.5);
}

static float3 bbShadeCar(float3 x, float3 n, float3 rd, float sh, float ao, thread const BBCar &car) {
    float3 q = bbCarSpace(x, car)/car.scale;
    if (bbCarWheel(q) < bbCarBody(q)) {
        float hub = length(float2(abs(q.x) - 1.34, q.y - 0.38));
        return bbGloss(hub < 0.21 ? float3(0.55, 0.56, 0.58) : float3(0.015), n, rd, sh, ao, hub < 0.21 ? 0.7 : 0.05);
    }
    float3 alb = car.paint;
    float shine = 1.0;
    float3 glow = float3(0.0);
    float3 c = q - float3(-0.18, 1.26, 0.0);
    float cabin = 1.22 - 0.42*clamp(c.y + 0.3, 0.0, 0.7);
    bool band = abs(c.y - 0.03) < 0.23;
    bool sideGlass = abs(q.z) > 0.6 && abs(c.x) < cabin - 0.24 && abs(c.x + 0.05) > 0.07;
    bool endGlass = abs(c.x) > cabin - 0.16 && abs(q.z) < 0.60;
    if (band && (sideGlass || endGlass)) { alb = float3(0.02, 0.05, 0.09); shine = 2.2; }
    if (q.y < 0.50) { alb = float3(0.05, 0.05, 0.055); shine = 0.3; }
    if (abs(q.x) > 2.0 && abs(abs(q.z) - 0.60) < 0.21 && abs(q.y - 0.80) < 0.11) {
        bool front = q.x > 0.0;
        alb = front ? float3(0.95, 0.90, 0.70) : float3(0.55, 0.02, 0.02);
        glow = front ? float3(0.9, 0.8, 0.5)*0.5 : float3(1.6, 0.08, 0.04)*car.glow;
        if (!front && car.glow < 0.0) glow = float3(1.5, 0.7, 0.05)*-car.glow;
    }
    return bbGloss(alb, n, rd, sh, ao, shine) + glow;
}

static float3 bbShadeBridge(float3 x, float3 n, float3 rd, float sh, float ao, thread const BBScene &sc) {
    float3 alb = float3(0.47, 0.46, 0.43)*(0.80 + 0.34*fbm(x.zy*0.8 + x.x*0.7));
    alb *= 1.0 - 0.22*noise2(float2(x.z*2.6, x.y*0.35))*step(n.y, 0.5);
    float y = x.y - sc.jolt;
    if (n.x < -0.5 && x.x < bbBridgeX - 2.5) {
        // Low-clearance chevrons along the bottom of the fascia over the road.
        if (y < 5.40 && y > 4.98 && abs(x.z + 0.6) < 5.4) {
            alb = fract((x.z + y)*1.15) < 0.5 ? float3(0.90, 0.58, 0.02) : float3(0.025);
        }
        // Radial cracks where the forehead lands.
        float2 d = float2(x.z - 0.15, y - 5.62);
        float rad = length(d), ang = atan2(d.y, d.x);
        float ray = abs(fract(ang*7.0/bbTau + 0.35*noise2(float2(rad*3.0, 4.0))) - 0.5)*rad*bbTau/7.0;
        float reach = 0.55 + 0.9*hash21(float2(floor(ang*7.0/bbTau + 0.35*noise2(float2(rad*3.0, 4.0))), 3.0));
        float crack = (1.0 - smoothstep(0.012, 0.035, ray))*smoothstep(reach, reach*0.6, rad) + (1.0 - smoothstep(0.16, 0.24, rad));
        alb *= 1.0 - 0.72*sc.crack*min(crack, 1.0);
    }
    return bbGloss(alb, n, rd, sh, ao, 0.04);
}

// Asphalt, lane paint, kerbs and paving. g is world xz, fp the pixel footprint.
static float3 bbStreet(float2 g, float t, float fp) {
    float grit = noise2(g*5.0), speck = hash21(floor(g*38.0));
    if (g.y < 4.4 && g.y > -5.6) {
        float3 c = float3(0.036, 0.038, 0.044)*(0.72 + 0.56*grit) + 0.008*speck;
        c *= 0.85 + 0.3*noise2(g*0.6);
        float aa = fp + 0.012;
        float dash = (1.0 - smoothstep(0.07 - aa, 0.07 + aa, abs(g.y)))*smoothstep(0.02, 0.0, fract(g.x/4.2) - 0.48);
        float edges = 1.0 - smoothstep(0.055 - aa, 0.055 + aa, min(abs(g.y - 3.95), abs(g.y + 3.55)));
        float bay = (1.0 - smoothstep(0.06 - aa, 0.06 + aa, abs(fract(g.x/5.6) - 0.5)*5.6))*step(g.y, -3.55);
        c = mix(c, float3(0.58, 0.57, 0.52)*(0.7 + 0.3*grit), clamp(dash + edges + bay, 0.0, 1.0));
        // Each stomp leaves a cracked three-toed print until the loop resets.
        float par = g.y < 0.0 ? 0.0 : 1.0;
        float k = par + 2.0*floor(((g.x - bbStartX)/bbStepLen - 0.5 - par)*0.5 + 0.5);
        if (k > -0.5 && k < 10.5 && k != 6.0) {
            float made = smoothstep(0.0, 0.07, t - k*bbStepTime)*(1.0 - smoothstep(16.5, 19.5, t));
            float2 d = float2(g.x - bbPlant(k, false) - 0.4, abs(g.y) - 0.95);
            float sole = (length(d/float2(0.95, 0.64)) - 1.0)*0.64;
            sole = min(sole, min(length(d - float2(0.86, 0.0)) - 0.27, length(float2(d.x - 0.68, abs(d.y) - 0.42)) - 0.25));
            c *= 1.0 - 0.5*made*(1.0 - smoothstep(-0.04, 0.03 + aa, sole));
            float rad = length(d), turn = atan2(d.y, d.x)*9.0/bbTau + 0.4*noise2(float2(rad*2.5, k));
            float ray = abs(fract(turn) - 0.5)*rad*bbTau/9.0;
            float reach = 1.2 + 0.9*hash21(float2(floor(turn), k));
            c *= 1.0 - 0.6*made*(1.0 - smoothstep(0.010, 0.03 + aa, ray))*smoothstep(reach, reach - 0.5, rad)*smoothstep(-0.05, 0.05, sole);
        }
        return c;
    }
    float kerb = g.y > 0.0 ? g.y - 4.4 : -5.6 - g.y;
    float3 c = float3(0.33, 0.32, 0.295)*(0.84 + 0.32*grit);
    float2 slab = abs(fract(float2(g.x, kerb - 0.25)/1.5) - 0.5)*1.5;
    c *= 1.0 - 0.4*(1.0 - smoothstep(0.0, 0.02 + fp, min(slab.x, slab.y)));
    if (kerb < 0.25) c = float3(0.50, 0.49, 0.46)*(0.85 + 0.25*grit)*smoothstep(-0.01, 0.05, kerb);
    return c;
}

// Roofline of the painted shop fronts on the far side of the street. The
// garage that swallows the overpass sits behind the bridge.
static float bbRoof(float x) {
    if (x > 4.3 && x < 12.6) return 10.4;
    float id = x < 4.3 ? floor((x + 61.7)/6.6) : floor((x - 12.6)/6.6) + 40.0;
    return 7.0 + 3.2*hash21(float2(id, 4.0));
}
static float3 bbFacade(float2 w, float roof, float fp) {
    if (w.x > 4.3 && w.x < 12.6) {
        float3 c = float3(0.46, 0.45, 0.42)*(0.85 + 0.25*noise2(w*2.2));
        float lx = abs(w.x - bbBridgeX);
        float level = abs(fract(w.y/3.4 + 0.22) - 0.5)*3.4;
        if (level < 0.62 && w.y < 9.6 && lx < 3.9) c = float3(0.035, 0.04, 0.05)*(0.6 + 0.8*smoothstep(0.0, 0.62, level));
        if (lx < 2.6 && (w.y < 5.0 || (w.y > 5.9 && w.y < 8.9))) c = float3(0.012, 0.014, 0.02)*(1.0 + 2.0*smoothstep(8.9, 5.9, w.y)*step(5.9, w.y));
        return c*(0.82 + 0.18*smoothstep(0.0, 4.0, w.y));
    }
    float cell = w.x < 4.3 ? (w.x + 61.7)/6.6 : (w.x - 12.6)/6.6 + 40.0;
    float id = floor(cell), fx = fract(cell)*6.6;
    float h1 = hash21(float2(id, 9.0)), h2 = hash21(float2(id, 21.0));
    float3 wall = mix(0.5 + 0.36*cos(bbTau*(h1 + float3(0.02, 0.17, 0.38))), float3(0.62, 0.52, 0.40), 0.30);
    float3 trim = float3(0.74, 0.72, 0.66);
    float3 glass = float3(0.03, 0.07, 0.13);
    float3 c = wall;
    if (w.y < 3.5) {
        // Shop front: display window, door and striped awning.
        c = wall*0.72;
        float2 win = abs(float2(fx - 2.4, w.y - 1.65)) - float2(1.75, 1.05);
        float wd = max(win.x, win.y);
        float2 door = abs(float2(fx - 5.35, w.y - 1.3)) - float2(0.55, 1.3);
        float dd = max(door.x, door.y);
        c = mix(c, trim, 1.0 - smoothstep(0.08, 0.10 + fp, min(wd, dd)));
        c = mix(c, glass*(1.0 + 1.6*smoothstep(0.5, 2.7, w.y)), 1.0 - smoothstep(-0.01, fp, wd));
        c = mix(c, mix(wall*0.45, glass, step(1.5, w.y)*step(abs(fx - 5.35), 0.36)), 1.0 - smoothstep(-0.01, fp, dd));
        float droop = 2.86 + 0.07*abs(sin(fx*bbPi/0.44));
        if (w.y > droop && w.y < 3.5 && fx > 0.3 && fx < 6.3) {
            float3 stripe = 0.5 + 0.42*cos(bbTau*(h2 + float3(0.0, 0.33, 0.67)));
            c = mix(stripe, float3(0.86, 0.84, 0.78), step(0.5, fract(fx/0.88)))*(0.72 + 0.28*smoothstep(2.86, 3.5, w.y));
        }
    } else if (w.y > roof - 0.5) {
        c = trim*mix(0.62, 0.9, smoothstep(roof - 0.5, roof - 0.2, w.y));
    } else {
        float fy = fract((w.y - 3.5)/3.0)*3.0, floorId = floor((w.y - 3.5)/3.0);
        float wx = fract(fx/1.65)*1.65, col = floor(fx/1.65);
        float2 win = abs(float2(wx - 0.825, fy - 1.55)) - float2(0.42, 0.72);
        float wd = max(win.x, win.y);
        if (w.y < roof - 1.1) {
            float room = hash21(float2(id*7.0 + col, floorId + 30.0));
            float3 pane = glass*(0.8 + 1.4*smoothstep(0.8, 2.3, fy));
            if (room > 0.72) pane = mix(float3(0.62, 0.50, 0.30), float3(0.55, 0.20, 0.16), step(0.86, room))*0.55;
            pane *= 1.0 - 0.5*(1.0 - smoothstep(0.0, 0.03 + fp, min(abs(wx - 0.825), abs(fy - 1.62))));
            c = mix(c, trim, 1.0 - smoothstep(0.07, 0.09 + fp, wd));
            c = mix(c, pane, 1.0 - smoothstep(-0.01, fp, wd));
            c = mix(c, trim*0.9, (1.0 - smoothstep(0.50, 0.52 + fp, abs(wx - 0.825)))*(1.0 - smoothstep(0.0, 0.07, abs(fy - 0.72))));
        }
    }
    c *= 0.7 + 0.3*smoothstep(0.0, 0.14, min(fx, 6.6 - fx));
    return c*(0.80 + 0.20*smoothstep(0.0, 4.0, w.y));
}

static float3 bbSky(float3 rd, float time) {
    float el = rd.y/max(length(rd.xz), 1e-3), az = rd.x/max(-rd.z, 0.2);
    float3 c = mix(float3(0.36, 0.60, 0.92), float3(0.04, 0.19, 0.62), smoothstep(-0.05, 0.8, el));
    // Slow clouds; two phases cross-fade so the drift never pops.
    float2 cp = float2(az*2.3, el*5.6);
    float ph = fract(time/200.0);
    float puff = mix(fbm(cp + float2(ph*2.4, 0.0)), fbm(cp + float2((ph - 1.0)*2.4, 0.0)), ph);
    c = mix(c, float3(1.0, 1.0, 1.0), 0.94*smoothstep(0.58, 0.70, puff + 0.05*el));
    // Hazy towers beyond the rooftops.
    float cell = floor(az*10.0);
    float tall = 0.14 + 0.20*hash21(float2(cell, 7.0))*step(0.5, hash21(float2(cell, 2.0)));
    if (el < tall) {
        float lit = step(0.6, hash21(floor(float2(az*80.0, el*60.0))));
        c = mix(c, float3(0.26, 0.42, 0.68)*(0.92 + 0.12*lit), 0.55);
    }
    return c;
}

// Five-point (or n-point) star distance for the cartoon overlays.
static float bbStar(float2 q, float r, float points, float inner) {
    float seg = bbTau/points;
    float a = abs(fract(atan2(q.x, q.y)/seg + 0.5) - 0.5)*seg;
    float2 s = length(q)*float2(cos(a), sin(a));
    float2 tip = float2(r, 0.0), valley = r*inner*float2(cos(seg*0.5), sin(seg*0.5));
    float2 ed = valley - tip;
    return dot(s - tip, normalize(float2(ed.y, -ed.x)));
}
// "HA" in six strokes; q spans roughly -1..1 across the pair.
static float bbHa(float2 q) {
    float2 h = q + float2(0.52, 0.0), a = q - float2(0.52, 0.0);
    float d = min(bbSeg(h, float2(-0.30, -0.5), float2(-0.30, 0.5)), bbSeg(h, float2(0.30, -0.5), float2(0.30, 0.5)));
    d = min(d, bbSeg(h, float2(-0.30, 0.0), float2(0.30, 0.0)));
    d = min(d, min(bbSeg(a, float2(-0.36, -0.5), float2(0.0, 0.5)), bbSeg(a, float2(0.0, 0.5), float2(0.36, -0.5))));
    return min(d, bbSeg(a, float2(-0.20, -0.12), float2(0.20, -0.12))) - 0.085;
}

static BBCar bbMakeCar(float3 pos, float3 ax, float3 paint) {
    BBCar c;
    c.pos = pos; c.ax = ax; c.ay = float3(0.0, 1.0, 0.0); c.az = cross(ax, c.ay);
    c.scale = float3(1.0); c.paint = paint; c.pivot = 0.0; c.glow = 0.0;
    return c;
}
static void bbPrepareScene(float t, thread BBScene &sc) {
    bbPreparePose(t, sc.m);
    float u = t - bbBonkTime, since = max(u, 0.0), hit = step(0.0, u);
    float beat = fract(t/bbStepTime);
    float thump = t < bbBonkTime ? bbImpact(beat) : 0.0;
    sc.jolt = hit*0.07*exp(-5.0*since)*sin(32.0*since);
    sc.shake = 0.05*thump*sin(40.0*beat) + hit*0.10*exp(-6.0*since)*sin(38.0*since);
    sc.crack = smoothstep(0.0, 0.05, u)*(1.0 - smoothstep(16.5, 19.5, t));
    float3 west = float3(-1.0, 0.0, 0.0);
    // Red car: brakes in the far lane, is flattened by footfall six, springs
    // back when the bonk shakes the street, then flees.
    float flee = max(t - 7.9, 0.0);
    sc.car[0] = bbMakeCar(float3(-2.0 + 2.2*pow(max(3.7 - t, 0.0), 2.0) - 3.2*flee*flee, 0.0, -1.02), west, float3(0.78, 0.045, 0.035));
    float footX = sc.m.ankle[0].z + sc.m.root.x;
    float flat = 1.0;
    if (t > 3.7 && t < bbBonkTime) flat = t < 4.32 ? mix(1.0, clamp((sc.m.ankle[0].y - 0.40)/1.60, 0.21, 1.0), smoothstep(-5.6, -5.2, footX)) : 0.21;
    if (u >= 0.0) flat = 1.0 - 0.79*exp(-6.0*u)*cos(16.0*u);
    sc.car[0].scale = float3(1.0 + 0.16*(1.0 - flat), flat, 1.0 + 0.22*(1.0 - flat));
    sc.car[0].pos.y = hit*0.5*sin(bbPi*clamp(u/0.5, 0.0, 1.0));
    sc.car[0].glow = t < 3.9 ? 1.0 : 0.0;
    // Yellow car: stops in the near lane and is punted over the rooftops.
    float kick = t - 3.29;
    sc.car[1] = bbMakeCar(float3(-3.45 + 3.0*pow(max(2.7 - t, 0.0), 2.0), 0.0, 1.02), west, float3(0.92, 0.50, 0.02));
    sc.car[1].glow = 1.0;
    if (kick > 0.0) {
        float2 a = bbSinCos(9.0*kick), b = bbSinCos(5.0*kick);
        float3 ax = west*a.y + float3(0.0, 1.0, 0.0)*a.x, ay = float3(0.0, 1.0, 0.0)*a.y - west*a.x, az = float3(0.0, 0.0, -1.0);
        sc.car[1].ax = ax;
        sc.car[1].ay = ay*b.y + az*b.x;
        sc.car[1].az = az*b.y - ay*b.x;
        sc.car[1].pos = float3(-3.45, 0.8, 1.02) + float3(5.5, 22.0, -24.0)*kick - float3(0.0, 4.9, 0.0)*kick*kick;
        sc.car[1].pivot = 0.8;
        sc.car[1].scale = float3(max(1.0 - smoothstep(1.35, 1.7, kick), 0.02));
        if (kick > 1.7) sc.car[1].pos = float3(0.0, -50.0, 0.0);
    }
    // Parked car at the far kerb hops with every stomp, hazards flashing.
    float near = exp(-abs(sc.m.root.x + 6.4)/7.0);
    sc.car[2] = bbMakeCar(float3(-6.4, t < bbBonkTime ? 0.34*near*sin(bbPi*clamp(beat/0.4, 0.0, 1.0)) : 0.0, -4.62), west, float3(0.05, 0.36, 0.50));
    sc.car[2].glow = -step(0.5, fract(t*2.2))*step(1.2, t)*step(t, 12.0);
    // Two cars cross the overpass every ten seconds and hop at the bonk.
    for (int i = 0; i < 2; i++) {
        float z = -30.0 + 8.0*fmod(t + (i == 0 ? 6.55 : 1.55), 10.0);
        float hop = hit*0.4*sin(bbPi*clamp(u/0.45, 0.0, 1.0))*step(abs(z - 2.0), 14.0);
        sc.car[3 + i] = bbMakeCar(float3(bbBridgeX - 1.15, 5.9 + sc.jolt + hop, z), float3(0.0, 0.0, 1.0), i == 0 ? float3(0.80, 0.80, 0.76) : float3(0.36, 0.10, 0.52));
    }
    for (int i = 0; i < 5; i++) sc.car[i].mid = sc.car[i].pos + sc.car[i].ay*(0.85*sc.car[i].scale.y - sc.car[i].pivot);
}

static float2 bbProject(float3 w, float3 ro, float3 fw, float3 rt, float3 up, thread float &scale) {
    float3 v = w - ro;
    scale = bbFocal/max(dot(v, fw), 0.1);
    return float2(dot(v, rt), dot(v, up))*scale;
}

float3 shade(float2 p, float time, float2 pixel) {
    float t = fmod(max(time, 0.0), bbLoop);
    float px = max(fwidth(p.y), 1e-5);
    BBScene sc;
    bbPrepareScene(t, sc);
    float3 ro = float3(0.0, 2.4 + sc.shake, 14.5);
    float3 target = float3(0.6, 4.0 + 0.4*sc.shake, 0.0);
    float3 fw = normalize(target - ro), rt = normalize(cross(fw, float3(0.0, 1.0, 0.0))), up = cross(rt, fw);
    float3 rd = normalize(fw*bbFocal + rt*p.x + up*p.y);

    // Analytic backdrop: street plane, painted shop fronts, sky.
    float tg = rd.y < -1e-4 ? -ro.y/rd.y : 1e9;
    float tf = rd.z < -1e-4 ? (bbFacadeZ - ro.z)/rd.z : 1e9;
    float3 wf = ro + rd*tf;
    float roof = bbRoof(wf.x);
    int back = 0;
    float tmax = 120.0;
    if (tf < tg && wf.y < roof) { back = 1; tmax = tf; }
    else if (tg < 1e8) { back = 2; tmax = tg; }
    // Nothing solid rises above the overpass traffic except the punted car.
    float ceiling = max(8.3, sc.car[1].pos.y + 3.0);
    float reach = rd.y > 1e-4 ? min(tmax, (ceiling - ro.y)/rd.y) : tmax;

    // Sphere-trace the solid scene. Near misses of the monster are kept so
    // the shag can spill past his silhouette.
    float tt = 0.5, hitT = -1.0, hitId = 0.0;
    float nearD = 1e9, nearT = 0.0, lastFur = 1e9, lastT = 0.0;
    bool falling = false;
    for (int i = 0; i < 120; i++) {
        float fur;
        float2 h = bbMap(ro + rd*tt, sc, true, fur);
        if (h.x < 0.0012*tt) { hitT = tt; hitId = h.y; break; }
        if (falling && fur > lastFur && lastFur < nearD) { nearD = lastFur; nearT = lastT; }
        falling = fur < lastFur;
        lastFur = fur;
        lastT = tt;
        tt += h.x;
        if (tt > reach) break;
    }

    float3 col;
    float dist = tmax;
    if (hitT > 0.0) {
        dist = hitT;
        float3 x = ro + rd*hitT;
        float eps = 0.003 + 0.0008*hitT, height, part;
        float3 n = hitId < 30.0 ? bbMonsterNormal(x, eps, sc.m, part) : bbNormal(x, eps, sc);
        // Surfaces turned from the sun need no shadow ray.
        float clearance;
        float sh = dot(n, bbSun) > -0.15 ? bbShadow(x + n*0.08, sc, clearance) : 0.0;
        float ao = bbOcclusion(x, n, sc);
        if (hitId < 30.0) col = bbShadeMonster(x, n, rd, hitId, sh, ao, sc.m, height);
        else if (hitId < 45.0) col = bbShadeBridge(x, n, rd, sh, ao, sc);
        else col = bbShadeCar(x, n, rd, sh, ao, sc.car[int(hitId - 49.5)]);
    } else if (back == 2) {
        float3 x = ro + rd*tg;
        float fp = tg*px/(bbFocal*max(-rd.y, 0.04));
        float3 alb = bbStreet(x.xz, t, fp);
        float clearance;
        float sh = bbShadow(x + float3(0.0, 0.03, 0.0), sc, clearance);
        float ao = 0.4 + 0.6*clamp(clearance/0.45, 0.0, 1.0);
        col = alb*(bbSunColor*bbSun.y*sh + bbSkyColor*ao);
        col += float3(0.45, 0.60, 0.85)*0.10*pow(1.0 - max(-rd.y, 0.0), 6.0)*ao;
    } else if (back == 1) {
        float3 alb = bbFacade(wf.xy, roof, tf*px/bbFocal);
        float clearance;
        float sh = wf.x > 3.0 && wf.x < 17.0 ? bbShadow(wf + float3(0.0, 0.0, 0.05), sc, clearance) : 1.0;
        col = alb*(bbSunColor*bbSun.z*sh + bbSkyColor*(0.75 + 0.25*smoothstep(0.0, 6.0, wf.y)));
    } else {
        col = bbSky(rd, fmod(max(time, 0.0), 200.0));
    }
    if (back != 0 || hitT > 0.0) col = mix(col, float3(0.42, 0.62, 0.90), 1.0 - exp(-0.0016*dist));

    // Shaggy fringe: strands that reach past the smooth silhouette.
    float gap = nearD/0.8;
    if (gap < 0.5) {
        float3 xf = ro + rd*nearT;
        float id;
        float3 n = bbMonsterNormal(xf, 0.01, sc.m, id);
        float3 base = xf - n*gap;
        float3 local;
        float3 tex = bbFurTex(base, id, sc.m, local);
        float len = bbFurLength(id, local);
        if (len > 0.0) {
            // Strands droop, so a tip seen out here grew from a root higher up.
            float tip;
            float strand = bbFurField(tex + float3(0.0, 0.7*gap, 0.0), tip);
            float reach = len*(0.20 + 0.25*strand + 0.85*tip*(1.0 - 0.6*abs(n.y)));
            float alpha = 1.0 - smoothstep(reach*0.72 - 0.03, reach, gap);
            if (alpha > 0.003) {
                float height;
                float3 fringe = bbShadeMonster(base, n, rd, id, smoothstep(-0.25, 0.35, dot(n, bbSun)), 1.0, sc.m, height);
                col = mix(col, fringe, alpha);
            }
        }
    }

    // Soft exposure roll-off, then flat cartoon overlays in screen space.
    col = 1.0 - exp(-max(col, 0.0)*0.9);
    col = mix(float3(dot(col, float3(0.25, 0.60, 0.15))), col, 1.22);
    float3 enc = sqrt(max(col, 0.0));
    enc = mix(enc, enc*enc*(3.0 - 2.0*enc), 0.45);
    col = enc*enc;
    float aa = px*1.4, scale;
    float u = t - bbBonkTime;
    // Dust kicked up by each stomp.
    if (t < bbBonkTime + 0.6) {
        float k = min(floor(t/bbStepTime), 10.0), age = t - k*bbStepTime;
        float3 at = float3(bbPlant(k, false), 0.25, fmod(k, 2.0) < 0.5 ? -0.95 : 0.95);
        float dust = 0.0;
        for (int j = 0; j < 6; j++) {
            float a = float(j)*1.047 + k;
            float3 w = at + float3(cos(a)*(0.7 + 2.2*age), 0.35*age + 0.2*float(j % 2), sin(a)*(0.5 + 1.4*age));
            float2 d = (p - bbProject(w, ro, fw, rt, up, scale))/(scale*(0.35 + 1.3*age));
            dust += exp(-3.0*dot(d, d));
        }
        col = mix(col, float3(0.60, 0.54, 0.44), min(dust, 1.0)*0.75*pow(max(1.0 - age/0.7, 0.0), 1.5));
    }
    // The punted car twinkles as it leaves.
    float gone = t - 3.29 - 1.62;
    if (gone > 0.0 && gone < 0.5) {
        float3 w = float3(-3.45, 0.8, 1.02) + float3(5.5, 22.0, -24.0)*1.62 - float3(0.0, 4.9, 0.0)*1.62*1.62;
        float2 d = p - bbProject(w, ro, fw, rt, up, scale);
        float size = 0.05*sin(bbPi*gone/0.5);
        col = mix(col, float3(1.0, 0.98, 0.85), 1.0 - smoothstep(-aa, aa, bbStar(d, size, 4.0, 0.22)));
        col += float3(1.0, 0.95, 0.8)*0.5*exp(-length(d)/(size*0.6 + 1e-4));
    }
    if (u > 0.0) {
        float3 brow = bbHeadToWorld(float3(0.0, 1.3, 0.6), sc.m);
        // Impact burst and falling grit where forehead meets concrete.
        if (u < 0.9) {
            float2 d = p - bbProject(float3(bbBridgeX - 2.65, 5.6, 0.2), ro, fw, rt, up, scale);
            float burst = bbStar(bbRot(d, bbSinCos(0.3)), scale*(0.5 + 9.0*min(u, 0.14)), 9.0, 0.5);
            col = mix(col, float3(1.0, 0.93, 0.55), (1.0 - smoothstep(-aa, aa, burst))*(1.0 - smoothstep(0.12, 0.3, u)));
            float grit = 0.0;
            for (int j = 0; j < 5; j++) {
                float fj = float(j);
                float3 w = float3(bbBridgeX - 2.9 - 0.25*fj*u, 5.2 - 2.6*u*u - 0.4*fj*u, -0.8 + 0.45*fj);
                float2 g = (p - bbProject(w, ro, fw, rt, up, scale))/(scale*(0.3 + 0.9*u));
                grit += exp(-3.0*dot(g, g));
            }
            col = mix(col, float3(0.62, 0.60, 0.56), min(grit, 1.0)*0.7*(1.0 - u/0.9));
        }
        // Dizzy stars circle his head until the giggles take over.
        float dizzy = smoothstep(0.1, 0.25, u)*(1.0 - smoothstep(1.3, 1.7, u));
        if (dizzy > 0.0) {
            for (int j = 0; j < 4; j++) {
                float a = 5.5*u + float(j)*bbTau/4.0;
                float3 w = brow + float3(1.25*cos(a), 0.95 + 0.12*sin(2.0*a), 1.25*sin(a));
                float2 d = p - bbProject(w, ro, fw, rt, up, scale);
                float star = bbStar(bbRot(d, bbSinCos(3.0*u + float(j))), scale*0.30, 5.0, 0.45);
                col = mix(col, float3(0.10, 0.07, 0.02), dizzy*(1.0 - smoothstep(-aa, aa, star - scale*0.05)));
                col = mix(col, float3(1.0, 0.80, 0.10), dizzy*(1.0 - smoothstep(-aa, aa, star)));
            }
        }
        // Comic "HA"s float up beside him while he laughs.
        float lt = t - (bbBonkTime + 1.5);
        if (lt > 0.0 && t < bbSneakTime - 0.6) {
            float2 head = bbProject(brow, ro, fw, rt, up, scale);
            for (int j = 0; j < 3; j++) {
                float fj = float(j);
                float life = fract(lt/1.2 - fj/3.0);
                if (lt < life*1.2) continue;
                float2 at = head + float2(-0.15 - 0.03*fmod(fj, 2.0) + 0.012*sin(7.0*life + fj), 0.02 + 0.08*fj + 0.04*life);
                float size = 0.030*(1.0 + 0.12*fj)*(0.4 + 0.6*smoothstep(0.0, 0.08, life) + 0.35*bbImpact(life*0.4));
                float2 q = bbRot(p - at, bbSinCos(-0.20 + 0.16*fj + 0.08*sin(9.0*life)))/size;
                float d = bbHa(q)*size;
                float fade = smoothstep(0.0, 0.05, life)*(1.0 - smoothstep(0.72, 0.95, life));
                col = mix(col, float3(0.09, 0.03, 0.12), fade*(1.0 - smoothstep(-aa, aa, d - 0.0045)));
                col = mix(col, float3(1.0, 0.95, 0.80), fade*(1.0 - smoothstep(-aa, aa, d)));
            }
        }
    }
    col += (hash21(pixel) - 0.5)/420.0;
    return max(col, 0.0);
}
