struct ShaderEnvironmentUniforms {
    float daySeconds;
    float yearFraction;
    float sunAltitude;
    float sunAzimuth;
};

struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

// A cut-paper skyline. The low layers carry a fringe of individual firs.
float inletRidge(float x, float layer) {
    float2 q = float2(x * 3.6, 7.1 * layer);
    float shore = smoothstep(0.12, 0.95, abs(x + 0.14 * sin(layer * 4.0)));
    float height = 0.145 - 0.049 * layer + shore * 0.21;
    height += 0.14 * noise2(q) + 0.048 * noise2(q * 3.7) + 0.014 * noise2(q * 13.0);
    if (layer >= 2.0) {
        float tree = x * (122.0 - layer * 16.0);
        float tip = 1.0 - abs(2.0 * fract(tree) - 1.0);
        height += tip * (0.009 + 0.025 * hash21(float2(floor(tree), layer)));
    }
    return height;
}

float3 inletScene(float2 p, float time, ShaderEnvironmentUniforms env, float2 impact, float age) {
    float daylight = smoothstep(-0.16, 0.19, env.sunAltitude);
    float directSun = smoothstep(0.0, 0.19, env.sunAltitude);
    float amber = exp(-3.5 * abs(env.sunAltitude - 0.06));
    float summer = 0.5 - 0.5 * cos(6.283185 * env.yearFraction);
    float clockPhase = env.daySeconds * (6.283185 / 86400.0);
    // Project west to the right. Compress elevation to keep the sun in frame.
    float2 sun = float2(-0.30 * sin(env.sunAzimuth), 0.535 * tanh(2.15 * env.sunAltitude));
    float2 view = p + float2(0.0, 0.145);
    float depth = max(-view.y, 0.0);
    float wind = time * 0.34;
    float2 waves = float2(p.x * 21.0, log(0.055 + depth) * 58.0);
    float chop = noise2(waves + float2(wind, wind * 1.6)) - noise2(1.9 * waves - wind);
    if (age >= 0.0 && age < 3.0) {
        float front = length((p - impact) * float2(1.0, 2.0)) - age * 0.4;
        chop += sin(150.0 * front) * exp(-32.0 * abs(front)) * (1.0 - age / 3.0);
    }
    if (depth > 0.0) {
        view.y = depth + chop * (0.022 + depth * 0.28);
        view.x += chop * (0.021 + depth * 0.14);
    }

    float3 horizon = mix(float3(0.095, 0.082, 0.21), float3(1.0, 0.76, 0.45), daylight);
    horizon = mix(horizon, float3(1.0, 0.235, 0.085), amber);
    float3 zenith = mix(float3(0.003, 0.006, 0.035), float3(0.026, 0.31, 0.51), daylight);
    float3 sky = mix(horizon, zenith, smoothstep(0.05, 0.69, view.y));
    float2 clouds = view * float2(3.5, 32.0) - float2(0.026 * time, 0.0);
    float veil = smoothstep(0.56, 0.8, noise2(clouds) + 0.17 * noise2(clouds * 3.2));
    sky += veil * mix(float3(0.018), float3(0.38, 0.24, 0.16), daylight);

    float2 stars = (view + float2(sin(clockPhase), cos(clockPhase))) * 67.0;
    float seed = hash21(floor(stars));
    float star = 1.0 - smoothstep(0.0, 0.17, length(fract(stars) - 0.5));
    sky += (1.0 - daylight) * step(0.966, seed) * star * (0.67 + 0.3 * sin(time + seed * 270.0));

    float radius = length(view - sun);
    float3 light = float3(1.0, 0.65, 0.26);
    sky += light * exp(-6.2 * radius) * daylight;
    sky = mix(sky, float3(1.0, 0.96, 0.72), 1.0 - smoothstep(0.062, 0.064, radius));
    float3 forest = mix(float3(0.09, 0.14, 0.23), float3(0.011, 0.105, 0.108), summer);
    forest *= 0.1 + 0.9 * daylight;
    for (int i = 0; i < 4; ++i) {
        float layer = float(i);
        float height = inletRidge(view.x, layer);
        float haze = 0.50 * exp(-0.98 * layer);
        float3 ridge = mix(forest * (1.0 - layer * 0.22), horizon, haze);
        sky = mix(sky, ridge, smoothstep(-0.001, 0.001, height - view.y));
    }

    if (depth > 0.0) {
        float3 water = mix(float3(0.006, 0.019, 0.058), float3(0.025, 0.22, 0.26), daylight);
        sky = mix(sky, water, 0.24 + depth * 1.15);
        float path = abs(view.x - sun.x) / (0.04 + depth * 0.34);
        sky += light * directSun * exp(-path * path) * smoothstep(0.04, 0.46, chop) * 1.8;
        sky += float3(0.15, 0.36, 0.42) * smoothstep(0.38, 0.71, chop) * (0.22 + daylight);
    }

    // Two linen sails and a dark hull, mirrored below the waterline.
    float2 boat = p - float2(-0.24 + 0.12 * sin(time * 0.067), -0.235 + 0.002 * sin(time * 1.6));
    bool reflected = boat.y < 0.0;
    boat.y = abs(boat.y);
    if (reflected) boat.x += chop * (0.02 + 0.23 * boat.y);
    float hull = min(0.011 - boat.y, 0.04 + boat.y - abs(boat.x));
    float sail = min(boat.y - 0.015, min(boat.x, (0.112 - boat.y) * 0.38 - boat.x));
    float jib = min(boat.y - 0.015, min(-boat.x - 0.004, (0.09 - boat.y) * 0.48 + boat.x));
    float opacity = reflected ? 0.38 : 1.0;
    sky = mix(sky, float3(0.009, 0.012, 0.025), opacity * smoothstep(-0.001, 0.001, hull));
    float3 linen = float3(1.0, 0.83, 0.56) * (0.21 + daylight);
    sky = mix(sky, linen, opacity * smoothstep(-0.001, 0.001, sail));
    return mix(sky, linen * 0.65, opacity * smoothstep(-0.001, 0.001, jib));
}

float3 shade(float2 p, float time, float2 pixel) {
    ShaderEnvironmentUniforms afternoon = {57600.0, 0.25, 0.39, 4.36};
    return inletScene(p, time, afternoon, float2(0.0), -1.0);
}

fragment float4 fragmentShaderWithEnvironment(RasterData in [[stage_in]],
                                             constant ShaderUniforms &u [[buffer(0)]],
                                             constant ShaderInteractionUniforms &input [[buffer(1)]],
                                             constant ShaderEnvironmentUniforms &env [[buffer(2)]]) {
    float2 scale = float2(u.resolution.x / u.resolution.y, -1.0);
    float2 p = (in.position.xy / u.resolution - 0.5) * scale;
    float2 impact = (input.rippleOrigin - 0.5) * scale;
    impact.y = clamp(impact.y, -0.48, -0.18);
    float age = input.rippleStartTime < 0.0 ? -1.0 : u.time - input.rippleStartTime;
    return float4(saturate(inletScene(p, u.time, env, impact, age)), 1.0);
}
