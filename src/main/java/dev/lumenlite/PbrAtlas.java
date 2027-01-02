package dev.lumenlite;

import com.mojang.blaze3d.systems.RenderSystem;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.texture.NativeImage;
import net.minecraft.client.texture.NativeImageBackedTexture;
import net.minecraft.client.texture.Sprite;
import net.minecraft.client.texture.SpriteLoader;
import net.minecraft.resource.Resource;
import net.minecraft.util.Identifier;

import java.io.InputStream;
import java.util.Map;
import java.util.Optional;

/**
 * Three textures, the same size as the block atlas:
 *  Sampler3 = _n (LabPBR normal RG, AO B, height A)
 *  Sampler4 = _s (smoothness R, F0 G, emission A)
 *  Sampler5 = sprite bounds (x/16, y/16, size/16, material code)
 */
public final class PbrAtlas {
    // NativeImage color order: ABGR
    private static final int FLAT_NORMAL = 0xFFFF8080;
    private static final int NO_SPECULAR = 0xFF000000;

    private static NativeImageBackedTexture normals;
    private static NativeImageBackedTexture specular;
    private static NativeImageBackedTexture bounds;

    private PbrAtlas() {}

    public static void rebuild(SpriteLoader.StitchResult result) {
        close();
        int w = result.width();
        int h = result.height();
        NativeImage n = new NativeImage(w, h, true);
        NativeImage s = new NativeImage(w, h, true);
        NativeImage b = new NativeImage(w, h, true);
        fill(n, 0, 0, w, h, FLAT_NORMAL);
        fill(s, 0, 0, w, h, NO_SPECULAR);

        int found = 0;
        for (Map.Entry<Identifier, Sprite> entry : result.regions().entrySet()) {
            Identifier id = entry.getKey();
            Sprite sprite = entry.getValue();
            int x = sprite.getX();
            int y = sprite.getY();
            int sw = sprite.getContents().getWidth();
            int sh = sprite.getContents().getHeight();

            found += blit(n, id, "_n", x, y, sw, sh);
            blit(s, id, "_s", x, y, sw, sh);

            boolean water = id.getPath().equals("block/water_still") || id.getPath().equals("block/water_flow");
            boolean aligned = sw == sh && sw % 16 == 0 && x % 16 == 0 && y % 16 == 0
                    && x / 16 <= 255 && y / 16 <= 255 && sw / 16 <= 255;
            int r = aligned ? x / 16 : 0;
            int g = aligned ? y / 16 : 0;
            int blue = aligned ? sw / 16 : 0;
            int a = water ? 255 : material(id.getPath());
            fill(b, x, y, sw, sh, (a << 24) | (blue << 16) | (g << 8) | r);
        }

        normals = new NativeImageBackedTexture(n);
        specular = new NativeImageBackedTexture(s);
        bounds = new NativeImageBackedTexture(b);
        LumenLite.LOG.info("PBR atlas {}x{}, {} normal maps found", w, h, found);
    }

    public static void bind() {
        if (normals == null) return;
        RenderSystem.setShaderTexture(3, normals.getGlId());
        RenderSystem.setShaderTexture(4, specular.getGlId());
        RenderSystem.setShaderTexture(5, bounds.getGlId());
    }

    /** 64 lava, 128 plant, 160 upper half of a tall plant, 192 leaves and kelp. */
    private static int material(String path) {
        String name = path.substring(path.lastIndexOf('/') + 1);
        if (!path.startsWith("block/")) return 0;
        if (name.equals("lava_still") || name.equals("lava_flow")) return 64;
        if (name.equals("tall_grass_top") || name.equals("large_fern_top") || name.equals("tall_seagrass_top")) return 160;
        if (name.matches("(oak|birch|dark_oak|acacia|jungle|mangrove)_leaves")) return 192;
        if (name.endsWith("_leaves") || name.equals("kelp") || name.equals("kelp_plant")) return 200;
        if (name.equals("grass_block_top")) return 96;
        if (name.matches("short_grass|fern|tall_grass_bottom|large_fern_bottom|seagrass|tall_seagrass_bottom|dandelion"
                + "|poppy|blue_orchid|allium|azure_bluet|oxeye_daisy|cornflower|lily_of_the_valley|.*_tulip|wheat_stage\\d")) return 128;
        return 0;
    }

    private static int blit(NativeImage target, Identifier sprite, String suffix, int x, int y, int w, int h) {
        Identifier file = Identifier.of(sprite.getNamespace(), "textures/" + sprite.getPath() + suffix + ".png");
        Optional<Resource> resource = MinecraftClient.getInstance().getResourceManager().getResource(file);
        if (resource.isEmpty()) return 0;

        try (InputStream in = resource.get().getInputStream(); NativeImage src = NativeImage.read(in)) {
            // for animated textures, use the first frame
            int frameW = src.getWidth();
            int frameH = Math.min(src.getHeight(), frameW * h / w);
            for (int py = 0; py < h; py++) {
                for (int px = 0; px < w; px++) {
                    target.setColor(x + px, y + py, src.getColor(px * frameW / w, py * frameH / h));
                }
            }
            return 1;
        } catch (Exception e) {
            LumenLite.LOG.warn("Could not read {}: {}", file, e.toString());
            return 0;
        }
    }

    private static void fill(NativeImage img, int x, int y, int w, int h, int color) {
        for (int py = y; py < y + h; py++) {
            for (int px = x; px < x + w; px++) {
                img.setColor(px, py, color);
            }
        }
    }

    private static void close() {
        if (normals != null) normals.close();
        if (specular != null) specular.close();
        if (bounds != null) bounds.close();
        normals = specular = bounds = null;
    }
}
