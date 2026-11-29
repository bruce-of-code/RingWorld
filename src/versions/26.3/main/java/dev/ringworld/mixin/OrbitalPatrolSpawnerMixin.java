package dev.ringworld.mixin;

import com.llamalad7.mixinextras.injector.wrapoperation.Operation;
import com.llamalad7.mixinextras.injector.wrapoperation.WrapOperation;
import dev.ringworld.server.RingServerOrbital;
import net.minecraft.core.BlockPos;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.world.attribute.EnvironmentAttribute;
import net.minecraft.world.attribute.EnvironmentAttributeSystem;
import net.minecraft.world.level.levelgen.PatrolSpawner;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;

/**
 * Orbital day: vanilla spawns patrols only while the (one, central) sky is bright
 * ({@code if (!isBrightOutside()) return;}), then picks a player and spawns 24-48 blocks away.
 * Let the tick continue when any player is in local daylight, and require local daylight at
 * the chosen spawn spot. (Until 2026-11-28 both tests were inverted, which left patrols
 * needing day at the player and night 24-48 blocks away: practically never.)
 */
@Mixin(PatrolSpawner.class)
abstract class OrbitalPatrolSpawnerMixin {
    @WrapOperation(method = "tick", at = @At(value = "INVOKE",
            target = "Lnet/minecraft/server/level/ServerLevel;isBrightOutside()Z"))
    private boolean ringworld$brightForSomeone(ServerLevel level, Operation<Boolean> original) {
        if (!RingServerOrbital.activeFor(level)) return original.call(level);
        return RingServerOrbital.brightForAnyPlayer(level);
    }

    @WrapOperation(method = "tick", at = @At(value = "INVOKE",
            target = "Lnet/minecraft/world/attribute/EnvironmentAttributeSystem;getValue(Lnet/minecraft/world/attribute/EnvironmentAttribute;Lnet/minecraft/core/BlockPos;)Ljava/lang/Object;"))
    private Object ringworld$localDayAtSpawn(EnvironmentAttributeSystem system, EnvironmentAttribute<?> attribute,
                                               BlockPos pos, Operation<Object> original, ServerLevel level) {
        Object value = original.call(system, attribute, pos);
        if (!RingServerOrbital.activeFor(level) || !(value instanceof Boolean allowed)) return value;
        return allowed && RingServerOrbital.brightAt(level, pos.getX() + 0.5);
    }
}
