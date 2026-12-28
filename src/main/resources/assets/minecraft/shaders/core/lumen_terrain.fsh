#version 150

#moj_import <lumen_common.glsl>

uniform sampler2D Sampler0;   // albedo atlas
uniform sampler2D Sampler3;   // _n atlas
uniform sampler2D Sampler4;   // _s atlas
uniform sampler2D Sampler5;   // sprite bounds + water flag
uniform sampler2D Sampler6;   // opaque scene color
uniform sampler2D Sampler7;   // opaque scene depth
uniform mat4 ModelViewMat;
uniform mat4 ProjMat;

uniform vec4 ColorModulator;
uniform float FogStart;
uniform float FogEnd;
uniform vec4 FogColor;
uniform float GameTime;
uniform float AlphaCutoff;
uniform int PomEnabled;

in float vertexDistance;
in vec4 vertexColor;
in vec2 texCoord0;
in vec3 viewPos;
in vec3 localPos;
in float skyLight;

out vec4 fragColor;

// ---- tuning values ----
const int POM_STEPS = 12;          // low-end PC: 8
const float POM_DEPTH = 0.20;      // block unit
const float POM_NEAR = 16.0;
const float POM_FAR = 24.0;

vec2 wrapUv(vec2 uv, vec2 origin, float size, vec2 atlas) {
    return (origin + mod(uv * atlas - origin, size)) / atlas;
}

// repeats exactly every 16 blocks, so no seams at chunk borders
vec3 waterNormal(vec2 p) {
    float t = GameTime * 6.28318530718;
    vec2 k = p * (6.28318530718 / 16.0);
    vec2 g = vec2(0.0);
    g += vec2(3, 1) * cos(dot(k, vec2(3, 1)) + t * 320.0) * 0.016;
    g += vec2(-2, 5) * cos(dot(k, vec2(-2, 5)) + t * 460.0) * 0.010;
    g += vec2(7, -4) * cos(dot(k, vec2(7, -4)) + t * 700.0) * 0.005;
    g += vec2(9, 11) * cos(dot(k, vec2(9, 11)) + t * 940.0) * 0.0025;
    return normalize(vec3(-g.x, 1.0, -g.y));
}

// screen-space reflection of trees and hills on water
vec4 traceReflection(vec3 origin, vec3 R) {
    float stepLen = 0.5;
    float t = stepLen * (0.5 + lumenHash(gl_FragCoord.xy));
    float prev = 0.0;
    for (int i = 0; i < 16; i++) {
        vec4 clip = ProjMat * ModelViewMat * vec4(origin + R * t, 1.0);
        if (clip.w <= 0.0) break;
        vec2 at = clip.xy / clip.w * 0.5 + 0.5;
        if (any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) break;
        float d = textureLod(Sampler7, at, 0.0).r;
        float scene = ProjMat[3][2] / (d * 2.0 - 1.0 + ProjMat[2][2]);
        if (d < 0.999999 && clip.w > scene && clip.w - scene < stepLen * 2.0 + 0.5) {
            float lo = prev, hi = t;
            for (int j = 0; j < 4; j++) {
                float mid = 0.5 * (lo + hi);
                vec4 c = ProjMat * ModelViewMat * vec4(origin + R * mid, 1.0);
                vec2 m = c.xy / c.w * 0.5 + 0.5;
                float md = textureLod(Sampler7, m, 0.0).r;
                if (c.w > ProjMat[3][2] / (md * 2.0 - 1.0 + ProjMat[2][2])) { hi = mid; at = m; }
                else lo = mid;
            }
            vec2 edge = smoothstep(vec2(0.0), vec2(0.1), at) * smoothstep(vec2(0.0), vec2(0.1), 1.0 - at);
            return vec4(textureLod(Sampler6, at, 0.0).rgb, edge.x * edge.y);
        }
        prev = t;
        stepLen *= 1.25;
        t += stepLen;
    }
    return vec4(0.0);
}

void main() {
    vec2 uv = texCoord0;
    vec2 dx = dFdx(texCoord0);
    vec2 dy = dFdy(texCoord0);
    vec3 px = dFdx(viewPos);
    vec3 py = dFdy(viewPos);

    float dist = length(viewPos);
    vec3 V = -viewPos / max(dist, 0.001);
    vec3 N = normalize(cross(px, py));
    if (dot(N, V) < 0.0) N = -N;

    // tangent space without changing the vertex format
    float det = dx.x * dy.y - dy.x * dx.y;
    bool hasTbn = abs(det) > 1e-14;
    vec3 T = hasTbn ? (px * dy.y - py * dx.y) / det : vec3(1, 0, 0);
    vec3 B = hasTbn ? (py * dx.x - px * dy.x) / det : vec3(0, 0, 1);

    vec4 info = texture(Sampler5, texCoord0);
    vec2 atlas = vec2(textureSize(Sampler0, 0));
    vec2 origin = floor(info.rg * 255.0 + 0.5) * 16.0;
    float size = floor(info.b * 255.0 + 0.5) * 16.0;
    bool water = info.a > 0.5;
    float fade = 1.0 - smoothstep(POM_NEAR, POM_FAR, dist);
    bool pbr = !water && hasTbn && size > 0.0 && fade > 0.0;

    if (pbr && PomEnabled == 1) {
        vec3 ray = -V * (POM_DEPTH * fade / max(dot(V, N), 0.25)) + N * POM_DEPTH * fade;
        vec2 total = vec2(dot(ray, T) / dot(T, T), dot(ray, B) / dot(B, B));
        float prevLayer = 0.0;
        float prevDepth = 1.0 - textureLod(Sampler3, uv, 0.0).a;
        if (prevDepth > 0.0) {
            for (int i = 1; i <= POM_STEPS; i++) {
                float layer = float(i) / float(POM_STEPS);
                vec2 at = wrapUv(texCoord0 + total * layer, origin, size, atlas);
                float d = 1.0 - textureLod(Sampler3, at, 0.0).a;
                if (d <= layer) {
                    float before = prevDepth - prevLayer;
                    float after = d - layer;
                    float w = before / max(before - after, 0.0001);
                    uv = wrapUv(texCoord0 + total * mix(prevLayer, layer, w), origin, size, atlas);
                    break;
                }
                uv = at;
                prevLayer = layer;
                prevDepth = d;
            }
        }
    }

    vec4 albedo = textureGrad(Sampler0, uv, dx, dy);
    vec4 color = albedo * vertexColor * ColorModulator;
    if (color.a < AlphaCutoff) discard;

    // sun position from GameTime
    float angle = (GameTime - 0.25) * 6.28318530718;
    vec3 sun = vec3(-sin(angle), cos(angle), 0.0);
    float day = lumenDay(sun);
    vec3 L = sun.y > -0.05 ? sun : -sun;
    vec3 H = normalize(L + V);

    if (water && N.y > 0.7) {
        vec3 wn = waterNormal(localPos.xz);
        vec3 R = reflect(-V, wn);
        R.y = abs(R.y);
        float fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(V, wn), 0.0), 5.0);
        vec3 refl = mix(FogColor.rgb, lumenSky(R, sun), 0.55);
        float cloud = smoothstep(0.45, 0.75, lumenNoise(R.xz / (R.y + 0.2) * 3.0));
        refl = mix(refl, vec3(0.85, 0.88, 0.92) * mix(0.1, 1.0, day), cloud * 0.35);
        vec4 hit = traceReflection(viewPos, R);
        refl = mix(refl, hit.rgb, hit.a);
        vec3 body = color.rgb * 0.65;
        color.rgb = mix(body, refl * mix(0.3, 1.0, skyLight), clamp(fresnel * 1.4 + 0.08, 0.0, 1.0));
        float glint = pow(max(dot(wn, H), 0.0), 220.0) * day * skyLight;
        color.rgb += vec3(1.0, 0.9, 0.7) * glint * 1.4;
        color.a = clamp(mix(0.62, 0.95, fresnel) + glint, 0.0, 1.0);
    } else if (pbr) {
        vec4 n = textureLod(Sampler3, uv, 0.0);
        vec4 s = textureLod(Sampler4, uv, 0.0);
        vec2 xy = n.rg * 2.0 - 1.0;
        float z = sqrt(max(1.0 - dot(xy, xy), 0.0));
        // LabPBR DirectX normal: +Y = down on the texture
        vec3 mapped = normalize(normalize(T) * xy.x + normalize(B) * xy.y + N * z);

        float relief = (max(dot(mapped, L), 0.0) - max(dot(N, L), 0.0)) * mix(0.15, 0.55, day) * skyLight;
        color.rgb *= mix(1.0, clamp((1.0 + relief) * mix(1.0, n.b, 0.7), 0.4, 1.5), fade);

        float smoothness = s.r;
        float metal = step(229.5 / 255.0, s.g);
        float f0 = mix(s.g, 0.85, metal);
        float power = exp2(2.0 + smoothness * 8.0);
        float spec = pow(max(dot(mapped, H), 0.0), power) * smoothness * (0.3 + f0 * 2.0);
        vec3 tint = mix(vec3(1.0, 0.93, 0.80), albedo.rgb, metal);
        color.rgb += tint * spec * day * skyLight * fade;

        // alpha 255 = no emission
        if (s.a < 254.5 / 255.0) {
            float glow = s.a * 255.0 / 254.0;
            color.rgb = max(color.rgb, albedo.rgb * glow);
        }
    }

    // golden sunlight, blue shade
    if (!water) {
        float facing = max(dot(N, L), 0.0);
        vec3 warm = mix(vec3(1.06, 1.02, 0.94), vec3(1.18, 0.98, 0.78), 1.0 - smoothstep(0.0, 0.5, sun.y));
        vec3 light = mix(vec3(0.86, 0.91, 1.02), warm, facing);
        color.rgb *= mix(vec3(1.0), light, day * skyLight);
    }

    float fog = vertexDistance <= FogStart ? 0.0 : smoothstep(FogStart, FogEnd, vertexDistance);
    fragColor = vec4(mix(color.rgb, FogColor.rgb, fog * FogColor.a), color.a);
}
