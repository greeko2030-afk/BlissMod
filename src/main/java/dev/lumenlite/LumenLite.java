package dev.lumenlite;

import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.rendering.v1.WorldRenderEvents;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

public class LumenLite implements ClientModInitializer {
    public static final Logger LOG = LoggerFactory.getLogger("lumenlite");

    @Override
    public void onInitializeClient() {
        Config.load();
        WorldRenderEvents.START.register(context -> PbrAtlas.bind());
        // bind again after entities, for water (translucent)
        WorldRenderEvents.AFTER_ENTITIES.register(context -> {
            PbrAtlas.bind();
            SceneCopy.capture();
        });
        if (Config.atmosphere) {
            WorldRenderEvents.AFTER_TRANSLUCENT.register(AtmospherePass::render);
        }
    }
}
