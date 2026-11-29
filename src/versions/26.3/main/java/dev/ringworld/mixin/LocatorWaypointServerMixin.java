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
 * Locator bar across the seam, server half (precision). Vanilla drops to azimuth-only past
 * 332 blocks of straight-line distance; across the seam that distance is ~a circumference
 * even for a neighbour. Judge it, and the transmit/receive range, by the shortest way round
 * the ring.
 */
@Mixin(LivingEntity.class)
abstract class LocatorWaypointServerMixin {
    @WrapOperation(method = "makeWaypointConnectionWith", at = @At(value = "INVOKE",
            target = "Lnet/minecraft/world/waypoints/WaypointTransmitter;isReallyFar(Lnet/minecraft/world/entity/LivingEntity;Lnet/minecraft/server/level/ServerPlayer;)Z"))
    private boolean ringworld$reallyFarRoundTheRing(LivingEntity source, ServerPlayer receiver, Operation<Boolean> original) {
        RingGeometry geometry = RingLocatorBar.geometry(source.level());
        if (geometry == null) return original.call(source, receiver);
        return RingLocatorBar.isReallyFar(geometry, source, receiver);
    }

    @WrapOperation(method = "makeWaypointConnectionWith", at = @At(value = "INVOKE",
            target = "Lnet/minecraft/world/waypoints/WaypointTransmitter;doesSourceIgnoreReceiver(Lnet/minecraft/world/entity/LivingEntity;Lnet/minecraft/server/level/ServerPlayer;)Z"))
    private boolean ringworld$rangeRoundTheRing(LivingEntity source, ServerPlayer receiver, Operation<Boolean> original) {
        boolean vanilla = original.call(source, receiver);
        RingGeometry geometry = RingLocatorBar.geometry(source.level());
        return geometry == null ? vanilla : RingLocatorBar.ignores(geometry, source, receiver, vanilla);
    }
}
