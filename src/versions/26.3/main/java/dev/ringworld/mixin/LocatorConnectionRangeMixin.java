package dev.ringworld.mixin;

import com.llamalad7.mixinextras.injector.wrapoperation.Operation;
import com.llamalad7.mixinextras.injector.wrapoperation.WrapOperation;
import dev.ringworld.server.RingLocatorBar;
import dev.ringworld.world.RingGeometry;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;

/**
 * Locator bar across the seam, server half (range). Every live connection re-tests the
 * waypoint transmit/receive range each tick with flat distance; with a lowered range that
 * drops a neighbour across the seam. Default ranges are far larger than any ring.
 */
@Mixin(targets = {
        "net.minecraft.world.waypoints.WaypointTransmitter$EntityAzimuthConnection",
        "net.minecraft.world.waypoints.WaypointTransmitter$EntityChunkConnection",
        "net.minecraft.world.waypoints.WaypointTransmitter$EntityBlockConnection"})
abstract class LocatorConnectionRangeMixin {
    @WrapOperation(method = "isBroken", at = @At(value = "INVOKE",
            target = "Lnet/minecraft/world/waypoints/WaypointTransmitter;doesSourceIgnoreReceiver(Lnet/minecraft/world/entity/LivingEntity;Lnet/minecraft/server/level/ServerPlayer;)Z"))
    private boolean ringworld$rangeRoundTheRing(LivingEntity source, ServerPlayer receiver, Operation<Boolean> original) {
        boolean vanilla = original.call(source, receiver);
        RingGeometry geometry = RingLocatorBar.geometry(source.level());
        return geometry == null ? vanilla : RingLocatorBar.ignores(geometry, source, receiver, vanilla);
    }
}
