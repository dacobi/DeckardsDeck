.pragma library

// Shared per-monitor Matrix rain & unlock-window incineration physics engine.
// Kept free of QML/Quickshell imports so unit tests run directly under Node,
// and declared `.pragma library` so ScreensaverOverlay, LockMatrixSurface, and
// LockRing's unlock texture all share the exact same live drop & ember state
// per monitor (guaranteeing zero jump or flash on seamless hand-offs).

var GLYPHS = "ｦｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ:=*+-<>"
var MAX_EMBERS = 220

var _states = {}

function randomGlyph() {
    return GLYPHS.charAt(Math.floor(Math.random() * GLYPHS.length))
}

function clamp(v, lo, hi) {
    v = Number(v)
    if (!isFinite(v))
        v = lo
    return Math.max(lo, Math.min(hi, v))
}

function makeColumn(index, cellW, rowCount, initialSpread) {
    var trailLen = 8 + Math.floor(Math.random() * 17)
    var chars = []
    for (var r = 0; r < rowCount + 4; r++)
        chars.push(randomGlyph())
    var headRow = initialSpread
        ? (Math.random() * (rowCount + trailLen) - trailLen * 0.8)
        : (-2 - Math.random() * Math.max(8, rowCount * 0.45))
    return {
        index: index,
        x: index * cellW,
        headRow: headRow,
        speed: 6.5 + Math.random() * 10.5,
        trailLen: trailLen,
        brightness: 0.72 + Math.random() * 0.28,
        searing: 0,
        chars: chars
    }
}

function createState(width, height, cellW, cellH) {
    var w = Math.max(64, Math.round(Number(width) || 1920))
    var h = Math.max(64, Math.round(Number(height) || 1080))
    var cw = Math.max(10, Math.round(Number(cellW) || 20))
    var ch = Math.max(12, Math.round(Number(cellH) || 22))
    var colCount = Math.max(4, Math.ceil(w / cw))
    var rowCount = Math.max(4, Math.ceil(h / ch))
    var cols = []
    for (var i = 0; i < colCount; i++)
        cols.push(makeColumn(i, cw, rowCount, true))
    return {
        width: w,
        height: h,
        cellW: cw,
        cellH: ch,
        colCount: colCount,
        rowCount: rowCount,
        cols: cols,
        embers: [],
        wasAvoidActive: false,
        lastStepMs: 0
    }
}

function getState(screenName, width, height, cellW, cellH) {
    var key = String(screenName || "__default__")
    var w = Math.max(64, Math.round(Number(width) || 1920))
    var h = Math.max(64, Math.round(Number(height) || 1080))
    var cw = Math.max(10, Math.round(Number(cellW) || 20))
    var ch = Math.max(12, Math.round(Number(cellH) || 22))
    var existing = _states[key]
    if (existing && existing.width === w && existing.height === h
            && existing.cellW === cw && existing.cellH === ch)
        return existing
    var fresh = createState(w, h, cw, ch)
    _states[key] = fresh
    return fresh
}

function resetState(screenName) {
    if (screenName)
        delete _states[String(screenName)]
    else
        _states = {}
}

function columnOverlapsRect(colX, cellW, avoidRect) {
    if (!avoidRect || !avoidRect.active)
        return false
    var aw = Number(avoidRect.w) || 0
    var ah = Number(avoidRect.h) || 0
    if (aw <= 0 || ah <= 0)
        return false
    var pad = 4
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

// Returns { minRow, maxRow } of characters to render for `col`, or null if none.
// When `blocked` is true, guarantees NO character is ever rendered at row > stopRow
// (neither over the unlock window nor beneath it).
function visibleCellRange(col, stopRow, blocked, rowCount) {
    var headInt = Math.floor(col.headRow)
    var minRow = Math.max(0, headInt - col.trailLen + 1)
    var maxRow = Math.min(rowCount - 1, headInt)
    if (blocked)
        maxRow = Math.min(maxRow, stopRow)
    if (maxRow < minRow)
        return null
    return { minRow: minRow, maxRow: maxRow, headInt: headInt }
}

function spawnEmbers(state, x, y, ch, count, spreadVx) {
    var n = Math.max(1, count || 2)
    var svx = spreadVx !== undefined ? spreadVx : 55
    for (var i = 0; i < n; i++) {
        if (state.embers.length >= MAX_EMBERS)
            state.embers.shift()
        state.embers.push({
            x: x + (Math.random() - 0.5) * (state.cellW * 0.7),
            y: y + (Math.random() - 0.5) * 4,
            vx: (Math.random() - 0.5) * svx * 2,
            vy: -(24 + Math.random() * 88),
            life: 0,
            maxLife: 0.26 + Math.random() * 0.24,
            char: i === 0 ? (ch || randomGlyph()) : "",
            size: 1.8 + Math.random() * 2.6
        })
    }
}

function respawnColumn(col, rowCount) {
    col.headRow = -2 - Math.random() * Math.max(8, rowCount * 0.4)
    col.speed = 6.5 + Math.random() * 10.5
    col.trailLen = 8 + Math.floor(Math.random() * 17)
    col.brightness = 0.72 + Math.random() * 0.28
    col.searing = 0
}

function stepState(state, dtSec, avoidRect, nowMs) {
    if (!state)
        return
    // Guard against double-stepping the same screen when two surfaces briefly overlap during handoff.
    if (nowMs !== undefined && nowMs > 0) {
        if (state.lastStepMs > 0 && (nowMs - state.lastStepMs) < 8)
            return
        state.lastStepMs = nowMs
    }
    var dt = clamp(dtSec, 0.001, 0.08)
    var avoidActive = !!(avoidRect && avoidRect.active && (Number(avoidRect.w) || 0) > 0 && (Number(avoidRect.h) || 0) > 0)
    var justActivated = avoidActive && !state.wasAvoidActive
    state.wasAvoidActive = avoidActive
    var stopRow = avoidActive ? stopRowFor(avoidRect, state.cellH) : state.rowCount + 10
    var ay = avoidActive ? (Number(avoidRect.y) || 0) : 0
    var ah = avoidActive ? (Number(avoidRect.h) || 0) : 0

    for (var i = 0; i < state.cols.length; i++) {
        var col = state.cols[i]
        var blocked = avoidActive && columnOverlapsRect(col.x, state.cellW, avoidRect)

        // When the unlock window pops open, immediately incinerate any live characters
        // already inside or below the window so nothing ever lingers over or beneath it.
        if (justActivated && blocked) {
            var curHeadInit = Math.floor(col.headRow)
            var curTailInit = curHeadInit - col.trailLen + 1
            if (curHeadInit > stopRow) {
                var hitY = clamp(curHeadInit * state.cellH, ay, ay + ah)
                var chIdx = ((curHeadInit % col.chars.length) + col.chars.length) % col.chars.length
                spawnEmbers(state, col.x + state.cellW * 0.5, hitY, col.chars[chIdx], 3, 75)
                if (curTailInit > stopRow) {
                    respawnColumn(col, state.rowCount)
                    continue
                } else {
                    col.searing = 1.0
                }
            }
        }

        var prevHead = Math.floor(col.headRow)
        col.headRow += col.speed * dt
        var curHead = Math.floor(col.headRow)

        // Subtle random Matrix glyph shimmer inside active trail
        if (Math.random() < 0.14) {
            var mutRow = curHead - Math.floor(Math.random() * col.trailLen)
            if (mutRow >= 0 && mutRow < col.chars.length)
                col.chars[mutRow] = randomGlyph()
        }
        if (curHead > prevHead && curHead >= 0 && curHead < col.chars.length)
            col.chars[curHead] = randomGlyph()

        if (blocked) {
            var tailRow = curHead - col.trailLen + 1
            if (curHead >= stopRow && tailRow <= stopRow && stopRow >= 0) {
                if (curHead > prevHead) {
                    var burnIdx = ((stopRow % col.chars.length) + col.chars.length) % col.chars.length
                    spawnEmbers(state, col.x + state.cellW * 0.5, ay, col.chars[burnIdx], 2, 52)
                    col.searing = 1.0
                } else {
                    col.searing = Math.max(0.25, col.searing - dt * 2.2)
                }
            } else {
                col.searing = Math.max(0, col.searing - dt * 4.5)
            }
            // Once the entire trail has burned off at the top rim, respawn above screen.
            if (tailRow > stopRow)
                respawnColumn(col, state.rowCount)
        } else {
            col.searing = Math.max(0, col.searing - dt * 4.5)
            if ((curHead - col.trailLen) > state.rowCount + 2)
                respawnColumn(col, state.rowCount)
        }
    }

    // Step incineration embers
    var nextEmbers = []
    for (var eIdx = 0; eIdx < state.embers.length; eIdx++) {
        var e = state.embers[eIdx]
        e.life += dt
        if (e.life >= e.maxLife)
            continue
        e.x += e.vx * dt
        e.y += e.vy * dt
        e.vy += 150 * dt
        e.vx *= 0.96
        nextEmbers.push(e)
    }
    state.embers = nextEmbers
}

function paletteFor(colorMode, themeAccent) {
    if (colorMode === "theme" && themeAccent && String(themeAccent).trim() !== "") {
        return {
            bg: "#04060a",
            head: "#f2ffff",
            primary: String(themeAccent),
            emberHot: "#ffffff",
            emberMid: "#ffb000",
            emberCool: "#ff2a55"
        }
    }
    return {
        bg: "#030604",
        head: "#e8ffe8",
        primary: "#00ff41",
        emberHot: "#ffffff",
        emberMid: "#ffb000",
        emberCool: "#ff3040"
    }
}
