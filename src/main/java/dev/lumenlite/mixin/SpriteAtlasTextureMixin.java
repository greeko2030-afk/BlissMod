package dev.lumenlite.mixin;

import dev.lumenlite.PbrAtlas;
import net.minecraft.client.texture.SpriteAtlasTexture;
import net.minecraft.client.texture.SpriteLoader;
import net.minecraft.util.Identifier;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

/** Block atlas stitch hoye gele same layout e PBR atlas banay. */
@Mixin(SpriteAtlasTexture.class)
public abstract class SpriteAtlasTextureMixin {
    @Shadow
    public abstract Identifier getId();

    @SuppressWarnings("deprecation")
    @Inject(method = "upload", at = @At("TAIL"))
    private void lumenlite$afterUpload(SpriteLoader.StitchResult result, CallbackInfo ci) {
        if (SpriteAtlasTexture.BLOCK_ATLAS_TEXTURE.equals(getId())) {
            PbrAtlas.rebuild(result);
        }
    }
}
