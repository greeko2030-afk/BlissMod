package dev.lumenlite;

import net.fabricmc.loader.api.FabricLoader;

import java.io.IOException;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;

/** config/lumenlite.properties: atmosphere=false disables the fog/sky/cloud pass (higher FPS). */
public final class Config {
    public static boolean atmosphere = true;

    private Config() {}

    public static void load() {
        Path path = FabricLoader.getInstance().getConfigDir().resolve("lumenlite.properties");
        Properties props = new Properties();
        try {
            if (Files.exists(path)) {
                try (Reader reader = Files.newBufferedReader(path)) {
                    props.load(reader);
                }
            } else {
                props.setProperty("atmosphere", "true");
                try (Writer writer = Files.newBufferedWriter(path)) {
                    props.store(writer, "LumenLite. On a slow PC, set atmosphere=false.");
                }
            }
            atmosphere = Boolean.parseBoolean(props.getProperty("atmosphere", "true").trim());
        } catch (IOException e) {
            LumenLite.LOG.warn("Config read failed, using defaults", e);
        }
        LumenLite.LOG.info("atmosphere={}", atmosphere);
    }
}
