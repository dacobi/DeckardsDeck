#version 440

// Deckard's Deck Welcome Tour expanding fire-ring & concentric ripple shader:
//   - Opening reveal (`hasSource < 0.5`, `flameScale = 1.0`, `rippleStrength = 1.0`):
//     Starts from a pure #000000 black screen and expands a fiery ripple /
//     incineration ring from center outward, opening a transparent circular
//     portal to reveal Page 1 underneath.
//   - Page 1 -> Page 2 incineration (`hasSource > 0.5`, `flameScale ~ 2.35`):
//     Samples the live Page 1 scene (`source`), applies heat-ripple refraction
//     and a wide charred scorch front ahead of the burn edge, and burns Page 1
//     away with a larger turbulent flame front & dense radial sparks to reveal
//     Page 2 underneath.
//
// Shares its std140 uniform block with welcome_fire_ring.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;       // Output surface size in pixels
    vec2 center;           // Expanding fire-ring origin in pixels
    float uiScale;         // Display scale factor
    float screenSeed;      // Per-monitor deterministic seed for sparks
    float hasSource;       // 0.0 = pure black veil, 1.0 = incinerate source texture
    float radius;          // Expanding fire-ring radius (pixels)
    float ringActive;      // 0.0 = solid unburned cover, 1.0 = expanding ring active
    float flameScale;      // 1.0 normal opening, ~2.35 oversized Page 1->2 flame front
    float rippleTime;      // Elapsed seconds for concentric ripple pulse
    float rippleStrength;  // 0.0..1.0 concentric ripple intensity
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

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 3; i++) {
        v += amp * valueNoise(p);
        p = p * 2.07 + vec2(13.1, 7.7);
        amp *= 0.5;
    }
    return v;
}

vec3 fireGradient(float heat) {
    float h = clamp(heat, 0.0, 1.0);
    vec3 emberDeep = vec3(0.75, 0.07, 0.06); // deep smoldering crimson
    vec3 emberCool = vec3(1.00, 0.20, 0.08); // fiery orange-red
    vec3 emberMid  = vec3(1.00, 0.66, 0.05); // molten amber
    vec3 emberHot  = vec3(1.00, 0.98, 0.90); // incandescent white-gold
    if (h < 0.28) {
        return mix(emberDeep, emberCool, h / 0.28);
    } else if (h < 0.68) {
        return mix(emberCool, emberMid, (h - 0.28) / 0.40);
    }
    return mix(emberMid, emberHot, (h - 0.68) / 0.32);
}

// Expanding circular fire front & trailing radial sparks.
// `fScale` widens the flame front, plasma core, inner tail, and spark size.
vec3 evalFireRing(vec2 toCenter, float dist, float ang, float dEdge, float r, float scale, float fScale) {
    float fs = max(0.75, fScale);
    float bandInner = -92.0 * scale * fs;
    float bandOuter =  68.0 * scale * fs;
    if (dEdge < bandInner || dEdge > bandOuter) {
        return vec3(0.0);
    }

    vec3 fire = vec3(0.0);

    // Turbulent angular + radial flame tongues
    float turb = fbm(vec2(ang * 5.5 + r * 0.004, r * 0.022 / fs + ubuf.screenSeed));
    float flameEdge = dEdge - (turb - 0.45) * 18.0 * scale * fs;

    // 1. Blistering plasma core, outer billowing amber halo, and inner crimson flame tail
    float coreLine  = exp(-abs(flameEdge) / (5.2 * scale * fs));
    float outerHalo = exp(-max(flameEdge, 0.0) / (26.0 * scale * fs))
                    * smoothstep(-14.0 * scale * fs, 3.0 * scale * fs, flameEdge);
    float innerTail = exp(-max(-flameEdge, 0.0) / (24.0 * scale * fs))
                    * smoothstep(6.0 * scale * fs, -8.0 * scale * fs, flameEdge);
    float flicker = 0.78 + 0.22 * sin(ang * 19.0 + r * 0.055) + 0.14 * (turb - 0.5);

    // Extra billowing plasma tongues when flameScale > 1.2 (Page 1 -> Page 2)
    float tongue = pow(clamp(turb, 0.0, 1.0), 1.6) * exp(-abs(dEdge + 6.0 * scale * fs) / (22.0 * scale * fs));

    fire += vec3(1.00, 0.98, 0.90) * coreLine * (1.15 + 0.15 * (fs - 1.0)) * flicker;
    fire += vec3(1.00, 0.62, 0.05) * (outerHalo * 0.78 + tongue * 0.55) * flicker;
    fire += vec3(1.00, 0.16, 0.12) * innerTail * 0.72 * flicker;

    // 2. Trailing radial incineration sparks around the circumference
    float numSectors = clamp(floor(max(r, 95.0) * 0.19 / scale), 32.0, 156.0);
    float sectorAng = TWO_PI / numSectors;
    float normAng = ang + PI;
    float baseSec = floor(normAng / sectorAng);
    int sparkCount = (fs > 1.5) ? 3 : 2;

    for (int ds = -1; ds <= 1; ds++) {
        float sec = mod(baseSec + float(ds) + numSectors, numSectors);
        for (int p = 0; p < 3; p++) {
            if (p >= sparkCount) break;
            float pSeed = sec * 17.3 + float(p) * 59.7 + ubuf.screenSeed * 11.3;
            float r0 = hash11(pSeed);
            float r1 = hash11(pSeed + 3.71);
            float r2 = hash11(pSeed + 9.13);

            float life = fract(r * (0.0048 + r0 * 0.0042) / sqrt(fs) + r1);
            float sparkR = r - life * (18.0 + r2 * 58.0) * scale * fs + (r0 - 0.5) * 10.0 * scale * fs;
            float sparkAng = (sec + 0.5 + (r1 - 0.5) * 0.72) * sectorAng - PI;

            vec2 sparkDir = vec2(cos(sparkAng), sin(sparkAng));
            vec2 sparkPos = sparkDir * sparkR;
            vec2 delta = toCenter - sparkPos;
            float radComp = dot(delta, sparkDir);
            float tanComp = length(delta - sparkDir * radComp);
            float sDist = length(vec2(radComp * 0.58, tanComp));

            float radius = (1.7 + r2 * 2.1) * scale * mix(1.0, fs, 0.55) * (1.0 - life * 0.52);
            float alpha = smoothstep(radius * 1.9, radius * 0.15, sDist) * (1.0 - life);
            if (alpha > 0.01) {
                fire += fireGradient(1.0 - life * 0.9) * alpha * 1.35;
            }
        }
    }

    return fire;
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float scale = max(0.75, ubuf.uiScale);
    float fs = max(0.75, ubuf.flameScale);

    bool isRingActive = ubuf.ringActive > 0.5;
    vec2 toCenter = px - ubuf.center;
    float dist = length(toCenter);
    float ang = atan(toCenter.y, toCenter.x);
    float dEdge = 1e6;
    float radialScorch = 0.0;
    float surfaceAlpha = 1.0;

    if (isRingActive) {
        float wobble = (sin(ang * 11.0 + ubuf.radius * 0.022) * 0.52
                      + sin(ang * 23.0 - ubuf.radius * 0.034) * 0.32
                      + (fbm(vec2(ang * 4.0, ubuf.radius * 0.012)) - 0.5) * 1.15)
                     * 6.5 * scale * fs;
        float effR = max(0.0, ubuf.radius + wobble);
        dEdge = dist - effR;

        // Fast early exit deep inside the cleared portal: 100% transparent!
        if (dEdge < -92.0 * scale * fs) {
            fragColor = vec4(0.0);
            return;
        }

        float scorchSpan = 74.0 * scale * fs;
        if (dEdge >= -10.0 * scale * fs && dEdge < scorchSpan) {
            radialScorch = smoothstep(scorchSpan, 0.0, dEdge);
        }

        // Smooth edge melt from solid cover (outside) to transparent portal (inside)
        float openFade = smoothstep(0.0, 26.0 * scale, ubuf.radius);
        surfaceAlpha = mix(1.0, smoothstep(-9.0 * scale * fs, 6.0 * scale * fs, dEdge), openFade);
    }

    vec3 col = vec3(0.0);
    if (surfaceAlpha > 0.005) {
        vec2 uv = qt_TexCoord0;
        float rippleSlope = 0.0;
        float rippleCrest = 0.0;
        vec2 rippleDispUv = vec2(0.0);

        // Modified concentric ripple wave propagating just ahead of the expanding fire ring
        if (ubuf.rippleStrength > 0.01 && isRingActive && ubuf.radius > 1.0) {
            float leadOffset = 46.0 * scale * mix(1.0, fs, 0.55);
            float waveR = ubuf.radius + leadOffset;
            float d = dist - waveR;
            float sigma = (d > 0.0) ? (62.0 * scale * mix(1.0, fs, 0.45)) : (110.0 * scale * mix(1.0, fs, 0.45));
            float env = exp(-(d * d) / (2.0 * sigma * sigma));

            float fadeIn = smoothstep(0.0, 45.0 * scale, ubuf.radius);
            float decay = fadeIn * ubuf.rippleStrength / sqrt(1.0 + dist / (580.0 * scale));
            float k = (0.095 / scale) / mix(1.0, fs, 0.35);
            float phase = k * d - ubuf.rippleTime * 3.5;

            rippleSlope = cos(phase) * env * decay;
            rippleCrest = sin(phase) * env * decay;

            vec2 dir = (dist > 0.001) ? (toCenter / dist) : vec2(0.0);
            rippleDispUv = dir * (rippleSlope * 24.0 * scale) / max(ubuf.resolution, vec2(1.0));
        }

        if (ubuf.hasSource > 0.5) {
            if (length(rippleDispUv) > 0.00001) {
                vec2 uvR = clamp(uv + rippleDispUv * 1.15, vec2(0.001), vec2(0.999));
                vec2 uvG = clamp(uv + rippleDispUv,        vec2(0.001), vec2(0.999));
                vec2 uvB = clamp(uv + rippleDispUv * 0.85, vec2(0.001), vec2(0.999));
                col = vec3(
                    texture(source, uvR).r,
                    texture(source, uvG).g,
                    texture(source, uvB).b
                );
                float spec = max(rippleSlope, 0.0);
                float shade = max(-rippleSlope, 0.0);
                col *= (1.0 - shade * 0.16);
                col += vec3(1.0, 0.65, 0.25) * (spec * 0.18);
            } else {
                col = texture(source, uv).rgb;
            }
        } else {
            // Opening reveal: pure black screen with subtle fiery-ember concentric ripple ahead of the ring
            col = vec3(0.0);
            if (ubuf.rippleStrength > 0.01 && isRingActive) {
                float spec = max(rippleSlope, 0.0);
                float body = max(rippleCrest, 0.0);
                col += vec3(1.00, 0.56, 0.14) * (spec * 0.38) + vec3(0.85, 0.16, 0.08) * (body * 0.14);
            }
        }

        // Scorch and ignite the cover surface right ahead of the advancing flame front
        if (radialScorch > 0.01) {
            float charAmt = smoothstep(0.0, 0.56, radialScorch);
            col = mix(col, col * 0.22, charAmt);
            vec3 sFire = fireGradient(radialScorch * 0.95);
            col = mix(col, sFire, clamp(radialScorch * radialScorch * 1.20, 0.0, 1.0));
        }

        col = clamp(col, 0.0, 1.0);
    }

    if (isRingActive) {
        float ringFade = smoothstep(0.0, 18.0 * scale, ubuf.radius);
        vec3 shockFire = evalFireRing(toCenter, dist, ang, dEdge, ubuf.radius, scale, fs) * ringFade;
        float fireAlpha = clamp(max(shockFire.r, max(shockFire.g, shockFire.b)), 0.0, 1.0);
        vec3 outRgb = clamp(col * surfaceAlpha + shockFire, 0.0, 1.0);
        float outA = clamp(max(surfaceAlpha, fireAlpha), 0.0, 1.0);
        fragColor = vec4(outRgb * ubuf.qt_Opacity, outA * ubuf.qt_Opacity);
    } else {
        fragColor = vec4(col * ubuf.qt_Opacity, ubuf.qt_Opacity);
    }
}
