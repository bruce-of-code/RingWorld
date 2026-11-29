#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <minecraft:fog.glsl>
#include <minecraft:globals.glsl>
#include <ringworld:render_uniforms.glsl>
#include <ringworld:handoff.glsl>

uniform sampler2D Sampler0;
uniform sampler2D Sampler1;
uniform sampler2D Sampler2;
uniform sampler2D Sampler3;

layout(location = 0) in vec2 texCoord0;
layout(location = 1) in vec4 vertexColor;
layout(location = 2) in float intrinsicDistance;
layout(location = 6) in float handoffDistance;
layout(location = 7) in vec2 ringPlane;
layout(location = 3) in float intrinsicHeight;
layout(location = 4) in float intrinsicWidth;
layout(location = 5) flat in vec3 depthMapping;

layout(location = 0) out vec4 fragColor;

float smootherstep(float edge0, float edge1, float value) {
    float t = clamp((value - edge0) / max(0.0001, edge1 - edge0), 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// Clamp each mip to its own wall strip, including the one-row final mip.
// Repeat U in the sampler: fract(U) before derivatives creates a seam LOD spike.
vec4 wallMip(vec2 uv, float strip, float level) {
    float halfTexel = 0.5 / float(textureSize(Sampler3, int(level)).y);
    uv.y = clamp(uv.y, strip * 0.25 + halfTexel, (strip + 1.0) * 0.25 - halfTexel);
    return textureLod(Sampler3, uv, level);
}

vec4 filteredWall(vec2 uv, float strip) {
    vec2 size = vec2(textureSize(Sampler3, 0));
    vec2 dx = dFdx(uv) * size;
    vec2 dy = dFdy(uv) * size;
    float level = clamp(0.5 * log2(max(1.0, max(dot(dx, dx), dot(dy, dy)))),
                        0.0, log2(size.y * 0.25));
    float low = floor(level);
    float high = ceil(level);
    return mix(wallMip(uv, strip, low), wallMip(uv, strip, high), fract(level));
}


// Orbital day (experiment 2026-11-22). TextureMat[2]: x = world day fraction, y = 1 when the
// orbital cycle is active, z = cos(tilt). Local day fraction at a point is the world fraction
// minus its longitude's share (RingOrbitalDay), so the sun's local elevation sine is
// cos(tilt) * cos(TAU * (local - 0.25)). Returns 0 (night) .. 1 (full day).
float ring_orbital_daylight(float canonicalAngle, out float elevation) {
    float local = TextureMat[2].x - canonicalAngle / 6.28318530717958647692;
    elevation = TextureMat[2].z * cos(6.28318530717958647692 * (local - 0.25));
    return smoothstep(-0.10, 0.25, elevation);
}

vec3 ring_orbital_light(float daylight, float elevation) {
    vec3 night = vec3(0.045, 0.050, 0.085);
    // Warm only in the last ~6 degrees: the ring's thin air reddens light just at the horizon.
    vec3 day = mix(vec3(1.00, 0.66, 0.40), vec3(1.0), smoothstep(0.0, 0.10, elevation));
    return mix(night, day, daylight);
}

void main() {
    vec2 surfaceUv = texCoord0;
    bool water = surfaceUv.x < 0.0;
    if (water) surfaceUv.x = -1.0 - surfaceUv.x;
    bool replacement = surfaceUv.x >= 8.0;
    bool covered = surfaceUv.x >= 4.0 && !replacement;
    // Retain the distant single surface outside the transition neighbourhood.
    // Near coverage continues to use the regular native-to-Atlas fade below.
    if (covered || replacement) {
        // Scale the width from the near edge, leaving the native handoff fixed.
        float outer = mix(RingWorldHandoff.z, RingWorldHandoff.y * 1.4, ColorModulator.x);
        bool useLayers = handoffDistance >= RingWorldHandoff.z && handoffDistance < outer;
        if (replacement != useLayers) discard;
        surfaceUv.x -= replacement ? 8.0 : 4.0;
    }
    bool side = surfaceUv.x >= 2.0;
    if (side) surfaceUv.x -= 2.0;
    vec4 previous = texture(Sampler1, surfaceUv);
    vec4 current = texture(Sampler0, surfaceUv);
    vec4 sampled = mix(previous, current, clamp(ColorModulator.z, 0.0, 1.0));
    if (side) sampled.rgb = vertexColor.rgb * 0.85;
    if (replacement) sampled = vec4(vertexColor.rgb, 0.0);
    bool rimBridge = texCoord0.y < 0.0 || texCoord0.y > 1.0;
    if (rimBridge) {
        float worldY = RingWorldVertical.w - intrinsicHeight;
        float bottomY = RingWorldVertical.y - float(RingWorldLayout.w);
        float vertical = clamp((worldY - bottomY) / max(1.0, float(RingWorldLayout.w)), 0.0, 0.999999);
        // Inner V markers are -1 / 2; outer/top marker is shared.
        float strip = intrinsicWidth < 0.0 ? 0.0 : 1.0;
        if (texCoord0.y < -1.5 || texCoord0.y > 2.5) strip += 2.0;
        vec4 wall = filteredWall(vec2(texCoord0.x, (strip + vertical) / 4.0), strip);
        // Decay is a closed height field; never punch holes in wall faces.
        sampled = vec4(wall.rgb, 0.0);
    }

    float circumference = float(RingWorldLayout.y);

    // Real chunks are the local surface within horizontal AND vertical range.
    // Cross-fade the visual proxy
    // beneath the outer live-chunk band, but do not make it fully opaque until
    // beyond the nominal loaded range. This turns a missing/streaming edge
    // into a soft continuation and keeps nearby rim walls free of proxy
    // geometry.
    float proxyAlpha = smootherstep(
        RingWorldHandoff.z,
        RingWorldHandoff.w,
        handoffDistance
    );
    // Fill missing destination chunks behind native geometry during a teleport.
    // Only colour coverage changes. Near proxy fragments still write far depth.
    float coverageAlpha = mix(proxyAlpha, 1.0, RingWorldRender.z);
    // Opaque backing only where native geometry leaves the bed uncovered.
    // Its depth is behind the live range, so loaded coral and sand still win.
    float waterY = RingWorldVertical.w - intrinsicHeight;
    bool waterBacking = water && proxyAlpha < 1.0
            && TextureMat[3].y > waterY;
    if (waterBacking) coverageAlpha = 1.0;
    if (coverageAlpha <= 0.001) {
        discard;
    }

    // A nearly transparent proxy must not occlude fully visible live terrain.
    // Reconstruct depth before the vertex clamp, including triangles that
    // straddle its boundary. Join the native curve to an ordered infinite
    // tail exactly where clamping starts: no plateau and no distance jump.
    bool overlay = TextureMat[0].w > 0.5 && !water && !replacement
            && proxyAlpha > 0.001 && handoffDistance < 2.0 * RingWorldHandoff.y;
    float inverseW = gl_FragCoord.w;
    if (overlay) inverseW = ring_handoff_overlay_inverse_w(inverseW, handoffDistance);
    float nativeDepth = depthMapping.x + depthMapping.y * inverseW;
    float tailOffset = depthMapping.z * inverseW;
    // Both backend NDC ranges map to [0,1] here; reversed depth has far=0.
#ifdef RINGWORLD_REVERSED_DEPTH
    float surfaceDepth = max(nativeDepth, tailOffset);
    gl_FragDepth = mix(0.0, surfaceDepth, proxyAlpha);
#else
    float surfaceDepth = min(nativeDepth, 1.0 + tailOffset);
    gl_FragDepth = mix(1.0, surfaceDepth, proxyAlpha);
#endif

    if (overlay) gl_FragDepth = surfaceDepth;

    if (waterBacking) {
        // Move along this view ray to just beyond the native fade, keeping the
        // physical water silhouette. Use the same ordered far tail on both APIs.
        float inverseW = gl_FragCoord.w * min(1.0, handoffDistance / (1.05 * RingWorldHandoff.y));
        float backNative = depthMapping.x + depthMapping.y * inverseW;
#ifdef RINGWORLD_REVERSED_DEPTH
        float backDepth = max(backNative, depthMapping.z * inverseW);
#else
        float backDepth = min(backNative, 1.0 + depthMapping.z * inverseW);
#endif
        gl_FragDepth = mix(backDepth, surfaceDepth, proxyAlpha);
    }

    // Match the final live chunks' atmosphere before their geometry fades.
    // ColorModulator.y carries the celestial rain fade (1 - rain).
    // Add bounded rain haze beyond the live-terrain transition. Full rain
    // retains 65% of the normal reveal instead of erasing the terrain.
    float rain = 1.0 - clamp(ColorModulator.y, 0.0, 1.0);
    float reveal = ring_handoff_reveal(intrinsicDistance, rain);

    // Atlas samples are exposed top surfaces, so use the same lightmap texel
    // as a real face with maximum sky light and no block light. This carries
    // Minecraft's current RGB sky tint and all client lightmap effects into
    // the visual LOD without pretending that the static atlas contains lamps.
    const vec2 fullSkyNoBlockLight = vec2(0.5 / 16.0, 15.5 / 16.0);
    vec3 surfaceLight = texture(Sampler2, fullSkyNoBlockLight).rgb;
    // The camera's own sky brightness (its local time), before the per-point orbital light.
    float cameraSky = max(surfaceLight.r, max(surfaceLight.g, surfaceLight.b));
    // Orbital day: light each distant point by ITS local sun, not the camera's sky, so
    // the day half, the night half and the terminator show on the far ring.
    bool orbitalDay = TextureMat[2].y > 0.5;
    float orbitalElevation = 0.0;
    float orbitalDaylight = 1.0;
    if (orbitalDay) {
        orbitalDaylight = ring_orbital_daylight(atan(ringPlane.x, -ringPlane.y), orbitalElevation);
        surfaceLight = ring_orbital_light(orbitalDaylight, orbitalElevation);
    }
    vec3 litTerrain = sampled.rgb * surfaceLight;
    if (waterBacking) litTerrain *= ring_handoff_water_backing(handoffDistance);
    // Surface texture alpha is a separate server-authored exposed block-light
    // level. Reveal it only when the live lightmap says environmental daylight
    // is low; daytime terrain RGB and nearby real lighting remain untouched.
    float skyBrightness = max(surfaceLight.r, max(surfaceLight.g, surfaceLight.b));
    float nightVisibility = 1.0 - smootherstep(0.38, 0.78, skyBrightness);
    // Do not turn every interpolated neighbour into a broad glowing patch.
    // Keep only the bright core of the authored light sample, then compress
    // it again so distant torches read as restrained pinpricks.
    float authoredLight = clamp(sampled.a, 0.0, 1.0);
    bool gammaLightProfile = RingWorldAtlasLight.x > 0.5;
    float lightCore = gammaLightProfile
        ? authoredLight
        : smootherstep(0.24, 0.84, authoredLight);
    float lightFalloff = gammaLightProfile ? RingWorldAtlasLight.y : 1.35;
    float artificialLight = pow(lightCore, lightFalloff) * nightVisibility;
    vec3 lampColor = vec3(1.00, 0.63, 0.28);
    float lightPeak = gammaLightProfile
        ? RingWorldAtlasLight.z
        : (0.42 + 0.24 * nightVisibility);
    litTerrain += lampColor * artificialLight * lightPeak;
    float contrast = TextureMat[1].w * smoothstep(0.35, 0.85, surfaceLight.g) * (1.0 - rain);
    reveal = mix(reveal, 1.0, 0.72 * contrast) * (1.0 - clamp(ColorModulator.w, 0.0, 1.0));
    float materialY = dot(litTerrain, vec3(0.2126, 0.7152, 0.0722));
    litTerrain *= 1.0 - 0.20 * (1.0 - smoothstep(0.05, 0.80, materialY)) * contrast * (1.0 - nightVisibility);
    // The incomplete texture is deliberately opaque: real generated colours
    // flavour nearby unknown cells, then each published revision cross-fades
    // into the next instead of exposing a hard tile update.
    vec3 edgeColor = ring_handoff_edge_color(FogColor.rgb);
    // The camera's sky colour is local; do not paint daytime haze over the far night side.
    if (orbitalDay) edgeColor *= mix(0.12, 1.0, orbitalDaylight);
    vec3 terrain = mix(edgeColor, litTerrain, reveal);
    float fog = ring_handoff_environment(handoffDistance, FogEnvironmentalStart, FogEnvironmentalEnd);
    vec3 color = mix(terrain, FogColor.rgb, fog * FogColor.a);
    float skyThrough = 1.0;
    // Orbital day, Atmosphere backdrop: the far ring is seen from inside a sunlit atmosphere
    // but stands outside it, like the Moon in a daytime sky. What reaches the eye is the sky's
    // own glow plus the ring's light, so a dark stretch of ring is just sky (invisible) and a
    // lit stretch is pale. Done with coverage: the ring's radiance is added and the sky already
    // drawn behind shows through in proportion to how dark the ring is there. Fades in where
    // the ring has risen out of the local air, and with the camera's own daylight, so at local
    // night the ring is opaque again (and hides the stars behind it).
    if (orbitalDay && RingWorldAtlasLight.w < 0.5) {
        float radius = circumference / 6.28318530717958647692;
        float rise = radius * (1.0 - cos(min(intrinsicDistance / radius, 3.14159265)));
        float wash = smoothstep(96.0, 448.0, rise) * smoothstep(0.45, 0.85, cameraSky);
        if (wash > 0.0) {
            vec3 radiance = litTerrain * 0.85;
            float opacity = clamp(max(radiance.r, max(radiance.g, radiance.b)), 0.0, 1.0);
            // The rim wall is a pixel wide from across the ring and its faces overlap there.
            // Added together they drew a white line along the lit edge, so the wall fades out
            // with the wash instead.
            if (rimBridge) {
                radiance = vec3(0.0);
                opacity = 0.0;
            }
            // Premultiplied blend between the opaque near look and the sky-washed far look.
            vec4 washed = mix(vec4(color, 1.0), vec4(radiance, opacity), wash);
            color = washed.rgb / max(washed.a, 0.0001);
            skyThrough = washed.a;
        }
    }
    // A washed-out wall fragment must not leave depth behind either.
    if (rimBridge && skyThrough <= 0.004) discard;
    fragColor = vec4(color, coverageAlpha * skyThrough);
}
