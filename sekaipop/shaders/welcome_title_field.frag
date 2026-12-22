#version 440

// Pass 1 GPU data-field shader for Welcome Page 1 ("DECKARDS" / "DECK").
// Takes `titleDilateTex` (R = raw Cyberpunk.otf mask, G = circularly dilated mask),
// completes exact circular morphological closing (`closed = max(raw, erode(dilated))`)
// to make Cyberpunk.otf solid dark charcoal internally while preserving open
// counters (D, A, R) and outer silhouettes, then bakes 4 independent data channels
// (rendered with `blending: false` ONLY while typing):
//   R = depthFromTop  (0.0 at true sky-exposed top rim -> 1.0 deep inside/bottom)
//   G = topLedgeProx  (1.0 touching sky-exposed top rim -> 0.0 above; 0.0 in cutouts/sides)
//   B = dual-packed:  where A >= 0.35 -> raw Cyberpunk.otf brush/hatch ink (0..1)
//                     where A <  0.35 -> 4-state full-height sky occlusion:
//                       1.00 = open sky all the way from top (no Line 1 or Line 2 above)
//                       0.67 = shadowed by Line 1 ("DECKARDS") only
//                       0.33 = shadowed by Line 2 ("DECK") only
//                       0.00 = shadowed by both Line 1 and Line 2
//   A = closedAlpha   (solid closed DECKARDS DECK silhouette mask)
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
    float closeRadiusPx;   // Matching erosion radius for morphological closing
} ubuf;

layout(binding = 1) uniform sampler2D titleDilateTex;

vec2 sampleDilate(vec2 uv) {
    if (uv.x < 0.001 || uv.x > 0.999 || uv.y < 0.001 || uv.y > 0.999) {
        return vec2(0.0);
    }
    return texture(titleDilateTex, uv).rg;
}

// Fast disk erosion of `dilatedMask` (G channel) at current pixel to obtain exact closed mask.
float computeClosedAt(vec2 uv, vec2 texel, float r) {
    vec2 c = sampleDilate(uv);
    float raw = c.r;
    float ero = c.g;
    if (ero < 0.01) {
        return raw;
    }
    const float TWO_PI = 6.28318530718;
    for (int i = 0; i < 16; i++) {
        float ang = TWO_PI * float(i) / 16.0;
        vec2 dir = vec2(cos(ang), sin(ang));
        ero = min(ero, sampleDilate(uv + dir * r * texel).g);
    }
    for (int i = 0; i < 8; i++) {
        float ang = TWO_PI * (float(i) + 0.5) / 8.0;
        vec2 dir = vec2(cos(ang), sin(ang));
        ero = min(ero, sampleDilate(uv + dir * (r * 0.52) * texel).g);
    }
    return max(raw, ero);
}

// Fast probe for ray marching (4-tap cross erosion is super cheap and clean along vertical rays).
float probeSolid(vec2 uv, vec2 texel, float r) {
    vec2 c = sampleDilate(uv);
    if (c.r > 0.30) return c.r;
    if (c.g < 0.30) return 0.0;
    float e = c.g;
    e = min(e, sampleDilate(uv + vec2( r,  0.0) * texel).g);
    e = min(e, sampleDilate(uv + vec2(-r,  0.0) * texel).g);
    e = min(e, sampleDilate(uv + vec2( 0.0,  r) * texel).g);
    e = min(e, sampleDilate(uv + vec2( 0.0, -r) * texel).g);
    return max(c.r, e);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(ubuf.resolution, vec2(1.0));
    vec2 texel = 1.0 / res;
    float r = clamp(ubuf.closeRadiusPx, 2.0, 9.0);

    float rawInk = sampleDilate(uv).r;
    float closedAlpha = computeClosedAt(uv, texel, r);

    // Per-line sky ceiling so both "DECKARDS" (line 1) and "DECK" (line 2)
    // independently catch falling embers strictly on their true top contours,
    // while internal cavities/holes within each letter are 100% shielded.
    float minY = (uv.y < ubuf.lineSplitUv) ? 0.0 : ubuf.lineSplitUv;
    float maxStroke = max(24.0, ubuf.maxStrokePx);
    float fineSpanUv = min(uv.y - minY, (maxStroke * 1.45) * texel.y);

    // 1a. Fine upward ray march within stroke height for crisp top-rim depth & ledge detection
    bool hitInkNear = false;
    float topmostInkY = uv.y;
    const int UP_STEPS = 56;
    if (fineSpanUv > texel.y * 0.5) {
        float stepUv = fineSpanUv / float(UP_STEPS);
        for (int i = 1; i <= UP_STEPS; i++) {
            float sy = uv.y - stepUv * float(i);
            if (sy < minY) break;
            float a = probeSolid(vec2(uv.x, sy), texel, r);
            if (a > 0.30) {
                hitInkNear = true;
                topmostInkY = sy;
            }
        }
    }

    // 1b. Full-height upward occlusion march to line ceiling (never cuts off below "DECK"!)
    bool hitInkInZone = hitInkNear;
    float fullSpanUv = uv.y - minY;
    if (!hitInkInZone && fullSpanUv > fineSpanUv + texel.y * 0.5) {
        float remStart = uv.y - fineSpanUv;
        float remSpan = remStart - minY;
        const int FAR_STEPS = 64;
        float stepUv = remSpan / float(FAR_STEPS);
        for (int i = 1; i <= FAR_STEPS; i++) {
            float sy = remStart - stepUv * float(i);
            if (sy < minY) break;
            if (probeSolid(vec2(uv.x, sy), texel, r) > 0.30) {
                hitInkInZone = true;
                break;
            }
        }
    }

    // 2. Depth downward from the true top rim of this letter (0.0 = top rim, 1.0 = bottom)
    float depthFromTop = 1.0;
    if (closedAlpha > 0.02) {
        float distPx = max(0.0, (uv.y - topmostInkY) * res.y);
        depthFromTop = clamp(distPx / maxStroke, 0.0, 1.0);
    }

    // 3. Sky-exposed top-ledge proximity (strictly ABOVE true top edges, zero in holes/sides/bottoms)
    float topLedgeProx = 0.0;
    float ledgeH = max(8.0, ubuf.ledgeHeightPx);
    if (closedAlpha < 0.55 && !hitInkInZone) {
        float overhangL = probeSolid(vec2(uv.x - texel.x * 2.0, max(minY, uv.y - texel.y * 4.0)), texel, r);
        float overhangR = probeSolid(vec2(uv.x + texel.x * 2.0, max(minY, uv.y - texel.y * 4.0)), texel, r);
        if (max(overhangL, overhangR) < 0.45) {
            const int DOWN_STEPS = 24;
            float stepPx = ledgeH / float(DOWN_STEPS);
            float bestDist = ledgeH + 1.0;
            for (int i = 1; i <= DOWN_STEPS; i++) {
                float dPx = stepPx * float(i);
                float sy = uv.y + dPx * texel.y;
                if (sy > 0.998) break;
                float aC = probeSolid(vec2(uv.x, sy), texel, r);
                float aL = probeSolid(vec2(uv.x - texel.x * 1.5, sy), texel, r);
                float aR = probeSolid(vec2(uv.x + texel.x * 1.5, sy), texel, r);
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

    // 4. Dual-pack B channel:
    //    - Inside solid letter (closedAlpha >= 0.35): original Cyberpunk.otf brush/hatch ink (0..1)
    //    - Outside letter (closedAlpha < 0.35): 4-state full-height sky occlusion:
    //        1.00 = open sky all the way from top (no Line 1 or Line 2 above)
    //        0.67 = shadowed by Line 1 ("DECKARDS") only
    //        0.33 = shadowed by Line 2 ("DECK") only
    //        0.00 = shadowed by both Line 1 and Line 2
    float skyState = 1.0;
    if (closedAlpha < 0.35) {
        if (uv.y < ubuf.lineSplitUv) {
            skyState = hitInkInZone ? 0.67 : 1.0;
        } else {
            bool hitLine1Above = false;
            const int L1_STEPS = 56;
            if (ubuf.lineSplitUv > texel.y * 0.5) {
                float l1StepUv = ubuf.lineSplitUv / float(L1_STEPS);
                for (int i = 1; i <= L1_STEPS; i++) {
                    float sy = ubuf.lineSplitUv - l1StepUv * float(i);
                    if (sy < 0.001) break;
                    if (probeSolid(vec2(uv.x, sy), texel, r) > 0.30) {
                        hitLine1Above = true;
                        break;
                    }
                }
            }
            bool hitLine2Above = hitInkInZone;
            if (hitLine1Above && hitLine2Above) {
                skyState = 0.0;
            } else if (hitLine2Above) {
                skyState = 0.33;
            } else if (hitLine1Above) {
                skyState = 0.67;
            } else {
                skyState = 1.0;
            }
        }
    }
    float bChan = (closedAlpha >= 0.35) ? rawInk : skyState;

    fragColor = vec4(depthFromTop, topLedgeProx, bChan, closedAlpha);
}
