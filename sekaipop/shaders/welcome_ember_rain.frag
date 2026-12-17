#version 440

// Deckard's Deck Welcome Page 1 unified GPU fragment shader:
//   1. Renders the direct-textured "DECKARDS DECK" title (`titleMaskTex`) in
//      dark charcoal typewriter ink directly over the Tyrell letterhead.
//   2. Runs a 3-layer 3D parallax Matrix rain (`glyphAtlas`, 8x8 Katakana/alnum)
//      whose falling streams are themselves glowing ember-shaded (smoldering
//      crimson tail -> molten amber-orange body -> incandescent white-gold head).
//   3. Detects falling embers landing on the upper contours of "DECKARDS DECK"
//      in `titleMaskTex`, piling glowing embers & rising micro-sparks along the
//      letter tops and progressively igniting the charcoal letters from their
//      top edges downward with animated molten fire cracks and flickering heat.
//
// Shares its std140 uniform block with welcome_ember_rain.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 letterRect;       // Centered Tyrell letter rect in pixels: (x, y, w, h)
    vec2 resolution;       // Output surface size in pixels
    float time;            // Continuous clock (seconds)
    float uiScale;         // Display scale factor
    float screenSeed;      // Deterministic seed
    float rainMix;         // 0.0 -> 1.0 smooth fade-in of ember Matrix rain
    float accumProgress;   // 0.0 -> 1.0 ember pile accumulation on top of DECKARDS DECK
    float igniteProgress;  // 0.0 -> 1.0 progressive ignition of DECKARDS DECK letters
} ubuf;

layout(binding = 1) uniform sampler2D glyphAtlas;
layout(binding = 2) uniform sampler2D titleMaskTex;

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
        p = p * 2.03 + vec2(9.2, 5.4);
        amp *= 0.5;
    }
    return v;
}

vec3 emberGradient(float heat) {
    float h = clamp(heat, 0.0, 1.0);
    vec3 c0 = vec3(0.38, 0.03, 0.02); // dark smoldering cinder
    vec3 c1 = vec3(0.95, 0.14, 0.05); // hot ember crimson-red
    vec3 c2 = vec3(1.00, 0.54, 0.04); // molten orange-amber
    vec3 c3 = vec3(1.00, 0.95, 0.78); // incandescent white-gold
    if (h < 0.30) {
        return mix(c0, c1, h / 0.30);
    } else if (h < 0.72) {
        return mix(c1, c2, (h - 0.30) / 0.42);
    }
    return mix(c2, c3, (h - 0.72) / 0.28);
}

// Sample glyph from 8x8 Katakana/alphanumeric atlas with optional 4-tap glow.
vec2 sampleGlyph(float glyphIdx, vec2 cellUv, float bloomAmt) {
    float idx = mod(floor(glyphIdx), 64.0);
    float gx = mod(idx, 8.0);
    float gy = floor(idx / 8.0);
    vec2 inner = clamp(cellUv, vec2(0.04), vec2(0.96));
    vec2 uv = (vec2(gx, gy) + inner) / 8.0;
    float core = texture(glyphAtlas, uv).a;

    float glow = 0.0;
    if (bloomAmt > 0.01) {
        vec2 d = vec2(0.012, 0.012);
        vec2 lo = (vec2(gx, gy) + vec2(0.02)) / 8.0;
        vec2 hi = (vec2(gx, gy) + vec2(0.98)) / 8.0;
        glow += texture(glyphAtlas, clamp(uv + vec2( d.x,  d.y), lo, hi)).a;
        glow += texture(glyphAtlas, clamp(uv + vec2(-d.x,  d.y), lo, hi)).a;
        glow += texture(glyphAtlas, clamp(uv + vec2( d.x, -d.y), lo, hi)).a;
        glow += texture(glyphAtlas, clamp(uv + vec2(-d.x, -d.y), lo, hi)).a;
        glow *= 0.25 * bloomAmt;
    }
    return vec2(core, glow);
}

// Safe sample of the direct-rendered DECKARDS DECK mask texture at screen pixel `p`.
float sampleTitleAtPx(vec2 p) {
    if (ubuf.letterRect.z <= 1.0 || ubuf.letterRect.w <= 1.0) {
        return 0.0;
    }
    vec2 luv = (p - ubuf.letterRect.xy) / ubuf.letterRect.zw;
    if (luv.x < 0.002 || luv.x > 0.998 || luv.y < 0.002 || luv.y > 0.998) {
        return 0.0;
    }
    return texture(titleMaskTex, luv).a;
}

// Instantaneous rain column heat hitting row `targetRow`.
float columnImpactAtRow(float col, float targetRow, float screenRows, float baseSpeed, float layerSeed) {
    float seed = col * 19.37 + layerSeed * 131.7 + ubuf.screenSeed * 53.1;
    float h0 = hash11(seed);
    float h1 = hash11(seed + 7.13);
    float h2 = hash11(seed + 17.91);

    float spd = baseSpeed * (0.72 + h0 * 0.72);
    float trailLen = 13.0 + h1 * 16.0;
    float span = max(screenRows + trailLen + 6.0, 42.0);

    float heat = 0.0;
    for (int w = 0; w < 2; w++) {
        float wf = float(w);
        float wPhase = (h2 + wf * 0.5 + hash11(seed + wf * 31.7) * 0.22) * span;
        float wSpd = spd * (w == 0 ? 1.0 : (0.86 + hash11(seed + 41.3) * 0.28));
        float headPos = mod(ubuf.time * wSpd + wPhase, span) - 2.0;
        float dist = headPos - targetRow;
        if (dist >= -0.4 && dist < trailLen) {
            float norm = clamp(1.0 - max(dist, 0.0) / trailLen, 0.0, 1.0);
            float headFlash = smoothstep(2.4, 0.0, abs(dist));
            heat = max(heat, max(headFlash, pow(norm, 1.15) * 0.75));
        }
    }
    return heat;
}

// Evaluates one glowing ember-shaded Matrix rain layer. Returns vec4(rgb, alpha).
vec4 evalEmberLayer(
    vec2 px,
    vec2 cellSize,
    float baseSpeed,
    float layerSeed,
    float opacityScale,
    float bloomAmt,
    bool interactWithTitle
) {
    float col = floor(px.x / cellSize.x);
    float row = floor(px.y / cellSize.y);
    vec2 cellUv = fract(px / cellSize);

    float screenRows = ubuf.resolution.y / max(cellSize.y, 1.0);
    float seed = col * 19.37 + layerSeed * 131.7 + ubuf.screenSeed * 53.1;
    float h0 = hash11(seed);
    float h1 = hash11(seed + 7.13);
    float h2 = hash11(seed + 17.91);
    float colBright = 0.76 + hash11(seed + 29.3) * 0.24;

    float spd = baseSpeed * (0.72 + h0 * 0.72);
    float trailLen = 13.0 + h1 * 17.0;
    float span = max(screenRows + trailLen + 6.0, 42.0);

    float bestTrail = 0.0;
    float bestHead = 0.0;

    for (int w = 0; w < 2; w++) {
        float wf = float(w);
        float wPhase = (h2 + wf * 0.5 + hash11(seed + wf * 31.7) * 0.22) * span;
        float wSpd = spd * (w == 0 ? 1.0 : (0.86 + hash11(seed + 41.3) * 0.28));
        float headPos = mod(ubuf.time * wSpd + wPhase, span) - 2.0;
        float dist = headPos - row;

        if (dist >= 0.0 && dist < trailLen) {
            float norm = 1.0 - (dist / trailLen);
            float tVal = pow(norm, 1.28);
            float hVal = smoothstep(1.4, 0.0, dist);
            bestTrail = max(bestTrail, tVal);
            bestHead = max(bestHead, hVal);
        }
    }

    if (bestTrail < 0.015) {
        return vec4(0.0);
    }

    // Check if this rain cell is landing on top of a DECKARDS DECK glyph
    float impactFlare = 0.0;
    float coverAtten = 1.0;
    if (interactWithTitle && ubuf.letterRect.z > 1.0) {
        vec2 cellCenter = (vec2(col, row) + vec2(0.5)) * cellSize;
        float hitHere  = sampleTitleAtPx(cellCenter);
        float hitBelow = sampleTitleAtPx(cellCenter + vec2(0.0, cellSize.y * 0.85));
        float hitAbove = sampleTitleAtPx(cellCenter - vec2(0.0, cellSize.y * 0.85));
        // Landing right on a top edge: flash white-orange!
        if (hitBelow > 0.25 && hitHere < 0.45) {
            impactFlare = 0.90;
        } else if (hitHere > 0.25 && hitAbove < 0.35) {
            impactFlare = 0.70;
        } else if (hitHere > 0.45) {
            // Softly diminish inside dense stroke body so ignited letters dominate cleanly
            coverAtten = 0.42;
        }
    }

    float cellRand = hash21(vec2(col + layerSeed * 17.0, row + ubuf.screenSeed * 13.0));
    float shimmerHz = (bestHead > 0.35 || impactFlare > 0.3)
        ? 11.0
        : ((cellRand > 0.60) ? (2.0 + cellRand * 3.0) : 0.35);
    float glyphTick = floor(ubuf.time * shimmerHz + cellRand * 19.0);
    float glyphIdx = floor(hash21(vec2(col * 3.1 + layerSeed * 7.0, row * 5.7 + glyphTick * 11.3)) * 64.0);

    vec2 g = sampleGlyph(glyphIdx, cellUv, bloomAmt * (0.55 + bestHead * 0.95 + impactFlare * 0.65));
    float core = g.x;
    float glow = g.y;
    if (core < 0.01 && glow < 0.01) {
        return vec4(0.0);
    }

    // Ember-shaded glyph color: smoldering crimson tail -> molten orange -> white-hot lead
    float emberFlicker = 0.85 + 0.15 * sin(ubuf.time * (5.0 + h0 * 6.0) + row * 1.7 + col * 2.3);
    float heat = clamp(bestTrail * 0.72 + bestHead * 0.48 + impactFlare * 0.45, 0.0, 1.0);
    vec3 glyphCol = emberGradient(heat) * emberFlicker;

    float intensity = bestTrail * colBright * opacityScale * coverAtten;
    float coreA = clamp(core * intensity * (0.95 + impactFlare * 0.35), 0.0, 1.0);
    float glowA = clamp(glow * intensity * 0.62, 0.0, 0.85);
    float alpha = clamp(max(coreA, glowA), 0.0, 1.0);
    vec3 rgb = glyphCol * (core * intensity * 1.18 + glow * intensity * 0.75);

    return vec4(rgb, alpha);
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float scale = max(0.75, ubuf.uiScale);

    // Track whether pixel sits over the Tyrell parchment letter
    bool inLetter = ubuf.letterRect.z > 1.0 && ubuf.letterRect.w > 1.0
                 && px.x >= ubuf.letterRect.x && px.x <= ubuf.letterRect.x + ubuf.letterRect.z
                 && px.y >= ubuf.letterRect.y && px.y <= ubuf.letterRect.y + ubuf.letterRect.w;

    // 1. Sample direct-rendered DECKARDS DECK mask + neighborhood for top-edge detection
    float titleAlpha = inLetter ? sampleTitleAtPx(px) : 0.0;

    // Detect proximity to the TOP edge of a letter stroke (both inside and just above)
    float aboveInk = 0.0;
    float belowInkNear = 0.0;
    float belowInkMid = 0.0;
    float belowInkFar = 0.0;
    if (inLetter) {
        aboveInk = sampleTitleAtPx(px - vec2(0.0, 4.0 * scale)) * 0.55
                 + sampleTitleAtPx(px - vec2(0.0, 10.0 * scale)) * 0.45;
        belowInkNear = max(
            sampleTitleAtPx(px + vec2(0.0, 2.5 * scale)),
            sampleTitleAtPx(px + vec2(0.0, 6.0 * scale))
        );
        belowInkMid = max(
            sampleTitleAtPx(px + vec2(0.0, 11.0 * scale)),
            sampleTitleAtPx(px + vec2(0.0, 17.0 * scale))
        );
        belowInkFar = max(
            sampleTitleAtPx(px + vec2(0.0, 26.0 * scale)),
            sampleTitleAtPx(px + vec2(0.0, 38.0 * scale))
        );
    }

    // Live rain column heat over this X coordinate (drives ember pile flare & ignition hotspots)
    float colHeat = 0.0;
    if (ubuf.rainMix > 0.01 && inLetter) {
        vec2 midCell = vec2(18.0, 22.0) * scale;
        vec2 fgCell  = vec2(24.0, 28.0) * scale;
        float midCol = floor(px.x / midCell.x);
        float fgCol  = floor(px.x / fgCell.x);
        float midRow = floor(px.y / midCell.y);
        float fgRow  = floor(px.y / fgCell.y);
        float midImp = columnImpactAtRow(midCol, midRow, ubuf.resolution.y / midCell.y, 13.5, 2.0);
        float fgImp  = columnImpactAtRow(fgCol,  fgRow,  ubuf.resolution.y / fgCell.y,  20.5, 3.0);
        colHeat = clamp(max(fgImp, midImp * 0.85), 0.0, 1.0) * ubuf.rainMix;
    }

    // Output accumulator in premultiplied RGBA
    vec3 outRgb = vec3(0.0);
    float outA = 0.0;

    // 2. Far-layer background ember Matrix rain (behind DECKARDS DECK letters)
    if (ubuf.rainMix > 0.005) {
        vec4 farL = evalEmberLayer(px, vec2(13.0, 16.0) * scale, 9.0, 1.0, 0.42 * ubuf.rainMix, 0.20, false);
        // Subtle darker cinder contrast under light parchment so far glyphs stay legible
        float parchBoost = inLetter ? 0.82 : 1.0;
        outRgb = farL.rgb * parchBoost;
        outA   = farL.a * (inLetter ? 0.68 : 0.85);
    }

    // 3. Direct-rendered "DECKARDS DECK" charcoal ink + progressive ember ignition!
    if (titleAlpha > 0.005) {
        // Organic typewriter ribbon charcoal ink (#1c1b20 with fine grain)
        float grain = valueNoise(px * 0.45) * 0.045;
        vec3 charcoal = vec3(0.11, 0.105, 0.12) + vec3(grain);

        vec3 letterCol = charcoal;

        if (ubuf.igniteProgress > 0.005) {
            float ig = clamp(ubuf.igniteProgress, 0.0, 1.0);
            // Top-edge factor: 1.0 right along top of any glyph stroke, 0.0 deeper inside
            float topEdge = clamp(1.0 - aboveInk, 0.0, 1.0);
            float deeperAbove = sampleTitleAtPx(px - vec2(0.0, 20.0 * scale));
            float upperZone = clamp(1.0 - deeperAbove * 0.85, 0.0, 1.0);

            // Animated crackling fire veins crawling through the charcoal letter body
            float n1 = fbm(px * (0.032 / scale) + vec2(0.0, ubuf.time * 1.9));
            float n2 = fbm(px * (0.078 / scale) - vec2(ubuf.time * 0.7, ubuf.time * 3.1));
            float fireNoise = n1 * 0.65 + n2 * 0.35;

            // Ignition spreads from top edges and rain-struck columns into the letter body
            float heatField = ig * (0.48 + topEdge * 0.68 + upperZone * 0.32 + colHeat * 0.45)
                            + (fireNoise - 0.44) * (0.72 * ig);
            float burnMask = smoothstep(0.32, 0.86, heatField);
            // Glowing ember cracks inside dark charred core
            float crack = smoothstep(0.56, 0.78, n2 + ig * 0.24 + topEdge * 0.18) * ig;
            float totalHeat = clamp(max(burnMask, crack * 0.85), 0.0, 1.0);

            // Scorch charcoal darker right next to the burning embers for high contrast
            vec3 charred = charcoal * (1.0 - 0.45 * smoothstep(0.15, 0.55, heatField));
            vec3 ignited = emberGradient(clamp(totalHeat * 1.08 + topEdge * ig * 0.25 + colHeat * 0.22, 0.0, 1.0));
            float flicker = 0.86 + 0.14 * sin(ubuf.time * 11.0 + px.x * 0.09 + n1 * 6.0);

            letterCol = mix(charred, ignited * flicker * 1.15, clamp(totalHeat * 1.12, 0.0, 1.0));
        }

        // Standard Porter-Duff Over: letter on top of far rain
        outRgb = letterCol * titleAlpha + outRgb * (1.0 - titleAlpha);
        outA   = titleAlpha + outA * (1.0 - titleAlpha);
    }

    // 4. Ember accumulation piles & rising micro-sparks along the TOP of DECKARDS DECK!
    if (inLetter && ubuf.accumProgress > 0.005 && titleAlpha < 0.85) {
        float acc = clamp(ubuf.accumProgress, 0.0, 1.0);
        // Only accumulate where ink sits directly below this pixel (top contour of letters)
        float hasSupport = smoothstep(0.12, 0.60, max(belowInkNear, belowInkMid * 0.75));
        if (hasSupport > 0.01) {
            float pileNoise = fbm(vec2(px.x * (0.09 / scale), ubuf.time * 0.45 + 3.1));
            float mound = smoothstep(0.10, 0.80, belowInkNear) * (0.55 + 0.45 * pileNoise)
                        + smoothstep(0.25, 0.85, belowInkMid)  * smoothstep(0.35, 0.82, pileNoise) * 0.65;
            float pileAmt = clamp(mound * acc * (0.72 + colHeat * 0.55), 0.0, 1.0);

            if (pileAmt > 0.02) {
                float sparkFlicker = 0.82 + 0.18 * sin(ubuf.time * 14.0 + px.x * 0.18 + pileNoise * 8.0);
                float pileHeat = clamp(0.38 + pileAmt * 0.52 + colHeat * 0.35, 0.0, 1.0);
                // Crisp dark cinder rim beneath bright glowing coals so it reads vividly on cream paper
                vec3 cinder = vec3(0.22, 0.05, 0.03);
                vec3 coalCol = mix(cinder, emberGradient(pileHeat) * sparkFlicker * 1.18, smoothstep(0.05, 0.42, pileAmt));
                float coalA = clamp(pileAmt * 0.92, 0.0, 0.96);

                outRgb = coalCol * coalA + outRgb * (1.0 - coalA);
                outA   = coalA + outA * (1.0 - coalA);
            }
        }

        // Rising embers & micro-sparks floating upward off the burning DECKARDS DECK tops
        float sparkZone = max(belowInkNear, max(belowInkMid, belowInkFar));
        if (sparkZone > 0.15) {
            float sGrid = 14.0 * scale;
            vec2 sCell = floor(vec2(px.x, px.y + ubuf.time * 52.0 * scale) / sGrid);
            vec2 sLocal = fract(vec2(px.x, px.y + ubuf.time * 52.0 * scale) / sGrid) - 0.5;
            float sr0 = hash21(sCell + vec2(ubuf.screenSeed * 7.1, 13.7));
            if (sr0 > 0.74) {
                float sr1 = hash21(sCell + vec2(31.4, 5.9));
                float drift = sin(ubuf.time * (3.0 + sr1 * 4.0) + sr0 * 25.0) * 0.24;
                vec2 sOff = vec2((sr1 - 0.5) * 0.45 + drift, (fract(sr0 * 17.3) - 0.5) * 0.45);
                float d = length(sLocal - sOff);
                float sz = (0.10 + fract(sr0 * 9.1) * 0.14) * acc;
                float spA = smoothstep(sz * 1.8, sz * 0.2, d) * sparkZone * acc * (0.65 + colHeat * 0.45);
                if (spA > 0.01) {
                    vec3 spCol = emberGradient(0.68 + sr1 * 0.32) * 1.25;
                    outRgb = spCol * spA + outRgb * (1.0 - spA * 0.65);
                    outA   = clamp(outA + spA * (1.0 - outA), 0.0, 1.0);
                }
            }
        }
    }

    // 5. Midground & Foreground glowing ember-shaded Matrix rain layers
    if (ubuf.rainMix > 0.005) {
        vec4 midL = evalEmberLayer(px, vec2(18.0, 22.0) * scale, 13.5, 2.0, 0.72 * ubuf.rainMix, 0.35, true);
        vec4 fgL  = evalEmberLayer(px, vec2(24.0, 28.0) * scale, 20.5, 3.0, 0.96 * ubuf.rainMix, 0.52, true);

        // Over warm parchment, enrich ember saturation slightly so falling embers stay crisp
        float midA = clamp(midL.a * (inLetter ? 0.88 : 0.95), 0.0, 1.0);
        outRgb = midL.rgb + outRgb * (1.0 - midA * 0.72);
        outA   = clamp(midA + outA * (1.0 - midA), 0.0, 1.0);

        float fgA = clamp(fgL.a * (inLetter ? 0.94 : 1.0), 0.0, 1.0);
        outRgb = fgL.rgb + outRgb * (1.0 - fgA * 0.78);
        outA   = clamp(fgA + outA * (1.0 - fgA), 0.0, 1.0);
    }

    outRgb = clamp(outRgb, 0.0, 1.0);
    outA   = clamp(outA, 0.0, 1.0);
    fragColor = vec4(outRgb * ubuf.qt_Opacity, outA * ubuf.qt_Opacity);
}
