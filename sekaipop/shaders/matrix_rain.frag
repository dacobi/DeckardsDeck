#version 440

// Deckard's Deck 3-layer 3D parallax Matrix rain + unlock-window incineration shader.
// Samples a one-time pre-baked 8x8 Katakana/alphanumeric glyph atlas (`glyphAtlas`)
// completely on the GPU at native monitor refresh rate (~0% CPU).
//
// Features:
//   - 3 overlapping parallax depth layers (dense far background, crisp midground,
//     bold 26px hero foreground streams) with 2 staggered stream waves per column.
//   - Strict pixel-exact clipping above `avoidRect.y` for every column intersecting
//     the unlock card across ALL 3 layers (zero letters over or below the card).
//   - 100% GPU incineration: searing white->amber->crimson contact glyphs at the top
//     rim, pulsing thermal plasma edge glow, procedural rising sparks/embers from
//     impacting streams, and a pop-in incineration surge (`avoidBurst`).
//
// Shares its std140 uniform block with matrix_rain.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 primaryColor;     // Classic Matrix #00ff41 or Deckard's Deck theme accent
    vec4 headColor;        // Bright white-tinted phosphor lead
    vec4 bgColor;          // Deep near-black base (#030604 or #04060a)
    vec4 avoidRect;        // Unlock window rect in pixels: (x, y, w, h)
    vec2 resolution;       // Output surface size in pixels: (width, height)
    float time;            // Shared continuous speed-scaled rain clock (seconds)
    float uiScale;         // Display scale factor
    float screenSeed;      // Per-monitor deterministic seed
    float avoidActive;     // 0.0 (hidden) or 1.0 (unlock card open)
    float avoidBurst;      // 1.0 -> 0.0 incineration flash when card pops open
} ubuf;

layout(binding = 1) uniform sampler2D glyphAtlas;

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

// Sample a glyph from the 8x8 atlas with optional 4-tap phosphor bloom.
vec2 sampleGlyph(float glyphIdx, vec2 cellUv, float bloomAmt) {
    float idx = mod(floor(glyphIdx), 64.0);
    float gx = mod(idx, 8.0);
    float gy = floor(idx / 8.0);
    // Keep slight inner margin so neighboring atlas cells never bleed.
    vec2 inner = clamp(cellUv, vec2(0.04), vec2(0.96));
    vec2 uv = (vec2(gx, gy) + inner) / 8.0;
    float core = texture(glyphAtlas, uv).a;

    float glow = 0.0;
    if (bloomAmt > 0.01) {
        vec2 d = vec2(0.011, 0.011);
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

// Evaluates a single column's wave impact heat at a specific row (used both for
// contact glyphs at stopRow and for driving GPU sparks right above avoidRect.y).
float columnImpactAtRow(float col, float targetRow, float screenRows, float baseSpeed, float layerSeed) {
    float seed = col * 19.37 + layerSeed * 131.7 + ubuf.screenSeed * 53.1;
    float h0 = hash11(seed);
    float h1 = hash11(seed + 7.13);
    float h2 = hash11(seed + 17.91);

    float spd = baseSpeed * (0.72 + h0 * 0.72);
    float trailLen = 14.0 + h1 * 18.0;
    float span = max(screenRows + trailLen + 6.0, 42.0);

    float heat = 0.0;
    // Two staggered waves per column
    for (int w = 0; w < 2; w++) {
        float wf = float(w);
        float wPhase = (h2 + wf * 0.5 + hash11(seed + wf * 31.7) * 0.22) * span;
        float wSpd = spd * (w == 0 ? 1.0 : (0.86 + hash11(seed + 41.3) * 0.28));
        float headPos = mod(ubuf.time * wSpd + wPhase, span) - 2.0;
        float dist = headPos - targetRow;
        if (dist >= -0.35 && dist < trailLen) {
            float norm = clamp(1.0 - max(dist, 0.0) / trailLen, 0.0, 1.0);
            float headFlash = smoothstep(2.2, 0.0, abs(dist));
            heat = max(heat, max(headFlash, pow(norm, 1.1) * 0.78));
        }
    }
    return heat;
}

// Evaluates one 3D parallax Matrix layer at screen pixel `px`.
vec3 evalLayer(
    vec2 px,
    vec2 cellSize,
    float baseSpeed,
    float layerSeed,
    float opacityScale,
    float headBoost,
    float bloomAmt
) {
    float col = floor(px.x / cellSize.x);
    float row = floor(px.y / cellSize.y);
    vec2 cellUv = fract(px / cellSize);

    float colLeft = col * cellSize.x;
    float colRight = colLeft + cellSize.x;
    bool avoidOn = ubuf.avoidActive > 0.5 && ubuf.avoidRect.z > 1.0 && ubuf.avoidRect.w > 1.0;
    bool blocked = avoidOn
        && (colRight > (ubuf.avoidRect.x - 3.0))
        && (colLeft < (ubuf.avoidRect.x + ubuf.avoidRect.z + 3.0));
    float stopRow = floor(ubuf.avoidRect.y / cellSize.y) - 1.0;

    // Strict guarantee: ZERO characters from this layer ever appear inside or below avoidRect.
    if (blocked && row > stopRow) {
        return vec3(0.0);
    }

    float screenRows = ubuf.resolution.y / max(cellSize.y, 1.0);
    float seed = col * 19.37 + layerSeed * 131.7 + ubuf.screenSeed * 53.1;
    float h0 = hash11(seed);
    float h1 = hash11(seed + 7.13);
    float h2 = hash11(seed + 17.91);
    float colBright = 0.74 + hash11(seed + 29.3) * 0.26;

    float spd = baseSpeed * (0.72 + h0 * 0.72);
    float trailLen = 14.0 + h1 * 18.0;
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
            float tVal = pow(norm, 1.32);
            float hVal = smoothstep(1.35, 0.0, dist);
            bestTrail = max(bestTrail, tVal);
            bestHead = max(bestHead, hVal);
        }
    }

    if (bestTrail < 0.015) {
        return vec3(0.0);
    }

    // Glyph selection with brisk head cycling and organic mid-trail Katakana shimmer.
    float cellRand = hash21(vec2(col + layerSeed * 17.0, row + ubuf.screenSeed * 13.0));
    float shimmerHz = (bestHead > 0.35) ? 11.0 : ((cellRand > 0.62) ? (1.8 + cellRand * 3.0) : 0.25);
    float glyphTick = floor(ubuf.time * shimmerHz + cellRand * 19.0);
    float glyphIdx = floor(hash21(vec2(col * 3.1 + layerSeed * 7.0, row * 5.7 + glyphTick * 11.3)) * 64.0);

    vec2 g = sampleGlyph(glyphIdx, cellUv, bloomAmt * (0.45 + bestHead * 0.9));
    float core = g.x;
    float glow = g.y;
    if (core < 0.01 && glow < 0.01) {
        return vec3(0.0);
    }

    // Base Matrix phosphor colour with white-tinted hot head.
    vec3 prim = ubuf.primaryColor.rgb;
    vec3 head = ubuf.headColor.rgb;
    vec3 glyphCol = mix(prim, head, bestHead * headBoost);
    float intensity = bestTrail * colBright * opacityScale;

    // Searing incineration on the exact row touching the unlock window's top rim!
    if (blocked && stopRow >= 0.0 && abs(row - stopRow) < 0.5) {
        float impact = columnImpactAtRow(col, stopRow, screenRows, baseSpeed, layerSeed);
        float burn = clamp(impact + ubuf.avoidBurst * 0.85, 0.0, 1.0);
        if (burn > 0.06) {
            vec3 emberCool = vec3(1.0, 0.17, 0.33); // crimson #ff2a55
            vec3 emberMid  = vec3(1.0, 0.69, 0.0);  // molten amber #ffb000
            vec3 emberHot  = vec3(1.0, 0.99, 0.94); // white-hot core
            vec3 fireCol = (burn > 0.65)
                ? mix(emberMid, emberHot, (burn - 0.65) / 0.35)
                : mix(emberCool, emberMid, burn / 0.65);
            glyphCol = mix(glyphCol, fireCol, clamp(burn * 1.15, 0.0, 1.0));
            intensity = max(intensity, burn * (0.85 + 0.35 * opacityScale));
            glow += core * burn * 0.55;
        }
    }

    vec3 outCol = glyphCol * core * intensity + glyphCol * glow * (0.65 * intensity);
    return outCol;
}

// 100% GPU incineration rim glow + procedural rising sparks/embers along avoidRect.y.
vec3 evalIncinerationFX(vec2 px, float scale) {
    if (ubuf.avoidActive <= 0.5 || ubuf.avoidRect.z <= 1.0 || ubuf.avoidRect.w <= 1.0) {
        return vec3(0.0);
    }

    float ax = ubuf.avoidRect.x;
    float ay = ubuf.avoidRect.y;
    float aw = ubuf.avoidRect.z;

    // Only compute inside the horizontal band directly above the unlock window top edge.
    float marginX = 14.0 * scale;
    float bandHeight = 76.0 * scale;
    if (px.x < ax - marginX || px.x > ax + aw + marginX || px.y > ay + 4.0 * scale || px.y < ay - bandHeight) {
        return vec3(0.0);
    }

    // Horizontal fade at card corners
    float edgeMask = smoothstep(ax - marginX, ax + 4.0 * scale, px.x)
                   * smoothstep(ax + aw + marginX, ax + aw - 4.0 * scale, px.x);

    // Measure live foreground & midground rain impact at this x-position so sparks
    // fire actively wherever rain streams are striking the unlock window.
    vec2 midCell = vec2(18.0, 22.0) * scale;
    vec2 fgCell  = vec2(25.0, 29.0) * scale;
    float midCol = floor(px.x / midCell.x);
    float fgCol  = floor(px.x / fgCell.x);
    float midStop = floor(ay / midCell.y) - 1.0;
    float fgStop  = floor(ay / fgCell.y) - 1.0;
    float midImpact = columnImpactAtRow(midCol, midStop, ubuf.resolution.y / midCell.y, 15.5, 2.0);
    float fgImpact  = columnImpactAtRow(fgCol,  fgStop,  ubuf.resolution.y / fgCell.y,  23.5, 3.0);
    float localHeat = clamp(max(fgImpact, midImpact * 0.85) + ubuf.avoidBurst * 0.95, 0.0, 1.0);

    vec3 fx = vec3(0.0);

    // 1. Searing thermal plasma glow right along the top edge (y = ay)
    float dy = ay - px.y;
    if (dy >= -3.0 * scale && dy < 22.0 * scale) {
        float rimProfile = exp(-abs(dy) / (4.2 * scale));
        float wideGlow   = exp(-max(dy, 0.0) / (14.0 * scale));
        vec3 rimCol = mix(vec3(1.0, 0.18, 0.34), vec3(1.0, 0.72, 0.08), localHeat);
        vec3 hotCol = mix(rimCol, vec3(1.0, 0.98, 0.92), smoothstep(0.55, 1.0, localHeat));
        fx += hotCol * rimProfile * (0.28 + 0.92 * localHeat) * edgeMask;
        fx += rimCol * wideGlow * (0.12 + 0.30 * localHeat) * edgeMask;
    }

    // 2. Procedural rising GPU embers & sparks (check 3 adjacent spark lanes to prevent clipping)
    float laneW = 9.0 * scale;
    float baseLane = floor((px.x - ax) / laneW);
    for (int dl = -1; dl <= 1; dl++) {
        float lane = baseLane + float(dl);
        float laneCenterX = ax + (lane + 0.5) * laneW;
        if (laneCenterX < ax - 4.0 * scale || laneCenterX > ax + aw + 4.0 * scale)
            continue;

        // Sample rain impact at the spark lane's own x
        float laneFgCol  = floor(laneCenterX / fgCell.x);
        float laneMidCol = floor(laneCenterX / midCell.x);
        float laneHeat = clamp(
            max(
                columnImpactAtRow(laneFgCol, fgStop, ubuf.resolution.y / fgCell.y, 23.5, 3.0),
                columnImpactAtRow(laneMidCol, midStop, ubuf.resolution.y / midCell.y, 15.5, 2.0) * 0.85
            ) + ubuf.avoidBurst * 1.0,
            0.0, 1.0
        );
        if (laneHeat < 0.14)
            continue;

        for (int p = 0; p < 2; p++) {
            float pSeed = lane * 13.7 + float(p) * 71.3 + ubuf.screenSeed * 29.1;
            float r0 = hash11(pSeed);
            float r1 = hash11(pSeed + 5.17);
            float r2 = hash11(pSeed + 11.43);

            float rate = 1.65 + r0 * 1.45;
            float life = fract(ubuf.time * rate + r1);
            float maxRise = (22.0 + r2 * 48.0) * scale * (0.55 + 0.55 * laneHeat);
            // Parabolic launch + gravity arc
            float rise = maxRise * (1.85 * life - 0.85 * life * life);
            float drift = (r0 - 0.5) * 28.0 * scale * life + sin(life * 9.0 + r1 * 6.28) * 3.5 * scale;

            vec2 sparkPos = vec2(laneCenterX + drift, ay - rise);
            vec2 delta = px - sparkPos;
            // Slightly elongated vertically along motion direction
            delta.y *= 0.72;
            float distPx = length(delta);
            float radius = (1.6 + r2 * 1.7) * scale * (1.0 - life * 0.55);
            float alpha = smoothstep(radius * 1.8, radius * 0.15, distPx) * (1.0 - life) * laneHeat;

            if (alpha > 0.01) {
                vec3 sparkCol = (life < 0.28)
                    ? mix(vec3(1.0, 0.99, 0.94), vec3(1.0, 0.74, 0.08), life / 0.28)
                    : mix(vec3(1.0, 0.68, 0.04), vec3(1.0, 0.16, 0.32), (life - 0.28) / 0.72);
                fx += sparkCol * alpha * 1.35;
            }
        }
    }

    return fx;
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float scale = max(0.75, ubuf.uiScale);

    // Subtle dark vignette base so the rain pops with deep contrast
    vec3 col = ubuf.bgColor.rgb;

    // Layer 0: Dense far background depth rain (eliminates empty voids)
    vec3 l0 = evalLayer(px, vec2(12.0, 15.0) * scale,  9.5, 1.0, 0.34, 0.28, 0.0);
    // Layer 1: Crisp midground Matrix streams
    vec3 l1 = evalLayer(px, vec2(18.0, 22.0) * scale, 15.5, 2.0, 0.74, 0.72, 0.24);
    // Layer 2: Bold 26px hero foreground streams (matching tmp reference scale + phosphor bloom)
    vec3 l2 = evalLayer(px, vec2(25.0, 29.0) * scale, 23.5, 3.0, 1.00, 1.00, 0.48);

    // Composite depth layers (foreground cleanly dominates over deeper layers)
    col += l0;
    col = mix(col, col * 0.35 + l1, clamp(max(l1.r, max(l1.g, l1.b)) * 1.35, 0.0, 1.0));
    col = mix(col, col * 0.22 + l2, clamp(max(l2.r, max(l2.g, l2.b)) * 1.45, 0.0, 1.0));

    // Add 100% GPU incineration rim glow & rising sparks along the unlock card's top rim
    col += evalIncinerationFX(px, scale);

    // Subtle CRT scanline sheen (very delicate 4% modulation)
    float scan = 0.96 + 0.04 * sin(px.y * 1.5707963);
    col *= scan;

    col = clamp(col, 0.0, 1.0);
    fragColor = vec4(col * ubuf.qt_Opacity, ubuf.qt_Opacity);
}
