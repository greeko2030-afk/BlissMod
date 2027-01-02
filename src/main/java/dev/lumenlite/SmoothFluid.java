package dev.lumenlite;

import net.fabricmc.fabric.api.client.render.fluid.v1.FluidRenderHandler;
import net.fabricmc.fabric.api.client.render.fluid.v1.FluidRenderHandlerRegistry;
import net.minecraft.block.BlockState;
import net.minecraft.client.render.VertexConsumer;
import net.minecraft.client.render.WorldRenderer;
import net.minecraft.client.texture.Sprite;
import net.minecraft.fluid.Fluid;
import net.minecraft.fluid.FluidState;
import net.minecraft.registry.tag.FluidTags;
import net.minecraft.util.math.BlockPos;
import net.minecraft.util.math.Direction;
import net.minecraft.world.BlockRenderView;

/**
 * Replaces the stepped vanilla fluid quads with a curved surface. Heights are taken at block corners
 * and joined with Catmull-Rom splines, so neighbouring blocks meet without steps or gaps.
 */
public final class SmoothFluid {
    private SmoothFluid() {
    }

    public static boolean render(BlockRenderView world, BlockPos pos, VertexConsumer out, FluidState state) {
        Fluid fluid = state.getFluid();
        FluidRenderHandler handler = FluidRenderHandlerRegistry.INSTANCE.get(fluid);
        if (handler == null) return false;
        Sprite sprite = handler.getFluidSprites(world, pos, state)[0];
        int color = handler.getFluidColor(world, pos, state);

        // 4x4 corner heights around this block; index 1 and 2 are its own corners
        float[][] h = new float[4][4];
        for (int i = 0; i < 4; i++) {
            for (int j = 0; j < 4; j++) {
                h[i][j] = corner(world, fluid, pos.getX() + i - 1, pos.getY(), pos.getZ() + j - 1);
            }
        }
        boolean covered = same(world.getFluidState(pos.up()), fluid);
        boolean flat = true;
        for (float[] row : h) {
            for (float v : row) flat &= Math.abs(v - h[1][1]) < 0.001f;
        }
        // an outer corner touched by this block alone gets rounded off
        boolean[] convex = new boolean[4];
        boolean rounded = false;
        for (int k = 0; k < 4; k++) {
            convex[k] = alone(world, fluid, pos, (k & 1) == 0 ? -1 : 1, (k & 2) == 0 ? -1 : 1);
            rounded |= convex[k];
        }
        int n = flat && !rounded ? 2 : 4;

        int light = maxLight(WorldRenderer.getLightmapCoordinates(world, pos),
                WorldRenderer.getLightmapCoordinates(world, pos.up()));
        Mesh mesh = new Mesh(out, sprite, color, light, pos.getX() & 15, pos.getY() & 15, pos.getZ() & 15, convex);

        float[][] top = new float[n + 1][n + 1];
        for (int i = 0; i <= n; i++) {
            for (int j = 0; j <= n; j++) {
                top[i][j] = covered ? 1.0f : surface(h, i / (float) n, j / (float) n);
            }
        }

        if (!covered) {
            boolean water = state.isIn(FluidTags.WATER);
            for (int i = 0; i < n; i++) {
                for (int j = 0; j < n; j++) {
                    int[][] c = {{i, j}, {i, j + 1}, {i + 1, j + 1}, {i + 1, j}};
                    float[] q = new float[20];
                    float[] normals = new float[12];
                    for (int k = 0; k < 4; k++) {
                        float tx = c[k][0] / (float) n, tz = c[k][1] / (float) n;
                        float y = top[c[k][0]][c[k][1]];
                        System.arraycopy(new float[] {tx, y, tz, tx, tz}, 0, q, k * 5, 5);
                        System.arraycopy(normal(h, tx, tz), 0, normals, k * 3, 3);
                    }
                    mesh.emit(1.0f, q, normals, 0, 1, 2, 3);
                    // back face for looking up from under water; same diagonal, so the two never cross
                    if (water) mesh.emit(1.0f, q, normals, 0, 3, 2, 1);
                }
            }
        }

        for (Direction side : Direction.Type.HORIZONTAL) {
            if (hidden(world, pos.offset(side), fluid)) continue;
            boolean alongX = side.getAxis() == Direction.Axis.Z;
            float edge = side.getDirection() == Direction.AxisDirection.POSITIVE ? 0.999f : 0.001f;
            int last = side.getDirection() == Direction.AxisDirection.POSITIVE ? n : 0;
            for (int i = 0; i < n; i++) {
                float a = i / (float) n, b = (i + 1) / (float) n;
                float ha = alongX ? top[i][last] : top[last][i];
                float hb = alongX ? top[i + 1][last] : top[last][i + 1];
                float xa = alongX ? a : edge, za = alongX ? edge : a;
                float xb = alongX ? b : edge, zb = alongX ? edge : b;
                mesh.quad(alongX ? 0.8f : 0.6f,
                        xa, ha, za, a, 1.0f - ha,
                        xb, hb, zb, b, 1.0f - hb,
                        xb, 0.0f, zb, b, 1.0f,
                        xa, 0.0f, za, a, 1.0f);
            }
        }

        if (!hidden(world, pos.down(), fluid)) {
            mesh.quad(0.5f,
                    0, 0.001f, 0, 0, 0,
                    1, 0.001f, 0, 1, 0,
                    1, 0.001f, 1, 1, 1,
                    0, 0.001f, 1, 0, 1);
        }
        return true;
    }

    private static boolean alone(BlockRenderView world, Fluid fluid, BlockPos pos, int dx, int dz) {
        for (BlockPos other : new BlockPos[] {pos.add(dx, 0, 0), pos.add(0, 0, dz)}) {
            if (same(world.getFluidState(other), fluid) || world.getBlockState(other).isSolid()) return false;
        }
        return !same(world.getFluidState(pos.add(dx, 0, dz)), fluid);
    }

    private static boolean same(FluidState state, Fluid fluid) {
        return !state.isEmpty() && state.getFluid().matchesType(fluid);
    }

    private static boolean hidden(BlockRenderView world, BlockPos pos, Fluid fluid) {
        return same(world.getFluidState(pos), fluid) || world.getBlockState(pos).isOpaqueFullCube(world, pos);
    }

    /** Height of the corner shared by the four blocks around (x, z). */
    private static float corner(BlockRenderView world, Fluid fluid, int x, int y, int z) {
        float sum = 0.0f, weight = 0.0f;
        BlockPos.Mutable p = new BlockPos.Mutable();
        for (int dx = -1; dx <= 0; dx++) {
            for (int dz = -1; dz <= 0; dz++) {
                p.set(x + dx, y + 1, z + dz);
                if (same(world.getFluidState(p), fluid)) return 1.0f;
                p.set(x + dx, y, z + dz);
                BlockState block = world.getBlockState(p);
                FluidState other = block.getFluidState();
                if (same(other, fluid)) {
                    float height = other.getHeight();
                    float w = height >= 0.8f ? 10.0f : 1.0f;
                    sum += height * w;
                    weight += w;
                } else if (!block.isSolid()) {
                    weight += 3.0f; // open air pulls the front down into a rounded lip
                }
            }
        }
        return weight == 0.0f ? 0.0f : sum / weight;
    }

    private static float spline(float a, float b, float c, float d, float t) {
        if (a <= 0.001f) a = b;
        if (d <= 0.001f) d = c;
        return 0.5f * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                + (3 * b - a - 3 * c + d) * t * t * t);
    }

    private static float surface(float[][] h, float tx, float tz) {
        float[] r = new float[4];
        for (int i = 0; i < 4; i++) r[i] = spline(h[i][0], h[i][1], h[i][2], h[i][3], tz);
        return Math.max(0.02f, Math.min(0.995f, spline(r[0], r[1], r[2], r[3], tx)));
    }

    private static float[] normal(float[][] h, float tx, float tz) {
        float e = 0.05f;
        float dx = (surface(h, tx + e, tz) - surface(h, tx - e, tz)) / (2 * e);
        float dz = (surface(h, tx, tz + e) - surface(h, tx, tz - e)) / (2 * e);
        float len = (float) Math.sqrt(dx * dx + dz * dz + 1.0f);
        return new float[] {-dx / len, 1.0f / len, -dz / len};
    }

    private static int maxLight(int a, int b) {
        return Math.max(a & 0xFFFF, b & 0xFFFF) | (Math.max(a >>> 16, b >>> 16) << 16);
    }

    private record Mesh(VertexConsumer out, Sprite sprite, int color, int light, float x, float y, float z, boolean[] convex) {
        /** Four vertices as (x, y, z, u, v); emitted with both windings so it is visible from both sides. */
        void quad(float shade, float... q) {
            float[] up = {0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0};
            emit(shade, q, up, 0, 1, 2, 3);
            emit(shade, q, up, 0, 3, 2, 1);
        }

        void emit(float shade, float[] q, float[] normals, int... order) {
            for (int i : order) vertex(shade, q, normals, i);
        }

        private void vertex(float shade, float[] q, float[] normals, int i) {
            int o = i * 5;
            float r = ((color >> 16) & 255) / 255.0f * shade;
            float g = ((color >> 8) & 255) / 255.0f * shade;
            float b = (color & 255) / 255.0f * shade;
            float u = q[o] * 2.0f - 1.0f, w = q[o + 2] * 2.0f - 1.0f;
            float px = q[o], pz = q[o + 2];
            if (convex[(u > 0 ? 1 : 0) + (w > 0 ? 2 : 0)]) {
                // square to circle, in this quarter only; edges shared with neighbours stay put
                px = (u * (float) Math.sqrt(Math.max(0.0f, 1.0f - w * w * 0.45f)) + 1.0f) * 0.5f;
                pz = (w * (float) Math.sqrt(Math.max(0.0f, 1.0f - u * u * 0.45f)) + 1.0f) * 0.5f;
            }
            out.vertex(x + px, y + q[o + 1], z + pz)
                    .color(r, g, b, 1.0f)
                    .texture(sprite.getFrameU(q[o + 3]), sprite.getFrameV(q[o + 4]))
                    .light(light)
                    .normal(normals[i * 3], normals[i * 3 + 1], normals[i * 3 + 2]);
        }
    }
}
