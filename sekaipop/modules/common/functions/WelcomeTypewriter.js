.pragma library

// Pure math & timing helpers for Welcome Tour Page 1:
//   - Physical ~1cm margin layout for the 3:4 Tyrell letterhead (`welcome-letter.jpeg`)
//   - Organic medium-speed human mechanical typewriter cadence & sound selection
//   - Expanding fire-ring max-radius helper

var LETTER_ASPECT = 1200 / 1600; // 0.75 (3:4 portrait letterhead)

var TITLE_TEXT = "DECKARDS\nDECK";
var SUBTITLE_TEXT = "WELCOME TO YOUR BLADE/NOIR CYBERPUNK DESKTOP SHELL";

var OPEN_RING_MS = 1250;
var TITLE_START_DELAY_MS = 1000;
var TITLE_BASE_MS = 180;
var SUBTITLE_BASE_MS = 155;
var SUBTITLE_LEAD_MS = 280;
var POST_SUBTITLE_HOLD_MS = 1500;
var EXIT_RING_MS = 2200;
var EXIT_FLAME_SCALE = 2.35;

var PAGE2_FHD_W = 1920;
var PAGE2_FHD_H = 1080;
var PAGE2_BOOT_DELAY_MS = 1250;
var PAGE2_WALLPAPER_FADE_MS = 350;
var PAGE2_DEFAULTS_DELAY_MS = 2500;
var PAGE2_XROOT_START_MS = 26619;
var PAGE2_XROOT_ARM_MS = 1000;
var PAGE2_XROOT_DEFAULTS_DELAY_MS = 1500;
var PAGE2_XROOT_GRACE_MS = 1000;
var PAGE2_XROOT_MOUSE_DEADZONE_PX = 120;
var PAGE2_TERMINAL_GUARD_MS = 400;

var FAST_DIGRAPHS = {
    "DE": true, "EC": true, "CK": true, "KA": true, "AR": true, "RD": true, "DS": true,
    "WE": true, "EL": true, "CO": true, "OM": true, "ME": true, "TO": true, "YO": true,
    "OU": true, "UR": true, "BL": true, "LA": true, "AD": true, "NO": true, "OI": true,
    "IR": true, "CY": true, "BE": true, "ER": true, "RP": true, "UN": true, "NK": true,
    "ES": true, "SK": true, "KT": true, "OP": true, "SH": true, "HE": true
};

// Centered 3:4 Tyrell letterhead geometry with ~1 cm top & bottom margin.
// `pxPerCm` is optional (in QML: Screen.pixelDensity * 10); when missing or
// out of sane physical bounds we fall back to ~3.6% of screen height.
function letterGeometry(screenW, screenH, pxPerCm) {
    var w = (screenW > 0 && isFinite(screenW)) ? screenW : 1920;
    var h = (screenH > 0 && isFinite(screenH)) ? screenH : 1080;

    var fallbackMargin = Math.round(h * 0.036);
    var margin = (pxPerCm > 18 && pxPerCm < 160 && isFinite(pxPerCm))
        ? Math.round(pxPerCm)
        : fallbackMargin;
    margin = Math.max(24, Math.min(margin, Math.round(h * 0.12)));

    var letterH = Math.max(120, Math.round(h - 2 * margin));
    var letterW = Math.round(letterH * LETTER_ASPECT);

    var maxW = Math.max(90, Math.round(w - 2 * margin));
    if (letterW > maxW) {
        letterW = maxW;
        letterH = Math.round(letterW / LETTER_ASPECT);
    }

    return {
        x: Math.round((w - letterW) * 0.5),
        y: Math.round((h - letterH) * 0.5),
        width: letterW,
        height: letterH,
        margin: margin
    };
}

// Deterministic Mulberry32 PRNG (0..1) so schedules are reproducible in tests
// and lively across live runs when seeded differently.
function makeRng(seed) {
    var a = (seed >>> 0) || 0x9e3779b9;
    return function() {
        a |= 0;
        a = (a + 0x6d2b79f5) | 0;
        var t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}

// Build a per-character human mechanical typewriter schedule.
// Returns [{ index, ch, delayMs, soundKind, variant }, ...].
//   soundKind: "key" | "space" | "return"
//   variant:   0..3 (never repeats the immediate previous key strike)
function buildSchedule(text, opts) {
    if (!text || text.length === 0)
        return [];

    var o = opts || {};
    var baseMs = (o.baseMs > 0) ? o.baseMs : SUBTITLE_BASE_MS;
    var seed = (o.seed !== undefined && o.seed !== null) ? o.seed : 201911;
    var rng = makeRng(seed);

    var out = [];
    var prevVariant = -1;

    for (var i = 0; i < text.length; i++) {
        var ch = text.charAt(i);
        var prev = i > 0 ? text.charAt(i - 1) : "";
        var soundKind = "key";
        var delay = 0;

        if (ch === "\n") {
            soundKind = "return";
            delay = Math.round(360 + rng() * 110);
        } else if (ch === " ") {
            soundKind = "space";
            delay = Math.round(baseMs + 70 + rng() * 85);
        } else {
            // Deliberate noir human typing cadence with organic jitter scaled to baseMs
            var jitter = (rng() - 0.48) * (baseMs * 0.60);
            delay = baseMs + jitter;

            // Slightly faster roll on common adjacent digraphs
            var pair = (prev + ch).toUpperCase();
            if (FAST_DIGRAPHS[pair]) {
                delay -= Math.round(baseMs * 0.16);
            }

            // Slight mechanical finger reset on doubled letters or punctuation/slashes
            if (ch === prev) {
                delay += 52 + rng() * 34;
            } else if (ch === "/" || ch === "-" || ch === "." || ch === ",") {
                delay += 65 + rng() * 55;
            } else if (prev === " " || prev === "\n") {
                // Slight beat after starting a new word/line
                delay += 36 + rng() * 44;
            }

            // Occasional natural human micro-hesitation (~13% of characters)
            if (i > 1 && rng() < 0.13) {
                delay += 105 + rng() * 95;
            }

            // First character fires promptly after the lead pause
            if (i === 0) {
                delay = (o.leadMs !== undefined) ? Math.max(0, Math.round(o.leadMs)) : 0;
            } else {
                delay = Math.max(Math.round(baseMs * 0.52), Math.round(delay));
            }
        }

        // Pick one of 4 keystrike variants without repeating the immediately previous one
        var variant = Math.floor(rng() * 4);
        if (soundKind === "key" && variant === prevVariant) {
            variant = (variant + 1 + Math.floor(rng() * 3)) % 4;
        }
        if (soundKind === "key") {
            prevVariant = variant;
        }

        out.push({
            index: i,
            ch: ch,
            delayMs: delay,
            soundKind: soundKind,
            variant: variant
        });
    }

    return out;
}

function totalDurationMs(schedule) {
    if (!schedule || !schedule.length)
        return 0;
    var sum = 0;
    for (var i = 0; i < schedule.length; i++)
        sum += schedule[i].delayMs;
    return sum;
}

// Distance from (cx, cy) to the farthest corner of (screenW x screenH) + extraPad
// so an expanding fire ring clears the entire screen including its flame tail.
function maxRadiusFor(screenW, screenH, cx, cy, extraPad) {
    var w = Math.max(1, screenW || 1920);
    var h = Math.max(1, screenH || 1080);
    var x = (cx !== undefined && cx !== null) ? cx : w * 0.5;
    var y = (cy !== undefined && cy !== null) ? cy : h * 0.5;
    var dx = Math.max(x, w - x);
    var dy = Math.max(y, h - y);
    return Math.ceil(Math.sqrt(dx * dx + dy * dy) + (extraPad || 0));
}

// Page 2 centered cyberpunk display bezel geometry housing a pixel-exact
// 1920x1080 FullHD interior viewport (`scale === 1.0` whenever the host monitor
// fits outerW x outerH + breathing margin; uniformly scaled down ONLY on smaller
// monitors so internal 1920x1080 coordinates remain invariant).
function bezelLayout(screenW, screenH, bezelSide, bezelTop, bezelBottom) {
    var w = (screenW > 0 && isFinite(screenW)) ? screenW : 2560;
    var h = (screenH > 0 && isFinite(screenH)) ? screenH : 1440;
    var side = (bezelSide >= 0 && isFinite(bezelSide)) ? bezelSide : 26;
    var top = (bezelTop >= 0 && isFinite(bezelTop)) ? bezelTop : 26;
    var bottom = (bezelBottom >= 0 && isFinite(bezelBottom)) ? bezelBottom : 42;

    var outerW = PAGE2_FHD_W + 2 * side;
    var outerH = PAGE2_FHD_H + top + bottom;
    var pad = 24;

    var scale = 1.0;
    if (w < outerW + pad || h < outerH + pad) {
        var availW = Math.max(160, w - pad);
        var availH = Math.max(90, h - pad);
        scale = Math.min(availW / outerW, availH / outerH);
    }

    return {
        innerWidth: PAGE2_FHD_W,
        innerHeight: PAGE2_FHD_H,
        outerWidth: outerW,
        outerHeight: outerH,
        bezelSide: side,
        bezelTop: top,
        bezelBottom: bottom,
        scale: scale
    };
}

// Pure formatter for the Page 2 black/green Baseline Complete terminal lines.
function buildDefaultsSummaryLines(cfg) {
    var c = cfg || {};
    var timeLabel = c.use24h === false ? "12-HOUR" : "24-HOUR";
    var langLabel = (c.secondLayout && String(c.secondLayout).trim() !== "")
        ? ("EN + " + String(c.secondLayout).trim().toUpperCase())
        : "EN (DEFAULT)";
    var poseLabel = c.use25D === false ? "2D FLAT" : "2.5D CYBERDECK";
    var themeLabel = c.themeName ? String(c.themeName).toUpperCase() : "LAPD 2019";
    var clipLabel = c.useClip === false ? "DISABLED" : "ENABLED (PER-MONITOR)";
    var cornerMap = { round: "ROUND", cut: "CUT (45 DEG)", cyberpunk: "CYBERPUNK CUT" };
    var cornerLabel = cornerMap[c.windowCorners] || "CYBERPUNK CUT";
    var ssLabel = c.matrixScreensaver === false
        ? "OFF"
        : ("MATRIX RAIN (" + (c.idleScreensaver > 0 ? c.idleScreensaver + "M" : "MANUAL") + ")");
    var lockLabel = (c.idleLock > 0 ? c.idleLock + "M" : "OFF")
        + " / BLANK " + (c.idleScreenOff > 0 ? c.idleScreenOff + "M" : "OFF")
        + " / " + (c.sleepAction === "hibernate" ? "HIBERNATE " : "SLEEP ")
        + (c.idleSleep > 0 ? c.idleSleep + "M" : "OFF");

    return [
        "[OK] TIME FORMAT        : " + timeLabel,
        "[OK] KEYBOARD LAYOUT    : " + langLabel,
        "[OK] DECK / PANEL POSE  : " + poseLabel,
        "[OK] COLOR SCHEME       : " + themeLabel,
        "[OK] WORKSPACE CLIP     : " + clipLabel,
        "[OK] WINDOW CORNERS     : " + cornerLabel,
        "[OK] SCREENSAVER        : " + ssLabel,
        "[OK] LOCK / BLANK / PWR : " + lockLabel
    ];
}
