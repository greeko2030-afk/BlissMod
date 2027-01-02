package dev.lumenlite;

import net.minecraft.client.MinecraftClient;
import net.minecraft.util.math.BlockPos;

import java.util.concurrent.ConcurrentHashMap;

/**
 * Remembers the last height of every fluid corner, so a rebuilt mesh can tell the vertex shader
 * where the surface was before. The shader then fills or drains it smoothly instead of jumping.
 */
public final class FluidMotion {
    /** Must match the durations in lumen_terrain.vsh. */
    public static final float WATER_TICKS = 8.0f;
    public static final float LAVA_TICKS = 40.0f;

    public record Level(float from, float to, long since) {
        public float at(long time, float duration) {
            float k = Math.max(0.0f, Math.min(1.0f, (time - since) / duration));
            return from + (to - from) * k * k * (3.0f - 2.0f * k);
        }
    }

    private static final ConcurrentHashMap<Long, Level> LEVELS = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<Long, Long> SECTIONS = new ConcurrentHashMap<>();
    private static volatile Object world;

    private FluidMotion() {
    }

    public static long time() {
        var current = MinecraftClient.getInstance().world;
        if (current != world) {
            world = current;
            LEVELS.clear();
            SECTIONS.clear();
        }
        return current == null ? 0L : current.getTime();
    }

    /** True while a chunk section is being meshed for the first time: nothing should animate then. */
    public static boolean firstBuild(BlockPos pos, long time) {
        long key = BlockPos.asLong(pos.getX() >> 4, pos.getY() >> 4, pos.getZ() >> 4);
        return time - SECTIONS.computeIfAbsent(key, k -> time) <= 10L;
    }

    public static Level update(long key, float height, long time, boolean firstBuild, float duration) {
        return LEVELS.compute(key, (k, old) -> {
            if (old == null) {
                return firstBuild ? new Level(height, height, time - 1000L) : new Level(0.0f, height, time);
            }
            return Math.abs(old.to() - height) < 0.001f ? old : new Level(old.at(time, duration), height, time);
        });
    }
}
