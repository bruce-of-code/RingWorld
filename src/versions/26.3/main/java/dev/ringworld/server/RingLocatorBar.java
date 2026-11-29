package dev.ringworld.server;

import dev.ringworld.world.RingGeometry;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.entity.LivingEntity;
import net.minecraft.world.entity.ai.attributes.Attributes;
import net.minecraft.world.level.Level;
import net.minecraft.world.waypoints.WaypointTransmitter;

/**
 * Locator-bar distance rules measured the shortest way round the ring. Lives outside the
 * mixin package on purpose: Mixin refuses to load a non-mixin class from there.
 */
public final class RingLocatorBar {
    private RingLocatorBar() { }

    /** Ring geometry for a level whose X axis wraps, or null for vanilla behaviour. */
    public static RingGeometry geometry(Level level) {
        return level instanceof ServerLevel server && level.dimension() == Level.OVERWORLD
                ? RingWorldServer.geometryFor(server) : null;
    }

    public static double distanceSquared(RingGeometry geometry, LivingEntity source, ServerPlayer receiver) {
        double dx = geometry.shortestCircumferenceDelta(source.getX(), receiver.getX());
        double dy = receiver.getY() - source.getY();
        double dz = receiver.getZ() - source.getZ();
        return dx * dx + dy * dy + dz * dz;
    }

    /** {@link WaypointTransmitter#isReallyFar} with ring distance. */
    public static boolean isReallyFar(RingGeometry geometry, LivingEntity source, ServerPlayer receiver) {
        double limit = WaypointTransmitter.REALLY_FAR_DISTANCE;
        return distanceSquared(geometry, source, receiver) > limit * limit;
    }

    /**
     * {@link WaypointTransmitter#doesSourceIgnoreReceiver} with ring distance. Flat distance is
     * never shorter than ring distance, so a vanilla "not ignored" stands; only a vanilla
     * "ignored" that came from the range test needs a second look.
     */
    public static boolean ignores(RingGeometry geometry, LivingEntity source, ServerPlayer receiver,
                                  boolean vanillaIgnores) {
        if (!vanillaIgnores || source.isSpectator() || source.hasIndirectPassenger(receiver)) return vanillaIgnores;
        double range = Math.min(source.getAttributeValue(Attributes.WAYPOINT_TRANSMIT_RANGE),
                receiver.getAttributeValue(Attributes.WAYPOINT_RECEIVE_RANGE));
        return distanceSquared(geometry, source, receiver) >= range * range;
    }
}
