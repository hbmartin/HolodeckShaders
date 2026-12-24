// Grand Tour — original Holodeck scene: a ray-traced tour of the solar system.
// Orbits use the J2000 mean elements published in JPL's "Approximate Positions
// of the Planets" (a, e, inclination, node, perihelion, mean longitude), solved
// in closed form with Kepler's equation. Time zero is 1 January 2000 and one
// Earth year lasts 20 seconds. The scene loops every 6600 seconds (330 years):
// each planet completes a whole number of orbits per loop, which keeps every
// period within 2% of its true ratio.
// Deliberate departures from reality, so that everything stays visible:
// heliocentric distance is shown as sqrt(AU), radii scale as radius^0.4, the
// Sun is shrunk further, and spins and moon periods are slowed.
// World space: the ecliptic is the XZ plane, +Y is ecliptic north, the Sun sits
// at the origin. Surfaces return linear light for the sRGB target.
// The clickpad swings and tilts the camera. Play/Pause launches a comet on a
// parabolic orbit (Barker's equation) whose approach follows the thumb, and
// the camera pulls back to watch it round the Sun.
// Ray-sphere and halo forms follow the library's sphere-shell recipe, the
// seamless sphere noise and continent outlines follow Moonbound Mischief, and
// the stars follow layered-stars; all are original Holodeck work. Uses the
// canonical common.metal hash and value noise. No external code or images.

// Matches the MetalShaderRuntime fragment buffer 1.
struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

constant float gtTau = 6.28318530718;
constant float gtLoop = 6600.0;
constant float gtFocal = 1.5;
constant float gtSunRadius = 0.16;
constant float gtShotLength = 27.5;
constant float gtCometSpan = 19.74;

// Unit vectors toward perihelion (P), a quarter orbit later (Q) and along the
// orbit normal (N) for Mercury…Neptune, in world space.
constant float3 gtOrbitP[8] = {
    float3(0.21987, 0.05936, -0.97372),
    float3(-0.66256, 0.04846, -0.74744),
    float3(-0.22389, 0.00000, -0.97461),
    float3(0.91356, -0.03095, 0.40551),
    float3(0.96689, -0.02270, -0.25419),
    float3(-0.04565, -0.01559, -0.99884),
    float3(-0.98748, 0.01339, -0.15720),
    float3(0.70719, -0.03084, -0.70635)
};
constant float3 gtOrbitQ[8] = {
    float3(-0.97127, 0.10653, -0.21282),
    float3(-0.74679, 0.03403, 0.66419),
    float3(-0.97461, 0.00000, 0.22389),
    float3(0.40595, 0.00917, -0.91385),
    float3(-0.25422, 0.00169, -0.96714),
    float3(-0.99817, 0.04048, 0.04499),
    float3(-0.15723, -0.00163, 0.98756),
    float3(-0.70665, 0.00171, -0.70756)
};
constant float3 gtOrbitN[8] = {
    float3(0.09110, 0.99254, 0.08108),
    float3(0.05762, 0.99825, 0.01364),
    float3(0.00000, 1.00000, 0.00000),
    float3(0.02457, 0.99948, 0.02094),
    float3(0.02238, 0.99974, -0.00414),
    float3(0.03973, 0.99906, -0.01741),
    float3(0.01296, 0.99991, 0.00371),
    float3(0.02303, 0.99952, -0.02058)
};
constant float gtSemiMajor[8] = {0.38710, 0.72334, 1.00000, 1.52371, 5.20289, 9.53668, 19.18916, 30.06992};
constant float gtEcc[8] = {0.20564, 0.00678, 0.01671, 0.09339, 0.04839, 0.05386, 0.04726, 0.00859};
// Mean anomaly at time zero, in revolutions.
constant float gtPhase0[8] = {0.48553, 0.13994, 0.99313, 0.05386, 0.05463, 0.88154, 0.39523, 0.72199};
constant float gtOrbitsPerLoop[8] = {1370.0, 536.0, 330.0, 175.0, 28.0, 11.0, 4.0, 2.0};
constant float3 gtTint[8] = {
    float3(0.55, 0.50, 0.45), float3(0.85, 0.62, 0.25), float3(0.20, 0.50, 1.00), float3(1.00, 0.30, 0.12),
    float3(0.85, 0.55, 0.30), float3(0.85, 0.70, 0.35), float3(0.25, 0.80, 0.85), float3(0.22, 0.38, 1.00)
};

// Rotation poles (IAU north) with an equatorial basis; entry 8 is the plain
// world frame used by the moons.
constant float3 gtAxis[9] = {
    float3(0.09139, 0.99246, 0.08169),
    float3(0.01869, 0.99977, -0.01087),
    float3(0.00000, 0.91748, -0.39778),
    float3(0.44611, 0.89326, 0.05548),
    float3(-0.01457, 0.99926, 0.03573),
    float3(0.08544, 0.88254, -0.46241),
    float3(-0.21201, 0.13428, 0.96800),
    float3(0.35588, 0.88273, 0.30681),
    float3(0.00000, 1.00000, 0.00000)
};
constant float3 gtAxisU[9] = {
    float3(0.99582, -0.09108, -0.00750),
    float3(0.99983, -0.01869, 0.00020),
    float3(1.00000, 0.00000, 0.00000),
    float3(0.89498, -0.44525, -0.02765),
    float3(0.99989, 0.01456, 0.00052),
    float3(0.99634, -0.07568, 0.03965),
    float3(0.97727, 0.02913, 0.21000),
    float3(0.93453, -0.33616, -0.11684),
    float3(1.00000, 0.00000, 0.00000)
};
constant float3 gtAxisV[9] = {
    float3(0.00000, -0.08204, 0.99663),
    float3(0.00000, 0.01087, 0.99994),
    float3(0.00000, 0.39778, 0.91748),
    float3(0.00000, -0.06199, 0.99808),
    float3(0.00000, -0.03574, 0.99936),
    float3(0.00000, 0.46411, 0.88578),
    float3(0.00000, -0.99052, 0.13740),
    float3(0.00000, -0.32830, 0.94457),
    float3(0.00000, 0.00000, 1.00000)
};
// Turns per loop; Venus and Uranus spin backwards.
constant float gtSpinsPerLoop[8] = {264.0, -110.0, 220.0, 213.0, 367.0, 330.0, -220.0, 236.0};

// Bodies: 0 Sun, 1…8 planets, 9 Moon, 10…13 Io, Europa, Ganymede, Callisto, 14 Titan.
constant float gtBodyRadius[15] = {
    0.16, 0.0204, 0.0294, 0.0300, 0.0233, 0.0789, 0.0737, 0.0523, 0.0516,
    0.0082, 0.0060, 0.0054, 0.0076, 0.0072, 0.0080
};
constant float3 gtFlat[15] = {
    float3(1.0, 0.7, 0.3), float3(0.23, 0.215, 0.20), float3(0.62, 0.50, 0.27), float3(0.15, 0.22, 0.36),
    float3(0.45, 0.20, 0.09), float3(0.50, 0.38, 0.24), float3(0.62, 0.50, 0.30), float3(0.30, 0.56, 0.62),
    float3(0.045, 0.12, 0.50), float3(0.15, 0.15, 0.15), float3(0.55, 0.45, 0.10), float3(0.50, 0.45, 0.36),
    float3(0.26, 0.23, 0.19), float3(0.11, 0.095, 0.08), float3(0.55, 0.30, 0.06)
};
// Limb glow of each planet's atmosphere, Mercury…Neptune.
constant float3 gtAtmosphere[8] = {
    float3(0.0), float3(0.45, 0.36, 0.20), float3(0.16, 0.38, 0.95), float3(0.11, 0.06, 0.035),
    float3(0.14, 0.11, 0.08), float3(0.16, 0.13, 0.08), float3(0.12, 0.30, 0.34), float3(0.07, 0.15, 0.45)
};

// Moons orbit in their planet's equatorial plane (the Moon 5° off the ecliptic).
constant int gtMoonParent[6] = {3, 5, 5, 5, 5, 6};
constant float gtMoonDistance[6] = {0.085, 0.125, 0.165, 0.215, 0.290, 0.250};
// Io, Europa and Ganymede keep their 4:2:1 resonance.
constant float gtMoonOrbits[6] = {275.0, 328.0, 164.0, 82.0, 35.0, 150.0};
constant float gtMoonPhase0[6] = {0.10, 0.00, 0.35, 0.70, 0.20, 0.55};
constant float3 gtMoonU[6] = {
    float3(0.99764, -0.06858, -0.00397),
    float3(0.99989, 0.01456, 0.00052),
    float3(0.99989, 0.01456, 0.00052),
    float3(0.99989, 0.01456, 0.00052),
    float3(0.99989, 0.01456, 0.00052),
    float3(0.99634, -0.07568, 0.03965)
};
constant float3 gtMoonV[6] = {
    float3(0.00000, 0.05778, -0.99833),
    float3(0.00000, 0.03574, -0.99936),
    float3(0.00000, 0.03574, -0.99936),
    float3(0.00000, 0.03574, -0.99936),
    float3(0.00000, 0.03574, -0.99936),
    float3(0.00000, -0.46411, -0.88578)
};

// The director's twelve shots. Body -1 keeps the Sun in the centre and takes
// its distance in world units; a planet index takes it in planet radii.
// Tracking shots measure azimuth from the sunward direction, so the lit side
// stays in view; the others hold a fixed direction and watch the phases turn.
// Mercury laps the Sun every 4.8 seconds, so its shot looks down from above.
constant int gtShotBody[12] = {-1, 2, 4, -1, 5, 3, -1, 1, -1, 7, 6, 0};
constant float gtShotDistance[12] = {10.5, 6.5, 6.2, 3.7, 8.6, 5.6, 1.0, 5.6, 14.0, 5.8, 7.2, 8.5};
constant float gtShotElevation[12] = {0.48, 0.26, 0.20, 0.66, 0.23, 0.28, 0.22, 0.30, 1.05, 0.30, 0.34, 0.95};
constant float gtShotAzimuth[12] = {0.9, 2.2, 0.85, 3.6, 0.80, -0.75, 1.9, 4.4, 5.4, 0.9, -0.85, 0.6};
constant float gtShotRate[12] = {0.012, 0.018, 0.014, -0.014, 0.012, 0.016, 0.020, -0.016, 0.010, 0.012, 0.014, 0.018};
constant float gtShotTrack[12] = {0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0};
constant float2 gtShotShift[12] = {
    float2(0.0, 0.0), float2(-0.16, 0.0), float2(0.14, 0.0), float2(0.0, 0.02),
    float2(0.0, 0.0), float2(0.15, 0.0), float2(-0.22, 0.0), float2(0.16, 0.0),
    float2(0.0, 0.0), float2(-0.15, 0.0), float2(0.10, 0.0), float2(0.0, 0.0)
};

struct GTSystem {
    float3 center[15];
    float2 orbitDir[8];   // each planet's unit direction in its own (P, Q) plane
    float moonPhase[6];   // radians
};

struct GTPose {
    float3 focus;
    float3 dir;           // from the focus toward the camera
    float dist;
    float2 shift;
};

static float2 gtRot(float2 v, float a) {
    float c = cos(a), s = sin(a);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Seamless value noise on the sphere: two canonical noise2 slices blended
// along z, so there is no longitude seam or polar pinch. Returns 0…1.
static float gtNoise3(float3 p) {
    float z = floor(p.z), f = p.z - z;
    f = f * f * (3.0 - 2.0 * f);
    float2 q = p.xy + float2(37.0, 113.0) * z;
    return mix(noise2(q), noise2(q + float2(37.0, 113.0)), f);
}

static float gtFbm3(float3 p, int octaves) {
    float value = 0.0, weight = 0.5;
    for (int i = 0; i < octaves; ++i) {
        value += weight * gtNoise3(p);
        p = p.yzx * 2.03 + float3(5.7, 9.2, 13.1);
        weight *= 0.5;
    }
    return value;
}

// Impact bowls with raised rims from a jittered 3D lattice cut by the sphere.
// Returns height in lattice units and its gradient for relief shading.
static float gtCraters(float3 p, thread float3 &grad) {
    float3 base = floor(p - 0.5);
    float height = 0.0;
    grad = float3(0.0);
    for (int k = 0; k < 8; ++k) {
        float3 id = base + float3(float(k & 1), float((k >> 1) & 1), float(k >> 2));
        float2 key = id.xy + id.z * float2(37.0, 113.0);
        float3 c = id + 0.5 + 0.56 * (float3(hash21(key + 1.7), hash21(key + 17.1), hash21(key + 43.7)) - 0.5);
        float rad = 0.14 + 0.24 * hash21(key + 71.3);
        float3 d = p - c;
        float len = length(d);
        float r = len / rad;
        if (r > 1.6) continue;
        float inside = max(1.0 - r * r, 0.0);
        float rim = exp(-(r - 1.0) * (r - 1.0) * 45.0);
        float fall = 1.0 - smoothstep(1.2, 1.6, r);
        height += rad * (0.35 * rim - 0.9 * inside * inside) * fall;
        grad += d / max(len, 1e-4) * (3.6 * r * inside - 31.5 * (r - 1.0) * rim) * fall;
    }
    return height;
}

// 1 where the point x sees the Sun past a sphere, 0 in its shadow.
static float gtSphereShadow(float3 x, float3 toSun, float3 center, float radius, float soft) {
    float3 oc = center - x;
    float along = dot(oc, toSun);
    if (along <= 0.0) return 1.0;
    float miss = length(oc - toSun * along);
    return smoothstep(radius * (1.0 - soft), radius * (1.0 + soft), miss);
}

// One planet from Kepler's equation. dir receives its unit direction in its
// own (P, Q) plane. Distance is compressed to sqrt(AU) along the same line.
static float3 gtPlanet(int i, float t, thread float2 &dir) {
    float e = gtEcc[i];
    float M = gtTau * fract(t * (gtOrbitsPerLoop[i] / gtLoop) + gtPhase0[i]);
    float E = M + e * sin(M);
    for (int k = 0; k < 2; ++k) E -= (E - e * sin(E) - M) / (1.0 - e * cos(E));
    float2 q = gtSemiMajor[i] * float2(cos(E) - e, sqrt(1.0 - e * e) * sin(E));
    float r = length(q);
    dir = q / r;
    return (gtOrbitP[i] * q.x + gtOrbitQ[i] * q.y) / sqrt(r);
}

static float3 gtMoon(int m, float t, float3 parent, thread float &phase) {
    phase = gtTau * fract(t * (gtMoonOrbits[m] / gtLoop) + gtMoonPhase0[m]);
    return parent + gtMoonDistance[m] * (gtMoonU[m] * cos(phase) + gtMoonV[m] * sin(phase));
}

// Every body is written with a fixed index, here and wherever the system is
// read, so the compiler keeps the whole state in registers. A loop over the
// bodies late in the scene measured about 7 ms slower per 4K frame.
static void gtSolve(float t, thread GTSystem &sys) {
    sys.center[0] = float3(0.0);
    sys.center[1] = gtPlanet(0, t, sys.orbitDir[0]);
    sys.center[2] = gtPlanet(1, t, sys.orbitDir[1]);
    sys.center[3] = gtPlanet(2, t, sys.orbitDir[2]);
    sys.center[4] = gtPlanet(3, t, sys.orbitDir[3]);
    sys.center[5] = gtPlanet(4, t, sys.orbitDir[4]);
    sys.center[6] = gtPlanet(5, t, sys.orbitDir[5]);
    sys.center[7] = gtPlanet(6, t, sys.orbitDir[6]);
    sys.center[8] = gtPlanet(7, t, sys.orbitDir[7]);
    sys.center[9] = gtMoon(0, t, sys.center[3], sys.moonPhase[0]);
    sys.center[10] = gtMoon(1, t, sys.center[5], sys.moonPhase[1]);
    sys.center[11] = gtMoon(2, t, sys.center[5], sys.moonPhase[2]);
    sys.center[12] = gtMoon(3, t, sys.center[5], sys.moonPhase[3]);
    sys.center[13] = gtMoon(4, t, sys.center[5], sys.moonPhase[4]);
    sys.center[14] = gtMoon(5, t, sys.center[6], sys.moonPhase[5]);
}

static float3 gtPlanetCenter(thread const GTSystem &sys, int planet) {
    float3 c = sys.center[1];
    c = planet == 1 ? sys.center[2] : c;
    c = planet == 2 ? sys.center[3] : c;
    c = planet == 3 ? sys.center[4] : c;
    c = planet == 4 ? sys.center[5] : c;
    c = planet == 5 ? sys.center[6] : c;
    c = planet == 6 ? sys.center[7] : c;
    c = planet == 7 ? sys.center[8] : c;
    return c;
}

static GTPose gtShotPose(int shot, float tau, thread const GTSystem &sys) {
    GTPose pose;
    int body = gtShotBody[shot];
    float dist = gtShotDistance[shot] * (1.0 - 0.004 * tau);
    float2 base = float2(1.0, 0.0);
    pose.focus = float3(0.0);
    if (body >= 0) {
        pose.focus = gtPlanetCenter(sys, body);
        dist *= gtBodyRadius[body + 1];
        if (gtShotTrack[shot] > 0.5) base = -normalize(pose.focus.xz);
    }
    float2 heading = gtRot(base, gtShotAzimuth[shot] + gtShotRate[shot] * tau);
    float elevation = gtShotElevation[shot];
    pose.dir = float3(heading.x * cos(elevation), sin(elevation), heading.y * cos(elevation));
    pose.dist = dist;
    pose.shift = gtShotShift[shot];
    return pose;
}

// --- Surfaces ---------------------------------------------------------------

// Photosphere as emitted light. The boiling comes from two samples that drift
// radially through the noise and cross-fade, so it repeats every 44 seconds.
static float3 gtSunSurface(float3 n, float3 rd, float t, float px) {
    float mu = max(dot(n, -rd), 0.0);
    float cells = 0.5, spots = 0.0;
    if (px > 5.0) {
        float3 q = n;
        q.xz = gtRot(q.xz, -gtTau * fract(t * (110.0 / gtLoop)));
        float phase = fract(t / 44.0), phase2 = fract(phase + 0.5);
        float w = abs(2.0 * phase - 1.0);
        float a = gtFbm3(q * (7.0 + 1.5 * phase) + 3.0, 4);
        float b = gtFbm3(q * (7.0 + 1.5 * phase2) + 17.0, 4);
        cells = 0.47 + (mix(a, b, w) - 0.47) / sqrt(w * w + (1.0 - w) * (1.0 - w));
        cells += 0.22 * (gtNoise3(q * 46.0) - 0.5);
        spots = smoothstep(0.80, 0.92, gtNoise3(q * 15.0 + 40.0)) * smoothstep(0.52, 0.62, gtNoise3(q * 3.0 + 9.0))
            * (1.0 - smoothstep(0.25, 0.55, abs(q.y)));
    }
    float heat = smoothstep(0.22, 0.74, cells);
    float3 color = mix(float3(1.0, 0.30, 0.04), float3(1.0, 0.80, 0.42), heat);
    color *= (0.62 + 0.85 * cells) * (1.0 - 0.85 * spots);
    float limb = 0.28 + 0.72 * pow(mu, 0.55);
    color *= mix(float3(1.0, 0.50, 0.20), float3(1.0), sqrt(mu));
    return color * limb * 4.2;
}

static float gtLandEllipse(float2 uv, float2 center, float2 radius) {
    float2 delta = uv - center;
    delta.x -= gtTau * floor(delta.x / gtTau + 0.5);
    return (length(delta / radius) - 1.0) * min(radius.x, radius.y);
}

// Approximate continents in (longitude, latitude), coastlines broken by noise.
static float gtEarthLand(float2 uv, float rough) {
    float d = gtLandEllipse(uv, float2(0.22, 0.05), float2(0.36, 0.51));      // Africa
    d = min(d, gtLandEllipse(uv, float2(0.40, -0.44), float2(0.20, 0.27)));
    d = min(d, gtLandEllipse(uv, float2(0.24, 0.76), float2(0.54, 0.22)));     // Europe
    d = min(d, gtLandEllipse(uv, float2(1.10, 0.76), float2(0.86, 0.43)));     // Asia
    d = min(d, gtLandEllipse(uv, float2(0.99, 0.30), float2(0.16, 0.31)));     // India
    d = min(d, gtLandEllipse(uv, float2(-1.65, 0.72), float2(0.58, 0.43)));    // North America
    d = min(d, gtLandEllipse(uv, float2(-1.48, 0.30), float2(0.24, 0.30)));
    d = min(d, gtLandEllipse(uv, float2(-1.10, -0.39), float2(0.24, 0.59)));   // South America
    d = min(d, gtLandEllipse(uv, float2(-0.73, 1.18), float2(0.21, 0.25)));    // Greenland
    d = min(d, gtLandEllipse(uv, float2(2.14, -0.46), float2(0.36, 0.24)));    // Australia
    d += 0.16 * (rough - 0.47);
    return 1.0 - smoothstep(-0.012, 0.012, d);
}

// Optical depth across Saturn's rings. rho is in Saturn radii and blur is the
// width of one pixel in the same unit.
static float gtSaturnRings(float rho, float blur) {
    float e = 0.004 + blur;
    float cRing = smoothstep(1.235 - e, 1.245 + e, rho) * (1.0 - smoothstep(1.520 - e, 1.530 + e, rho));
    float bRing = smoothstep(1.520 - e, 1.535 + e, rho) * (1.0 - smoothstep(1.945 - e, 1.955 + e, rho));
    float gap = smoothstep(1.950 - e, 1.960 + e, rho) * (1.0 - smoothstep(2.020 - e, 2.030 + e, rho));
    float aRing = smoothstep(2.022 - e, 2.032 + e, rho) * (1.0 - smoothstep(2.262 - e, 2.270 + e, rho));
    float w = 0.004 + blur;
    float encke = 1.0 - 0.8 * exp(-(rho - 2.214) * (rho - 2.214) / (w * w)) * (0.004 / w);
    float fRing = 0.22 * exp(-(rho - 2.326) * (rho - 2.326) / (w * w)) * (0.004 / w);
    float depth = cRing * (0.07 + 0.16 * saturate((rho - 1.24) / 0.29))
        + bRing * (0.75 + 0.55 * smoothstep(1.60, 1.90, rho))
        + gap * 0.05 + aRing * 0.50 * encke + fRing;
    float ringlets = (noise2(float2(rho * 70.0, 4.3)) - 0.5) / (1.0 + blur * 60.0)
        + 0.6 * (noise2(float2(rho * 330.0, 8.1)) - 0.5) / (1.0 + blur * 300.0);
    return max(depth * (1.0 + 0.9 * ringlets), 0.0);
}

// The thin dark rings of Uranus, as opacity.
static float gtUranusRings(float rho, float blur) {
    const float radius[5] = {1.64, 1.75, 1.79, 1.86, 2.00};
    const float width[5] = {0.006, 0.004, 0.004, 0.005, 0.012};
    const float amount[5] = {0.15, 0.18, 0.18, 0.18, 0.50};
    float depth = 0.0;
    for (int i = 0; i < 5; ++i) {
        float w = width[i] + blur;
        float x = (rho - radius[i]) / w;
        depth += amount[i] * exp(-x * x) * width[i] / w;
    }
    return depth;
}

// A vector from world space into a body's spinning frame; spin is (cos, sin).
static float3 gtToBody(int frame, float3 v, float2 spin) {
    float3 l = float3(dot(v, gtAxisU[frame]), dot(v, gtAxis[frame]), dot(v, gtAxisV[frame]));
    return float3(l.x * spin.x - l.z * spin.y, l.y, l.z * spin.x + l.x * spin.y);
}

// Lit colour of body at world point x with unit normal n. px is the body's
// radius in pixels and gates surface detail.
static float3 gtShadeBody(int body, float3 x, float3 n, float3 rd, float t, float px, thread const GTSystem &sys) {
    if (body == 0) return gtSunSurface(n, rd, t, px);
    float3 sunward = normalize(-x);
    int frame = body <= 8 ? body - 1 : 8;
    float turn = body == 9 ? sys.moonPhase[0] : body == 10 ? sys.moonPhase[1] : body == 11 ? sys.moonPhase[2]
        : body == 12 ? sys.moonPhase[3] : body == 13 ? sys.moonPhase[4] : sys.moonPhase[5];
    if (body <= 8) turn = gtTau * fract(t * (abs(gtSpinsPerLoop[body - 1]) / gtLoop)) * sign(gtSpinsPerLoop[body - 1]);
    float2 spin = float2(cos(turn), sin(turn));
    float3 q = gtToBody(frame, n, spin);
    float3 L = gtToBody(frame, sunward, spin);
    float3 V = gtToBody(frame, -rd, spin);
    float3 normal = q;
    float detail = smoothstep(3.0, 10.0, px);
    float3 albedo = gtFlat[body];
    float3 glow = float3(0.0), rim = float3(0.0);
    float wrap = 0.0, gloss = 0.0, limbDark = 0.0, shadow = 1.0;

    if (body == 1) {                                   // Mercury
        if (detail > 0.0) {
            float3 g1, g2;
            float h = gtCraters(q * 4.5, g1) + 0.6 * gtCraters(q * 11.0 + 3.7, g2);
            float m = gtFbm3(q * 5.0 + 2.0, 4);
            albedo = float3(0.23, 0.215, 0.20) * (0.60 + 0.80 * m + 0.9 * h);
            float3 g = g1 + g2;
            normal = normalize(q - detail * 0.30 * (g - q * dot(g, q)));
        }
    } else if (body == 2) {                            // Venus
        if (detail > 0.0) {
            float warp = gtFbm3(q * float3(2.4, 5.5, 2.4) + 1.0, 4);
            float3 s = float3(q.x * 1.8, q.y * 7.5 + 3.0 * warp + 1.6 * abs(q.x), q.z * 1.8);
            float bands = gtFbm3(s + 4.0, 4);
            albedo = mix(float3(0.42, 0.28, 0.10), float3(0.78, 0.66, 0.40), smoothstep(0.30, 0.70, bands));
        }
        wrap = 0.22;
        rim = float3(0.50, 0.40, 0.22);
        limbDark = 0.5;
    } else if (body == 3) {                            // Earth
        if (detail > 0.0) {
            float2 uv = float2(atan2(q.x, q.z), asin(clamp(q.y, -1.0, 1.0)));
            float terrain = gtFbm3(q * 9.0 + 1.3, 4);
            float land = gtEarthLand(uv, terrain);
            float north = (uv.y - 0.40) / 0.22, south = (uv.y + 0.42) / 0.16;
            float dry = saturate(exp(-north * north) + 0.8 * exp(-south * south));
            float3 landColor = mix(float3(0.030, 0.085, 0.025), float3(0.32, 0.23, 0.11),
                                   saturate(dry * (0.45 + 1.1 * terrain)));
            landColor *= 0.70 + 0.60 * terrain;
            float3 sea = mix(float3(0.004, 0.020, 0.080), float3(0.008, 0.050, 0.130), terrain);
            albedo = mix(sea, landColor, land);
            float ice = smoothstep(0.90, 0.95, abs(q.y) + 0.08 * (terrain - 0.5));
            albedo = mix(albedo, float3(0.62, 0.68, 0.74), ice);
            // Weather drifts past the ground once every 330 seconds.
            float3 cq = q;
            cq.xz = gtRot(cq.xz, gtTau * fract(t * (20.0 / gtLoop)));
            float broad = gtFbm3(cq * float3(3.4, 5.0, 3.4) + float3(4.0, 8.0, -3.0), 5);
            float wisps = gtFbm3(cq * 19.0 + float3(12.0, -7.0, 3.0), 3);
            float cloud = 1.0 - exp(-2.2 * smoothstep(0.50, 0.68, broad + 0.20 * (wisps - 0.48)));
            gloss = 0.35 * (1.0 - land) * (1.0 - cloud) * (1.0 - ice);
            float towns = smoothstep(0.52, 0.68, gtFbm3(q * 52.0 + 9.0, 3))
                * smoothstep(0.42, 0.58, gtFbm3(q * 6.0 + 21.0, 3));
            glow = float3(1.0, 0.58, 0.20) * 0.7 * towns * land * (1.0 - cloud) * (1.0 - ice) * (1.0 - 0.7 * dry);
            albedo = mix(albedo, float3(0.72, 0.76, 0.80), cloud);
        }
        wrap = 0.12;
        rim = float3(0.10, 0.28, 0.75);
        shadow = mix(1.0, gtSphereShadow(x, sunward, sys.center[9], gtBodyRadius[9], 0.7), 0.85);
    } else if (body == 4) {                            // Mars
        if (detail > 0.0) {
            float m = gtFbm3(q * 3.0 + 5.0, 5);
            float fine = gtFbm3(q * 14.0, 3);
            albedo = mix(float3(0.34, 0.13, 0.05), float3(0.56, 0.27, 0.12), smoothstep(0.35, 0.65, m));
            float dark = smoothstep(0.50, 0.60, gtFbm3(q * 2.2 + float3(9.0, 1.0, 4.0), 4));
            albedo = mix(albedo, float3(0.13, 0.07, 0.045), 0.75 * dark * (1.0 - smoothstep(0.3, 0.8, abs(q.y))));
            albedo *= 0.78 + 0.44 * fine;
            float caps = smoothstep(0.90, 0.94, q.y + 0.05 * (fine - 0.5))
                + smoothstep(0.94, 0.97, -q.y + 0.04 * (fine - 0.5));
            albedo = mix(albedo, float3(0.66, 0.66, 0.68), saturate(caps));
            float3 g;
            float h = gtCraters(q * 7.0 + 2.2, g);
            albedo *= 1.0 + 1.2 * h;
            normal = normalize(q - detail * 0.12 * (g - q * dot(g, q)));
        }
        wrap = 0.04;
        rim = float3(0.16, 0.085, 0.045);
    } else if (body == 5 || body == 6) {               // Jupiter, Saturn
        bool jupiter = body == 5;
        if (detail > 0.0) {
            float turbulence = gtFbm3(q * float3(4.0, 12.0, 4.0) + 3.0, 4) - 0.47;
            // The Great Red Spot sits 22° south; the belts bow around it.
            const float3 spotCenter = float3(0.0, -0.3746, 0.9272);
            float2 sp = float2(q.x / 0.24, dot(q, float3(0.0, 0.9272, 0.3746)) / 0.12);
            float spotRadius = length(sp);
            float facing = jupiter ? step(0.0, dot(q, spotCenter)) : 0.0;
            float lat = q.y + (jupiter ? 0.050 : 0.022) * turbulence
                - 0.045 * sp.y * exp(-spotRadius * spotRadius * 0.55) * facing;
            float belts = noise2(float2(lat * 8.5 + (jupiter ? 30.0 : 55.0), 3.7));
            float fine = noise2(float2(lat * 36.0, 9.1));
            float zone = smoothstep(0.36, 0.60, belts + 0.22 * (fine - 0.5));
            float curl = gtFbm3(q * float3(10.0, 34.0, 10.0) + 8.0, 3);
            if (jupiter) {
                float3 belt = mix(float3(0.28, 0.12, 0.05), float3(0.40, 0.22, 0.11), fine);
                float3 bright = mix(float3(0.60, 0.48, 0.31), float3(0.68, 0.60, 0.46), fine);
                albedo = mix(belt, bright, zone);
                albedo = mix(albedo, float3(0.27, 0.28, 0.30), smoothstep(0.70, 0.96, abs(q.y)));
                albedo *= 0.78 + 0.46 * curl;
                float spot = (1.0 - smoothstep(0.55, 1.0, spotRadius)) * facing;
                float swirl = 0.5 + 0.5 * sin(atan2(sp.y, sp.x) * 2.0 + spotRadius * 9.0 + turbulence * 6.0);
                albedo = mix(albedo, float3(0.48, 0.12, 0.04) * (0.8 + 0.3 * swirl), 0.92 * spot);
            } else {
                albedo = mix(float3(0.50, 0.36, 0.17), float3(0.70, 0.58, 0.36), zone);
                albedo = mix(albedo, float3(0.36, 0.34, 0.25), smoothstep(0.72, 0.97, abs(q.y)));
                albedo *= 0.90 + 0.20 * curl;
            }
        }
        wrap = 0.06;
        limbDark = 0.8;
        rim = jupiter ? float3(0.10, 0.08, 0.06) : float3(0.12, 0.10, 0.06);
        if (jupiter) {
            shadow = gtSphereShadow(x, sunward, sys.center[10], gtBodyRadius[10], 0.25)
                * gtSphereShadow(x, sunward, sys.center[11], gtBodyRadius[11], 0.25)
                * gtSphereShadow(x, sunward, sys.center[12], gtBodyRadius[12], 0.25)
                * gtSphereShadow(x, sunward, sys.center[13], gtBodyRadius[13], 0.25);
        } else {
            // Sunlight crossing the ring plane on its way to the cloud tops.
            float3 axis = gtAxis[5];
            float slope = dot(sunward, axis);
            float reach = -dot(x - sys.center[6], axis) / (abs(slope) > 1e-4 ? slope : 1e-4);
            if (reach > 0.0) {
                float rho = length(x + sunward * reach - sys.center[6]) / gtBodyRadius[6];
                if (rho > 1.2 && rho < 2.4) shadow *= exp(-1.7 * gtSaturnRings(rho, 0.012));
            }
        }
    } else if (body == 7) {                            // Uranus
        if (detail > 0.0) {
            float bands = noise2(float2(q.y * 6.0 + 12.0, 5.2));
            albedo = float3(0.27, 0.53, 0.60) * (0.92 + 0.14 * bands);
            albedo = mix(albedo, float3(0.42, 0.64, 0.66), smoothstep(0.35, 0.95, q.y));
        }
        wrap = 0.10;
        limbDark = 0.9;
        rim = float3(0.10, 0.24, 0.28);
    } else if (body == 8) {                            // Neptune
        if (detail > 0.0) {
            float bands = noise2(float2(q.y * 7.0 + 40.0, 6.6));
            albedo = mix(float3(0.030, 0.085, 0.40), float3(0.055, 0.15, 0.56), bands);
            float2 sp = float2(q.x / 0.24, dot(q, float3(0.0, 0.9397, 0.3420)) / 0.12);
            float spot = (1.0 - smoothstep(0.5, 1.0, length(sp))) * step(0.0, q.z);
            albedo = mix(albedo, float3(0.015, 0.04, 0.22), 0.8 * spot);
            float streaks = smoothstep(0.60, 0.74, gtFbm3(q * float3(3.0, 17.0, 3.0) + 5.0, 4));
            float lanes = exp(-pow((q.y + 0.30) / 0.10, 2.0)) + exp(-pow((q.y - 0.42) / 0.07, 2.0));
            albedo = mix(albedo, float3(0.55, 0.66, 0.80), 0.85 * streaks * saturate(lanes));
        }
        wrap = 0.10;
        limbDark = 0.9;
        rim = float3(0.05, 0.12, 0.40);
    } else if (body == 9) {                            // Moon
        if (detail > 0.0) {
            float3 g1, g2;
            float h = gtCraters(q * 4.0 + 1.3, g1) + 0.6 * gtCraters(q * 10.0 + 5.1, g2);
            float mare = smoothstep(0.50, 0.60, gtFbm3(q * 2.1 + float3(3.0, 1.0, 7.0), 4));
            albedo = mix(float3(0.20, 0.195, 0.19), float3(0.07, 0.07, 0.075), mare);
            albedo *= 0.80 + 0.40 * gtFbm3(q * 8.0, 3) + 0.9 * h;
            float3 g = g1 + g2;
            normal = normalize(q - detail * 0.28 * (g - q * dot(g, q)));
        }
        shadow = gtSphereShadow(x, sunward, sys.center[3], gtBodyRadius[3], 0.15);
    } else {                                           // Galilean moons, Titan
        if (detail > 0.0) albedo *= 0.65 + 0.70 * gtFbm3(q * (body == 10 ? 6.0 : 4.0) + float(body), 3);
        shadow = body == 14 ? gtSphereShadow(x, sunward, sys.center[6], gtBodyRadius[6], 0.05)
                            : gtSphereShadow(x, sunward, sys.center[5], gtBodyRadius[5], 0.05);
        if (body == 14) {
            wrap = 0.30;
            rim = float3(0.30, 0.16, 0.04);
        }
    }

    float facing = dot(q, L);
    float ndv = max(dot(q, V), 0.0);
    float diffuse = saturate((dot(normal, L) + wrap) / (1.0 + wrap)) * smoothstep(-wrap - 0.02, 0.05, facing);
    diffuse *= mix(1.0, 0.40 + 0.60 * sqrt(ndv), limbDark);
    const float3 sunlight = float3(1.60, 1.54, 1.46);
    float3 color = albedo * sunlight * diffuse * shadow + albedo * 0.004;
    if (gloss > 0.0) {
        float3 halfway = normalize(L + V);
        color += sunlight * gloss * pow(max(dot(q, halfway), 0.0), 200.0) * shadow * step(0.0, facing);
    }
    color += rim * pow(1.0 - ndv, 2.5) * saturate(facing * 1.6 + 0.4) * shadow;
    color += glow * (1.0 - smoothstep(-0.14, 0.04, facing));
    return color;
}

// Ring layer of Saturn (planet 5) or Uranus (planet 6) as rgb and opacity.
// hitT receives the distance to the ring plane.
static float4 gtRingLayer(int planet, float3 center, float3 ro, float3 rd, float pa, thread float &hitT) {
    float3 axis = gtAxis[planet];
    float radius = gtBodyRadius[planet + 1];
    float slope = dot(rd, axis);
    hitT = 1e20;
    float3 toCenter = center - ro;
    float nearest = dot(toCenter, rd);
    if (nearest <= 0.0 || length(toCenter - rd * nearest) > 2.45 * radius) return float4(0.0);
    if (abs(slope) < 1e-4) return float4(0.0);
    float tp = dot(center - ro, axis) / slope;
    if (tp <= 0.0) return float4(0.0);
    float3 x = ro + rd * tp;
    float3 rel = x - center;
    float len = length(rel);
    float rho = len / radius;
    if (rho < 1.2 || rho > 2.4) return float4(0.0);
    hitT = tp;
    float radial = dot(rel, rd) / len;
    float blur = tp * pa / radius * sqrt(1.0 + radial * radial / (slope * slope));
    float3 sunward = normalize(-x);
    float sunSlope = dot(sunward, axis);
    float shade = gtSphereShadow(x, sunward, center, radius, 0.04);
    if (planet == 6) {
        float opacity = saturate(gtUranusRings(rho, blur) / max(abs(slope), 0.25)) / (1.0 + 600.0 * blur * blur);
        return float4(float3(0.16, 0.17, 0.18) * shade, opacity);
    }
    float depth = gtSaturnRings(rho, blur);
    float opacity = 1.0 - exp(-1.6 * depth / max(abs(slope), 0.12));
    float3 base = mix(float3(0.30, 0.26, 0.22), float3(0.74, 0.63, 0.47), saturate(depth * 1.1));
    // Lit face when the Sun and the camera are on the same side of the plane;
    // otherwise the rings glow by transmission and the dense B ring goes dark.
    float light = sunSlope * slope < 0.0
        ? 0.30 + 0.70 * saturate(abs(sunSlope) * 3.5)
        : 0.10 + 0.55 * exp(-2.5 * depth);
    return float4(base * float3(1.60, 1.54, 1.46) * light * shade, opacity);
}

// --- Sky --------------------------------------------------------------------

// One layer of stars from a 3D lattice cut by the sky sphere, about 1.5 pixels
// wide at any resolution. Returns additive light.
static float3 gtStarLayer(float3 rd, float scale, float pa, float density, float gain, float reach) {
    float3 id = floor(rd * scale);
    float2 key = id.xy + id.z * float2(37.0, 113.0);
    float h = hash21(key);
    if (h > density) return float3(0.0);
    float3 star = normalize(id + 0.2 + 0.6 * float3(hash21(key + 11.3), hash21(key + 27.9), hash21(key + 63.1)));
    // Keep only stars whose point on the sky sphere sits well inside this cell,
    // so the cell faces never cut a star in half.
    float3 inCell = star * scale - id;
    if (min(min(inCell.x, inCell.y), inCell.z) < 0.14 || max(max(inCell.x, inCell.y), inCell.z) > 0.86) return float3(0.0);
    float3 c = cross(rd, star);
    float magnitude = reach * pow(h / density, 12.0);
    float size = pa * (0.55 + 0.55 * magnitude);
    float3 tint = mix(float3(0.62, 0.74, 1.0), float3(1.0, 0.80, 0.58), hash21(key + 5.5));
    return tint * gain * (0.10 + 2.2 * magnitude) * exp(-dot(c, c) / (size * size));
}

static float3 gtSky(float3 rd, float pa) {
    const float3 galacticPole = float3(-0.86768, 0.49713, 0.0003);
    const float3 galacticCenter = float3(-0.05487, -0.09654, 0.99382);
    float b = dot(rd, galacticPole);
    float toward = 0.5 + 0.5 * dot(rd, galacticCenter);
    float band = exp(-b * b / (0.012 + 0.045 * toward * toward));
    float3 color = float3(0.0);
    if (band > 0.01) {
        float clouds = gtFbm3(rd * 5.0 + 11.0, 4);
        float dust = gtFbm3(rd * 9.0 + float3(3.0, 7.0, 1.0), 3);
        float glow = band * (0.25 + 1.3 * clouds * clouds) * (0.35 + 0.95 * toward);
        glow *= 1.0 - 0.80 * smoothstep(0.42, 0.62, dust) * exp(-b * b / 0.010);
        color += glow * mix(float3(0.018, 0.022, 0.034), float3(0.050, 0.040, 0.028), toward * toward);
    }
    color += gtStarLayer(rd, 85.0, pa, 0.22 + 0.30 * band, 0.9, 0.25);
    color += gtStarLayer(rd, 34.0, pa, 0.24, 1.8, 1.0);
    return color;
}

// The corona as seen behind everything else. Rays that point away from the
// Sun are treated as passing ever farther from it, so the glow fades smoothly
// instead of stopping at the plane beside the camera.
static float3 gtCorona(float3 ro, float3 rd, float t) {
    float range = length(ro);
    float along = dot(-ro, rd);
    float3 nearest = ro + rd * max(along, 0.0);
    float len = length(nearest);
    float x = len * (1.0 + 3.0 * max(-along, 0.0) / range) / gtSunRadius;
    if (x > 16.0) return float3(0.0);
    float y = max(x - 1.0, 0.0);
    float streamers = 1.0;
    if (x < 9.0) {
        float3 dir = nearest / max(len, 1e-4);
        dir.xz = gtRot(dir.xz, -gtTau * fract(t * (110.0 / gtLoop)));
        float s = gtFbm3(dir * 3.2 + 6.0, 3);
        streamers = 0.35 + 2.6 * s * s;
    }
    float3 color = float3(1.0, 0.55, 0.22) * 1.7 * exp(-y * 5.5);
    color += float3(1.0, 0.74, 0.48) * 0.06 * streamers / (1.0 + 2.0 * y * y + 0.4 * y * y * y * y) * (1.0 - smoothstep(9.0, 16.0, x));
    return color;
}

// --- Orbits, belt and comets --------------------------------------------------

// One thin orbit line with a brighter trail behind its planet, which sits at
// the in-plane direction planet. tFront and alpha describe the nearest opaque
// body along the ray.
static float3 gtOrbitLine(int i, float2 planet, float3 ro, float3 rd, float pa, float tFront, float alpha) {
    float3 normal = gtOrbitN[i];
    float slope = dot(rd, normal);
    if (abs(slope) < 1e-4) return float3(0.0);
    float tp = -dot(ro, normal) / slope;
    if (tp <= 0.0 || tp > 60.0) return float3(0.0);
    float3 hit = ro + rd * tp;
    float2 q = float2(dot(hit, gtOrbitP[i]), dot(hit, gtOrbitQ[i]));
    float rh = max(length(q), 1e-4);
    float2 dir = q / rh;
    float e = gtEcc[i];
    float orbit = sqrt(gtSemiMajor[i] * (1.0 - e * e) / (1.0 + e * dir.x));
    float radial = dot(hit, rd) / rh;
    float footprint = tp * pa * sqrt(1.0 + radial * radial / (slope * slope));
    float x = abs(rh - orbit) / footprint;
    if (x > 9.0) return float3(0.0);
    float behind = atan2(planet.y * dir.x - planet.x * dir.y, planet.x * dir.x + planet.y * dir.y);
    float arc = abs(behind) * orbit / gtBodyRadius[i + 1];
    if (behind < 0.0) behind += gtTau;
    float trail = exp(-behind * 1.3);
    float line = saturate(0.85 + 0.7 * trail - x) + 0.10 * exp(-x * x * 0.10);
    float gap = smoothstep(2.0, 7.0, arc);
    float fade = (1.0 - smoothstep(0.03, 0.12, footprint / orbit)) * (1.0 - smoothstep(30.0, 60.0, tp))
        * smoothstep(0.015, 0.10, abs(slope));
    float seen = tp < tFront ? 1.0 : 1.0 - alpha;
    return gtTint[i] * line * (0.06 + 0.94 * trail) * gap * fade * seen;
}

// Main asteroid belt, 2.1…3.3 AU, with the Kirkwood gaps: a fine and a coarse
// sheet of rocks over faint dust. Each ring of cells turns at its own
// Keplerian rate, rounded to whole turns per loop.
static float3 gtBelt(float3 ro, float3 rd, float t, float pa, float tFront, float alpha) {
    float3 sum = float3(0.0);
    for (int layer = 0; layer < 2; ++layer) {
        float3 normal = layer == 0 ? float3(0.035, 0.9992, 0.020) : float3(-0.030, 0.9992, -0.025);
        float cell = layer == 0 ? 0.014 : 0.045;
        float slope = dot(rd, normal);
        if (abs(slope) < 0.02) continue;
        float tp = -dot(ro, normal) / slope;
        if (tp <= 0.0 || tp > 40.0) continue;
        float3 hit = ro + rd * tp;
        float r = length(hit);
        if (r < 1.40 || r > 1.87) continue;
        float au = r * r;
        float density = smoothstep(2.00, 2.25, au) * (1.0 - smoothstep(3.20, 3.45, au));
        float g1 = (au - 2.50) / 0.035, g2 = (au - 2.82) / 0.030, g3 = (au - 2.96) / 0.025;
        density *= (1.0 - 0.6 * exp(-g1 * g1)) * (1.0 - 0.5 * exp(-g2 * g2)) * (1.0 - 0.4 * exp(-g3 * g3));
        float pixel = tp * pa;
        float ring = floor(r / cell);
        float mid = (ring + 0.5) * cell;
        float turns = floor(330.0 / (mid * mid * mid) + 0.5);
        float count = floor(gtTau * mid / cell);
        float turn = fract(atan2(-hit.z, hit.x) / gtTau - t * (turns / gtLoop));
        float along = turn * count;
        float2 id = float2(ring + 97.0 * float(layer), floor(along));
        float2 at = 0.25 + 0.5 * float2(hash21(id + 13.7), hash21(id + 51.3));
        float2 offset = (float2(fract(r / cell), fract(along)) - at) * cell;
        // Measure across the line of sight so rocks stay round when seen edge-on.
        float3 outward = hit / r;
        float3 off = outward * offset.x + cross(normal, outward) * offset.y;
        off -= rd * dot(off, rd);
        float bright = hash21(id + 29.1);
        float size = cell * (0.03 + 0.07 * bright);
        float shown = max(size, 0.75 * pixel);
        float rock = step(0.45, hash21(id)) * exp(-dot(off, off) / (shown * shown)) * size * size / (shown * shown);
        // Rocks are flat sprites in the belt plane, so hide them when it is seen edge-on.
        rock *= (0.15 + 0.85 * bright * bright) * smoothstep(0.10, 0.30, abs(slope));
        float lod = smoothstep(0.2 * cell, 0.6 * cell, pixel / max(abs(slope), 0.1));
        float clumps = noise2(float2(cos(turn * gtTau), sin(turn * gtTau)) * (r * 9.0) + ring * 3.1);
        float3 tint = mix(float3(0.75, 0.66, 0.56), float3(0.58, 0.63, 0.74), hash21(id + 5.0));
        float seen = (tp < tFront ? 1.0 : 1.0 - alpha) * (1.0 - smoothstep(20.0, 40.0, tp));
        sum += density * seen * (tint * rock * 1.1 * (1.0 - lod) + float3(0.0018, 0.0016, 0.0014) * (0.3 + 1.4 * clumps));
    }
    return sum;
}

// Brightness of a tapering tail: the closest approach of the ray to the
// segment from start along dir, widening from w0 by w1 over its length.
static float gtTail(float3 ro, float3 rd, float3 start, float3 dir, float len, float w0, float w1, float pixel) {
    float3 w = ro - start;
    float b = dot(rd, dir) * len;
    float d = dot(rd, w);
    float e = dot(dir, w) * len;
    float u = saturate((e - b * d) / max(len * len - b * b, 1e-6));
    float s = max(b * u - d, 0.0);
    float miss = length(w + rd * s - dir * (len * u));
    float width = max(w0 + w1 * u, pixel);
    return exp(-miss * miss / (width * width)) * pow(1.0 - u, 1.5) * sqrt(w0 / width);
}

// A comet on a parabolic orbit with perihelion at 0.15 AU, from 3.4 AU inbound
// to 3.4 AU outbound in gtCometSpan seconds. seed.x turns the orbit about the
// ecliptic pole and seed.y tilts it up to 50° either way.
static float3 gtComet(float3 ro, float3 rd, float pa, float age, float2 seed, float tFront, float alpha) {
    if (age <= 0.0 || age >= gtCometSpan) return float3(0.0);
    const float q = 0.15;
    float years = (age - 0.5 * gtCometSpan) / 20.0;
    // Barker's equation: D + D³/3 = sqrt(GM / 2q³) · time, D = tan(ν/2).
    float W = 1.5 * years * gtTau / (1.41421356 * q * sqrt(q));
    float y = pow(abs(W) + sqrt(W * W + 1.0), 1.0 / 3.0);
    float D = sign(W) * (y - 1.0 / y);
    float r = q * (1.0 + D * D);
    float2 inPlane = q * float2(1.0 - D * D, 2.0 * D);
    float2 heading = normalize(float2(-D, 1.0));
    float lon = gtTau * seed.x, tilt = (seed.y - 0.5) * 1.75;
    float3 px = float3(cos(lon), 0.0, sin(lon));
    float3 py = float3(-sin(lon) * cos(tilt), sin(tilt), cos(lon) * cos(tilt));
    float3 real = px * inPlane.x + py * inPlane.y;
    float3 pos = real / sqrt(r);
    float3 away = real / r;
    float3 dustDir = normalize(away - 0.55 * (px * heading.x + py * heading.y));

    float3 oc = pos - ro;
    float along = dot(oc, rd);
    if (along <= 0.0) return float3(0.0);
    float activity = 1.0 / (1.0 + 0.5 * r * r);
    float len = 0.30 + 1.60 * activity;
    float pixel = along * pa;
    float miss = length(oc - rd * along);
    float width = max(0.010 + 0.012 * activity, 1.2 * pixel);
    float x = miss / width;
    float coma = 2.6 * exp(-x * x) + 0.30 / (1.0 + 0.45 * x * x);
    float ion = gtTail(ro, rd, pos, away, len, 0.8 * width, 0.10 * len, pixel);
    float dust = gtTail(ro, rd, pos, dustDir, 0.6 * len, width, 0.22 * len, pixel);
    float fade = smoothstep(0.0, 1.5, age) * (1.0 - smoothstep(gtCometSpan - 2.5, gtCometSpan, age));
    float seen = along < tFront ? 1.0 : 1.0 - alpha;
    float power = 0.3 + activity;
    return fade * seen * (float3(0.75, 0.90, 1.0) * coma * (0.4 + 0.6 * activity)
        + float3(0.22, 0.50, 1.0) * ion * 1.5 * power + float3(1.0, 0.80, 0.52) * dust * 0.8 * power);
}

// --- Scene --------------------------------------------------------------------

// The two nearest bodies along a ray, plus what the same pass learns on the way.
struct GTTrace {
    float3 centerA, centerB;
    float tA, tB, coverA, coverB, alongA, alongB, missA, missB;
    int bodyA, bodyB;
    float sunVisible;     // share of the Sun's disc the camera can see
    float3 halo;          // strongest atmosphere glow beside a limb
    float haloDepth;
};

// Tests one body: analytic edge coverage (bodies under a pixel are drawn one
// pixel wide so they do not flicker), how much of the Sun it hides from the
// camera, and its atmosphere just outside the limb.
static void gtVisit(thread GTTrace &tr, int body, float3 center, float3 ro, float3 rd, float pa, float3 sunDir, float sunRange) {
    float3 oc = center - ro;
    float b = dot(oc, rd);
    float l2 = dot(oc, oc);
    float radius = gtBodyRadius[body];
    float d = sqrt(max(l2 - b * b, 0.0));
    float footprint = max(b, 0.0) * pa;
    float shown = max(radius, 0.9 * footprint);
    if (b > 0.0 && l2 > radius * radius && d < shown + 0.5 * footprint) {
        float t = b - sqrt(max(radius * radius - d * d, 0.0));
        float cover = saturate((shown - d) / max(footprint, 1e-6) + 0.5) * max(radius * radius / (shown * shown), 0.35);
        if (t < tr.tA) {
            tr.centerB = tr.centerA; tr.tB = tr.tA; tr.coverB = tr.coverA;
            tr.alongB = tr.alongA; tr.missB = tr.missA; tr.bodyB = tr.bodyA;
            tr.centerA = center; tr.tA = t; tr.coverA = cover;
            tr.alongA = b; tr.missA = d; tr.bodyA = body;
        } else if (t < tr.tB) {
            tr.centerB = center; tr.tB = t; tr.coverB = cover;
            tr.alongB = b; tr.missB = d; tr.bodyB = body;
        }
    }
    if (body == 0) return;
    float s = dot(oc, sunDir);
    if (s > 0.0 && s < sunRange) {
        float apparent = gtSunRadius * s / sunRange;
        tr.sunVisible *= smoothstep(radius - apparent, radius + apparent, length(oc - sunDir * s));
    }
    if (body > 8) return;
    float y = (d - radius) / radius;
    if (b > 0.0 && y >= 0.0 && y < 0.3) {
        float3 limb = normalize(ro + rd * b - center);
        float lit = saturate(dot(limb, normalize(-center)) * 1.6 + 0.45);
        float thin = saturate(radius / max(b * pa, 1e-6) / 6.0);
        float3 glow = gtAtmosphere[body - 1] * 0.6 * exp(-y / 0.028) * lit * thin;
        if (glow.x + glow.y + glow.z > tr.halo.x + tr.halo.y + tr.halo.z) {
            tr.halo = glow;
            tr.haloDepth = b;
        }
    }
}

// pixelSize is one pixel in p units. pad and pressOrigin are normalized with
// the origin at the top left; a negative pressTime means no press yet.
static float3 gtScene(float2 p, float time, float2 pixel, float pixelSize, float2 pad, float2 pressOrigin, float pressTime) {
    float clock = max(time, 0.0);
    float t = fmod(clock, gtLoop);
    float pa = pixelSize / gtFocal;

    GTSystem sys;
    gtSolve(t, sys);

    // Director: hold a shot, then ease into the next over its last 8 seconds.
    float cycle = fmod(t, 12.0 * gtShotLength);
    int shot = min(int(cycle / gtShotLength), 11);
    float into = cycle - gtShotLength * float(shot);
    GTPose pose = gtShotPose(shot, into, sys);
    float blend = saturate((into - (gtShotLength - 8.0)) / 8.0);
    if (blend > 0.0) {
        blend = blend * blend * blend * (blend * (blend * 6.0 - 15.0) + 10.0);
        GTPose next = gtShotPose(shot == 11 ? 0 : shot + 1, into - gtShotLength, sys);
        // Rise and pull back in the middle of a move so no path cuts through a body.
        float arc = 4.0 * blend * (1.0 - blend);
        float travel = length(next.focus - pose.focus);
        pose.dist = exp(mix(log(pose.dist), log(next.dist), blend)) + 0.9 * travel * arc;
        pose.dir = normalize(mix(pose.dir, next.dir, blend) + float3(0.0, 0.55 * arc, 0.0));
        pose.focus = mix(pose.focus, next.focus, blend);
        pose.shift = mix(pose.shift, next.shift, blend);
    }

    // A press pulls the camera back over the inner system to follow the comet.
    float age = clock - pressTime;
    bool pressed = pressTime >= 0.0 && age >= 0.0 && age < 22.0;
    if (pressed) {
        float watch = smoothstep(0.0, 3.0, age) * (1.0 - smoothstep(17.0, 21.5, age));
        pose.dir = normalize(mix(pose.dir, normalize(float3(pose.dir.x, 0.75, pose.dir.z)), watch));
        pose.dist = exp(mix(log(pose.dist), log(3.7), watch));
        pose.focus = mix(pose.focus, float3(0.0), watch);
        pose.shift = mix(pose.shift, float2(0.0), watch);
    }

    // Clickpad steering: up to 100° of swing and 30° of tilt about the focus.
    float2 steer = (clamp(pad, 0.0, 1.0) - 0.5) * 2.0;
    float elevation = clamp(asin(clamp(pose.dir.y, -1.0, 1.0)) - 0.52 * steer.y, -1.2, 1.4);
    float2 heading = gtRot(normalize(pose.dir.xz + float2(1e-5, 0.0)), 1.745 * steer.x);
    float3 back = float3(heading.x * cos(elevation), sin(elevation), heading.y * cos(elevation));
    float3 ro = pose.focus + back * pose.dist;
    float3 forward = -back;
    float3 right = normalize(cross(forward, float3(0.0, 1.0, 0.0)));
    float3 up = cross(right, forward);
    float2 sp = p - pose.shift;
    float3 rd = normalize(forward * gtFocal + right * sp.x + up * sp.y);

    float3 toSun = -ro;
    float sunRange = length(toSun);
    float3 sunDir = toSun / sunRange;
    GTTrace tr;
    tr.centerA = float3(0.0); tr.centerB = float3(0.0);
    tr.tA = 1e20; tr.tB = 1e20; tr.coverA = 0.0; tr.coverB = 0.0;
    tr.alongA = 1.0; tr.alongB = 1.0; tr.missA = 0.0; tr.missB = 0.0;
    tr.bodyA = -1; tr.bodyB = -1;
    tr.sunVisible = 1.0;
    tr.halo = float3(0.0);
    tr.haloDepth = 0.0;
    gtVisit(tr, 0, sys.center[0], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 1, sys.center[1], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 2, sys.center[2], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 3, sys.center[3], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 4, sys.center[4], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 5, sys.center[5], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 6, sys.center[6], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 7, sys.center[7], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 8, sys.center[8], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 9, sys.center[9], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 10, sys.center[10], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 11, sys.center[11], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 12, sys.center[12], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 13, sys.center[13], ro, rd, pa, sunDir, sunRange);
    gtVisit(tr, 14, sys.center[14], ro, rd, pa, sunDir, sunRange);

    // Shade the nearest body, and the one behind it where the first only
    // partly covers the pixel.
    float3 color = float3(0.0);
    float alpha = 0.0;
    float tFront = tr.tA;
    for (int layer = 0; layer < 2; ++layer) {
        int body = layer == 0 ? tr.bodyA : tr.bodyB;
        if (body < 0 || alpha > 0.995) break;
        float3 center = layer == 0 ? tr.centerA : tr.centerB;
        float hit = layer == 0 ? tr.tA : tr.tB;
        float along = layer == 0 ? tr.alongA : tr.alongB;
        float miss = layer == 0 ? tr.missA : tr.missB;
        float cover = layer == 0 ? tr.coverA : tr.coverB;
        float radius = gtBodyRadius[body];
        float3 n = miss < radius ? (ro + rd * hit - center) / radius : normalize(ro + rd * along - center);
        float3 surface = gtShadeBody(body, center + n * radius, n, rd, t, radius / max(along * pa, 1e-6), sys);
        color += (1.0 - alpha) * cover * surface;
        alpha += (1.0 - alpha) * cover;
    }

    if (alpha < 0.995) color += (1.0 - alpha) * (gtSky(rd, pa) + gtCorona(ro, rd, t));
    color += tr.halo * (tr.haloDepth < tFront ? 1.0 : 1.0 - alpha);

    // Rings of Saturn and Uranus, over whatever lies behind them.
    float ringT;
    float4 ring = gtRingLayer(5, sys.center[6], ro, rd, pa, ringT);
    color = mix(color, ring.rgb, ring.w * (ringT < tFront ? 1.0 : 1.0 - alpha));
    ring = gtRingLayer(6, sys.center[7], ro, rd, pa, ringT);
    color = mix(color, ring.rgb, ring.w * (ringT < tFront ? 1.0 : 1.0 - alpha));

    color += gtOrbitLine(0, sys.orbitDir[0], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(1, sys.orbitDir[1], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(2, sys.orbitDir[2], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(3, sys.orbitDir[3], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(4, sys.orbitDir[4], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(5, sys.orbitDir[5], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(6, sys.orbitDir[6], ro, rd, pa, tFront, alpha)
        + gtOrbitLine(7, sys.orbitDir[7], ro, rd, pa, tFront, alpha);
    color += gtBelt(ro, rd, t, pa, tFront, alpha);

    // One scheduled comet per wide shot, plus the one launched by Play/Pause.
    float lap = 12.0 * gtShotLength;
    float first1 = fmod(cycle + 5.0, lap), first2 = cycle - 84.0;
    float ambientAge = first1 < gtCometSpan ? first1 : first2;
    float visit = fmod(floor((t + 5.0) / lap), 20.0) + (first1 < gtCometSpan ? 0.0 : 31.0);
    color += gtComet(ro, rd, pa, ambientAge, float2(hash21(float2(visit, 4.7)), 0.25 + 0.5 * hash21(float2(visit, 9.1))),
                     tFront, alpha);
    if (pressed) {
        color += gtComet(ro, rd, pa, age, clamp(pressOrigin, 0.0, 1.0), tFront, alpha);
        color += float3(0.05, 0.08, 0.14) * exp(-age * 7.0);
    }

    // Lens bloom around the Sun, dimmed as bodies pass in front of it. It is
    // measured in view angle, so it stays round when the Sun is far off-axis.
    float discAngle = asin(min(gtSunRadius / sunRange, 1.0));
    float beyond = max(acos(clamp(dot(rd, sunDir), -1.0, 1.0)) - discAngle, 0.0) * gtFocal;
    float size = discAngle * gtFocal;
    float bloom = 0.40 * exp(-beyond / (0.22 * size + 0.010)) + 0.018 * exp(-beyond / (0.6 * size + 0.04));
    float ahead = dot(sunDir, forward);
    if (ahead > 0.2) {
        float2 offset = p - pose.shift - float2(dot(sunDir, right), dot(sunDir, up)) * (gtFocal / ahead);
        bloom += 0.05 * exp(-abs(offset.y) / 0.005) * exp(-abs(offset.x) / 0.30) * smoothstep(0.2, 0.5, ahead);
    }
    color += float3(1.0, 0.78, 0.52) * bloom * tr.sunVisible;

    // Filmic shoulder and dither.
    color = max(color, 0.0);
    color = color / (1.0 + color / 1.35);
    color += (hash21(pixel) - 0.5) / 255.0;
    return max(color, 0.0);
}

// The standard fragment wrapper supplies the untouched tour to older renderers.
float3 shade(float2 p, float time, float2 pixel) {
    return gtScene(p, time, pixel, fwidth(p.y), float2(0.5), float2(0.5), -1.0);
}

fragment float4 fragmentShaderWithInput(RasterData in [[stage_in]],
                                       constant ShaderUniforms &u [[buffer(0)]],
                                       constant ShaderInteractionUniforms &input [[buffer(1)]]) {
    float2 resolution = max(u.resolution, float2(1.0));
    float2 p = (in.position.xy - resolution * 0.5) / resolution.y;
    p.y = -p.y;
    float3 color = gtScene(p, u.time, in.position.xy, 1.0 / resolution.y,
                           input.position, input.rippleOrigin, input.rippleStartTime);
    return float4(clamp(color, 0.0, 1.0), 1.0);
}
