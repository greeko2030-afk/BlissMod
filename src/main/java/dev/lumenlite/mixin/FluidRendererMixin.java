package dev.lumenlite.mixin;

import dev.lumenlite.Compat;
import dev.lumenlite.SmoothFluid;
import net.minecraft.block.BlockState;
import net.minecraft.client.render.VertexConsumer;
import net.minecraft.client.render.block.FluidRenderer;
import net.minecraft.fluid.FluidState;
import net.minecraft.registry.tag.FluidTags;
import net.minecraft.util.math.BlockPos;
import net.minecraft.world.BlockRenderView;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(FluidRenderer.class)
public abstract class FluidRendererMixin {
    @Inject(method = "render", at = @At("HEAD"), cancellable = true)
    private void lumenlite$smooth(BlockRenderView world, BlockPos pos, VertexConsumer consumer,
                                  BlockState blockState, FluidState fluidState, CallbackInfo ci) {
        boolean vanilla = fluidState.isIn(FluidTags.WATER) || fluidState.isIn(FluidTags.LAVA);
        if (!Compat.VULKAN && dev.lumenlite.Config.smoothFluid && vanilla && SmoothFluid.render(world, pos, consumer, fluidState)) {
            ci.cancel();
        }
    }
}
