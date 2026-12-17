.pragma library
.import "PaletteMath.js" as PM

// Pure helpers for the fullscreen Wallpaper Change wide fire-front transition:
//   - Maps ColorQuantizer / PaletteMath extracted colors from the incoming
//     wallpaper into the 4 flame-front roles { colDeep, colCool, colMid, colHot }
//     consumed by shaders/wallpaper_fire_ring.frag.
//   - Computes unified multi-monitor global origin and max radius so the front
//     erupts from the active monitor's center and sweeps continuously across
//     every targeted monitor.

var FIRE_DURATION_MS = 2200;
var FIRE_FLAME_SCALE = 2.35;
var FIRE_RIPPLE_STRENGTH = 0.60;
var FIRE_RIPPLE_TIME_TO = 2.2;
var FIRE_CAPTURE_TIMEOUT_MS = 320;
var FIRE_READY_TIMEOUT_MS = 500;
var FIRE_MATUGEN_WAIT_MS = 480;

function clamp(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

function hueDiff(h1, h2) {
    var d = Math.abs(h1 - h2) % 360;
    return d > 180 ? 360 - d : d;
}

function defaultColors() {
    return {
        colDeep: "#152b3d",
        colCool: "#9d176d",
        colMid:  "#00f0ff",
        colHot:  "#d8fcff"
    };
}

function fromThemePalette(pal) {
    if (!pal || !pal.A)
        return defaultColors();
    var a = PM.norm(pal.A) || "#00f0ff";
    var b = PM.norm(pal.C || pal.B || pal.A) || "#9d176d";
    var d = PM.norm(pal.deep || pal.border || "#111622") || "#111622";
    return {
        colDeep: PM.mix(d, b, 0.42),
        colCool: b,
        colMid:  a,
        colHot:  PM.mix(a, "#ffffff", 0.78)
    };
}

// Convert ColorQuantizer hex list (same input PaletteExtractor hands to
// PaletteMath.pick) into 4 vivid flame-front roles matching the incoming wallpaper.
function fromQuantized(hexList, fallbackPalette) {
    var valid = [];
    if (Array.isArray(hexList)) {
        for (var i = 0; i < hexList.length; i++) {
            var h = PM.norm(hexList[i]);
            if (h !== "")
                valid.push(h);
        }
    }
    if (valid.length === 0)
        return fromThemePalette(fallbackPalette);

    var picked = PM.pick(valid, PM.SLOTS);
    var maxSat = 0;
    for (var j = 0; j < valid.length; j++) {
        var vh = PM.toHsl(valid[j]);
        if (vh.s > maxSat)
            maxSat = vh.s;
    }

    // Truly monochrome / greyscale wallpaper: keep a clean silver-white plasma front.
    if (maxSat < 0.08) {
        return {
            colDeep: "#2e3034",
            colCool: "#7f8288",
            colMid:  "#d2d4d8",
            colHot:  "#f8f9fa"
        };
    }

    var shell = PM.toShell(picked);
    var midHsl = PM.toHsl(shell.A);
    var colMid = PM.fromHsl(
        midHsl.h,
        clamp(Math.max(midHsl.s, 0.62), 0.62, 0.98),
        clamp(midHsl.l, 0.50, 0.66)
    );

    // Pick a hue-distinct secondary swatch from the extracted wallpaper colors
    // (preferring vibrant swatches separated by >= 28 deg so two-tone wallpapers shine).
    var candidates = [shell.B].concat(picked).concat(valid);
    var bestSec = null;
    var bestScore = -1;
    for (var k = 0; k < candidates.length; k++) {
        var ch = PM.norm(candidates[k]);
        if (ch === "")
            continue;
        var hsl = PM.toHsl(ch);
        if (hsl.s < 0.18 || hsl.l < 0.10 || hsl.l > 0.92)
            continue;
        var hd = hueDiff(hsl.h, midHsl.h);
        var score = (hd >= 28 ? 1.5 : 0.4) * (hd / 180.0) + hsl.s * 0.85;
        if (score > bestScore) {
            bestScore = score;
            bestSec = hsl;
        }
    }

    var coolH = (bestSec && hueDiff(bestSec.h, midHsl.h) >= 22)
        ? bestSec.h
        : ((midHsl.h + 26) % 360);
    var coolS = bestSec ? clamp(Math.max(bestSec.s, 0.58), 0.58, 0.96) : clamp(Math.max(midHsl.s, 0.58), 0.58, 0.94);
    var coolL = bestSec ? clamp(bestSec.l, 0.36, 0.52) : 0.44;
    var colCool = PM.fromHsl(coolH, coolS, coolL);

    var deepRaw = PM.mix(shell.deep, colCool, 0.45);
    var deepHsl = PM.toHsl(deepRaw);
    var colDeep = PM.fromHsl(
        deepHsl.h,
        clamp(Math.max(deepHsl.s, 0.42), 0.42, 0.85),
        clamp(deepHsl.l, 0.14, 0.28)
    );

    var colHot = PM.mix(colMid, "#ffffff", 0.78);

    return {
        colDeep: colDeep,
        colCool: colCool,
        colMid:  colMid,
        colHot:  colHot
    };
}

// Compute the global origin (center of active screen) and the max Euclidean radius
// needed to sweep cleanly past every corner of every target screen + flame tail padding.
function globalBlastGeometry(screens, activeScreenName, padPx) {
    var list = Array.isArray(screens) ? screens : [];
    var pad = (typeof padPx === "number" && isFinite(padPx) && padPx >= 0) ? padPx : 320;
    if (list.length === 0) {
        return { originX: 960, originY: 540, maxRadius: 1500 };
    }

    var active = list[0];
    if (activeScreenName) {
        for (var i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === activeScreenName) {
                active = list[i];
                break;
            }
        }
    }

    var ax = Number(active.x) || 0;
    var ay = Number(active.y) || 0;
    var aw = Math.max(1, Number(active.width) || 1920);
    var ah = Math.max(1, Number(active.height) || 1080);
    var originX = ax + aw * 0.5;
    var originY = ay + ah * 0.5;

    var maxD = 0;
    for (var j = 0; j < list.length; j++) {
        var s = list[j];
        if (!s)
            continue;
        var sx = Number(s.x) || 0;
        var sy = Number(s.y) || 0;
        var sw = Math.max(1, Number(s.width) || 1920);
        var sh = Math.max(1, Number(s.height) || 1080);
        var corners = [
            [sx, sy],
            [sx + sw, sy],
            [sx, sy + sh],
            [sx + sw, sy + sh]
        ];
        for (var c = 0; c < 4; c++) {
            var d = Math.hypot(corners[c][0] - originX, corners[c][1] - originY);
            if (d > maxD)
                maxD = d;
        }
    }

    return {
        originX: originX,
        originY: originY,
        maxRadius: Math.ceil(maxD + pad)
    };
}
