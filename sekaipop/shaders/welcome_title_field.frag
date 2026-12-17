#version 440

// Pass 1 GPU data-field shader for Welcome Page 1 ("DECKARDS" / "DECK").
// Rendered into an offscreen ShaderEffectSource with `blending: false` ONLY
// while typing so Pass 2 (`welcome_ember_rain.frag`) gets exact per-pixel:
//   R = depthFromTop  (0.0 at true sky-exposed top rim -> 1.0 deep inside/bottom of letter)
//   G = topLedgeProx  (1.0 touching sky-exposed top rim -> 0.0 at ledgeHeightPx above;
//                      guaranteed 0.0 inside letter cutouts/holes, sides, and undersides)
//   B = skyOpen       (1.0 unobstructed open sky above on this line; 0.0 blocked by ink)
//   A = letterAlpha   (crisp anti-aliased DECKARDS DECK glyph coverage)
//
// Shares its std140 uniform block with welcome_title_field.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;       // Offscreen letter texture size in pixels
    float lineSplitUv;     // Normalized Y midpoint separating line 1 ("DECKARDS") and line 2 ("DECK")
    float maxStrokePx;     // Approximate single-line glyph height in pixels
    float ledgeHeightPx;   // Max ember pile height above true top contours in pixels
} ubuf;

layout(binding = 1) uniform sampler2D titleMaskTex;

float sampleMask(vec2 uv) {
    if (uv.x < 0.001 || uv.x > 0.999 || uv.y < 0.001 || uv.y > 0.999) {
        return 0.0;
    }
    return texture(titleMaskTex, uv).a;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(ubuf.resolution, vec2(1.0));
    vec2 texel = 1.0 / res;

    float letterAlpha = sampleMask(uv);

    // Per-line sky ceiling so both "DECKARDS" (line 1) and "DECK" (line 2)
    // independently catch falling embers strictly on their true top contours,
    // while internal cavities/holes within each letter are 100% shielded.
    float minY = (uv.y < ubuf.lineSplitUv) ? 0.0 : ubuf.lineSplitUv;
    float maxStroke = max(24.0, ubuf.maxStrokePx);
    float spanUv = min(uv.y - minY, (maxStroke * 1.45) * texel.y);

    // 1. Upward ray march from current pixel to line ceiling:
    //    - Finds whether ANY solid ink sits strictly above us on this line (`hitInkAbove`)
    //    - Finds the highest solid ink pixel in this column on this line (`topmostInkY`),
    //      so lower crossbars (e.g. middle/bottom bars of E, D, C, S) get their true
    //      depth from the TOP of the letter rather than from an inner hollow ceiling.
    bool hitInkAbove = false;
    float topmostInkY = uv.y;
    const int UP_STEPS = 56;
    if (spanUv > texel.y * 0.5) {
        float stepUv = spanUv / float(UP_STEPS);
        for (int i = 1; i <= UP_STEPS; i++) {
            float sy = uv.y - stepUv * float(i);
            if (sy < minY) break;
            float a = sampleMask(vec2(uv.x, sy));
            if (a > 0.30) {
                hitInkAbove = true;
                topmostInkY = sy;
            }
        }
    }

    // 2. Depth downward from the true top rim of this letter (0.0 = top rim, 1.0 = bottom)
    float depthFromTop = 1.0;
    if (letterAlpha > 0.02) {
        float distPx = max(0.0, (uv.y - topmostInkY) * res.y);
        // If current pixel IS the topmost ink pixel, refine smoothly across anti-aliased edge
        depthFromTop = clamp(distPx / maxStroke, 0.0, 1.0);
    }

    // 3. Sky-exposed top-ledge proximity (strictly ABOVE true top edges, zero in holes/sides/bottoms)
    float topLedgeProx = 0.0;
    float ledgeH = max(8.0, ubuf.ledgeHeightPx);
    if (letterAlpha < 0.55 && !hitInkAbove) {
        // Also ensure immediate left/right neighbors aren't deep under an overhang
        float overhangL = sampleMask(vec2(uv.x - texel.x * 2.0, max(minY, uv.y - texel.y * 4.0)));
        float overhangR = sampleMask(vec2(uv.x + texel.x * 2.0, max(minY, uv.y - texel.y * 4.0)));
        if (max(overhangL, overhangR) < 0.45) {
            const int DOWN_STEPS = 24;
            float stepPx = ledgeH / float(DOWN_STEPS);
            float bestDist = ledgeH + 1.0;
            for (int i = 1; i <= DOWN_STEPS; i++) {
                float dPx = stepPx * float(i);
                float sy = uv.y + dPx * texel.y;
                if (sy > 0.998) break;
                // Mild 3-tap horizontal kernel keeps ember mounds continuous across slanted tops
                float aC = sampleMask(vec2(uv.x, sy));
                float aL = sampleMask(vec2(uv.x - texel.x * 1.5, sy));
                float aR = sampleMask(vec2(uv.x + texel.x * 1.5, sy));
                float a = max(aC, max(aL, aR) * 0.85);
                if (a > 0.32) {
                    bestDist = dPx;
                    break;
                }
            }
            if (bestDist <= ledgeH) {
                topLedgeProx = clamp(1.0 - (bestDist / ledgeH), 0.0, 1.0);
            }
        }
    }

    // 4. Open-sky mask: 1.0 where falling rain can freely reach, 0.0 inside or shadowed under a letter
    float skyOpen = (!hitInkAbove && letterAlpha < 0.35) ? 1.0 : 0.0;

    // Write raw un-premultiplied 4-channel data (`ShaderEffect.blending` must be false)
    fragColor = vec4(depthFromTop, topLedgeProx, skyOpen, letterAlpha);
}
