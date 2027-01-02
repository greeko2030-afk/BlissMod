package dev.lumenlite;

import net.minecraft.client.MinecraftClient;
import net.minecraft.server.integrated.IntegratedServer;
import net.minecraft.world.level.ServerWorldProperties;

/** Reads the weather timers of the singleplayer server. Servers elsewhere do not send them. */
public final class Weather {
    private static final float BUILD_UP = 3600.0f;  // grey clouds start 3 minutes before rain
    private static final float CLEAR_UP = 1800.0f;  // and clear during the last 90 seconds of it
    public static float overcast;

    private Weather() {
    }

    public static void tick(MinecraftClient client) {
        if (client.world == null || client.isPaused()) return;
        float target = client.world.isRaining() ? 1.0f : 0.0f;
        IntegratedServer server = client.getServer();
        if (server != null) {
            ServerWorldProperties p = server.getSaveProperties().getMainWorldProperties();
            if (p.isRaining()) {
                target = Math.min(1.0f, p.getRainTime() / CLEAR_UP);
            } else {
                int wait = p.getClearWeatherTime() > 0 ? p.getClearWeatherTime() : p.getRainTime();
                target = wait > 0 ? Math.max(0.0f, 1.0f - wait / BUILD_UP) : 0.0f;
            }
        }
        overcast += (target - overcast) * 0.01f;
    }
}
