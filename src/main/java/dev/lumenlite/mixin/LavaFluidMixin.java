package dev.lumenlite.mixin;

import dev.lumenlite.Config;
import net.minecraft.fluid.LavaFluid;
import net.minecraft.world.WorldView;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/**
 * Vanilla lava loses 2 levels per block in the overworld (3 blocks), 1 in the Nether (7 blocks).
 * One level per block everywhere is the longest a vanilla fluid state can reach.
 */
@Mixin(LavaFluid.class)
public abstract class LavaFluidMixin {
    @Inject(method = "getLevelDecreasePerBlock", at = @At("HEAD"), cancellable = true, require = 0)
    private void lumenlite$farFlow(WorldView world, CallbackInfoReturnable<Integer> cir) {
        if (Config.lavaFlowFar) cir.setReturnValue(1);
    }
}
