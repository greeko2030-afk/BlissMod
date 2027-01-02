#version 150

uniform sampler2D SceneColor;
uniform sampler2D SceneDepth;
uniform mat4 InvViewProj;
uniform mat4 ViewProj;
uniform vec3 SunDir;
uniform vec3 CameraPos;
uniform vec3 BiomeFog;
uniform float Density;
uniform float Outdoor;
uniform float Rain;
uniform float Thunder;
uniform float Overcast;
uniform float Seconds;
uniform int VolumetricClouds;
uniform int PlanarClouds;
uniform int Ssao;
uniform int Underwater;

in vec2 uv;
out vec4 fragColor;

//#COMMON

// ---- tuning values ----
const float FOG_BASE_Y = 63.0;
const float FOG_HEIGHT_FALLOFF = 0.045;
const float CLOUD_COVER = 0.50;
const int CLOUD_OCTAVES = 3;   // low-end PC: 3

float lm_clouds(vec2 p) {
    float sum = 0.0, amp = 0.5;
    for (int i = 0; i < CLOUD_OCTAVES; i++) {
        sum += amp * lumenNoise(p);
        p = p * 2.13 + 17.3;
        amp *= 0.5;
    }
    return sum;
}

float lm_distanceAt(vec2 at) {
    float d = texture(SceneDepth, at).r;
    vec4 p = InvViewProj * vec4(at * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    return length(p.xyz / p.w);
}

// soft shadow in corners and at block bases
float lm_ambientOcclusion(float dist) {
    if (dist > 32.0) return 1.0;
    vec2 radius = vec2(textureSize(SceneDepth, 0).y) / vec2(textureSize(SceneDepth, 0)) * min(0.45 / dist, 0.05);
    float turn = lumenHash(gl_FragCoord.xy) * 0.785;
    float occ = 0.0;
    for (int i = 0; i < 4; i++) {
        float a = turn + float(i) * 0.785398;
        vec2 o = vec2(cos(a), sin(a)) * radius;
        float diff = dist - 0.5 * (lm_distanceAt(uv + o) + lm_distanceAt(uv - o));
        occ += clamp(diff * 5.0, 0.0, 1.0) * (1.0 - smoothstep(0.5, 1.5, diff));
    }
    return 1.0 - occ * 0.12 * (1.0 - smoothstep(20.0, 32.0, dist));
}

// light shafts: march from the pixel toward the sun (or moon), blocked by solid geometry
float lm_godRays(vec3 lightDir) {
    vec4 clip = ViewProj * vec4(lightDir * 100.0, 1.0);
    if (clip.w <= 0.0) return 0.0;
    vec2 sunUv = clip.xy / clip.w * 0.5 + 0.5;
    float visible = 1.0 - smoothstep(0.7, 1.5, length(sunUv - 0.5));
    if (visible <= 0.0) return 0.0;
    vec2 delta = (sunUv - uv) / 24.0;
    vec2 at = uv + delta * lumenHash(gl_FragCoord.xy);
    float light = 0.0, weight = 1.0, total = 0.0;
    for (int i = 0; i < 24; i++) {
        float inside = step(0.0, at.x) * step(at.x, 1.0) * step(0.0, at.y) * step(at.y, 1.0);
        light += weight * inside * step(0.999999, texture(SceneDepth, at).r);
        total += weight;
        weight *= 0.93;
        at += delta;
    }
    return light / total * visible;
}

const float CLOUD_BOTTOM = 170.0;
const float CLOUD_TOP = 235.0;
const int CLOUD_STEPS = 24;

float lm_cloudNoise3(vec3 p) {
    float y = floor(p.y);
    float f = p.y - y;
    f = f * f * (3.0 - 2.0 * f);
    return mix(lumenNoise(p.xz + y * 37.1), lumenNoise(p.xz + (y + 1.0) * 37.1), f);
}

float lm_cloudDensity(vec3 p, float storm) {
    float h = (p.y - CLOUD_BOTTOM) / (CLOUD_TOP - CLOUD_BOTTOM);
    if (h < 0.0 || h > 1.0) return 0.0;
    vec3 q = (p + vec3(Seconds * 2.0, 0.0, 0.0)) * 0.012;
    float n = lm_cloudNoise3(q) * 0.60 + lm_cloudNoise3(q * 2.7) * 0.27 + lm_cloudNoise3(q * 6.1) * 0.13;
    float shape = smoothstep(0.0, 0.18, h) * (1.0 - smoothstep(0.45, 1.0, h));
    return clamp((n * shape - (0.40 - storm * 0.18)) * 4.0, 0.0, 1.0);
}

// rgb = cloud light, a = how much of the background is left
vec4 lm_cumulus(vec3 dir, float maxDist, float day, float storm) {
    vec4 result = vec4(0.0, 0.0, 0.0, 1.0);
    if (abs(dir.y) < 0.02) return result;
    float t0 = (CLOUD_BOTTOM - CameraPos.y) / dir.y;
    float t1 = (CLOUD_TOP - CameraPos.y) / dir.y;
    float near = max(min(t0, t1), 0.0);
    float far = min(min(max(t0, t1), maxDist), near + 500.0);
    if (far <= near || near > 1800.0) return result;
    float stepLen = (far - near) / float(CLOUD_STEPS);
    float t = near + stepLen * lumenHash(gl_FragCoord.xy);
    vec3 toLight = SunDir.y > 0.0 ? SunDir : -SunDir;
    float cday = smoothstep(-0.20, 0.06, SunDir.y);   // clouds stay lit until after sunset
    float golden = 1.0 - smoothstep(0.05, 0.45, abs(SunDir.y));
    vec3 sunColor = mix(vec3(0.05, 0.06, 0.10), mix(vec3(0.95, 0.90, 0.82), vec3(1.30, 0.70, 0.36), golden), cday)
                  * (1.0 - storm * 0.6);
    vec3 ambient = mix(vec3(0.02, 0.025, 0.05), mix(vec3(0.52, 0.62, 0.76), vec3(0.66, 0.50, 0.52), golden), cday)
                 * (1.0 - storm * 0.4);
    vec3 paleGrey = vec3(0.70, 0.73, 0.77) * mix(0.08, 1.0, cday) * (1.0 - Thunder * 0.5);
    sunColor *= 1.0 - Overcast * 0.75;
    ambient = mix(ambient, paleGrey, Overcast);
    for (int i = 0; i < CLOUD_STEPS; i++) {
        vec3 p = CameraPos + dir * t;
        float d = lm_cloudDensity(p, storm);
        if (d > 0.01) {
            float shadow = exp(-2.5 * lm_cloudDensity(p + toLight * 14.0, storm));
            float alpha = 1.0 - exp(-d * stepLen * 0.07);
            result.rgb += result.a * alpha * (ambient + sunColor * mix(0.35, 1.0, shadow) * 0.55);
            result.a *= 1.0 - alpha;
            if (result.a < 0.03) break;
        }
        t += stepLen;
    }
    // fade out toward the horizon
    float keep = 1.0 - smoothstep(900.0, 1800.0, near);
    result.rgb *= keep;
    result.a = mix(1.0, result.a, keep);
    return result;
}

// slow curtains of green and violet light on clear nights
vec3 lm_aurora(vec3 dir) {
    if (dir.y < 0.08) return vec3(0.0);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 8; i++) {
        float layer = float(i) / 8.0;
        vec2 p = dir.xz / dir.y * (1.0 + layer * 0.35);
        float wave = lumenNoise(p * 0.7 + vec2(Seconds * 0.015, 0.0)) * 3.0;
        float band = pow(max(1.0 - abs(sin(p.x * 1.3 + wave)), 0.0), 8.0) * lumenNoise(p * 2.0 - Seconds * 0.03);
        sum += mix(vec3(0.05, 0.9, 0.45), vec3(0.4, 0.2, 0.8), layer) * band * (1.0 - layer);
    }
    return sum * 0.16 * smoothstep(0.08, 0.35, dir.y);
}

// short screen-space march toward the sun: small objects cast shadows on the ground
float lm_contactShadow(vec3 rel, float dist) {
    if (dist > 40.0 || SunDir.y < 0.05) return 1.0;
    float jitter = lumenHash(gl_FragCoord.xy);
    for (int i = 1; i <= 10; i++) {
        vec3 p = rel * 0.996 + SunDir * (float(i) - jitter * 0.5) * 0.14;
        vec4 clip = ViewProj * vec4(p, 1.0);
        if (clip.w <= 0.0) break;
        vec2 at = clip.xy / clip.w * 0.5 + 0.5;
        if (any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) break;
        float behind = length(p) - lm_distanceAt(at);
        if (behind > 0.08 && behind < 0.7) return 0.78;
    }
    return 1.0;
}

vec3 lm_grade(vec3 color) {
    // roll off highlights; the grade curve below is only valid for 0..1
    color = mix(color, 0.8 + 0.2 * (1.0 - exp(-(color - 0.8) * 5.0)), step(0.8, color));
    color = clamp(color, 0.0, 1.0);
    // fitted ACES filmic curve, blended in lightly
    vec3 x = color * 0.8;
    vec3 film = clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
    color = mix(color, film, 0.35);

    // cinematic grade
    float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = mix(vec3(luma), color, 1.08);
    color = mix(color, color * color * (3.0 - 2.0 * color), 0.18);
    color += (lumenHash(gl_FragCoord.xy) - 0.5) / 255.0;
    return color;
}

// clear water: absorption (red dies first) plus scattering haze from suspended particles
vec3 lm_underwater(vec3 scene, vec3 dir, float dist, bool isSky, float day) {
    const vec3 ABSORB = vec3(0.060, 0.018, 0.011);   // per block
    const float SCATTER = 0.028;                     // turbidity: higher = murkier
    float light = (0.25 + 0.75 * day) * mix(0.35, 1.0, Outdoor);
    vec3 deep = vec3(0.012, 0.11, 0.19) * light * (0.55 + 0.9 * clamp(dir.y * 0.5 + 0.5, 0.0, 1.0));
    float d = isSky ? 160.0 : dist;
    vec3 color = (isSky ? deep : scene) * exp(-ABSORB * d);

    // drifting, uneven cloud of particles, not a flat painted layer
    vec3 mid = CameraPos + dir * min(d, 12.0);
    float plume = 0.6 + 0.8 * lumenNoise(mid.xz * 0.12 + vec2(mid.y * 0.2, Seconds * 0.08));
    float veil = 1.0 - exp(-SCATTER * plume * d);
    color = mix(color, deep * 1.25 + vec3(0.0, 0.025, 0.02) * light, veil);

    // sun shafts swaying with the surface waves
    vec3 sun = SunDir.y > 0.0 ? SunDir : -SunDir;
    float shafts = 0.0;
    for (int i = 0; i < 8; i++) {
        float t = (float(i) + lumenHash(gl_FragCoord.xy)) * 2.5;
        if (t > d) break;
        vec3 p = CameraPos + dir * t;
        vec2 top = p.xz + sun.xz / max(sun.y, 0.25) * max(63.0 - p.y, 0.0);
        float n = lumenNoise(top * 0.45 + vec2(Seconds * 0.35, Seconds * 0.22))
                * lumenNoise(top * 0.80 - vec2(Seconds * 0.25, 0.0));
        shafts += smoothstep(0.30, 0.62, n) * exp(-t * 0.09);
    }
    color += vec3(0.20, 0.52, 0.55) * shafts * 0.07 * day * Outdoor * (1.0 - Rain * 0.7);

    // tiny floating specks close to the eye
    for (int i = 0; i < 4; i++) {
        float t = 1.2 + float(i) * 1.4;
        if (t > d) break;
        vec3 p = (CameraPos + dir * t) * 3.0 + vec3(Seconds * 0.12, Seconds * 0.05, Seconds * 0.08);
        vec3 c = floor(p);
        if (lumenHash(c.xz + c.y * 17.0) > 0.93) {
            color += vec3(0.30, 0.42, 0.40) * light * (1.0 - smoothstep(0.04, 0.12, length(fract(p) - 0.5)));
        }
    }
    return color;
}

void main() {
    vec3 scene = texture(SceneColor, uv).rgb;
    float depth = texture(SceneDepth, uv).r;

    vec4 h = InvViewProj * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec3 rel = h.xyz / h.w;
    vec3 dir = normalize(rel);
    bool isSky = depth >= 0.999999;
    float dist = isSky ? 320.0 : length(rel);

    float day = lumenDay(SunDir);
    if (Underwater == 1) {
        vec3 c = lm_underwater(scene, dir, dist, isSky, day);
        if (!isSky && Ssao == 1) c *= lm_ambientOcclusion(dist);
        fragColor = vec4(lm_grade(c), 1.0);
        return;
    }
    float storm = max(Rain * Overcast * 0.6, Thunder);
    float sunAmount = pow(max(dot(dir, SunDir), 0.0), 8.0) * day * (1.0 - Rain);
    vec3 gray = mix(vec3(0.45, 0.49, 0.54), vec3(0.68, 0.71, 0.75), Overcast * (1.0 - Thunder)) * mix(0.12, 1.0, day);

    vec3 color = scene;
    if (isSky) {
        vec3 sky = lumenSky(dir, SunDir);
        sky += vec3(1.0, 0.92, 0.75) * smoothstep(0.9993, 0.9997, dot(dir, SunDir)) * (1.0 - Rain);
        // forward scattering: soft halo around the sun
        float mu = max(dot(dir, SunDir), 0.0);
        sky += vec3(1.0, 0.75, 0.45) * (pow(mu, 32.0) * 0.18 + pow(mu, 256.0) * 0.25) * day * (1.0 - Rain);
        sky += lm_aurora(dir) * (1.0 - day) * (1.0 - Rain);
        // keep the vanilla moon and stars at night
        sky += max(scene - 0.25, 0.0) * (1.0 - day);

        if (PlanarClouds == 1 && dir.y > 0.0) {
            vec2 p = dir.xz / (dir.y + 0.12) * 1.6 + vec2(Seconds * 0.008, 0.0) + CameraPos.xz * 0.0008;
            float n = lm_clouds(p * vec2(0.6, 1.8));
            float cover = smoothstep(CLOUD_COVER - max(storm, Overcast) * 0.3, CLOUD_COVER + 0.28 - max(storm, Overcast) * 0.2, n);
            float cday = smoothstep(-0.20, 0.06, SunDir.y);
            float golden = 1.0 - smoothstep(0.05, 0.45, abs(SunDir.y));
            vec3 lit = mix(vec3(0.06, 0.07, 0.11), mix(vec3(0.88, 0.90, 0.94), vec3(1.0, 0.66, 0.42), golden), cday);
            vec3 shade = mix(vec3(0.03, 0.035, 0.06), mix(vec3(0.55, 0.61, 0.70), vec3(0.62, 0.43, 0.47), golden), cday);
            vec3 cloud = mix(lit, shade, smoothstep(0.5, 0.82, n));
            cloud = mix(cloud, gray * 1.05, Overcast);
            sky = mix(sky, cloud, cover * smoothstep(0.0, 0.18, dir.y) * mix(0.45, 0.85, Overcast));
        }
        color = mix(scene, mix(sky, gray, max(storm * 0.8, Overcast * 0.5)), Outdoor);
    }

    if (!isSky && Ssao == 1) color *= lm_ambientOcclusion(dist);
    if (!isSky) color *= mix(1.0, lm_contactShadow(rel, dist), Outdoor * (1.0 - storm));

    // height fog: dense low down, thin higher up
    float camF = exp(-FOG_HEIGHT_FALLOFF * clamp(CameraPos.y - FOG_BASE_Y, -16.0, 200.0));
    float k = FOG_HEIGHT_FALLOFF * dir.y * dist;
    float along = abs(k) < 0.001 ? 1.0 : (1.0 - exp(-clamp(k, -8.0, 40.0))) / k;

    vec2 wp = CameraPos.xz + rel.xz * 0.5;
    float patchy = 0.7 + 0.6 * lumenNoise(wp * 0.045 + vec2(Seconds * 0.05, 0.0));

    float golden = 1.0 - smoothstep(0.0, 0.35, abs(SunDir.y));
    float amount = Density * (1.0 + golden * 1.2) * (1.0 + Rain * 1.5) * camF * along * dist * patchy;
    float fog = (1.0 - exp(-amount)) * Outdoor;
    if (isSky) fog *= 1.0 - smoothstep(0.0, 0.45, dir.y);

    vec3 fogColor = BiomeFog * mix(0.10, 1.0, day);
    vec3 horizonSky = lumenSky(normalize(vec3(dir.x, 0.03, dir.z + 0.001)), SunDir);
    fogColor = mix(fogColor, horizonSky, golden * 0.6);
    fogColor = mix(fogColor, gray, storm * 0.5);
    fogColor += vec3(0.35, 0.24, 0.10) * sunAmount;
    color = mix(color, fogColor, clamp(fog, 0.0, 0.93));

    if (VolumetricClouds == 1) {
        vec4 c = lm_cumulus(dir, isSky ? 1.0e6 : dist, day, max(storm, Overcast * 0.8));
        color = mix(color, color * c.a + c.rgb, Outdoor);
    }

    vec3 lightDir = SunDir.y > -0.05 ? SunDir : -SunDir;
    float nearSun = pow(max(dot(dir, lightDir), 0.0), 4.0);
    if (nearSun > 0.02) {
        vec3 rayColor = SunDir.y > -0.05
            ? mix(vec3(1.0, 0.86, 0.62), vec3(1.0, 0.55, 0.22), golden) * (0.40 + 0.30 * golden) * max(day, golden)
            : vec3(0.35, 0.45, 0.70) * 0.14;
        float rays = lm_godRays(lightDir) * nearSun * (isSky ? 0.45 : 1.0) * (1.0 - storm) * Outdoor;
        color += rayColor * rays * (1.0 - clamp(color, 0.0, 1.0));
    }

    fragColor = vec4(lm_grade(color), 1.0);
}
