// Sky and noise, shared by the terrain shader and the atmosphere pass
float lumenHash(vec2 p) {
    vec3 q = fract(p.xyx * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float lumenNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(lumenHash(i), lumenHash(i + vec2(1, 0)), f.x),
               mix(lumenHash(i + vec2(0, 1)), lumenHash(i + vec2(1, 1)), f.x), f.y);
}

float lumenDay(vec3 sun) {
    return smoothstep(-0.12, 0.25, sun.y);
}

vec3 lumenSky(vec3 dir, vec3 sun) {
    float day = lumenDay(sun);
    float h = clamp(dir.y, 0.0, 1.0);
    vec3 zenith = mix(vec3(0.012, 0.018, 0.045), vec3(0.30, 0.50, 0.80), day);
    vec3 horizon = mix(vec3(0.035, 0.045, 0.085), vec3(0.66, 0.76, 0.88), day);
    vec3 sky = mix(horizon, zenith, pow(h, 0.55));
    float dusk = (1.0 - smoothstep(0.0, 0.4, abs(sun.y))) * (1.0 - h);
    float toward = pow(max(dot(dir, sun), 0.0), 3.0);
    return mix(sky, vec3(1.0, 0.48, 0.20), dusk * (0.25 + 0.65 * toward));
}
