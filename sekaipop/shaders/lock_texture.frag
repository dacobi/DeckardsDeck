#version 440

// Deckard's Deck textured (or cleared pure-black) lockscreen shader:
//   - Multi-monitor stone-in-a-pond water-ripple shockwave (`rippleActive > 0.5`)
//     radiating outward from `rippleCenter` when user input opens the login window:
//     refracts the lockscreen wallpaper with subtle chromatic dispersion and
//     glossy caustic wave-crest highlights (or subtle theme-accent caustic rings
//     on a cleared pure-black screen).
//   - Single-pass expanding radial incineration shockwave (`unlockActive > 0.5`)
//     matching matrix_rain.frag: scorches and burns away the texture with a
//     white->amber->crimson fire rim & trailing radial sparks, revealing the live
//     desktop transparently inside the expanding circle.
//
// Shares its std140 uniform block with lock_texture.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accentColor;      // Theme accent (subtle caustic shimmer on cleared black screen)
    vec2 resolution;       // Output surface size in pixels: (width, height)
    vec2 rippleCenter;     // Pond-ripple origin in local monitor pixels
    vec2 unlockCenter;     // Expanding incineration origin in local monitor pixels
    float uiScale;         // Display scale factor
    float screenSeed;      // Per-monitor deterministic seed for unlock sparks
    float hasTexture;      // 1.0 (wallpaper texture) or 0.0 (cleared pure #000000 black)
    float rippleTime;      // Elapsed seconds since login window opened (0..2.6s)
    float rippleActive;    // 0.0 (idle) or 1.0 (pond ripple propagating)
    float unlockRadius;    // Expanding incineration shockwave radius (pixels)
    float unlockActive;    // 0.0 (locked) or 1.0 (unlocking incineration active)
} ubuf;

layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265359;
const float TWO_PI = 6.28318530718;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

vec3 fireGradient(float heat) {
    float h = clamp(heat, 0.0, 1.0);
    vec3 emberCool = vec3(1.0, 0.15, 0.30); // crimson #ff264d
    vec3 emberMid  = vec3(1.0, 0.68, 0.02); // molten amber #ffad05
    vec3 emberHot  = vec3(1.0, 0.99, 0.94); // white-hot core
    return (h > 0.62)
        ? mix(emberMid, emberHot, (h - 0.62) / 0.38)
        : mix(emberCool, emberMid, h / 0.62);
}

// Expanding circular incineration shockwave & radial sparks during unlock.
vec3 evalRadialUnlockFire(vec2 toCenter, float dist, float ang, float dEdge, float r, float scale) {
    if (dEdge < -72.0 * scale || dEdge > 46.0 * scale) {
        return vec3(0.0);
    }

    vec3 fire = vec3(0.0);

    // 1. Blistering plasma wave front right along dEdge == 0
    float coreLine  = exp(-abs(dEdge) / (4.5 * scale));
    float outerHalo = exp(-max(dEdge, 0.0) / (22.0 * scale)) * smoothstep(-10.0 * scale, 2.0 * scale, dEdge);
    float innerTail = exp(-max(-dEdge, 0.0) / (18.0 * scale)) * smoothstep(4.0 * scale, -6.0 * scale, dEdge);
    float flicker = 0.82 + 0.18 * sin(ang * 23.0 + r * 0.06);

    fire += vec3(1.0, 0.99, 0.92) * coreLine * 1.15 * flicker;
    fire += vec3(1.0, 0.66, 0.04) * outerHalo * 0.72 * flicker;
    fire += vec3(1.0, 0.18, 0.30) * innerTail * 0.62 * flicker;

    // 2. Trailing radial incineration sparks around the circumference
    float numSectors = clamp(floor(max(r, 90.0) * 0.18 / scale), 28.0, 140.0);
    float sectorAng = TWO_PI / numSectors;
    float normAng = ang + PI;
    float baseSec = floor(normAng / sectorAng);

    for (int ds = -1; ds <= 1; ds++) {
        float sec = mod(baseSec + float(ds) + numSectors, numSectors);
        for (int p = 0; p < 2; p++) {
            float pSeed = sec * 17.3 + float(p) * 59.7 + ubuf.screenSeed * 11.3;
            float r0 = hash11(pSeed);
            float r1 = hash11(pSeed + 3.71);
            float r2 = hash11(pSeed + 9.13);

            float life = fract(r * (0.0055 + r0 * 0.0045) + r1);
            float sparkR = r - life * (16.0 + r2 * 48.0) * scale + (r0 - 0.5) * 8.0 * scale;
            float sparkAng = (sec + 0.5 + (r1 - 0.5) * 0.7) * sectorAng - PI;

            vec2 sparkDir = vec2(cos(sparkAng), sin(sparkAng));
            vec2 sparkPos = sparkDir * sparkR;
            vec2 delta = toCenter - sparkPos;
            float radComp = dot(delta, sparkDir);
            float tanComp = length(delta - sparkDir * radComp);
            float sDist = length(vec2(radComp * 0.62, tanComp));

            float radius = (1.7 + r2 * 2.0) * scale * (1.0 - life * 0.55);
            float alpha = smoothstep(radius * 1.85, radius * 0.15, sDist) * (1.0 - life);
            if (alpha > 0.01) {
                fire += fireGradient(1.0 - life) * alpha * 1.35;
            }
        }
    }

    return fire;
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float scale = max(0.75, ubuf.uiScale);

    bool unlocking = ubuf.unlockActive > 0.5;
    vec2 toUnlock = vec2(0.0);
    float uDist = 0.0;
    float uAng = 0.0;
    float dEdge = 1e6;
    float radialScorch = 0.0;
    float surfaceAlpha = 1.0;

    if (unlocking) {
        toUnlock = px - ubuf.unlockCenter;
        uDist = length(toUnlock);
        uAng = atan(toUnlock.y, toUnlock.x);
        float wobble = (sin(uAng * 13.0 + ubuf.unlockRadius * 0.025) * 0.58
                      + sin(uAng * 27.0 - ubuf.unlockRadius * 0.038) * 0.42) * 5.0 * scale;
        dEdge = uDist - (ubuf.unlockRadius + wobble);

        // Fast early exit deep inside the cleared circle: 100% transparent live desktop!
        if (dEdge < -72.0 * scale) {
            fragColor = vec4(0.0);
            return;
        }

        if (dEdge >= -8.0 * scale && dEdge < 64.0 * scale) {
            radialScorch = smoothstep(64.0 * scale, 0.0, dEdge);
        }

        surfaceAlpha = smoothstep(-8.0 * scale, 5.0 * scale, dEdge);
    }

    vec3 col = vec3(0.0);
    if (surfaceAlpha > 0.005) {
        vec2 uv = qt_TexCoord0;
        float rippleSlope = 0.0;
        float rippleCrest = 0.0;
        vec2 rippleDispUv = vec2(0.0);

        if (ubuf.rippleActive > 0.5 && ubuf.rippleTime > 0.001) {
            vec2 toRip = px - ubuf.rippleCenter;
            float rDist = length(toRip);
            float waveR = ubuf.rippleTime * (1120.0 * scale) + 60.0 * scale;
            float d = rDist - waveR;
            float sigma = (d > 0.0) ? (58.0 * scale) : (230.0 * scale);
            float env = exp(-(d * d) / (2.0 * sigma * sigma));

            float fadeIn = smoothstep(0.0, 0.06, ubuf.rippleTime);
            float fadeOut = smoothstep(2.6, 2.0, ubuf.rippleTime);
            float decay = fadeIn * fadeOut * exp(-ubuf.rippleTime * 0.72) / sqrt(1.0 + rDist / (460.0 * scale));

            // Slightly dispersive concentric water rings behind the leading wave front.
            float k = (0.088 + clamp(-d / (1400.0 * scale), 0.0, 0.05)) / scale;
            float phase = k * d;
            rippleSlope = cos(phase) * env * decay;
            rippleCrest = sin(phase) * env * decay;

            vec2 dir = (rDist > 0.001) ? (toRip / rDist) : vec2(0.0);
            rippleDispUv = dir * (rippleSlope * 30.0 * scale) / max(ubuf.resolution, vec2(1.0));
        }

        if (ubuf.hasTexture > 0.5) {
            if (ubuf.rippleActive > 0.5 && length(rippleDispUv) > 0.00001) {
                vec2 uvR = clamp(uv + rippleDispUv * 1.10, vec2(0.001), vec2(0.999));
                vec2 uvG = clamp(uv + rippleDispUv,        vec2(0.001), vec2(0.999));
                vec2 uvB = clamp(uv + rippleDispUv * 0.90, vec2(0.001), vec2(0.999));
                col = vec3(
                    texture(source, uvR).r,
                    texture(source, uvG).g,
                    texture(source, uvB).b
                );
                // Specular water-crest sheen and subtle trough shadow.
                float spec = max(rippleSlope, 0.0);
                float shade = max(-rippleSlope, 0.0);
                col *= (1.0 - shade * 0.14);
                col += vec3(0.88, 0.96, 1.0) * (spec * 0.24) + ubuf.accentColor.rgb * (max(rippleCrest, 0.0) * 0.06);
            } else {
                col = texture(source, uv).rgb;
            }
        } else {
            // Cleared texture: pure black screen with subtle cyber-caustic pond ripples on wake.
            col = vec3(0.0);
            if (ubuf.rippleActive > 0.5) {
                float spec = max(rippleSlope, 0.0);
                float body = max(rippleCrest, 0.0);
                vec3 sheen = mix(ubuf.accentColor.rgb, vec3(0.92, 0.98, 1.0), 0.35);
                col += sheen * (spec * 0.55) + ubuf.accentColor.rgb * (body * 0.16);
            }
        }

        // Scorch and ignite the lockscreen texture right ahead of the advancing unlock fire front.
        if (radialScorch > 0.01) {
            float charAmt = smoothstep(0.0, 0.52, radialScorch);
            col = mix(col, col * 0.28, charAmt);
            vec3 sFire = fireGradient(radialScorch);
            col = mix(col, sFire, clamp(radialScorch * radialScorch * 1.15, 0.0, 1.0));
        }

        col = clamp(col, 0.0, 1.0);
    }

    if (unlocking) {
        vec3 shockFire = evalRadialUnlockFire(toUnlock, uDist, uAng, dEdge, ubuf.unlockRadius, scale);
        float fireAlpha = clamp(max(shockFire.r, max(shockFire.g, shockFire.b)), 0.0, 1.0);
        vec3 outRgb = clamp(col * surfaceAlpha + shockFire, 0.0, 1.0);
        float outA = clamp(max(surfaceAlpha, fireAlpha), 0.0, 1.0);
        fragColor = vec4(outRgb * ubuf.qt_Opacity, outA * ubuf.qt_Opacity);
    } else {
        fragColor = vec4(col * ubuf.qt_Opacity, ubuf.qt_Opacity);
    }
}
