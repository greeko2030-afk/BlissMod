package dev.lumenlite;

import com.mojang.blaze3d.platform.GlStateManager;
import com.mojang.blaze3d.systems.RenderSystem;
import net.fabricmc.fabric.api.client.rendering.v1.WorldRenderContext;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import net.minecraft.client.render.Camera;
import net.minecraft.client.world.ClientWorld;
import net.minecraft.world.World;
import org.joml.Matrix4f;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL14;
import org.lwjgl.opengl.GL20;
import org.lwjgl.opengl.GL30;
import org.lwjgl.system.MemoryStack;

import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

/** One fullscreen pass: biome fog, sky, cloud, color grade. Raw LWJGL. */
public final class AtmospherePass {
    private static final Atmosphere ATMOSPHERE = new Atmosphere();
    private static int program, postProgram, vao, colorTex, depthTex, width, height;
    private static boolean failed;

    private AtmospherePass() {}

    public static void render(WorldRenderContext context) {
        ClientWorld world = context.world();
        Camera camera = context.camera();
        if (failed || world.getRegistryKey() != World.OVERWORLD) return;
        // lava and powder snow keep the vanilla fog; clear water gets its own look
        String submersion = camera.getSubmersionType().name();
        boolean underwater = submersion.equals("WATER") && Config.clearWater;
        if (!submersion.equals("NONE") && !underwater) return;

        if (program == 0 && !init()) return;

        Framebuffer main = MinecraftClient.getInstance().getFramebuffer();
        float tickDelta = context.tickCounter().getTickDelta(false);
        ATMOSPHERE.update(world, camera.getBlockPos());

        int prevProgram = GL11.glGetInteger(GL20.GL_CURRENT_PROGRAM);
        int prevVao = GL11.glGetInteger(GL30.GL_VERTEX_ARRAY_BINDING);

        // unit 1: depth
        GlStateManager._activeTexture(GL13.GL_TEXTURE1);
        int prevTex1 = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);
        // unit 0: color
        GlStateManager._activeTexture(GL13.GL_TEXTURE0);
        int prevTex0 = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);

        resize(main.textureWidth, main.textureHeight);
        main.beginWrite(false);

        GlStateManager._bindTexture(colorTex);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
        GlStateManager._activeTexture(GL13.GL_TEXTURE1);
        GlStateManager._bindTexture(depthTex);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);

        RenderSystem.disableDepthTest();
        RenderSystem.depthMask(false);
        RenderSystem.disableBlend();
        RenderSystem.disableCull();

        GL20.glUseProgram(program);
        setUniforms(context, world, camera, tickDelta);
        GL20.glUniform1i(loc("Underwater"), underwater ? 1 : 0);
        GL30.glBindVertexArray(vao);
        GL11.glDrawArrays(GL11.GL_TRIANGLES, 0, 3);

        // second pass reads the finished atmosphere image
        GlStateManager._activeTexture(GL13.GL_TEXTURE0);
        GlStateManager._bindTexture(colorTex);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
        GL20.glUseProgram(postProgram);
        setPostUniforms(context, world, tickDelta);
        GL11.glDrawArrays(GL11.GL_TRIANGLES, 0, 3);

        GL30.glBindVertexArray(prevVao);
        GL20.glUseProgram(prevProgram);
        GlStateManager._bindTexture(prevTex1);
        GlStateManager._activeTexture(GL13.GL_TEXTURE0);
        GlStateManager._bindTexture(prevTex0);

        RenderSystem.enableCull();
        RenderSystem.depthMask(true);
        RenderSystem.enableDepthTest();
    }

    private static void setUniforms(WorldRenderContext context, ClientWorld world, Camera camera, float tickDelta) {
        Matrix4f inverse = new Matrix4f(context.projectionMatrix()).mul(context.positionMatrix()).invert();
        try (MemoryStack stack = MemoryStack.stackPush()) {
            GL20.glUniformMatrix4fv(loc("InvViewProj"), false, inverse.get(stack.mallocFloat(16)));
        }
        Matrix4f viewProj = new Matrix4f(context.projectionMatrix()).mul(context.positionMatrix());
        try (MemoryStack stack = MemoryStack.stackPush()) {
            GL20.glUniformMatrix4fv(loc("ViewProj"), false, viewProj.get(stack.mallocFloat(16)));
        }
        float angle = world.getSkyAngleRadians(tickDelta);
        float rain = world.getRainGradient(tickDelta);
        float thunder = world.getThunderGradient(tickDelta);
        float seconds = (world.getTime() % 24000L + tickDelta) / 20.0f;

        GL20.glUniform1i(loc("SceneColor"), 0);
        GL20.glUniform1i(loc("SceneDepth"), 1);
        GL20.glUniform3f(loc("SunDir"), (float) -Math.sin(angle), (float) Math.cos(angle), 0.0f);
        GL20.glUniform3f(loc("CameraPos"),
                (float) (camera.getPos().x % 4096.0), (float) camera.getPos().y, (float) (camera.getPos().z % 4096.0));
        GL20.glUniform3f(loc("BiomeFog"), ATMOSPHERE.r, ATMOSPHERE.g, ATMOSPHERE.b);
        GL20.glUniform1f(loc("Density"), ATMOSPHERE.density);
        GL20.glUniform1f(loc("Outdoor"), ATMOSPHERE.outdoor);
        GL20.glUniform1f(loc("Rain"), rain);
        GL20.glUniform1f(loc("Thunder"), thunder);
        GL20.glUniform1f(loc("Overcast"), Weather.overcast);
        GL20.glUniform1f(loc("Seconds"), seconds);
        GL20.glUniform1i(loc("VolumetricClouds"), Config.volumetricClouds ? 1 : 0);
        GL20.glUniform1i(loc("PlanarClouds"), Config.planarClouds ? 1 : 0);
        GL20.glUniform1i(loc("Ssao"), Config.ssao ? 1 : 0);
    }

    private static void setPostUniforms(WorldRenderContext context, ClientWorld world, float tickDelta) {
        Matrix4f viewProj = new Matrix4f(context.projectionMatrix()).mul(context.positionMatrix());
        Matrix4f inverse = new Matrix4f(viewProj).invert();
        try (MemoryStack stack = MemoryStack.stackPush()) {
            GL20.glUniformMatrix4fv(post("ViewProj"), false, viewProj.get(stack.mallocFloat(16)));
            GL20.glUniformMatrix4fv(post("InvViewProj"), false, inverse.get(stack.mallocFloat(16)));
        }
        float angle = world.getSkyAngleRadians(tickDelta);
        GL20.glUniform1i(post("SceneColor"), 0);
        GL20.glUniform1i(post("SceneDepth"), 1);
        GL20.glUniform3f(post("SunDir"), (float) -Math.sin(angle), (float) Math.cos(angle), 0.0f);
        GL20.glUniform1f(post("Rain"), world.getRainGradient(tickDelta));
        GL20.glUniform1f(post("Outdoor"), ATMOSPHERE.outdoor);
        GL20.glUniform1i(post("Bloom"), Config.bloom ? 1 : 0);
        GL20.glUniform1i(post("DepthOfField"), Config.depthOfField ? 1 : 0);
        GL20.glUniform1i(post("LensFlare"), Config.lensFlare ? 1 : 0);
        GL20.glUniform1i(post("ChromaticAberration"), Config.chromaticAberration ? 1 : 0);
    }

    private static int post(String name) {
        return GL20.glGetUniformLocation(postProgram, name);
    }

    private static int loc(String name) {
        return GL20.glGetUniformLocation(program, name);
    }

    private static void resize(int w, int h) {
        if (w == width && h == height) return;
        if (colorTex != 0) GlStateManager._deleteTexture(colorTex);
        if (depthTex != 0) GlStateManager._deleteTexture(depthTex);
        width = w;
        height = h;
        colorTex = texture(GL11.GL_RGBA8, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE);
        depthTex = texture(GL14.GL_DEPTH_COMPONENT24, GL11.GL_DEPTH_COMPONENT, GL11.GL_FLOAT);
    }

    private static int texture(int internalFormat, int format, int type) {
        int id = GlStateManager._genTexture();
        GlStateManager._bindTexture(id);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_NEAREST);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_NEAREST);
        GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, internalFormat, width, height, 0, format, type, (ByteBuffer) null);
        return id;
    }

    private static boolean init() {
        try {
            String common = read("/resourcepacks/lumen_core/assets/minecraft/shaders/include/lumen_common.glsl");
            String vs = read("/assets/lumenlite/post/atmosphere.vsh");
            int atmosphere = link(vs, read("/assets/lumenlite/post/atmosphere.fsh").replace("//#COMMON", common));
            postProgram = link(vs, read("/assets/lumenlite/post/post.fsh"));
            vao = GL30.glGenVertexArrays();
            program = atmosphere;
            // shows which backend runs the GL calls (native, D3D12, Zink/Vulkan)
            LumenLite.LOG.info("Renderer: {} | {}", GL11.glGetString(GL11.GL_RENDERER), GL11.glGetString(GL11.GL_VERSION));
            return true;
        } catch (Exception e) {
            failed = true;
            LumenLite.LOG.error("Atmosphere pass disabled", e);
            return false;
        }
    }

    private static int link(String vs, String fs) {
        int v = compile(GL20.GL_VERTEX_SHADER, vs);
        int f = compile(GL20.GL_FRAGMENT_SHADER, fs);
        int p = GL20.glCreateProgram();
        GL20.glAttachShader(p, v);
        GL20.glAttachShader(p, f);
        GL20.glLinkProgram(p);
        if (GL20.glGetProgrami(p, GL20.GL_LINK_STATUS) == GL11.GL_FALSE) {
            throw new IllegalStateException(GL20.glGetProgramInfoLog(p));
        }
        GL20.glDeleteShader(v);
        GL20.glDeleteShader(f);
        return p;
    }

    private static int compile(int type, String source) {
        int shader = GL20.glCreateShader(type);
        GL20.glShaderSource(shader, source);
        GL20.glCompileShader(shader);
        if (GL20.glGetShaderi(shader, GL20.GL_COMPILE_STATUS) == GL11.GL_FALSE) {
            String[] lines = source.split("\n");
            StringBuilder dump = new StringBuilder();
            for (int i = 0; i < lines.length; i++) dump.append(i + 1).append(": ").append(lines[i]).append('\n');
            LumenLite.LOG.error("Rejected shader source:\n{}", dump);
            throw new IllegalStateException(GL20.glGetShaderInfoLog(shader));
        }
        return shader;
    }

    private static String read(String path) throws IOException {
        try (InputStream in = AtmospherePass.class.getResourceAsStream(path)) {
            if (in == null) throw new IOException("Missing " + path);
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
    }
}
