package dev.lumenlite;

import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.GlUniform;
import net.minecraft.client.gl.ShaderProgram;
import net.minecraft.client.world.ClientWorld;
import net.minecraft.entity.Entity;
import net.minecraft.entity.vehicle.BoatEntity;
import net.minecraft.fluid.FlowableFluid;
import net.minecraft.fluid.FluidState;
import net.minecraft.util.math.BlockPos;
import net.minecraft.world.biome.Biome;
import net.minecraft.particle.ParticleTypes;
import net.minecraft.registry.tag.FluidTags;
import net.minecraft.util.math.Vec3d;

import java.util.Map;
import java.util.WeakHashMap;

/**
 * Looks like physics, is not: moving entities leave up to 8 timed "hits".
 * Shaders turn each one into a damped ripple or a damped grass spring.
 * Visual only, gameplay is untouched.
 */
public final class FakePhysics {
    private static final int SLOTS = 8;
    private static final double[][] HITS = new double[SLOTS][3];
    private static final long[] START = new long[SLOTS];
    private static final int[] LEVEL = new int[SLOTS];
    private static final Map<Entity, Last> LAST = new WeakHashMap<>();
    private static ClientWorld lastWorld;
    private static int next;
    private static final int FALL_SLOTS = 4;
    private static final double[][] FALLS = new double[FALL_SLOTS][3];
    private static int falls;

    private static final class Last {
        boolean wet, ground;
        double dy;
    }

    private FakePhysics() {}

    public static void tick(MinecraftClient client) {
        ClientWorld world = client.world;
        if (world != lastWorld) {
            lastWorld = world;
            LAST.clear();
            java.util.Arrays.fill(LEVEL, 0);
        }
        if (world == null || client.player == null || client.isPaused()) return;

        if (Config.gameplayPhysics && client.isIntegratedServerRunning() && world.isRaining()
                && client.player.getVehicle() instanceof BoatEntity boat && boat.isTouchingWater()
                && world.getBiome(boat.getBlockPos()).value().getPrecipitation(boat.getBlockPos())
                        == Biome.Precipitation.RAIN) {
            GameplayPhysics.push(boat, world.getTime(), world.isThundering());
        }

        if (!Config.fakePhysics) return;
        if (world.getTime() % 10 == 0) findFalls(world, client.player.getBlockPos());

        for (Entity e : world.getEntities()) {
            if (e.squaredDistanceTo(client.player) > 24 * 24) continue;
            boolean wet = e.isTouchingWater();
            boolean ground = e.isOnGround();
            double dx = e.getX() - e.prevX, dy = e.getY() - e.prevY, dz = e.getZ() - e.prevZ;
            Last last = LAST.get(e);
            if (last == null) {
                last = new Last();
                last.wet = wet;
                last.ground = ground;
                LAST.put(e, last);
            }
            boolean moving = dx * dx + dz * dz > 0.001;
            boolean turn = (e.age + e.getId()) % (e == client.player ? 4 : 10) == 0;
            double surface = e.getY() + e.getFluidHeight(FluidTags.WATER);
            double fall = Math.max(-last.dy, -dy);

            if (wet && !last.wet && fall > 0.15) {
                int level = Math.min(4, 1 + (int) (fall * 4));
                add(e.getX(), surface, e.getZ(), level);
                splash(world, e, surface, level);
            } else if (wet && moving && turn && !e.isSubmergedInWater()) {
                add(e.getX(), surface, e.getZ(), 1);
            } else if (ground && !last.ground && last.dy < -0.5) {
                add(e.getX(), e.getY(), e.getZ(), 4);
                ring(world, e);
            } else if (ground && moving && turn) {
                add(e.getX(), e.getY(), e.getZ(), 2);
            }
            last.wet = wet;
            last.ground = ground;
            last.dy = dy;
        }
    }

    /** Places where a falling stream lands in water, the four nearest the player. */
    private static void findFalls(ClientWorld world, BlockPos centre) {
        java.util.List<BlockPos> found = new java.util.ArrayList<>();
        for (BlockPos pos : BlockPos.iterate(centre.add(-10, -6, -10), centre.add(10, 3, 10))) {
            FluidState here = world.getFluidState(pos);
            if (!here.isIn(FluidTags.WATER) || !falling(here)) continue;
            FluidState below = world.getFluidState(pos.down());
            if (below.isIn(FluidTags.WATER) && !falling(below)) found.add(pos.toImmutable());
        }
        found.sort(java.util.Comparator.comparingDouble(p -> p.getSquaredDistance(centre)));
        falls = Math.min(FALL_SLOTS, found.size());
        for (int i = 0; i < falls; i++) {
            BlockPos p = found.get(i);
            FALLS[i][0] = p.getX() + 0.5;
            FALLS[i][1] = p.getY() - 1 + world.getFluidState(p.down()).getHeight();
            FALLS[i][2] = p.getZ() + 0.5;
            for (int k = 0; k < 6; k++) {
                double a = world.random.nextDouble() * Math.PI * 2;
                world.addParticle(ParticleTypes.SPLASH, FALLS[i][0] + Math.cos(a) * 0.45, FALLS[i][1] + 0.1,
                        FALLS[i][2] + Math.sin(a) * 0.45, Math.cos(a) * 0.1, 0.0, Math.sin(a) * 0.1);
            }
        }
    }

    private static boolean falling(FluidState state) {
        return state.contains(FlowableFluid.FALLING) && state.get(FlowableFluid.FALLING);
    }

    private static void add(double x, double y, double z, int level) {
        HITS[next][0] = x;
        HITS[next][1] = y;
        HITS[next][2] = z;
        START[next] = System.nanoTime();
        LEVEL[next] = level;
        next = (next + 1) % SLOTS;
    }

    /** Crown of droplets; vanilla particle gravity does the rest. */
    private static void splash(ClientWorld world, Entity e, double y, int level) {
        int count = 8 * level;
        for (int i = 0; i < count; i++) {
            double a = Math.PI * 2 * i / count;
            double cos = Math.cos(a), sin = Math.sin(a), r = e.getWidth() * 0.6;
            double speed = 0.08 * level;
            world.addParticle(ParticleTypes.SPLASH, e.getX() + cos * r, y + 0.05, e.getZ() + sin * r,
                    cos * speed, 0.0, sin * speed);
            if (i % 3 == 0) {
                world.addParticle(ParticleTypes.BUBBLE, e.getX() + cos * r * 0.5, y - 0.3, e.getZ() + sin * r * 0.5,
                        0.0, 0.05, 0.0);
            }
        }
    }

    /** Dust pushed outward by a hard landing. */
    private static void ring(ClientWorld world, Entity e) {
        for (int i = 0; i < 12; i++) {
            double a = Math.PI * 2 * i / 12;
            world.addParticle(ParticleTypes.POOF, e.getX(), e.getY() + 0.1, e.getZ(),
                    Math.cos(a) * 0.1, 0.01, Math.sin(a) * 0.1);
        }
    }

    /** xyz = camera-relative position, w = level * 10 + age in seconds. */
    public static void upload(ShaderProgram program, Vec3d camera) {
        long now = System.nanoTime();
        for (int i = 0; i < FALL_SLOTS; i++) {
            GlUniform uniform = program.getUniform("LumenFall" + i);
            if (uniform == null) continue;
            uniform.set((float) (FALLS[i][0] - camera.x), (float) (FALLS[i][1] - camera.y),
                    (float) (FALLS[i][2] - camera.z), i < falls ? 1.0f : 0.0f);
        }
        for (int i = 0; i < SLOTS; i++) {
            GlUniform uniform = program.getUniform("LumenHit" + i);
            if (uniform == null) continue;
            float age = (now - START[i]) / 1.0e9f;
            boolean live = LEVEL[i] > 0 && age < 3.0f;
            uniform.set((float) (HITS[i][0] - camera.x), (float) (HITS[i][1] - camera.y),
                    (float) (HITS[i][2] - camera.z), live ? LEVEL[i] * 10 + age : 0.0f);
        }
    }
}
