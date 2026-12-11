.pragma library

// Pure JS helpers for the multi-instance Launcher widget
// (modules/sekai/launcherBar/LauncherBar.qml & services/LauncherBarService.qml),
// kept free of QML/Quickshell so unit tests can run directly under Node.

var POSITIONS = ["left", "right", "top", "bottom"]
var ORIENTATIONS = ["vertical", "horizontal"]
var STYLES = ["float", "bar", "capsule", "transparent"]
var HIDE_MODES = ["off", "auto", "smart"]

var MIN_ICON_SIZE = 24
var MAX_ICON_SIZE = 64
var DEFAULT_ICON_SIZE = 36

var MIN_HOVER_DELAY_MS = 200
var MAX_HOVER_DELAY_MS = 5000
var DEFAULT_HOVER_DELAY_MS = 1000

var MIN_SHRINK_HOVER_MS = 0
var MAX_SHRINK_HOVER_MS = 5000
var DEFAULT_SHRINK_HOVER_MS = 0

var MIN_SHRINK_STAY_MS = 400
var MAX_SHRINK_STAY_MS = 10000
var DEFAULT_SHRINK_STAY_MS = 2000

function clamp(v, lo, hi) {
    v = Number(v)
    if (!isFinite(v))
        v = lo
    return Math.max(lo, Math.min(hi, v))
}

function num(v, fallback) {
    v = Number(v)
    return isFinite(v) ? v : fallback
}

function pick(list, v, fallback) {
    return list.indexOf(v) >= 0 ? v : fallback
}

function newId() {
    return "lb" + Date.now().toString(36) + Math.floor(Math.random() * 46656).toString(36)
}

function isEdgeVertical(position) {
    return position === "left" || position === "right"
}

// Default outward growth orientation for a docked edge:
// Left/Right side edges start horizontal (growing inward across the screen);
// Top/Bottom edges start vertical (growing inward down/up from the edge).
function defaultOrientation(position) {
    return isEdgeVertical(position) ? "horizontal" : "vertical"
}

function isVertical(position, orientation) {
    if (orientation === "vertical")
        return true
    if (orientation === "horizontal")
        return false
    return defaultOrientation(position) === "vertical"
}

// Determines which end of the bar holds the cyberpunk Anchor Strip:
// - Perpendicular to docked edge: anchor sits against the screen border
//   (right end for Right+Horizontal, bottom end for Bottom+Vertical).
// - Parallel to docked edge: growReverse=true flips anchor to the far end
//   (bottom for Left/Right+Vertical so it grows Up; right for Top/Bottom+Horizontal so it grows Left).
function isAnchorAtEnd(position, orientation, growReverse) {
    var orient = pick(ORIENTATIONS, orientation, defaultOrientation(position))
    var edgeVert = isEdgeVertical(position)
    var barVert = orient === "vertical"
    if (edgeVert !== barVert) {
        return (position === "right" && !barVert)
            || (position === "bottom" && barVert)
    }
    return growReverse === true
}

// Cyberpunk anchor strip length along the launcher's main axis:
// exactly 1/3 of the launcher bar's cross-axis thickness.
function anchorThickness(barThickness) {
    var t = num(barThickness, 56)
    return Math.max(12, Math.round(t / 3))
}

function normalizeApp(raw) {
    if (!raw || typeof raw !== "object")
        return null
    var id = String(raw.id || raw.wmClass || raw.class || raw.name || "").trim()
    var name = String(raw.name || id || "App").trim()
    var icon = String(raw.icon || raw.iconName || "").trim()
    var exec = String(raw.exec || "").trim()
    var wmClass = String(raw.wmClass || raw.class || "").trim()
    if (id === "" && name === "")
        return null
    var normId = id !== "" ? id : name.toLowerCase().replace(/\s+/g, "-")
    return {
        id: normId,
        name: name,
        icon: icon,
        exec: exec,
        wmClass: wmClass
    }
}

function defaults(id) {
    return {
        id: id || newId(),
        screen: "",
        position: "left",
        orientation: "horizontal",
        growReverse: false,
        edgeOffset: -1,
        scale: 0,
        iconSize: DEFAULT_ICON_SIZE,
        style: "float",
        hideMode: "off",
        alwaysOnTop: true,
        reserveSpace: false,
        locked: false,
        collapsed: false,
        autoShrink: false,
        shrinkHoverOpen: false,
        shrinkHoverDelayMs: DEFAULT_SHRINK_HOVER_MS,
        shrinkStayMs: DEFAULT_SHRINK_STAY_MS,
        addHoverDelayMs: DEFAULT_HOVER_DELAY_MS,
        apps: []
    }
}

function normalize(raw) {
    if (!raw || typeof raw !== "object")
        return null
    var id = (typeof raw.id === "string" && raw.id.trim() !== "") ? raw.id.trim() : newId()
    var d = defaults(id)
    var apps = []
    var seenApps = {}
    if (Array.isArray(raw.apps)) {
        for (var i = 0; i < raw.apps.length; i++) {
            var a = normalizeApp(raw.apps[i])
            if (!a)
                continue
            var k = a.id.toLowerCase()
            if (seenApps[k])
                continue
            seenApps[k] = true
            apps.push(a)
        }
    }
    // Map legacy "reserve" hideMode to hideMode="off" + reserveSpace=true
    var rawHide = raw.hideMode
    var reserve = raw.reserveSpace === true
    if (rawHide === "reserve") {
        rawHide = "off"
        reserve = true
    }
    var pos = pick(POSITIONS, raw.position, d.position)
    var orient = pick(ORIENTATIONS, raw.orientation, defaultOrientation(pos))
    return {
        id: id,
        screen: typeof raw.screen === "string" ? raw.screen : d.screen,
        position: pos,
        orientation: orient,
        growReverse: raw.growReverse === true,
        edgeOffset: num(raw.edgeOffset, d.edgeOffset),
        scale: Math.max(0, num(raw.scale, d.scale)),
        iconSize: Math.round(clamp(num(raw.iconSize, d.iconSize), MIN_ICON_SIZE, MAX_ICON_SIZE)),
        style: pick(STYLES, raw.style, d.style),
        hideMode: pick(HIDE_MODES, rawHide, d.hideMode),
        alwaysOnTop: raw.alwaysOnTop !== undefined ? raw.alwaysOnTop === true : d.alwaysOnTop,
        reserveSpace: reserve,
        locked: raw.locked === true,
        collapsed: raw.locked === true && raw.collapsed === true,
        autoShrink: raw.autoShrink === true,
        shrinkHoverOpen: raw.shrinkHoverOpen === true,
        shrinkHoverDelayMs: Math.round(clamp(num(raw.shrinkHoverDelayMs, d.shrinkHoverDelayMs), MIN_SHRINK_HOVER_MS, MAX_SHRINK_HOVER_MS)),
        shrinkStayMs: Math.round(clamp(num(raw.shrinkStayMs, d.shrinkStayMs), MIN_SHRINK_STAY_MS, MAX_SHRINK_STAY_MS)),
        addHoverDelayMs: Math.round(clamp(num(raw.addHoverDelayMs, d.addHoverDelayMs), MIN_HOVER_DELAY_MS, MAX_HOVER_DELAY_MS)),
        apps: apps
    }
}

// Parse & migrate persisted JSON (supports both legacy v1 single-bar state and v2 multi-instance state).
function migrateState(parsed, fallback) {
    if (!parsed || typeof parsed !== "object")
        return { version: 2, shown: false, items: [] }

    if (Array.isArray(parsed.items)) {
        var seen = {}
        var list = []
        for (var i = 0; i < parsed.items.length; i++) {
            var rec = normalize(parsed.items[i])
            if (rec && !seen[rec.id]) {
                seen[rec.id] = true
                list.push(rec)
            }
        }
        return {
            version: 2,
            shown: parsed.shown === true,
            items: list
        }
    }

    // Legacy v1: { x, y, scale, screen, shown, apps: [...] }
    var fb = (fallback && typeof fallback === "object") ? fallback : {}
    var hasLegacyApps = Array.isArray(parsed.apps) && parsed.apps.length > 0
    var wasShown = parsed.shown === true
    if (!wasShown && !hasLegacyApps)
        return { version: 2, shown: false, items: [] }

    var migrated = normalize({
        id: "lb_main",
        screen: typeof parsed.screen === "string" ? parsed.screen : (fb.screen || ""),
        position: fb.position || "left",
        edgeOffset: -1,
        scale: num(parsed.scale, 0),
        iconSize: num(fb.iconSize, DEFAULT_ICON_SIZE),
        style: fb.style || "float",
        hideMode: fb.hideMode || "off",
        alwaysOnTop: true,
        reserveSpace: fb.hideMode === "reserve",
        locked: false,
        addHoverDelayMs: DEFAULT_HOVER_DELAY_MS,
        apps: Array.isArray(parsed.apps) ? parsed.apps : []
    })
    return {
        version: 2,
        shown: wasShown,
        items: migrated ? [migrated] : []
    }
}

// Determine the nearest screen edge (Up/Down/Left/Right) for a drop at (cx, cy) in design px.
function nearestEdge(cx, cy, roomW, roomH) {
    var w = Math.max(1, num(roomW, 1920))
    var h = Math.max(1, num(roomH, 1080))
    var x = clamp(cx, 0, w)
    var y = clamp(cy, 0, h)
    var dLeft = x
    var dRight = w - x
    var dTop = y
    var dBottom = h - y
    var best = "left"
    var bestD = dLeft
    if (dRight < bestD) { best = "right"; bestD = dRight }
    if (dTop < bestD) { best = "top"; bestD = dTop }
    if (dBottom < bestD) { best = "bottom"; bestD = dBottom }
    return {
        position: best,
        orientation: defaultOrientation(best),
        edgeOffset: isEdgeVertical(best) ? Math.round(y) : Math.round(x)
    }
}

// Clamp a launcher's offset along its docked edge.
// Negative offset means centered along the edge.
function clampEdgeOffset(offset, pillLen, edgeLen) {
    var eLen = Math.max(0, num(edgeLen, 0))
    var pLen = Math.max(0, num(pillLen, 0))
    var maxOff = Math.max(0, eLen - pLen)
    if (num(offset, -1) < 0)
        return Math.round(maxOff / 2)
    return Math.round(clamp(offset, 0, maxOff))
}

// Detect a corner-turn edge snap while dragging a Launcher in Edit Desktop.
// Preserves `orientation` across the corner and adjusts `growReverse` whenever
// needed so the Launcher never grows off the desktop.
function checkCornerTurn(position, orientation, growReverse, x, y, pillW, pillH, screenW, screenH, pullX, pullY, cornerZone, turnPull) {
    var cz = num(cornerZone, 48)
    var tp = num(turnPull, 36)
    var sw = Math.max(1, num(screenW, 1920))
    var sh = Math.max(1, num(screenH, 1080))
    var pw = Math.max(1, num(pillW, 60))
    var ph = Math.max(1, num(pillH, 60))
    var px = num(pullX, 0)
    var py = num(pullY, 0)
    var orient = pick(ORIENTATIONS, orientation, defaultOrientation(position))
    var barVert = orient === "vertical"

    var nextPos = ""
    var enteredFar = false

    if (position === "right") {
        if (px <= -tp && y <= cz) {
            nextPos = "top"; enteredFar = true
        } else if (px <= -tp && (y + ph) >= (sh - cz)) {
            nextPos = "bottom"; enteredFar = true
        }
    } else if (position === "left") {
        if (px >= tp && y <= cz) {
            nextPos = "top"; enteredFar = false
        } else if (px >= tp && (y + ph) >= (sh - cz)) {
            nextPos = "bottom"; enteredFar = false
        }
    } else if (position === "top") {
        if (py >= tp && x <= cz) {
            nextPos = "left"; enteredFar = false
        } else if (py >= tp && (x + pw) >= (sw - cz)) {
            nextPos = "right"; enteredFar = false
        }
    } else if (position === "bottom") {
        if (py <= -tp && x <= cz) {
            nextPos = "left"; enteredFar = true
        } else if (py <= -tp && (x + pw) >= (sw - cz)) {
            nextPos = "right"; enteredFar = true
        }
    }

    if (nextPos === "")
        return null

    var nextEdgeVert = isEdgeVertical(nextPos)
    var nextParallel = (nextEdgeVert === barVert)
    var nextGrowRev = nextParallel ? enteredFar : false
    var nextAnchorAtEnd = isAnchorAtEnd(nextPos, orient, nextGrowRev)
    var nextPinFar = nextAnchorAtEnd && nextParallel

    var nextEdgeLen = nextEdgeVert ? sh : sw
    var nextAlongSpan = nextEdgeVert ? ph : pw
    var startAtCorner = enteredFar ? Math.max(0, nextEdgeLen - nextAlongSpan - 8) : 8
    var nextOffset = Math.round(nextPinFar ? (startAtCorner + nextAlongSpan) : startAtCorner)

    return {
        position: nextPos,
        orientation: orient,
        growReverse: nextGrowRev,
        edgeOffset: nextOffset
    }
}

// Pick a default position for a newly added launcher that avoids piling on existing ones.
function pickNewPlacement(existingItems, screenName) {
    var used = {}
    var countOnEdge = { left: 0, right: 0, top: 0, bottom: 0 }
    if (Array.isArray(existingItems)) {
        for (var i = 0; i < existingItems.length; i++) {
            var it = existingItems[i]
            if (!it)
                continue
            if (screenName && it.screen && it.screen !== screenName)
                continue
            used[it.position] = true
            if (countOnEdge[it.position] !== undefined)
                countOnEdge[it.position]++
        }
    }
    var order = ["left", "right", "top", "bottom"]
    for (var j = 0; j < order.length; j++) {
        if (!used[order[j]])
            return { position: order[j], orientation: defaultOrientation(order[j]), edgeOffset: -1 }
    }
    // All four edges have at least one launcher: pick the least crowded and stagger offset.
    var bestPos = "left"
    var minC = countOnEdge.left
    for (var k = 1; k < order.length; k++) {
        if (countOnEdge[order[k]] < minC) {
            minC = countOnEdge[order[k]]
            bestPos = order[k]
        }
    }
    return { position: bestPos, orientation: defaultOrientation(bestPos), edgeOffset: 80 + minC * 120 }
}

// ===== App / Window Class Matching =====

function normClassKey(s) {
    return String(s === undefined || s === null ? "" : s)
        .toLowerCase()
        .replace(/\.desktop$/i, "")
        .trim()
}

function classTokens(raw) {
    var k = normClassKey(raw)
    if (k === "")
        return []
    var out = [k]
    var parts = k.split(".")
    if (parts.length > 1) {
        var tail = parts[parts.length - 1]
        if (tail !== "" && out.indexOf(tail) < 0)
            out.push(tail)
    }
    var compact = k.replace(/[\s_-]+/g, "")
    if (compact !== "" && out.indexOf(compact) < 0)
        out.push(compact)
    return out
}

function appTokens(app) {
    if (!app || typeof app !== "object")
        return []
    var out = []
    var fields = [app.wmClass, app.id, app.name]
    for (var i = 0; i < fields.length; i++) {
        var toks = classTokens(fields[i])
        for (var j = 0; j < toks.length; j++) {
            if (out.indexOf(toks[j]) < 0)
                out.push(toks[j])
        }
    }
    return out
}

// Returns true when Hyprland window class `windowClass` (or resolved desktop entry id)
// corresponds to launcher entry `app`.
function matchesApp(windowClass, app, resolvedDesktopId) {
    if (!app || typeof app !== "object")
        return false
    var winToks = classTokens(windowClass)
    if (resolvedDesktopId) {
        var extra = classTokens(resolvedDesktopId)
        for (var e = 0; e < extra.length; e++) {
            if (winToks.indexOf(extra[e]) < 0)
                winToks.push(extra[e])
        }
    }
    if (winToks.length === 0)
        return false
    var aToks = appTokens(app)
    for (var i = 0; i < winToks.length; i++) {
        if (winToks[i].length < 2)
            continue
        if (aToks.indexOf(winToks[i]) >= 0)
            return true
    }
    return false
}
