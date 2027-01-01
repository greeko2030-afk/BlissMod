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
uniform float LumenRain;
uniform vec3 LumenSun;
uniform vec4 LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7;


in float vertexDistance;
in vec4 vertexColor;
in vec2 texCoord0;
in vec3 viewPos;
in vec3 localPos;
in float skyLight;
in float blockLight;

out vec4 fragColor;

// ---- tuning values ----
const int POM_STEPS = 12;          // low-end PC: 8
const float POM_DEPTH = 0.20;      // block unit
const float POM_NEAR = 16.0;
const float POM_FAR = 24.0;

vec2 wrapUv(vec2 uv, vec2 origin, float size, vec2 atlas) {
    return (origin + mod(uv * atlas - origin, size)) / atlas;
}

const float TAU = 6.28318530718;

// gravity + capillary dispersion: w^2 = (g k + (sigma/rho) k^3) tanh(k h)
// whole cycles per day and per 16 blocks, so no jumps and no seams
vec2 wave(vec2 p, vec2 n, float height) {
    vec2 k = n * (TAU / 16.0);
    float len = length(k);
    float w = sqrt((9.81 * len + 0.000073 * len * len * len) * tanh(len * 4.0));
    float cycles = floor(w * 1200.0 / TAU + 0.5);
    return k * cos(dot(k, p) + cycles * TAU * GameTime) * height;
}

vec2 waterSlope(vec2 p) {
    return wave(p, vec2(3, 1), 0.030) + wave(p, vec2(-2, 5), 0.012) + wave(p, vec2(7, -4), 0.005)
         + wave(p, vec2(9, 11), 0.0018) + wave(p, vec2(-17, -13), 0.0007);
}

vec2 rainRipple(vec2 p) {
    vec2 cell = floor(p * 2.0);
    vec2 id = mod(cell, 32.0);
    float h = lumenHash(id);
    float age = fract(GameTime * 1440.0 + h);
    vec2 d = p - (cell + 0.5) * 0.5 - (vec2(h, lumenHash(id + 7.7)) - 0.5) * 0.12;
    float r = length(d);
    float x = (r - age * 0.18) * 70.0;
    return d / max(r, 0.001) * cos(x) * exp(-x * x * 0.08) * (1.0 - age) * 0.3;
}

// entity ripples: a ring that travels, spreads and dies out
vec2 hitSlope(vec3 at) {
    vec4 hits[8] = vec4[8](LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7);
    vec2 g = vec2(0.0);
    for (int i = 0; i < 8; i++) {
        float level = floor(hits[i].w / 10.0);
        if (level < 1.0 || abs(at.y - hits[i].y) > 1.0) continue;
        float age = hits[i].w - level * 10.0;
        vec2 d = at.xz - hits[i].xz;
        float r = length(d);
        float x = (r - age * 1.5) * 11.0;
        g += d / max(r, 0.001) * sin(x) * exp(-x * x * 0.05 - age * 1.3) * level * 0.14 / sqrt(1.0 + r * 2.0);
    }
    return g;
}

// tiling value noise
float tileNoise(vec2 p, vec2 period) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = lumenHash(mod(i, period)), b = lumenHash(mod(i + vec2(1, 0), period));
    float c = lumenHash(mod(i + vec2(0, 1), period)), d = lumenHash(mod(i + 1.0, period));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// painted light net on the river bed, no photons traced
float caustic(vec2 p) {
    float t = GameTime * TAU;
    vec2 q = p * (TAU / 16.0);
    q += 0.12 * sin(q.yx * 6.0 + t * 300.0);
    float v = sin(q.x * 9.0 + q.y * 4.0 + t * 420.0) + sin(q.y * 10.0 - q.x * 3.0 - t * 360.0);
    return pow(1.0 - abs(v) * 0.5, 6.0);
}

// ---- lava: hot at the source, cooling into dark crust down the flow ----
// heat 1 = source (cracked, glowing), ~0.5 = flowing orange with crust patches, 0 = cooled black rope lava
vec3 lavaLook(vec2 xz, float heat, vec2 flow, float tilt) {
    // slow drift along the flow, faster on steeper ground
    vec2 drift = flow * GameTime * 96.0 * (0.4 + 0.6 * tilt);
    vec2 p = xz * 2.0;
    vec2 warp = vec2(tileNoise(p * 0.5 - drift * 0.25, vec2(16.0)),
                     tileNoise(p * 0.5 + 7.0 - drift * 0.25, vec2(16.0))) - 0.5;
    vec2 q = p + warp * 2.2 - drift;
    float base = tileNoise(q, vec2(32.0)) * 0.55 + tileNoise(q * 2.0, vec2(64.0)) * 0.30
               + tileNoise(q * 4.0, vec2(128.0)) * 0.15;
    float n = clamp((base - 0.25) / 0.5, 0.0, 1.0);

    // how much of the surface is crust: almost all far away, almost none at the source
    float thr = smoothstep(0.12, 0.88, heat);
    float crust = smoothstep(thr - 0.07, thr + 0.07, 1.0 - n);
    crust = clamp(crust * (1.0 - smoothstep(0.80, 0.96, heat)), 0.0, 1.0);

    // glowing cracks in the middle of the molten part (last picture: yellow veins on red)
    float ridge = 1.0 - abs(2.0 * tileNoise(q * 1.6 + 3.1, vec2(52.0)) - 1.0);
    float cracks = smoothstep(0.80, 0.97, ridge);

    vec3 deepRed = vec3(0.62, 0.07, 0.015);
    vec3 orange = vec3(1.00, 0.40, 0.04);
    vec3 yellow = vec3(1.00, 0.78, 0.22);
    vec3 molten = mix(deepRed, orange, smoothstep(0.15, 0.85, n));
    molten = mix(molten, yellow, cracks * (0.35 + 0.65 * heat));
    molten = mix(molten, yellow, smoothstep(0.55, 1.0, n) * heat * 0.6);
    molten *= 1.0 + 0.5 * heat;

    // cooled rope lava: grey-black with fine ridges, only a faint red glow in the cracks
    float rope = 0.5 + 0.5 * sin((q.x * 0.8 + q.y * 0.6 + base * 7.0) * 5.0);
    vec3 rock = mix(vec3(0.035, 0.032, 0.036), vec3(0.17, 0.15, 0.16), tileNoise(q * 3.0, vec2(96.0)));
    rock *= 0.65 + 0.7 * rope;
    vec3 glowCrack = deepRed * cracks * (0.25 + 0.9 * heat) * 1.4;
    // pahoehoe turns into rough clinker (aa) where cooled lava is sheared on a slope
    float aa = smoothstep(0.15, 0.6, tilt) * (1.0 - smoothstep(0.35, 0.65, heat));
    float lump = tileNoise(q * 5.0, vec2(160.0));
    float chip = tileNoise(q * 11.0 + 5.0, vec2(352.0));
    vec3 clinker = mix(vec3(0.02, 0.016, 0.015), vec3(0.20, 0.12, 0.09), smoothstep(0.3, 0.75, lump))
                 * (0.6 + 0.8 * chip);
    rock = mix(rock, clinker, aa);
    // bright breakout lines where a new toe pushes through the crust
    float toe = 1.0 - abs(2.0 * tileNoise(q * 0.7 + 11.0, vec2(22.4)) - 1.0);
    vec3 breakout = orange * smoothstep(0.955, 0.995, toe) * smoothstep(0.1, 0.5, heat) * crust;
    return mix(molten, rock + glowCrack, crust) + breakout;
}

// water that flows: soft long ripples pushed along the slope instead of frame-by-frame texture
vec2 flowRipple(vec2 xz, vec2 dir) {
    vec2 p = xz * 2.5 - dir * GameTime * 1500.0;
    vec2 e = vec2(0.25, 0.0);
    float a = tileNoise(p + e.xy, vec2(40.0)) - tileNoise(p - e.xy, vec2(40.0));
    float b = tileNoise(p + e.yx, vec2(40.0)) - tileNoise(p - e.yx, vec2(40.0));
    return vec2(a, b);
}

float linearZ(float d) {
    return ProjMat[3][2] / (d * 2.0 - 1.0 + ProjMat[2][2]);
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
    int kind = int(info.a * 255.0 + 0.5);
    bool water = kind == 255;
    bool lava = kind == 64;
    float fade = 1.0 - smoothstep(POM_NEAR, POM_FAR, dist);
    bool pbr = !water && !lava && hasTbn && size > 0.0 && fade > 0.0;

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

    // lava heat comes from the surface height: a source is nearly full, each block of flow is one level lower
    float heightFrac = fract(localPos.y + 0.001);
    float hx = dFdx(heightFrac), hy = dFdy(heightFrac);   // derivatives outside any branch
    float heat = 0.0;
    vec2 lavaFlow = vec2(0.0, 1.0);
    float lavaTilt = 0.0;
    if (lava && size > 0.0) {
        float h = N.y > 0.5 ? heightFrac : 0.62;
        heat = clamp((h - 0.12) / 0.78, 0.0, 1.0);
        if (N.y > 0.5) {
            // downhill direction from the height gradient on screen
            float det2 = px.x * py.z - px.z * py.x;
            if (abs(det2) > 1e-8) {
                vec2 g = vec2(py.z * hx - px.z * hy, -py.x * hx + px.x * hy) / det2;
                lavaTilt = clamp(length(g) * 2.0, 0.0, 1.0);
                if (lavaTilt > 0.02) lavaFlow = -normalize(g);
            }
        }
        uv = wrapUv(texCoord0, origin, size, atlas);
    }

    vec4 albedo = textureGrad(Sampler0, uv, dx, dy);
    vec4 color = albedo * vertexColor * ColorModulator;
    if (water && size > 0.0) {
        // mip 4 of a 16x16 sprite = its average colour: no pixel pattern, no frame stepping
        vec4 avg = textureLod(Sampler0, (origin + 0.5 * size) / atlas, 4.0);
        color = vec4(avg.rgb * vertexColor.rgb * ColorModulator.rgb, albedo.a * vertexColor.a * ColorModulator.a);
    }
    if (color.a < AlphaCutoff) discard;

    // sun position from GameTime
    vec3 sun = LumenSun;
    float day = lumenDay(sun);
    vec3 L = sun.y > -0.05 ? sun : -sun;
    vec3 H = normalize(L + V);

    float lit = mix(0.15, 1.0, day) * max(skyLight, 0.2);
    if (water && N.y > 0.7) {
        vec2 screen = gl_FragCoord.xy / vec2(textureSize(Sampler6, 0));
        float waterZ = linearZ(gl_FragCoord.z);
        float perZ = dist / waterZ;
        float bedZ = linearZ(textureLod(Sampler7, screen, 0.0).r);
        float thick = max(bedZ - waterZ, 0.0) * perZ;

        vec2 slope = waterSlope(localPos.xz) * mix(0.3, 1.0, smoothstep(0.0, 1.2, thick));
        slope += hitSlope(viewPos);
        // flowing water: gentle ripples travelling downhill, stronger on steeper surface
        float flowAmt = 1.0 - smoothstep(0.93, 0.995, N.y);
        if (flowAmt > 0.0) slope += flowRipple(localPos.xz, normalize(N.xz + 0.0001)) * flowAmt * 0.12;
        if (LumenRain > 0.0) slope += rainRipple(localPos.xz) * LumenRain * skyLight;
        vec3 wn = normalize(vec3(-slope.x, 1.0, -slope.y));

        // fake refraction: nudge the copied scene
        vec2 bent = screen + wn.xz * 0.05 * min(thick, 1.0) / max(1.0, dist * 0.15);
        float bentZ = linearZ(textureLod(Sampler7, bent, 0.0).r);
        if (bentZ > waterZ) thick = (bentZ - waterZ) * perZ;
        else bent = screen;

        // Beer-Lambert: red dies first
        vec3 through = exp(-thick * vec3(0.42, 0.10, 0.07));
        vec3 bed = textureLod(Sampler6, bent, 0.0).rgb;
        vec2 bedXZ = localPos.xz - V.xz * thick;
        float depthDown = thick * max(V.y, 0.0);
        bed *= 1.0 + caustic(bedXZ) * 0.7 * day * skyLight * exp(-depthDown * 0.3) * smoothstep(0.05, 0.4, depthDown);
        vec3 body = mix(color.rgb * 0.45, bed, through);

        vec3 R = reflect(-V, wn);
        R.y = abs(R.y);
        float fresnel = 0.02 + 0.98 * pow(1.0 - max(dot(V, wn), 0.0), 5.0);
        vec3 refl = mix(FogColor.rgb, lumenSky(R, sun), 0.55);
        float cloud = smoothstep(0.45, 0.75, lumenNoise(R.xz / (R.y + 0.2) * 3.0));
        refl = mix(refl, vec3(0.85, 0.88, 0.92) * mix(0.1, 1.0, day), cloud * 0.35);
        vec4 hit = traceReflection(viewPos, R);
        refl = mix(refl * mix(0.3, 1.0, skyLight), hit.rgb, hit.a);

        float glint = pow(max(dot(wn, H), 0.0), 220.0) * day * skyLight * (1.0 - LumenRain);
        float moonGlint = pow(max(dot(wn, H), 0.0), 320.0) * (1.0 - day) * step(sun.y, -0.05)
                        * skyLight * (1.0 - LumenRain);
        color.rgb = mix(body, refl, fresnel) + vec3(1.0, 0.9, 0.7) * glint * 1.4
                  + vec3(0.55, 0.68, 0.95) * moonGlint * 0.45;

        // foam on shores and on sloped, flowing water
        float edge = max(1.0 - smoothstep(0.0, 0.3, depthDown), (1.0 - smoothstep(0.96, 0.999, N.y)) * 0.45);
        float froth = tileNoise(localPos.xz * 4.0 + slope * 8.0 + GameTime * 640.0, vec2(64.0));
        color.rgb = mix(color.rgb, vec3(0.9, 0.93, 0.95) * lit, edge * smoothstep(0.35, 0.75, froth));
        color.a = 1.0;
    } else if (water && N.y < -0.7) {
        // seen from below: sky only inside a ~48.6 degree cone, mirror-like outside it
        vec2 slope = waterSlope(localPos.xz) + hitSlope(viewPos);
        if (LumenRain > 0.0) slope += rainRipple(localPos.xz) * LumenRain * skyLight;
        vec3 wn = normalize(vec3(-slope.x * 2.0, 1.0, -slope.y * 2.0));
        float cosUp = max(dot(-V, wn), 0.0);
        float window = smoothstep(0.62, 0.71, cosUp);
        float rim = window * (1.0 - window) * 4.0;
        vec3 mirror = vec3(0.012, 0.075, 0.12) * mix(0.3, 1.0, day);
        vec3 clear = lumenSky(normalize(vec3(-V.x * 1.33, max(cosUp, 0.1), -V.z * 1.33)), sun);
        color.rgb = mix(mirror, clear, window) + vec3(0.25, 0.45, 0.5) * rim * day * skyLight * 0.35;
        color.a = mix(0.82, 0.28, window);
    } else if (water && abs(N.y) < 0.5) {
        // waterfall: streaks of air sliding down
        vec2 q = vec2((localPos.x + localPos.z) * 6.0, localPos.y * 1.5 + GameTime * 9600.0);
        float streak = smoothstep(0.45, 0.85, tileNoise(q, vec2(96.0, 24.0)));
        color.rgb = mix(color.rgb, vec3(0.88, 0.93, 0.97) * lit, streak * 0.65);
        color.a = max(color.a, streak * 0.9);
    } else if (lava) {
        if (size > 0.0) color.rgb = lavaLook(localPos.xz, heat, lavaFlow, lavaTilt);
        else color.rgb = albedo.rgb;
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

    if (!water && !lava && N.y > 0.9) {
        // rain: darker ground and puddles that mirror the grey sky
        float wet = LumenRain * smoothstep(0.88, 0.96, skyLight);
        if (wet > 0.0) {
            float puddle = smoothstep(0.50, 0.68, tileNoise(localPos.xz * 0.5, vec2(8.0)));
            vec2 ring = rainRipple(localPos.xz) * puddle;
            vec3 pn = normalize(vec3(-ring.x, 1.0, -ring.y));
            float fr = 0.02 + 0.98 * pow(1.0 - max(dot(V, pn), 0.0), 5.0);
            vec3 grey = vec3(0.55, 0.60, 0.68) * mix(0.12, 1.0, day);
            color.rgb *= 1.0 - 0.28 * wet;
            color.rgb = mix(color.rgb, grey, clamp(fr * 2.0 + 0.12, 0.0, 0.8) * puddle * wet);
        }
        // snow sparkle that changes as you move
        if (min(albedo.r, albedo.g) > 0.86 && dist < 24.0) {
            float s = lumenHash(mod(floor(localPos.xz * 16.0), 256.0) + floor(V.xz * 24.0));
            color.rgb += step(0.992, s) * day * skyLight * 0.5 * (1.0 - LumenRain);
        }
    }

    // torches and lamps give warm light that falls off softly
    if (!water && !lava) {
        float torch = blockLight * blockLight * (1.0 - 0.8 * skyLight * lumenDay(sun));
        color.rgb *= mix(vec3(1.0), vec3(1.22, 0.98, 0.72), torch);
    }

    // golden sunlight, blue shade
    if (!water && !lava) {
        float facing = max(dot(N, L), 0.0);
        vec3 warm = mix(vec3(1.06, 1.02, 0.94), vec3(1.18, 0.98, 0.78), 1.0 - smoothstep(0.0, 0.5, sun.y));
        vec3 light = mix(vec3(0.86, 0.91, 1.02), warm, facing);
        color.rgb *= mix(vec3(1.0), light, day * skyLight);
    }

    float fog = vertexDistance <= FogStart ? 0.0 : smoothstep(FogStart, FogEnd, vertexDistance);
    fragColor = vec4(mix(color.rgb, FogColor.rgb, fog * FogColor.a), color.a);
}
