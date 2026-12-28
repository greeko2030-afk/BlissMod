package dev.lumenlite;

import com.mojang.blaze3d.platform.GlStateManager;
import com.mojang.blaze3d.systems.RenderSystem;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL14;

import java.nio.ByteBuffer;

/** Copies the opaque scene before water is drawn: Sampler6 = color, Sampler7 = depth. */
public final class SceneCopy {
    private static int color, depth, width, height;

    private SceneCopy() {}

    public static void capture() {
        Framebuffer main = MinecraftClient.getInstance().getFramebuffer();
        GlStateManager._activeTexture(GL13.GL_TEXTURE0);
        int previous = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);

        if (main.textureWidth != width || main.textureHeight != height) {
            if (color != 0) GlStateManager._deleteTexture(color);
            if (depth != 0) GlStateManager._deleteTexture(depth);
            width = main.textureWidth;
            height = main.textureHeight;
            color = create(GL11.GL_RGBA8, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE);
            depth = create(GL14.GL_DEPTH_COMPONENT24, GL11.GL_DEPTH_COMPONENT, GL11.GL_FLOAT);
        }
        GlStateManager._bindTexture(color);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
        GlStateManager._bindTexture(depth);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
        GlStateManager._bindTexture(previous);

        RenderSystem.setShaderTexture(6, color);
        RenderSystem.setShaderTexture(7, depth);
    }

    private static int create(int internalFormat, int format, int type) {
        int id = GlStateManager._genTexture();
        GlStateManager._bindTexture(id);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_NEAREST);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_NEAREST);
        GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, internalFormat, width, height, 0, format, type, (ByteBuffer) null);
        return id;
    }
}
