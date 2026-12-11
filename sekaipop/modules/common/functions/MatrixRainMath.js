.pragma library

// Shared per-monitor timing, seed, palette, and geometry helpers for the
// Deckard's Deck GPU Matrix rain shader (shaders/matrix_rain.frag).
//
// Declared `.pragma library` so ScreensaverOverlay, LockMatrixSurface, and
// LockRing's unlock texture all share the exact same monotonic speed-scaled
// clock and per-monitor seed — guaranteeing pixel-identical seamless hand-offs
// across screensaver -> lock -> unlock transitions.

var ATLAS_COLS = 8
var ATLAS_ROWS = 8
// Exactly 64 crisp Katakana, numeric, and cyberdeck glyphs matching the 8x8 atlas.
var GLYPHS = "ｦｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789MATRIX=*"

var _clockLastMs = 0
var _simTime = 0

function clamp(v, lo, hi) {
    v = Number(v)
    if (!isFinite(v))
        v = lo
    return Math.max(lo, Math.min(hi, v))
}

function speedMultiplier(mode) {
    if (mode === "slow")
        return 0.28
    if (mode === "fast")
        return 0.80
    return 0.48
}

// Deterministic per-monitor seed in [1, 997] so each screen gets distinct streams
// while overlapping windows on the SAME screen render pixel-identical frames.
function screenSeed(screenName) {
    var s = String(screenName || "__default__")
    var h = 2166136261
    for (var i = 0; i < s.length; i++) {
        h ^= s.charCodeAt(i)
        h = Math.imul ? Math.imul(h, 16777619) : ((h * 16777619) | 0)
    }
    return 1 + (Math.abs(h) % 997)
}

// Advances the shared monotonic rain clock safely even when multiple monitors
// or hand-off surfaces call it within the same vsync frame.
function advanceTime(nowMs, speedMult) {
    var t = (nowMs !== undefined && nowMs > 0) ? Number(nowMs) : Date.now()
    var mult = clamp(speedMult !== undefined ? speedMult : 1.0, 0.1, 4.0)
    if (_clockLastMs > 0) {
        var rawDt = (t - _clockLastMs) / 1000.0
        if (rawDt > 5.0 && _simTime > 1200.0) {
            // Returning from a long idle gap: keep float precision crisp in GLSL.
            _simTime = 0
        } else if (rawDt > 0) {
            _simTime += Math.min(rawDt, 0.08) * mult
        }
    }
    _clockLastMs = t
    return _simTime
}

function currentTime() {
    return _simTime
}

function resetClock() {
    _clockLastMs = 0
    _simTime = 0
}

function columnOverlapsRect(colX, cellW, avoidRect) {
    if (!avoidRect || !avoidRect.active)
        return false
    var aw = Number(avoidRect.w) || 0
    var ah = Number(avoidRect.h) || 0
    if (aw <= 0 || ah <= 0)
        return false
    var pad = 3
    var ax = Number(avoidRect.x) || 0
    return (colX + cellW) > (ax - pad) && colX < (ax + aw + pad)
}

function stopRowFor(avoidRect, cellH) {
    if (!avoidRect || !avoidRect.active)
        return 1e9
    var ay = Number(avoidRect.y) || 0
    var ch = Math.max(1, Number(cellH) || 22)
    return Math.floor(ay / ch) - 1
}

function paletteFor(colorMode, themeAccent) {
    if (colorMode === "theme" && themeAccent && String(themeAccent).trim() !== "") {
        return {
            bg: "#04060a",
            head: "#f2ffff",
            primary: String(themeAccent)
        }
    }
    return {
        bg: "#030604",
        head: "#eaffef",
        primary: "#00ff41"
    }
}
