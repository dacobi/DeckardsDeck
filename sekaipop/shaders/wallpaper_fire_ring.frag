#version 440

// Deckard's Deck Wallpaper Change wide fire-front transition shader:
//   - Derived from welcome_fire_ring.frag's oversized Page 1 -> Page 2
//     incinerating ring (`flameScale ~ 2.35`, `rippleStrength ~ 0.60`),
//     replacing hardcoded fire hues with palette colors extracted from the
//     incoming wallpaper (`colDeep`, `colCool`, `colMid`, `colHot`).
//   - Samples the frozen pre-switch screen capture (`source`), refracts and
//     scorches it ahead of the expanding turbulent front, and opens a 100%
//     transparent circular portal revealing the real live desktop underneath.
//
// Shares its std140 uniform block with wallpaper_fire_ring.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;       // Output surface size in pixels
    vec2 center;           // Expanding ring origin in local window pixels (global across monitors)
    float uiScale;         // Display scale factor
    float screenSeed;      // Per-monitor deterministic seed for sparks
    float radius;          // Expanding ring radius (pixels)
    float ringActive;      // 0.0 = frozen cover waiting for swap, 1.0 = expanding fire front
    float flameScale;      // ~2.35 oversized wide flame front
    float rippleTime;      // Elapsed seconds for concentric ripple pulse
    float rippleStrength;  // 0.0..1.0 concentric ripple intensity
    vec4 colDeep;          // Deep smoldering scorch / low-heat spark tail
    vec4 colCool;          // Secondary accent inner flame tail / mid-cool sparks
    vec4 colMid;           // Primary accent billowing tongues / outer halo / ripple specular
    vec4 colHot;           // Incandescent near-white core tinted by the new wallpaper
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

vec3 paletteFireGradient(float heat) {
    float h = clamp(heat, 0.0, 1.0);
    vec3 cDeep = ubuf.colDeep.rgb;
    vec3 cCool = ubuf.colCool.rgb;
    vec3 cMid  = ubuf.colMid.rgb;
    vec3 cHot  = ubuf.colHot.rgb;
    if (h < 0.28) {
        return mix(cDeep, cCool, h / 0.28);
    } else if (h < 0.68) {
        return mix(cCool, cMid, (h - 0.28) / 0.40);
    }
    return mix(cMid, cHot, (h - 0.68) / 0.32);
}

// Expanding circular wide flame front & trailing radial sparks in extracted palette colors.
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

    // 1. Incandescent plasma core, outer billowing halo, and inner secondary flame tail
    float coreLine  = exp(-abs(flameEdge) / (5.2 * scale * fs));
    float outerHalo = exp(-max(flameEdge, 0.0) / (26.0 * scale * fs))
                    * smoothstep(-14.0 * scale * fs, 3.0 * scale * fs, flameEdge);
    float innerTail = exp(-max(-flameEdge, 0.0) / (24.0 * scale * fs))
                    * smoothstep(6.0 * scale * fs, -8.0 * scale * fs, flameEdge);
    float flicker = 0.78 + 0.22 * sin(ang * 19.0 + r * 0.055) + 0.14 * (turb - 0.5);

    // Extra billowing plasma tongues for the wide front (flameScale ~ 2.35)
    float tongue = pow(clamp(turb, 0.0, 1.0), 1.6) * exp(-abs(dEdge + 6.0 * scale * fs) / (22.0 * scale * fs));

    fire += ubuf.colHot.rgb  * coreLine * (1.15 + 0.15 * (fs - 1.0)) * flicker;
    fire += ubuf.colMid.rgb  * (outerHalo * 0.82 + tongue * 0.60) * flicker;
    fire += ubuf.colCool.rgb * innerTail * 0.78 * flicker;

    // 2. Trailing radial sparks around the circumference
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
                fire += paletteFireGradient(1.0 - life * 0.9) * alpha * 1.35;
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

        // Fast early exit deep inside the cleared portal: 100% transparent revealing live desktop!
        if (dEdge < -92.0 * scale * fs) {
            fragColor = vec4(0.0);
            return;
        }

        float scorchSpan = 74.0 * scale * fs;
        if (dEdge >= -10.0 * scale * fs && dEdge < scorchSpan) {
            radialScorch = smoothstep(scorchSpan, 0.0, dEdge);
        }

        // Smooth edge melt from frozen pre-switch desktop (outside) to transparent portal (inside)
        float openFade = smoothstep(0.0, 26.0 * scale, ubuf.radius);
        surfaceAlpha = mix(1.0, smoothstep(-9.0 * scale * fs, 6.0 * scale * fs, dEdge), openFade);
    }

    vec3 col = vec3(0.0);
    if (surfaceAlpha > 0.005) {
        vec2 uv = qt_TexCoord0;
        float rippleSlope = 0.0;
        vec2 rippleDispUv = vec2(0.0);

        // Concentric heat-ripple wave propagating just ahead of the expanding front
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

            vec2 dir = (dist > 0.001) ? (toCenter / dist) : vec2(0.0);
            rippleDispUv = dir * (rippleSlope * 24.0 * scale) / max(ubuf.resolution, vec2(1.0));
        }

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
            col += ubuf.colMid.rgb * (spec * 0.22);
        } else {
            col = texture(source, uv).rgb;
        }

        // Scorch and ignite the frozen cover right ahead of the advancing flame front
        if (radialScorch > 0.01) {
            float charAmt = smoothstep(0.0, 0.56, radialScorch);
            col = mix(col, col * 0.20 + ubuf.colDeep.rgb * 0.08, charAmt);
            vec3 sFire = paletteFireGradient(radialScorch * 0.95);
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
