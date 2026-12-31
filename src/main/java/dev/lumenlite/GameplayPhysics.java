package dev.lumenlite;

import net.fabricmc.api.ModInitializer;
import net.fabricmc.fabric.api.event.lifecycle.v1.ServerTickEvents;
import net.minecraft.entity.Entity;
import net.minecraft.entity.ItemEntity;
import net.minecraft.entity.LivingEntity;
import net.minecraft.entity.decoration.ArmorStandEntity;
import net.minecraft.entity.vehicle.BoatEntity;
import net.minecraft.registry.Registries;
import net.minecraft.server.world.ServerWorld;
import net.minecraft.util.math.BlockPos;
import net.minecraft.util.math.Vec3d;
import net.minecraft.world.biome.Biome;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.regex.Pattern;

/**
 * Cheap rules that change gameplay, run on the server (singleplayer included):
 * heavy items sink, hard landings push things away, storm waves move boats and items.
 */
public final class GameplayPhysics implements ModInitializer {
    private static final Pattern HEAVY = Pattern.compile(
            "anvil|netherite|obsidian|deepslate|stone|chain|bucket|brick|_ore$|_ingot$|^iron_|^raw_(iron|gold|copper)");
    /** fall distance of each entity one tick ago */
    private static final Map<Entity, Float> FALL = new WeakHashMap<>();

    @Override
    public void onInitialize() {
        Config.load();
        if (Config.gameplayPhysics) ServerTickEvents.END_WORLD_TICK.register(GameplayPhysics::tick);
    }

    private static void tick(ServerWorld world) {
        List<Entity> landed = new ArrayList<>();
        List<Float> heights = new ArrayList<>();
        for (Entity e : world.iterateEntities()) {
            Float before = FALL.put(e, e.fallDistance);
            if (before != null && before > 4.0f && e.fallDistance == 0.0f && !e.isSpectator()
                    && (e.isOnGround() || e.isTouchingWater())) {
                landed.add(e);
                heights.add(before);
            }
            if (!e.isTouchingWater()) continue;
            if (e instanceof ItemEntity item && isHeavy(item)) {
                sink(item);
            } else if (e instanceof ItemEntity || (e instanceof BoatEntity && !e.hasPassengers())) {
                waves(world, e);
            }
        }
        // pushed after the loop, so the entity list is not walked twice at once
        for (int i = 0; i < landed.size(); i++) shockwave(world, landed.get(i), heights.get(i));
    }

    private static boolean isHeavy(ItemEntity item) {
        return HEAVY.matcher(Registries.ITEM.getId(item.getStack().getItem()).getPath()).find();
    }

    /** Fake Archimedes: heavy things go down instead of floating up. */
    private static void sink(ItemEntity item) {
        if (item.isOnGround()) return;
        Vec3d v = item.getVelocity();
        item.setVelocity(v.x * 0.9, -0.08, v.z * 0.9);
        if (item.age % 10 == 0) item.velocityModified = true;
    }

    private static void shockwave(ServerWorld world, Entity source, float height) {
        double radius = 2.0 + Math.min(height, 12.0f) / 4.0;
        double power = Math.min(height * 0.05, 0.6);
        for (Entity e : world.getOtherEntities(source, source.getBoundingBox().expand(radius, 1.0, radius))) {
            boolean movable = e instanceof LivingEntity || e instanceof ItemEntity || e instanceof BoatEntity;
            if (!movable || e instanceof ArmorStandEntity || e.isSpectator() || e.hasVehicle()) continue;
            double dx = e.getX() - source.getX(), dz = e.getZ() - source.getZ();
            double d = Math.sqrt(dx * dx + dz * dz);
            if (d < 0.01 || d > radius) continue;
            double s = power * (1.0 - d / radius);
            e.addVelocity(dx / d * s, 0.1 + s * 0.3, dz / d * s);
            e.velocityModified = true;
        }
    }

    private static void waves(ServerWorld world, Entity e) {
        if (!world.isRaining()) return;
        BlockPos pos = e.getBlockPos();
        if (!world.isSkyVisible(pos.up())
                || world.getBiome(pos).value().getPrecipitation(pos) != Biome.Precipitation.RAIN) return;
        push(e, world.getTime(), world.isThundering());
        if (e.age % 5 == 0) e.velocityModified = true;
    }

    /** A travelling sine with a fixed wind direction. Also used for the boat you ride. */
    static void push(Entity e, long time, boolean storm) {
        double phase = time * 0.12 - e.getX() * 0.5 - e.getZ() * 0.2;
        double force = storm ? 0.012 : 0.004;
        double along = force * (0.4 + Math.sin(phase));
        e.addVelocity(along * 0.93, force * 0.8 * Math.cos(phase), along * 0.37);
    }
}
