package dev.lumenlite;

import net.fabricmc.loader.api.FabricLoader;

/** VulkanMod replaces the OpenGL renderer, so every OpenGL effect must stay off when it is installed. */
public final class Compat {
    public static final boolean VULKAN = FabricLoader.getInstance().isModLoaded("vulkanmod");

    private Compat() {
    }
}
