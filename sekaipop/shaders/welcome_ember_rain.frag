#version 440

// Pass 2 unified GPU fragment shader for Welcome Page 1:
//   - Samples the underlying Tyrell letterhead + typed subtitle texture directly
//     (`letterBaseTex`) so all text & parchment pixels are directly accessible to
//     fragment shaders.
//   - Samples the pre-baked 4-channel charcoal field (`titleFieldTex`):
//       R = depthFromTop  (0.0 at true top rim -> 1.0 deep inside/bottom of letter)
//       G = topLedgeProx  (1.0 touching sky-exposed top -> 0.0 above; 0.0 in cutouts/sides)
//       B = skyOpen       (1.0 open sky above; 0.0 blocked by a letter stroke)
//       A = letterAlpha   (crisp anti-aliased DECKARDS DECK mask)
//   - Renders "DECKARDS DECK" as deep matte carbon-black charcoal internally,
//     accumulates glowing embers & sparks STRICTLY on the sky-exposed TOP edges,
//     and ignites the charcoal strictly from the top downward like real coal.
//   - Clips falling ember Matrix rain cleanly against the letters so streams
//     splash on the tops without washing out the dark charcoal interiors.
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
    float accumProgress;   // 0.0 -> 1.0 ember pile accumulation strictly on top of DECKARDS DECK
    float igniteProgress;  // 0.0 -> 1.0 progressive top-down coal ignition
    float lineSplitUv;     // Normalized Y midpoint separating line 1 ("DECKARDS") and line 2 ("DECK")
} ubuf;

layout(binding = 1) uniform sampler2D glyphAtlas;
layout(binding = 2) uniform sampler2D titleFieldTex;
layout(binding = 3) uniform sampler2D letterBaseTex;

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

// Glowing coal / ember blackbody palette: deep black-red coal -> cherry -> molten orange -> white-gold
vec3 coalGradient(float heat) {
    float h = clamp(heat, 0.0, 1.0);
    vec3 c0 = vec3(0.24, 0.015, 0.01); // barely glowing dark coal
    vec3 c1 = vec3(0.84, 0.08,  0.02); // deep cherry-red coal
    vec3 c2 = vec3(1.00, 0.44,  0.02); // molten orange ember
    vec3 c3 = vec3(1.00, 0.93,  0.70); // incandescent white-gold tip
    if (h < 0.34) {
        return mix(c0, c1, h / 0.34);
    } else if (h < 0.74) {
        return mix(c1, c2, (h - 0.34) / 0.40);
    }
    return mix(c2, c3, (h - 0.74) / 0.26);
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

// Safe sample of the pre-baked 4-channel title field at screen pixel `p`.
// Returns (depthFromTop=1, topLedgeProx=0, skyOpen=1, letterAlpha=0) outside letterRect.
vec4 sampleFieldAtPx(vec2 p) {
    if (ubuf.letterRect.z <= 1.0 || ubuf.letterRect.w <= 1.0) {
        return vec4(1.0, 0.0, 1.0, 0.0);
    }
    vec2 luv = (p - ubuf.letterRect.xy) / ubuf.letterRect.zw;
    if (luv.x < 0.001 || luv.x > 0.999 || luv.y < 0.001 || luv.y > 0.999) {
        return vec4(1.0, 0.0, 1.0, 0.0);
    }
    return texture(titleFieldTex, luv);
}

// Instantaneous rain column heat hitting row `targetRow`.
// When `requirePassLine1` is true (Line 2 under a Line 1 letter), only drops that won
// the 50/50 pass-through over Line 1 contribute impact heat.
float columnImpactAtRow(float col, float targetRow, float screenRows, float baseSpeed, float layerSeed, bool requirePassLine1) {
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
        float rawAdv = ubuf.time * wSpd + wPhase;
        float cycle = floor(rawAdv / span);
        if (requirePassLine1) {
            bool passLine1 = hash21(vec2(col * 17.3 + layerSeed * 43.1, cycle * 29.7 + wf * 11.3)) < 0.5;
            if (!passLine1) continue;
        }
        float headPos = mod(rawAdv, span) - 2.0;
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

    // Pre-sample titleFieldTex once so each falling drop wave independently flips:
    //   - 50/50 passLine1 on Line 1 ("DECKARDS"): splash & stop forever, OR pass visibly over
    //   - 50/50 passLine2 on Line 2 ("DECK"):     splash & stop forever, OR pass visibly over
    // Also samples the bottom row of titleFieldTex below letterRect so a blocked drop
    // NEVER teleports back into existence below "DECK" or below the Tyrell letter.
    bool checkTitle = false;
    bool belowLetter = false;
    bool inLine1Zone = true;
    bool shadowL1 = false;
    bool shadowL2 = false;
    vec4 fPx = vec4(1.0, 0.0, 1.0, 0.0);
    vec4 fCell = vec4(1.0, 0.0, 1.0, 0.0);
    if (interactWithTitle && ubuf.letterRect.z > 1.0 && ubuf.letterRect.w > 1.0) {
        vec2 luv = (px - ubuf.letterRect.xy) / ubuf.letterRect.zw;
        if (luv.x >= 0.001 && luv.x <= 0.999) {
            if (luv.y >= 0.001 && luv.y <= 0.999) {
                checkTitle = true;
                inLine1Zone = (luv.y < ubuf.lineSplitUv);
                fPx = texture(titleFieldTex, luv);
                vec2 cellCenter = (vec2(col, row) + vec2(0.5)) * cellSize;
                fCell = sampleFieldAtPx(cellCenter);
                if (inLine1Zone) {
                    shadowL1 = (fPx.a > 0.16) || (fPx.b < 0.84);
                } else {
                    vec4 gapF = texture(titleFieldTex, vec2(luv.x, clamp(ubuf.lineSplitUv - 0.004, 0.002, 0.998)));
                    shadowL1 = (gapF.a > 0.16) || (gapF.b < 0.84);
                    shadowL2 = (fPx.a > 0.16) || (fPx.b < 0.50);
                }
            } else if (luv.y > 0.999) {
                // Below the bottom edge of the Tyrell letter: carry both line shadows down to screen bottom
                checkTitle = true;
                belowLetter = true;
                inLine1Zone = false;
                vec4 botF = texture(titleFieldTex, vec2(luv.x, 0.996));
                shadowL1 = (botF.b < 0.17) || (botF.b > 0.50 && botF.b < 0.84);
                shadowL2 = (botF.b < 0.50);
            }
        }
    }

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
    float impactFlare = 0.0;

    for (int w = 0; w < 2; w++) {
        float wf = float(w);
        float wPhase = (h2 + wf * 0.5 + hash11(seed + wf * 31.7) * 0.22) * span;
        float wSpd = spd * (w == 0 ? 1.0 : (0.86 + hash11(seed + 41.3) * 0.28));
        float rawAdv = ubuf.time * wSpd + wPhase;
        float cycle = floor(rawAdv / span);
        float headPos = mod(rawAdv, span) - 2.0;
        float dist = headPos - row;

        if (dist >= 0.0 && dist < trailLen) {
            bool passLine1 = hash21(vec2(col * 17.3 + layerSeed * 43.1, cycle * 29.7 + wf * 11.3)) < 0.5;
            bool passLine2 = hash21(vec2(col * 23.9 + layerSeed * 67.3, cycle * 37.1 + wf * 19.7)) < 0.5;
            bool blocked = false;
            float wFlare = 0.0;

            if (checkTitle) {
                if (inLine1Zone) {
                    if (shadowL1 && !passLine1) {
                        blocked = true;
                    } else if (!passLine1 && (fCell.g > 0.15 || fPx.g > 0.20)) {
                        wFlare = clamp(max(fCell.g, fPx.g) * 1.15, 0.0, 1.0);
                    }
                } else {
                    if (shadowL1 && !passLine1) {
                        // Stopped on Line 1 ("DECKARDS") -> never teleports underneath
                        blocked = true;
                    } else if (shadowL2 && !passLine2) {
                        // Stopped on Line 2 ("DECK") -> never teleports underneath or below letter
                        blocked = true;
                    } else if (!belowLetter && !passLine2 && (fCell.g > 0.15 || fPx.g > 0.20)) {
                        wFlare = clamp(max(fCell.g, fPx.g) * 1.15, 0.0, 1.0);
                    }
                }
            }

            if (!blocked) {
                float norm = 1.0 - (dist / trailLen);
                float tVal = pow(norm, 1.28);
                float hVal = smoothstep(1.4, 0.0, dist);
                bestTrail = max(bestTrail, tVal);
                bestHead = max(bestHead, hVal);
                impactFlare = max(impactFlare, wFlare);
            }
        }
    }

    if (bestTrail < 0.015) {
        return vec4(0.0);
    }

    float cellRand = hash21(vec2(col + layerSeed * 17.0, row + ubuf.screenSeed * 13.0));
    float shimmerHz = (bestHead > 0.35 || impactFlare > 0.25)
        ? 11.0
        : ((cellRand > 0.60) ? (2.0 + cellRand * 3.0) : 0.35);
    float glyphTick = floor(ubuf.time * shimmerHz + cellRand * 19.0);
    float glyphIdx = floor(hash21(vec2(col * 3.1 + layerSeed * 7.0, row * 5.7 + glyphTick * 11.3)) * 64.0);

    vec2 g = sampleGlyph(glyphIdx, cellUv, bloomAmt * (0.55 + bestHead * 0.95 + impactFlare * 0.70));
    float core = g.x;
    float glow = g.y;
    if (core < 0.01 && glow < 0.01) {
        return vec4(0.0);
    }

    float emberFlicker = 0.86 + 0.14 * sin(ubuf.time * (5.0 + h0 * 6.0) + row * 1.7 + col * 2.3);
    float heat = clamp(bestTrail * 0.70 + bestHead * 0.46 + impactFlare * 0.50, 0.0, 1.0);
    vec3 glyphCol = coalGradient(heat) * emberFlicker;

    float intensity = bestTrail * colBright * opacityScale;
    float coreA = clamp(core * intensity * (0.95 + impactFlare * 0.40), 0.0, 1.0);
    float glowA = clamp(glow * intensity * 0.60, 0.0, 0.82);
    float alpha = clamp(max(coreA, glowA), 0.0, 1.0);
    vec3 rgb = glyphCol * (core * intensity * 1.16 + glow * intensity * 0.72);

    return vec4(rgb, alpha);
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float scale = max(0.75, ubuf.uiScale);

    bool inLetter = ubuf.letterRect.z > 1.0 && ubuf.letterRect.w > 1.0
                 && px.x >= ubuf.letterRect.x && px.x <= ubuf.letterRect.x + ubuf.letterRect.z
                 && px.y >= ubuf.letterRect.y && px.y <= ubuf.letterRect.y + ubuf.letterRect.w;

    vec2 letterUv = inLetter
        ? (px - ubuf.letterRect.xy) / ubuf.letterRect.zw
        : vec2(-1.0);

    // Pre-baked charcoal field:
    //   R = depthFromTop, G = topLedgeProx,
    //   B = rawInk (when A >= 0.35) or skyOpen (when A < 0.35),
    //   A = closedAlpha (solid morphologically-closed DECKARDS DECK mask)
    vec4 field = inLetter ? texture(titleFieldTex, clamp(letterUv, vec2(0.001), vec2(0.999)))
                          : vec4(1.0, 0.0, 1.0, 0.0);
    float depthFromTop = field.r;
    float topLedgeProx = field.g;
    float titleAlpha   = field.a;
    float rawInk       = (titleAlpha >= 0.35) ? field.b : 0.0;
    float skyOpen      = (titleAlpha < 0.35)  ? field.b : 0.0;

    // Live rain column impact heat over this X coordinate
    float colHeat = 0.0;
    if (ubuf.rainMix > 0.01 && inLetter) {
        vec2 midCell = vec2(18.0, 22.0) * scale;
        vec2 fgCell  = vec2(24.0, 28.0) * scale;
        float midCol = floor(px.x / midCell.x);
        float fgCol  = floor(px.x / fgCell.x);
        float midRow = floor(px.y / midCell.y);
        float fgRow  = floor(px.y / fgCell.y);
        bool reqPass = (letterUv.y >= ubuf.lineSplitUv) && (skyOpen < 0.84);
        float midImp = columnImpactAtRow(midCol, midRow, ubuf.resolution.y / midCell.y, 13.5, 2.0, reqPass);
        float fgImp  = columnImpactAtRow(fgCol,  fgRow,  ubuf.resolution.y / fgCell.y,  20.5, 3.0, reqPass);
        colHeat = clamp(max(fgImp, midImp * 0.85), 0.0, 1.0) * ubuf.rainMix;
    }

    // Output accumulator in premultiplied RGBA
    vec3 outRgb = vec3(0.0);
    float outA = 0.0;

    // 1. Base surface: inside letterRect render the underlying letterhead + subtitle texture directly!
    if (inLetter) {
        vec3 paperCol = texture(letterBaseTex, clamp(letterUv, vec2(0.001), vec2(0.999))).rgb;

        // Subtle heat-scorch staining on parchment right along the top edges where coals pile up
        if (topLedgeProx > 0.01 && ubuf.accumProgress > 0.01) {
            float scorchNoise = 0.72 + 0.28 * fbm(px * (0.08 / scale));
            float scorch = pow(topLedgeProx, 1.6) * ubuf.accumProgress * scorchNoise * 0.36;
            vec3 scorchTint = vec3(0.28, 0.14, 0.08);
            paperCol = mix(paperCol, paperCol * scorchTint, clamp(scorch, 0.0, 0.55));
        }

        outRgb = paperCol;
        outA = 1.0;
    }

    // 2. Direct-rendered ALMOST-OPAQUE BLACK / DARK-GRAY CHARCOAL "DECKARDS DECK"
    //    + strict top-down burning coal ignition!
    if (inLetter && titleAlpha > 0.005) {
        // Rough porous charcoal grain across the solid filled letter interior
        float coarseCoal = fbm(px * (0.095 / scale));
        float fineCoal   = valueNoise(px * (0.42 / scale));
        float coalTex    = coarseCoal * 0.65 + fineCoal * 0.35;

        // Filled interior: rich dark charcoal gray (#151519..#212026) with subtle coal relief
        vec3 charcoalInterior = vec3(0.078, 0.076, 0.086) + vec3(0.048, 0.046, 0.052) * pow(coalTex, 1.35);
        // Original Cyberpunk.otf brush rim & diagonal hatch strokes: deep carbon-black (#050507..#0b0b0e)
        vec3 charcoalInk = vec3(0.016, 0.015, 0.019) + vec3(0.024, 0.023, 0.028) * pow(coalTex, 1.5);
        vec3 letterCol = mix(charcoalInterior, charcoalInk, smoothstep(0.15, 0.85, rawInk));

        // Almost-opaque coverage (~95% on filled charcoal interior, 100% on original jet-black strokes)
        float coalOpacity = clamp(max(titleAlpha * 0.95, rawInk), 0.0, 1.0);

        if (ubuf.igniteProgress > 0.005) {
            float ig = clamp(ubuf.igniteProgress, 0.0, 1.0);

            // Organic jagged downward coal-burn frontier driven strictly by `depthFromTop` (0=top -> 1=bottom)
            float frontNoise = fbm(vec2(px.x * (0.038 / scale), depthFromTop * 3.5 + ubuf.time * 0.35));
            float veinNoise  = fbm(px * (0.095 / scale) - vec2(0.0, ubuf.time * 0.95));
            float microCrack = valueNoise(px * (0.24 / scale) + vec2(ubuf.time * 0.4, -ubuf.time * 1.2));

            // Creeps strictly downward from top edge to ~42-56% of letter height, keeping lower half deep dark coal
            float burnFrontier = ig * (0.44 + colHeat * 0.10) + (frontNoise - 0.50) * (0.26 * ig);
            float distInsideBurn = burnFrontier - depthFromTop;

            if (distInsideBurn > 0.0) {
                float zone = clamp(distInsideBurn / max(0.08, burnFrontier), 0.0, 1.0);
                // Top rim itself glows hottest; deeper inside the burn zone, glowing red-orange
                // coal fissures weave between dark charred carbon islands!
                float topRim = smoothstep(0.14, 0.0, depthFromTop) * ig;
                float coalFissure = smoothstep(0.36, 0.78, veinNoise * 0.72 + microCrack * 0.28 + zone * 0.32);
                float emberCoverage = clamp(max(topRim * 0.95, coalFissure * smoothstep(0.0, 0.42, zone)), 0.0, 1.0);

                // Keep dark carbon chunks right alongside glowing coal cracks for authentic charcoal look
                float heat = clamp(zone * 0.62 + topRim * 0.42 + veinNoise * 0.22 + colHeat * 0.24, 0.0, 1.0);
                float flicker = 0.84 + 0.16 * sin(ubuf.time * 9.5 + px.x * 0.11 + frontNoise * 7.0);
                vec3 glowingCoal = coalGradient(heat) * flicker * (1.0 + topRim * 0.22);

                // Un-cracked islands inside the burn zone char even blacker (#030304)
                vec3 blackenedCoal = letterCol * 0.48;
                letterCol = mix(blackenedCoal, glowingCoal, emberCoverage);
                coalOpacity = mix(coalOpacity, 1.0, emberCoverage * 0.9);
            }
        }

        outRgb = letterCol * coalOpacity + outRgb * (1.0 - coalOpacity);
        outA   = max(outA, coalOpacity);
    }

    // 3. Glowing ember accumulation & rising micro-sparks STRICTLY on sky-exposed TOP edges!
    if (inLetter && ubuf.accumProgress > 0.005 && topLedgeProx > 0.008 && titleAlpha < 0.85) {
        float acc = clamp(ubuf.accumProgress, 0.0, 1.0);

        // Organic bumpy ember mound hugging only the top contour of DECKARDS / DECK
        float moundShape = fbm(vec2(px.x * (0.11 / scale), ubuf.time * 0.32 + 2.7));
        // Pile height grows smoothly from 0% to ~85% of ledgeHeightPx as embers accumulate
        float pileThreshold = 1.0 - acc * (0.35 + 0.52 * moundShape + colHeat * 0.16);
        float pileMask = smoothstep(pileThreshold - 0.12, pileThreshold + 0.18, topLedgeProx);

        if (pileMask > 0.01) {
            float coalGrain = valueNoise(px * (0.35 / scale) + vec2(0.0, ubuf.time * 0.5));
            float sparkFlicker = 0.82 + 0.18 * sin(ubuf.time * 13.0 + px.x * 0.19 + moundShape * 8.0);
            float pileHeat = clamp(0.32 + pileMask * 0.45 + topLedgeProx * 0.22 + colHeat * 0.34 + (coalGrain - 0.5) * 0.22, 0.0, 1.0);

            // Dark charred ash crust rimming the glowing coals so the pile reads unmistakably on parchment
            vec3 ashCrust = vec3(0.06, 0.02, 0.015);
            vec3 emberCol = mix(ashCrust, coalGradient(pileHeat) * sparkFlicker * 1.15, smoothstep(0.04, 0.38, pileMask));
            float coalA = clamp(pileMask * 0.94, 0.0, 0.98);

            outRgb = emberCol * coalA + outRgb * (1.0 - coalA);
            outA   = max(outA, coalA);
        }

        // Tiny glowing sparks drifting upward strictly above the top ember piles
        float sGrid = 13.0 * scale;
        vec2 sCell = floor(vec2(px.x, px.y + ubuf.time * 48.0 * scale) / sGrid);
        vec2 sLocal = fract(vec2(px.x, px.y + ubuf.time * 48.0 * scale) / sGrid) - 0.5;
        float sr0 = hash21(sCell + vec2(ubuf.screenSeed * 7.1, 13.7));
        if (sr0 > 0.72) {
            float sr1 = hash21(sCell + vec2(31.4, 5.9));
            float drift = sin(ubuf.time * (3.0 + sr1 * 4.0) + sr0 * 25.0) * 0.24;
            vec2 sOff = vec2((sr1 - 0.5) * 0.45 + drift, (fract(sr0 * 17.3) - 0.5) * 0.45);
            float d = length(sLocal - sOff);
            float sz = (0.09 + fract(sr0 * 9.1) * 0.13) * acc;
            float spA = smoothstep(sz * 1.8, sz * 0.2, d) * smoothstep(0.02, 0.55, topLedgeProx) * acc * (0.70 + colHeat * 0.40);
            if (spA > 0.01) {
                vec3 spCol = coalGradient(0.70 + sr1 * 0.30) * 1.25;
                outRgb = spCol * spA + outRgb * (1.0 - spA * 0.65);
                outA   = clamp(outA + spA * (1.0 - outA), 0.0, 1.0);
            }
        }
    }

    // 4. Far, Midground & Foreground glowing ember-shaded Matrix rain layers
    //    (all drawn AFTER charcoal letters so 50/50 pass-over drops visibly fall over
    //     both DECKARDS and DECK instead of hiding behind the letters and reappearing!)
    if (ubuf.rainMix > 0.005) {
        vec4 farL = evalEmberLayer(px, vec2(13.0, 16.0) * scale, 9.0, 1.0, (inLetter ? 0.30 : 0.44) * ubuf.rainMix, inLetter ? 0.18 : 0.22, true);
        float farA = clamp(farL.a * (inLetter ? 0.55 : 0.85), 0.0, 1.0);
        outRgb = farL.rgb * (inLetter ? 0.78 : 1.0) + outRgb * (1.0 - farA);
        outA   = clamp(farA + outA * (1.0 - farA), 0.0, 1.0);

        vec4 midL = evalEmberLayer(px, vec2(18.0, 22.0) * scale, 13.5, 2.0, 0.72 * ubuf.rainMix, 0.34, true);
        vec4 fgL  = evalEmberLayer(px, vec2(24.0, 28.0) * scale, 20.5, 3.0, 0.96 * ubuf.rainMix, 0.50, true);

        float midA = clamp(midL.a * (inLetter ? 0.88 : 0.95), 0.0, 1.0);
        outRgb = midL.rgb + outRgb * (1.0 - midA * 0.76);
        outA   = clamp(midA + outA * (1.0 - midA), 0.0, 1.0);

        float fgA = clamp(fgL.a * (inLetter ? 0.94 : 1.0), 0.0, 1.0);
        outRgb = fgL.rgb + outRgb * (1.0 - fgA * 0.82);
        outA   = clamp(fgA + outA * (1.0 - fgA), 0.0, 1.0);
    }

    outRgb = clamp(outRgb, 0.0, 1.0);
    outA   = clamp(outA, 0.0, 1.0);
    fragColor = vec4(outRgb * ubuf.qt_Opacity, outA * ubuf.qt_Opacity);
}
