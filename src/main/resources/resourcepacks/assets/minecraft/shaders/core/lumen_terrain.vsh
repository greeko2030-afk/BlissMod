#version 150

in vec3 Position;
in vec4 Color;
in vec2 UV0;
in ivec2 UV2;
in vec3 Normal;

uniform sampler2D Sampler2;
uniform mat4 ModelViewMat;
uniform mat4 ProjMat;
uniform vec3 ChunkOffset;
uniform int FogShape;
uniform sampler2D Sampler0;
uniform sampler2D Sampler5;
uniform float GameTime;
uniform float LumenRain;
uniform vec4 LumenFall0, LumenFall1, LumenFall2, LumenFall3;
uniform vec4 LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7;


out float vertexDistance;
out vec4 vertexColor;
out vec2 texCoord0;
out vec3 viewPos;     // camera-relative, world axis
out vec3 localPos;    // position inside the chunk section
out float skyLight;
out float blockLight;
out vec3 smoothNormal;
out vec3 plainLight;   // lightmap without the biome tint

void main() {
    vec3 pos = Position + ChunkOffset;
    // fake wind: only vertices move, nothing is simulated
    vec4 info = textureLod(Sampler5, UV0, 0.0);
    int kind = int(info.a * 255.0 + 0.5);
    if (kind == 128 || kind == 160 || kind == 192 || kind == 200) {
        float t = GameTime * 6.28318530718;
        vec3 q = Position * (6.28318530718 / 16.0);
        float phase = q.x * 3.0 + q.z * 2.0 + (kind >= 192 ? q.y * 5.0 : 0.0);
        vec2 sway = vec2(sin(t * 500.0 + phase), cos(t * 620.0 + phase))
                  * (1.0 + LumenRain * 1.5) * float(UV2.y) / 240.0;
        if (kind >= 192) {
            pos.xz += sway * 0.022;
        } else {
            float inSprite = UV0.y * float(textureSize(Sampler0, 0).y) - floor(info.g * 255.0 + 0.5) * 16.0;
            float top = step(inSprite, floor(info.b * 255.0 + 0.5) * 8.0);
            float weight = kind == 160 ? 1.0 + top : top;
            pos.xz += sway * 0.05 * weight;
            // bend away from whoever passed, then wobble back like a spring
            vec4 hits[8] = vec4[8](LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7);
            vec2 bend = vec2(0.0);
            for (int i = 0; i < 8; i++) {
                float level = floor(hits[i].w / 10.0);
                if (level < 1.0 || abs(pos.y - hits[i].y - 0.5) > 1.2) continue;
                float age = hits[i].w - level * 10.0;
                vec2 d = pos.xz - hits[i].xz;
                float near = 1.0 - smoothstep(0.2, 0.5 + level * 0.25, length(d));
                vec2 push = normalize(d + 0.0001) * near * exp(-age * 2.5) * cos(age * 11.0) * 0.35;
                if (dot(push, push) > dot(bend, bend)) bend = push;
            }
            pos.xz += bend * weight;
        }
    }
    // newly flowed fluid rises or sinks smoothly from its old height (alpha 255 = no motion data)
    ivec2 lightUv = UV2 & 255;
    bool fluid = kind == 255 || kind == 64;
    int code = int(Color.a * 255.0 + 0.5);
    if (fluid && code != 255 && (code & 127) != 64) {
        int since = (UV2.x >> 8) | ((UV2.y >> 8) << 7) | ((code >> 7) << 14);
        float age = mod(GameTime * 24000.0 - float(since) + 100.0, 24000.0) - 100.0;
        float done = smoothstep(0.0, kind == 64 ? 40.0 : 8.0, age);
        pos.y += float((code & 127) - 64) / 63.0 * (1.0 - done);
    }
    // only raised fluid surface vertices move (block corners stay put, so no gaps)
    if ((kind == 255 || kind == 64) && fract(Position.y) > 0.05) {
        vec2 w = Position.xz * (6.28318530718 / 16.0);
        float t = GameTime * 6.28318530718;
        if (kind == 255) {
            pos.y += (sin(w.x * 3.0 + w.y + t * 600.0) * 0.6 + sin(w.y * 5.0 - w.x * 2.0 + t * 880.0) * 0.4)
                     * (0.035 + LumenRain * 0.015) - 0.015;
            // impacts really move the surface: a dip first, then rings running outward
            vec4 hits[8] = vec4[8](LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7);
            for (int i = 0; i < 8; i++) {
                float level = floor(hits[i].w / 10.0);
                if (level < 1.0 || abs(pos.y - hits[i].y) > 1.0) continue;
                float age = hits[i].w - level * 10.0;
                float r = length(pos.xz - hits[i].xz);
                float x = (r - age * 1.4) * 5.0;
                pos.y += level * (0.022 * cos(x) * exp(-x * x * 0.08 - age * 1.2)
                                  - 0.05 * exp(-r * r * 6.0 - age * 8.0));
            }
            vec4 streams[4] = vec4[4](LumenFall0, LumenFall1, LumenFall2, LumenFall3);
            for (int i = 0; i < 4; i++) {
                if (streams[i].w < 0.5 || abs(pos.y - streams[i].y) > 1.0) continue;
                float r = length(pos.xz - streams[i].xz);
                pos.y += 0.05 * sin(r * 5.0 - t * 2400.0) * exp(-r * 0.6) - 0.07 * exp(-r * r * 3.0);
            }
        } else {
            // rounded toes plus slow swelling as fresh lava pushes under the crust
            float lobe = sin(w.x * 3.0 + sin(w.y * 2.0)) * sin(w.y * 3.0 + sin(w.x * 2.0));
            float swell = 0.5 + 0.5 * sin(t * 90.0 + w.x * 2.0 + w.y);
            pos.y += lobe * lobe * (0.05 + 0.03 * swell) - 0.015;
        }
    }
    gl_Position = ProjMat * ModelViewMat * vec4(pos, 1.0);

    vertexDistance = FogShape == 0 ? length(pos) : max(length(pos.xz), abs(pos.y));
    vec2 light = clamp(vec2(lightUv) / 256.0, vec2(0.5 / 16.0), vec2(15.5 / 16.0));
    vertexColor = vec4(Color.rgb, fluid ? 1.0 : Color.a) * texture(Sampler2, light);
    texCoord0 = UV0;
    plainLight = texture(Sampler2, light).rgb;
    viewPos = pos;
    localPos = Position;
    smoothNormal = Normal;
    blockLight = clamp(float(lightUv.x) / 240.0, 0.0, 1.0);
    skyLight = clamp(float(lightUv.y) / 240.0, 0.0, 1.0);
}
