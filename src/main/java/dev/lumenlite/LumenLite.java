package dev.lumenlite;

import net.fabricmc.fabric.api.resource.ResourceManagerHelper;
import net.fabricmc.fabric.api.resource.ResourcePackActivationType;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.util.Identifier;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.fabricmc.fabric.api.client.rendering.v1.WorldRenderContext;
import net.fabricmc.fabric.api.client.rendering.v1.WorldRenderEvents;
import net.minecraft.client.gl.GlUniform;
import net.minecraft.client.gl.ShaderProgram;
import net.minecraft.client.render.GameRenderer;
import net.minecraft.util.math.BlockPos;
import net.minecraft.world.biome.Biome;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

public class LumenLite implements ClientModInitializer {
    public static final Logger LOG = LoggerFactory.getLogger("lumenlite");

    @Override
    public void onInitializeClient() {
        Config.load();
        if (Compat.VULKAN) {
            LOG.warn("VulkanMod found: LumenLite shaders are OpenGL only and stay disabled");
            return;
        }
        ResourceManagerHelper.registerBuiltinResourcePack(Identifier.of("lumenlite", "lumen_core"),
                FabricLoader.getInstance().getModContainer("lumenlite").orElseThrow(),
                ResourcePackActivationType.ALWAYS_ENABLED);
        if (Config.fakePhysics || Config.gameplayPhysics) ClientTickEvents.END_CLIENT_TICK.register(FakePhysics::tick);
        ClientTickEvents.END_CLIENT_TICK.register(Weather::tick);
        WorldRenderEvents.START.register(context -> {
            PbrAtlas.bind();
            setRain(context);
        });
        // bind again after entities, for water (translucent)
        WorldRenderEvents.AFTER_ENTITIES.register(context -> {
            PbrAtlas.bind();
            SceneCopy.capture();
        });
        if (Config.atmosphere) {
            WorldRenderEvents.AFTER_TRANSLUCENT.register(AtmospherePass::render);
        }
    }

    /** Rain strength for the terrain shaders, zero in dry and snowy biomes. */
    private static void setRain(WorldRenderContext context) {
        BlockPos pos = context.camera().getBlockPos();
        boolean rainy = context.world().getBiome(pos).value().getPrecipitation(pos) == Biome.Precipitation.RAIN;
        float rain = rainy ? context.world().getRainGradient(context.tickCounter().getTickDelta(false)) : 0.0f;
        // real time of day: the GameTime uniform ignores /time set
        float angle = context.world().getSkyAngleRadians(context.tickCounter().getTickDelta(false));
        float sunX = (float) -Math.sin(angle);
        float sunY = (float) Math.cos(angle);
        ShaderProgram[] programs = {
                GameRenderer.getRenderTypeSolidProgram(), GameRenderer.getRenderTypeCutoutProgram(),
                GameRenderer.getRenderTypeCutoutMippedProgram(), GameRenderer.getRenderTypeTranslucentProgram()};
        for (ShaderProgram program : programs) {
            if (program == null) continue;
            GlUniform uniform = program.getUniform("LumenRain");
            if (uniform != null) uniform.set(rain);
            GlUniform sun = program.getUniform("LumenSun");
            if (sun != null) sun.set(sunX, sunY, 0.0f);
            GlUniform autumn = program.getUniform("LumenAutumn");
            if (autumn != null) autumn.set(Config.autumnLeaves ? 1.0f : 0.0f);
            if (Config.fakePhysics) FakePhysics.upload(program, context.camera().getPos());
        }
    }
}
