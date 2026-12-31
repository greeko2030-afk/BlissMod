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
uniform vec4 LumenHit0, LumenHit1, LumenHit2, LumenHit3, LumenHit4, LumenHit5, LumenHit6, LumenHit7;


out float vertexDistance;
out vec4 vertexColor;
out vec2 texCoord0;
out vec3 viewPos;     // camera-relative, world axis
out vec3 localPos;    // position inside the chunk section
out float skyLight;

void main() {
    vec3 pos = Position + ChunkOffset;
    // fake wind: only vertices move, nothing is simulated
    vec4 info = textureLod(Sampler5, UV0, 0.0);
    int kind = int(info.a * 255.0 + 0.5);
    if (kind == 128 || kind == 160 || kind == 192) {
        float t = GameTime * 6.28318530718;
        vec3 q = Position * (6.28318530718 / 16.0);
        float phase = q.x * 3.0 + q.z * 2.0 + (kind == 192 ? q.y * 5.0 : 0.0);
        vec2 sway = vec2(sin(t * 500.0 + phase), cos(t * 620.0 + phase))
                  * (1.0 + LumenRain * 1.5) * float(UV2.y) / 240.0;
        if (kind == 192) {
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
    gl_Position = ProjMat * ModelViewMat * vec4(pos, 1.0);

    vertexDistance = FogShape == 0 ? length(pos) : max(length(pos.xz), abs(pos.y));
    vec2 light = clamp(vec2(UV2) / 256.0, vec2(0.5 / 16.0), vec2(15.5 / 16.0));
    vertexColor = Color * texture(Sampler2, light);
    texCoord0 = UV0;
    viewPos = pos;
    localPos = Position;
    skyLight = clamp(float(UV2.y) / 240.0, 0.0, 1.0);
}
