package dev.lumenlite.mixin;

import com.mojang.blaze3d.systems.RenderSystem;
import dev.lumenlite.Config;
import net.minecraft.client.render.BackgroundRenderer;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.CameraSubmersionType;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

/** Removes the vanilla fog wall under water; the atmosphere pass absorbs light by distance instead. */
@Mixin(BackgroundRenderer.class)
public abstract class BackgroundRendererMixin {
    @Inject(method = "applyFog", at = @At("TAIL"), require = 0)
    private static void lumenlite$clearWater(Camera camera, BackgroundRenderer.FogType fogType,
                                             float viewDistance, boolean thickFog, float tickDelta,
                                             CallbackInfo ci) {
        if (Config.clearWater && Config.atmosphere
                && camera.getSubmersionType() == CameraSubmersionType.WATER) {
            // fog only starts at the very edge of the loaded chunks, so the world does not just end
            RenderSystem.setShaderFogStart(viewDistance * 0.9f);
            RenderSystem.setShaderFogEnd(viewDistance);
        }
    }
}
