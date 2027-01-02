#version 150

uniform sampler2D SceneColor;
uniform sampler2D SceneDepth;
uniform mat4 ViewProj;
uniform mat4 InvViewProj;
uniform vec3 SunDir;
uniform float Rain;
uniform float Outdoor;
uniform int Bloom;
uniform int DepthOfField;
uniform int LensFlare;
uniform int ChromaticAberration;

in vec2 uv;
out vec4 fragColor;

float lm_distanceAt(vec2 at) {
    float d = texture(SceneDepth, at).r;
    if (d >= 0.999999) return 512.0;
    vec4 p = InvViewProj * vec4(at * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    return length(p.xyz / p.w);
}

vec2 lm_spiral(int i, float count) {
    float a = float(i) * 2.39996;
    return vec2(cos(a), sin(a)) * sqrt((float(i) + 0.5) / count);
}

void main() {
    vec2 size = vec2(textureSize(SceneColor, 0));
    vec2 px = 1.0 / size;
    float scale = size.y / 1080.0;
    vec3 color = texture(SceneColor, uv).rgb;

    // focus follows the crosshair; only clearly out-of-focus pixels blur
    if (DepthOfField == 1) {
        float focus = clamp(lm_distanceAt(vec2(0.5)), 2.0, 96.0);
        float d = lm_distanceAt(uv);
        float blur = smoothstep(0.35, 1.6, abs(d - focus) / focus) * (d < focus ? 1.0 : 0.6);
        // when looking into the distance, keep the sky and clouds sharp
        if (d >= 512.0 && focus > 24.0) blur = 0.0;
        float radius = blur * 7.0 * scale;
        if (radius > 0.6) {
            vec3 sum = color;
            for (int i = 0; i < 16; i++) sum += texture(SceneColor, uv + lm_spiral(i, 16.0) * radius * px).rgb;
            color = sum / 17.0;
        }
    }

    if (ChromaticAberration == 1) {
        vec2 fromCenter = uv - 0.5;
        vec2 shift = fromCenter * dot(fromCenter, fromCenter) * 0.008;
        color.r += texture(SceneColor, uv + shift).r - texture(SceneColor, uv).r;
        color.b += texture(SceneColor, uv - shift).b - texture(SceneColor, uv).b;
        color = clamp(color, 0.0, 1.0);
    }

    // high threshold and screen blend, so a bright sky cannot wash out
    if (Bloom == 1) {
        vec3 sum = vec3(0.0);
        for (int i = 0; i < 24; i++) {
            vec3 c = texture(SceneColor, uv + lm_spiral(i, 24.0) * 40.0 * scale * px).rgb;
            sum += c * smoothstep(0.86, 1.0, dot(c, vec3(0.2126, 0.7152, 0.0722)));
        }
        color += (1.0 - color) * sum / 24.0 * 0.45;
    }

    if (LensFlare == 1 && SunDir.y > 0.0) {
        vec4 clip = ViewProj * vec4(SunDir * 100.0, 1.0);
        if (clip.w > 0.0) {
            vec2 sun = clip.xy / clip.w * 0.5 + 0.5;
            if (all(greaterThan(sun, vec2(0.0))) && all(lessThan(sun, vec2(1.0)))
                    && texture(SceneDepth, sun).r >= 0.999999) {
                // clouds in front of the sun dim the flare
                vec3 s = texture(SceneColor, sun).rgb;
                float strength = smoothstep(0.75, 0.98, dot(s, vec3(0.333))) * (1.0 - Rain) * Outdoor;
                vec2 aspect = vec2(size.x / size.y, 1.0);
                vec3 flare = vec3(0.0);
                for (int i = 1; i <= 4; i++) {
                    vec2 ghost = mix(sun, 1.0 - sun, float(i) * 0.35);
                    float r = 0.02 + 0.018 * float(i);
                    float disc = 1.0 - smoothstep(r * 0.7, r, length((uv - ghost) * aspect));
                    flare += disc * mix(vec3(1.0, 0.6, 0.3), vec3(0.3, 0.6, 1.0), float(i) / 4.0) * 0.07;
                }
                flare += vec3(1.0, 0.8, 0.5) * 0.12 * exp(-9.0 * length((uv - sun) * aspect));
                color += (1.0 - color) * flare * strength;
            }
        }
    }

    fragColor = vec4(color, 1.0);
}
