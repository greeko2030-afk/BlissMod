#version 150

uniform sampler2D SceneColor;
uniform sampler2D SceneDepth;
uniform mat4 InvViewProj;
uniform vec3 SunDir;
uniform vec3 CameraPos;
uniform vec3 BiomeFog;
uniform float Density;
uniform float Outdoor;
uniform float Rain;
uniform float Thunder;
uniform float Seconds;

in vec2 uv;
out vec4 fragColor;

//#COMMON

// ---- tune korar jayga ----
const float FOG_BASE_Y = 63.0;
const float FOG_HEIGHT_FALLOFF = 0.045;
const float CLOUD_COVER = 0.46;
const int CLOUD_OCTAVES = 4;   // low-end PC: 3

float clouds(vec2 p) {
    float sum = 0.0, amp = 0.5;
    for (int i = 0; i < CLOUD_OCTAVES; i++) {
        sum += amp * lumenNoise(p);
        p = p * 2.13 + 17.3;
        amp *= 0.5;
    }
    return sum;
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
    float storm = max(Rain * 0.6, Thunder);
    float sunAmount = pow(max(dot(dir, SunDir), 0.0), 8.0) * day * (1.0 - Rain);
    vec3 gray = vec3(0.45, 0.49, 0.54) * mix(0.12, 1.0, day);

    vec3 color = scene;
    if (isSky) {
        vec3 sky = lumenSky(dir, SunDir);
        sky += vec3(1.0, 0.92, 0.75) * smoothstep(0.9993, 0.9997, dot(dir, SunDir)) * (1.0 - Rain);
        // raat e vanilla moon/star rekhe dei
        sky += max(scene - 0.25, 0.0) * (1.0 - day);

        if (dir.y > 0.0) {
            vec2 p = dir.xz / (dir.y + 0.12) * 1.6 + vec2(Seconds * 0.008, 0.0) + CameraPos.xz * 0.0008;
            float n = clouds(p);
            float cover = smoothstep(CLOUD_COVER - storm * 0.3, CLOUD_COVER + 0.28 - storm * 0.2, n);
            vec3 lit = mix(vec3(0.06, 0.07, 0.11), vec3(0.95, 0.96, 0.98), day);
            vec3 shade = mix(vec3(0.03, 0.035, 0.06), vec3(0.55, 0.61, 0.70), day);
            vec3 cloud = mix(lit, shade, smoothstep(0.5, 0.82, n));
            sky = mix(sky, cloud, cover * smoothstep(0.0, 0.18, dir.y));
        }
        color = mix(scene, mix(sky, gray, storm * 0.8), Outdoor);
    }

    // height fog: nich e ghono, upore patla
    float camF = exp(-FOG_HEIGHT_FALLOFF * clamp(CameraPos.y - FOG_BASE_Y, -16.0, 200.0));
    float k = FOG_HEIGHT_FALLOFF * dir.y * dist;
    float along = abs(k) < 0.001 ? 1.0 : (1.0 - exp(-clamp(k, -8.0, 40.0))) / k;

    vec2 wp = CameraPos.xz + rel.xz * 0.5;
    float patchy = 0.7 + 0.6 * lumenNoise(wp * 0.045 + vec2(Seconds * 0.05, 0.0));

    float amount = Density * (1.0 + Rain * 1.5) * camF * along * dist * patchy;
    float fog = (1.0 - exp(-amount)) * Outdoor;
    if (isSky) fog *= 1.0 - smoothstep(0.0, 0.45, dir.y);

    vec3 fogColor = BiomeFog * mix(0.10, 1.0, day);
    fogColor = mix(fogColor, gray, storm * 0.5);
    fogColor += vec3(0.35, 0.24, 0.10) * sunAmount;
    color = mix(color, fogColor, clamp(fog, 0.0, 0.93));

    // cinematic grade
    float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = mix(vec3(luma), color, 1.08);
    color = mix(color, color * color * (3.0 - 2.0 * color), 0.18);
    color += (lumenHash(gl_FragCoord.xy) - 0.5) / 255.0;

    fragColor = vec4(color, 1.0);
}
