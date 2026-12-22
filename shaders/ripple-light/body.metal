// Matches the MetalShaderRuntime fragment buffer 1.
struct ShaderInteractionUniforms {
    float2 position;
    float2 rippleOrigin;
    float rippleStartTime;
    float padding;
};

static float2 rippleLightCoordinates(float2 uv, float2 resolution) {
    return (uv - 0.5) * float2(resolution.x / max(resolution.y, 1.0), -1.0);
}

static float3 rippleLightColor(float2 p, float time, float2 light, float2 origin, float rippleStartTime) {
    float dist = length(p - light);
    float shimmer = 0.9 + 0.1 * cos(time * 1.4);
    float halo = exp(-dist * 16.0) * shimmer;
    float core = 1.0 - smoothstep(0.003, 0.011, dist);
    float vignette = exp(-3.0 * length(p * float2(0.8, 1.0)));
    float3 color = float3(0.002, 0.006, 0.018) + vignette * float3(0.007, 0.017, 0.036);
    color += halo * float3(0.045, 0.36, 0.54) + core * float3(0.72, 0.94, 1.0);

    float age = time - rippleStartTime;
    if (rippleStartTime >= 0.0 && age >= 0.0 && age < 2.6) {
        float wave = length(p - origin) - (0.012 + age * 0.65);
        float peak = wave / (0.005 + age * 0.004);
        float tail = (wave + 0.023) / (0.012 + age * 0.009);
        float envelope = 1.0 - smoothstep(0.2, 2.6, age);
        color += float3(0.15, 0.65, 0.85) * envelope * (exp(-peak * peak) + 0.3 * exp(-tail * tail));
    }
    return color;
}

// The standard fragment wrapper supplies the idle scene to older renderers.
float3 shade(float2 p, float time, float2 pixel) {
    return rippleLightColor(p, time, float2(0.0), float2(0.0), -1.0);
}

fragment float4 fragmentShaderWithInput(RasterData in [[stage_in]],
                                       constant ShaderUniforms &u [[buffer(0)]],
                                       constant ShaderInteractionUniforms &input [[buffer(1)]]) {
    float2 p = rippleLightCoordinates(in.position.xy / max(u.resolution, float2(1.0)), u.resolution);
    float2 light = rippleLightCoordinates(input.position, u.resolution);
    float2 origin = rippleLightCoordinates(input.rippleOrigin, u.resolution);
    return float4(clamp(rippleLightColor(p, u.time, light, origin, input.rippleStartTime), 0.0, 1.0), 1.0);
}
