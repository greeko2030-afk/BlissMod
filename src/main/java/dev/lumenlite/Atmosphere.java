package dev.lumenlite;

import net.minecraft.client.world.ClientWorld;
import net.minecraft.registry.entry.RegistryEntry;
import net.minecraft.registry.tag.BiomeTags;
import net.minecraft.util.math.BlockPos;
import net.minecraft.world.LightType;
import net.minecraft.world.biome.Biome;
import net.minecraft.world.biome.BiomeKeys;

/** Fog color and density per biome, blended gradually instead of switching. */
public final class Atmosphere {
    public float r = 0.68f, g = 0.76f, b = 0.86f;
    public float density = 0.004f;
    public float outdoor = 1.0f;
    private long last = System.nanoTime();

    public void update(ClientWorld world, BlockPos pos) {
        RegistryEntry<Biome> biome = world.getBiome(pos);
        float tr = 0.68f, tg = 0.76f, tb = 0.86f, td = 0.004f;

        if (biome.matchesKey(BiomeKeys.SWAMP) || biome.matchesKey(BiomeKeys.MANGROVE_SWAMP)) {
            tr = 0.38f; tg = 0.50f; tb = 0.20f; td = 0.024f;
        } else if (biome.isIn(BiomeTags.IS_JUNGLE)) {
            tr = 0.52f; tg = 0.66f; tb = 0.52f; td = 0.012f;
        } else if (biome.matchesKey(BiomeKeys.DESERT)) {
            tr = 0.86f; tg = 0.76f; tb = 0.58f; td = 0.003f;
        } else if (biome.matchesKey(BiomeKeys.DARK_FOREST)) {
            tr = 0.40f; tg = 0.48f; tb = 0.46f; td = 0.014f;
        } else if (biome.matchesKey(BiomeKeys.SNOWY_PLAINS) || biome.matchesKey(BiomeKeys.SNOWY_TAIGA)) {
            tr = 0.80f; tg = 0.85f; tb = 0.92f; td = 0.008f;
        }

        float targetOutdoor = world.getLightLevel(LightType.SKY, pos) / 15.0f;

        long now = System.nanoTime();
        float t = 1.0f - (float) Math.exp(-(now - last) / 1.5e9);
        last = now;
        r += (tr - r) * t;
        g += (tg - g) * t;
        b += (tb - b) * t;
        density += (td - density) * t;
        outdoor += (targetOutdoor - outdoor) * t;
    }
}
