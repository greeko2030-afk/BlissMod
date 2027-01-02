package dev.lumenlite;

import net.fabricmc.loader.api.FabricLoader;

import java.io.IOException;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;

/** config/lumenlite.properties: every effect defaults to on (extreme). */
public final class Config {
    public static boolean atmosphere = true;
    public static boolean volumetricClouds = true;
    public static boolean planarClouds = true;
    public static boolean ssao = true;
    public static boolean bloom = true;
    public static boolean depthOfField = true;
    public static boolean lensFlare = true;
    public static boolean chromaticAberration = true;

    /** no fog wall under water, light is absorbed by distance instead */
    public static boolean clearWater = true;
    /** lava spreads 7 blocks in the overworld too (vanilla: 3) */
    public static boolean lavaFlowFar = true;

    public static boolean fakePhysics = true;
    /** maple-coloured leaves and leaf litter in tree shade */
    public static boolean autumnLeaves = true;
    /** curved, smoothly moving water and lava; false gives the vanilla fluid shape */
    public static boolean smoothFluid = true;

    public static boolean gameplayPhysics = true;

    private Config() {}

    public static void load() {
        Path path = FabricLoader.getInstance().getConfigDir().resolve("lumenlite.properties");
        Properties props = new Properties();
        try {
            if (Files.exists(path)) {
                try (Reader reader = Files.newBufferedReader(path)) {
                    props.load(reader);
                }
            }
            atmosphere = flag(props, "atmosphere");
            gameplayPhysics = flag(props, "gameplay_physics");
            fakePhysics = flag(props, "fake_physics");
            smoothFluid = flag(props, "smooth_fluid");
            autumnLeaves = flag(props, "autumn_leaves");
            clearWater = flag(props, "clear_water");
            lavaFlowFar = flag(props, "lava_flow_far");
            volumetricClouds = flag(props, "volumetric_clouds");
            planarClouds = flag(props, "planar_clouds");
            ssao = flag(props, "ssao");
            bloom = flag(props, "bloom");
            depthOfField = flag(props, "depth_of_field");
            lensFlare = flag(props, "lens_flare");
            chromaticAberration = flag(props, "chromatic_aberration");
            try (Writer writer = Files.newBufferedWriter(path)) {
                props.store(writer, "LumenLite. Set an effect to false for more FPS.");
            }
        } catch (IOException e) {
            org.slf4j.LoggerFactory.getLogger("lumenlite").warn("Config read failed, using defaults", e);
        }
    }

    private static boolean flag(Properties props, String key) {
        String value = props.getProperty(key, "true").trim();
        props.setProperty(key, value);
        return Boolean.parseBoolean(value);
    }
}
