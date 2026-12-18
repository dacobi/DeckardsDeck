.pragma library

// Pure JS helpers for the built-in Workspace Clip widget
// (modules/sekai/clip/WorkspaceClip.qml & services/ClipService.qml),
// kept free of QML/Quickshell so unit tests can run directly under Node.

var CORNERS = ["top-left", "top-right", "bottom-left", "bottom-right"]
var POSITIONS = ["left", "right", "top", "bottom"]
var ORIENTATIONS = ["vertical", "horizontal"]
var STYLES = ["float", "bar", "capsule", "transparent"]
var HIDE_MODES = ["off", "auto", "smart"]

var MIN_ICON_SIZE = 24
var MAX_ICON_SIZE = 64
var DEFAULT_ICON_SIZE = 36

var MIN_SHRINK_HOVER_MS = 0
var MAX_SHRINK_HOVER_MS = 5000
var DEFAULT_SHRINK_HOVER_MS = 0

var MIN_SHRINK_STAY_MS = 400
var MAX_SHRINK_STAY_MS = 10000
var DEFAULT_SHRINK_STAY_MS = 2000

var MIN_HIDE_HOVER_MS = 0
var MAX_HIDE_HOVER_MS = 2000
var DEFAULT_HIDE_HOVER_MS = 0

var MIN_HIDE_DELAY_MS = 400
var MAX_HIDE_DELAY_MS = 10000
var DEFAULT_HIDE_DELAY_MS = 2000

var MIN_IDLE_FADE_DELAY_MS = 0
var MAX_IDLE_FADE_DELAY_MS = 30000
var DEFAULT_IDLE_FADE_DELAY_MS = 3000

var MIN_IDLE_FADE_TRANSPARENCY = 0
var MAX_IDLE_FADE_TRANSPARENCY = 100
var DEFAULT_IDLE_FADE_TRANSPARENCY = 65

var DEFAULT_BREAK_LOOSE_PX = 42
var DEFAULT_TRIANGLE_HIT_RATIO = 0.56
var DEFAULT_TRIANGLE_HIT_SLOP_PX = 3.0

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

function isEdgeVertical(position) {
    return position === "left" || position === "right"
}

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

// Determines which end of the Clip holds the square Anchor:
// - Perpendicular to docked edge: anchor sits against the screen border.
// - Parallel to docked edge: growReverse=true flips anchor to the far end
//   (bottom for Left/Right+Vertical -> grows Up; right for Top/Bottom+Horizontal -> grows Left).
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

// Computes per-edge tiled-window outer visual insets in design pixels from
// Hyprland's monitor reserved array `[left, top, right, bottom]` (in physical px),
// Hyprland's `general:gaps_out` (in physical px), and the monitor's `uiScale`.
// When `reserved` is unavailable, falls back to `fallbackBarPos` + `fallbackBarReserved`
// (already in design px).
function windowEdgeInsets(reserved, gapsOutPx, uiScale, fallbackBarPos, fallbackBarReserved) {
    var sc = Math.max(0.25, num(uiScale, 1))
    var gap = Math.max(0, num(gapsOutPx, 14)) / sc
    if (reserved && reserved.length >= 4) {
        return {
            left: Math.max(0, num(reserved[0], 0)) / sc + gap,
            top: Math.max(0, num(reserved[1], 0)) / sc + gap,
            right: Math.max(0, num(reserved[2], 0)) / sc + gap,
            bottom: Math.max(0, num(reserved[3], 0)) / sc + gap
        }
    }
    var bp = pick(POSITIONS, fallbackBarPos, "top")
    var br = Math.max(0, num(fallbackBarReserved, 0))
    return {
        left: (bp === "left" ? br : 0) + gap,
        top: (bp === "top" ? br : 0) + gap,
        right: (bp === "right" ? br : 0) + gap,
        bottom: (bp === "bottom" ? br : 0) + gap
    }
}

// Computes how many physical pixels Wayland layer-shell already inset a
// PanelWindow on each edge when ExclusionMode.Normal shrinks the window
// relative to the full monitor (e.g. a top Bar's 44px exclusive zone pushing
// a left/right Clip window down to y = scr.y + 44, h = fullH - 44).
function compositorWindowInsets(fullW, fullH, winW, winH, reserved, fallbackBarPos, fallbackBarReservedPx) {
    var fw = Math.max(1, num(fullW, 1920))
    var fh = Math.max(1, num(fullH, 1080))
    var aw = num(winW, 0) > 0 ? num(winW, fw) : fw
    var ah = num(winH, 0) > 0 ? num(winH, fh) : fh
    var dw = Math.max(0, fw - aw)
    var dh = Math.max(0, fh - ah)

    var bp = pick(POSITIONS, fallbackBarPos, "top")
    var br = Math.max(0, num(fallbackBarReservedPx, 0))
    var hasRes = reserved && reserved.length >= 4
    var resL = hasRes ? Math.max(0, num(reserved[0], 0)) : (bp === "left" ? br : 0)
    var resT = hasRes ? Math.max(0, num(reserved[1], 0)) : (bp === "top" ? br : 0)
    var resR = hasRes ? Math.max(0, num(reserved[2], 0)) : (bp === "right" ? br : 0)
    var resB = hasRes ? Math.max(0, num(reserved[3], 0)) : (bp === "bottom" ? br : 0)

    var cL = Math.min(dw, resL)
    var cR = Math.min(Math.max(0, dw - cL), resR)
    if (cL + cR < dw) {
        if (bp === "right")
            cR += (dw - cL - cR)
        else
            cL += (dw - cL - cR)
    }

    var cT = Math.min(dh, resT)
    var cB = Math.min(Math.max(0, dh - cT), resB)
    if (cT + cB < dh) {
        if (bp === "bottom")
            cB += (dh - cT - cB)
        else
            cT += (dh - cT - cB)
    }

    return { left: cL, top: cT, right: cR, bottom: cB }
}

// Same as windowEdgeInsets, subtracting compositor-applied PanelWindow insets
// so window-local coordinates align flush with tiled windows whether
// reserveSpace (ExclusionMode.Normal) is on or off.
function localWindowEdgeInsets(reserved, gapsOutPx, uiScale, compInsetPx, fallbackBarPos, fallbackBarReserved) {
    var sc = Math.max(0.25, num(uiScale, 1))
    var ci = (compInsetPx && typeof compInsetPx === "object")
        ? compInsetPx
        : { left: 0, top: 0, right: 0, bottom: 0 }
    var base = windowEdgeInsets(reserved, gapsOutPx, sc, fallbackBarPos, fallbackBarReserved)
    var gap = Math.max(0, num(gapsOutPx, 14)) / sc
    return {
        left: Math.max(gap, base.left - Math.max(0, num(ci.left, 0)) / sc),
        top: Math.max(gap, base.top - Math.max(0, num(ci.top, 0)) / sc),
        right: Math.max(gap, base.right - Math.max(0, num(ci.right, 0)) / sc),
        bottom: Math.max(gap, base.bottom - Math.max(0, num(ci.bottom, 0)) / sc)
    }
}

// Computes automatic edge, orientation, growth direction, and exact corner offset
// for a Clip placed in `corner` given the shell Bar's edge `barPosition`.
//
// Rules:
//   - Bar on top/bottom -> icons grow vertically:
//       top-left / top-right     -> left / right edge, vertical DOWN (growReverse = false)
//       bottom-left / bottom-right -> left / right edge, vertical UP (growReverse = true)
//   - Bar on left/right -> icons grow horizontally:
//       top-left / bottom-left   -> top / bottom edge, horizontal RIGHT (growReverse = false)
//       top-right / bottom-right -> top / bottom edge, horizontal LEFT (growReverse = true)
//
// `edgeInsets` (optional `{ left, top, right, bottom }`) overrides `barClearance` + `cornerMargin`
// so corner placement aligns directly with Hyprland tiled window edges.
function autoPlacementForCorner(corner, barPosition, screenW, screenH, barClearance, cornerMargin, edgeInsets) {
    var c = pick(CORNERS, corner, "top-right")
    var bar = pick(POSITIONS, barPosition, "top")
    var sw = Math.max(1, num(screenW, 1920))
    var sh = Math.max(1, num(screenH, 1080))
    var bc = Math.max(0, num(barClearance, 0))
    var m = Math.max(0, num(cornerMargin, 8))

    var hasInsets = edgeInsets && typeof edgeInsets === "object"
    var inLeft = hasInsets ? Math.max(0, num(edgeInsets.left, m)) : ((bar === "left" ? bc : 0) + m)
    var inTop = hasInsets ? Math.max(0, num(edgeInsets.top, m)) : ((bar === "top" ? bc : 0) + m)
    var inRight = hasInsets ? Math.max(0, num(edgeInsets.right, m)) : ((bar === "right" ? bc : 0) + m)
    var inBottom = hasInsets ? Math.max(0, num(edgeInsets.bottom, m)) : ((bar === "bottom" ? bc : 0) + m)

    var isLeft = (c === "top-left" || c === "bottom-left")
    var isTop = (c === "top-left" || c === "top-right")

    if (bar === "top" || bar === "bottom") {
        var posV = isLeft ? "left" : "right"
        var growRevV = !isTop
        var topStart = inTop
        var botEnd = Math.max(topStart, sh - inBottom)
        return {
            corner: c,
            position: posV,
            orientation: "vertical",
            growReverse: growRevV,
            edgeOffset: Math.round(isTop ? topStart : botEnd)
        }
    }

    var posH = isTop ? "top" : "bottom"
    var growRevH = !isLeft
    var leftStart = inLeft
    var rightEnd = Math.max(leftStart, sw - inRight)
    return {
        corner: c,
        position: posH,
        orientation: "horizontal",
        growReverse: growRevH,
        edgeOffset: Math.round(isLeft ? leftStart : rightEnd)
    }
}

// Clamp a Clip's offset along its docked edge while respecting Bar clearance on perpendicular ends.
function clampEdgeOffset(offset, pillLen, edgeLen, minPad, maxPad) {
    var eLen = Math.max(0, num(edgeLen, 0))
    var pLen = Math.max(0, num(pillLen, 0))
    var lo = Math.max(0, num(minPad, 0))
    var hi = Math.max(lo, eLen - pLen - Math.max(0, num(maxPad, 0)))
    if (num(offset, -1) < 0)
        return Math.round((lo + hi) / 2)
    return Math.round(clamp(offset, lo, hi))
}

// Returns true when dragging perpendicular away from the docked wall exceeds `threshold`,
// detaching the Clip from its wall so it can be dragged freely toward another corner.
function shouldBreakLoose(position, rawX, rawY, edgeFixedX, edgeFixedY, threshold) {
    var t = Math.max(8, num(threshold, DEFAULT_BREAK_LOOSE_PX))
    var rx = num(rawX, 0)
    var ry = num(rawY, 0)
    var fx = num(edgeFixedX, 0)
    var fy = num(edgeFixedY, 0)
    if (position === "left")
        return (rx - fx) >= t
    if (position === "right")
        return (fx - rx) >= t
    if (position === "top")
        return (ry - fy) >= t
    if (position === "bottom")
        return (fy - ry) >= t
    return false
}

// Detects whether a freely dragged Clip (given its anchor center in design coords)
// is inside one of the four corner snap zones. Returns corner id or "" if in open space.
function detectCornerSnap(centerX, centerY, screenW, screenH, snapRadius) {
    var sw = Math.max(1, num(screenW, 1920))
    var sh = Math.max(1, num(screenH, 1080))
    var cx = num(centerX, sw / 2)
    var cy = num(centerY, sh / 2)
    var rad = num(snapRadius, Math.min(200, Math.max(110, Math.min(sw, sh) * 0.22)))

    var targets = [
        { id: "top-left", x: 0, y: 0 },
        { id: "top-right", x: sw, y: 0 },
        { id: "bottom-left", x: 0, y: sh },
        { id: "bottom-right", x: sw, y: sh }
    ]

    var best = ""
    var bestDist = rad + 1
    for (var i = 0; i < targets.length; i++) {
        var dx = cx - targets[i].x
        var dy = cy - targets[i].y
        var d = Math.sqrt(dx * dx + dy * dy)
        if (d <= rad && d < bestDist) {
            bestDist = d
            best = targets[i].id
        }
    }
    return best
}

// Shared geometry & normalized hit-test metrics for the square Clip Anchor's
// Next (top-left) and Previous (bottom-right) corner triangles so painting
// and pointer hit-testing stay locked together at every Anchor size.
function anchorTriangleMetrics(size) {
    var s = Math.max(16, num(size, 56))
    var pad = Math.max(5, Math.round(s * 0.095))
    var leg = Math.max(11, Math.round((s - pad * 2) * 0.40))
    var slop = DEFAULT_TRIANGLE_HIT_SLOP_PX
    return {
        pad: pad,
        leg: leg,
        // Hypotenuse x + y = (2*pad + leg) / s plus a magnetic edge halo
        hitHyp: clamp((2 * pad + leg + slop) / s, 0.48, 0.66),
        // Leg extent along the outer edges so tips stay responsive without
        // encroaching on the opposite chamfered corners
        hitLeg: clamp((pad + leg + slop) / s, 0.40, 0.58)
    }
}

// Exact normalized hit-test inside the square Clip Anchor (nx, ny in [0..1]).
// Returns:
//   "next"   -> top-left triangular button
//   "prev"   -> bottom-right triangular button
//   "center" -> anchor body (click-to-toggle open/close)
function anchorHitZone(nx, ny, hitRatio, legRatio) {
    var hypLim = clamp(num(hitRatio, DEFAULT_TRIANGLE_HIT_RATIO), 0.2, 0.68)
    var legLim = (legRatio === undefined || legRatio === null)
        ? hypLim
        : clamp(num(legRatio, hypLim), 0.2, 0.68)
    var x = num(nx, 0.5)
    var y = num(ny, 0.5)
    if (x < 0 || x > 1 || y < 0 || y > 1)
        return "center"
    // Top-left corner triangle: (0, 0) -- (legLim, 0) -- (0, legLim) clipped by x + y <= hypLim
    if (x <= legLim && y <= legLim && (x + y) <= hypLim)
        return "next"
    // Bottom-right corner triangle: mirrored at (1, 1)
    if (x >= (1 - legLim) && y >= (1 - legLim) && ((1 - x) + (1 - y)) <= hypLim)
        return "prev"
    return "center"
}

function defaults(screenName, defaultCorner, barPosition, globalOpts) {
    var corner = pick(CORNERS, defaultCorner, "top-right")
    var placed = autoPlacementForCorner(corner, barPosition, 1920, 1080, 0)
    var g = (globalOpts && typeof globalOpts === "object") ? globalOpts : {}
    return {
        screen: String(screenName || ""),
        corner: placed.corner,
        position: placed.position,
        orientation: placed.orientation,
        growReverse: placed.growReverse,
        edgeOffset: -1,
        scale: 0,
        customPlaced: false,
        iconSize: Math.round(clamp(num(g.iconSize, DEFAULT_ICON_SIZE), MIN_ICON_SIZE, MAX_ICON_SIZE)),
        style: pick(STYLES, g.style, "float"),
        hideMode: pick(HIDE_MODES, g.hideMode, "off"),
        hideHoverDelayMs: Math.round(clamp(num(g.hideHoverDelayMs, DEFAULT_HIDE_HOVER_MS), MIN_HIDE_HOVER_MS, MAX_HIDE_HOVER_MS)),
        hideDelayMs: Math.round(clamp(num(g.hideDelayMs, DEFAULT_HIDE_DELAY_MS), MIN_HIDE_DELAY_MS, MAX_HIDE_DELAY_MS)),
        idleFade: g.idleFade === true,
        idleFadeDelayMs: Math.round(clamp(num(g.idleFadeDelayMs, DEFAULT_IDLE_FADE_DELAY_MS), MIN_IDLE_FADE_DELAY_MS, MAX_IDLE_FADE_DELAY_MS)),
        idleFadeTransparency: Math.round(clamp(num(g.idleFadeTransparency, DEFAULT_IDLE_FADE_TRANSPARENCY), MIN_IDLE_FADE_TRANSPARENCY, MAX_IDLE_FADE_TRANSPARENCY)),
        alwaysOnTop: g.alwaysOnTop !== undefined ? (g.alwaysOnTop === true) : true,
        reserveSpace: g.reserveSpace === true,
        autoShrink: g.autoShrink === true,
        shrinkHoverOpen: g.shrinkHoverOpen !== undefined ? (g.shrinkHoverOpen === true) : true,
        shrinkHoverDelayMs: Math.round(clamp(num(g.shrinkHoverDelayMs, DEFAULT_SHRINK_HOVER_MS), MIN_SHRINK_HOVER_MS, MAX_SHRINK_HOVER_MS)),
        shrinkStayMs: Math.round(clamp(num(g.shrinkStayMs, DEFAULT_SHRINK_STAY_MS), MIN_SHRINK_STAY_MS, MAX_SHRINK_STAY_MS)),
        collapsed: false
    }
}

function normalize(raw, screenName, defaultCorner, barPosition, globalOpts) {
    var d = defaults(screenName, defaultCorner, barPosition, globalOpts)
    if (!raw || typeof raw !== "object")
        return d

    var corner = pick(CORNERS, raw.corner, d.corner)
    var custom = raw.customPlaced === true
    var autoPlaced = autoPlacementForCorner(corner, barPosition, 1920, 1080, 0)

    var pos = custom ? pick(POSITIONS, raw.position, autoPlaced.position) : autoPlaced.position
    var orient = custom ? pick(ORIENTATIONS, raw.orientation, autoPlaced.orientation) : autoPlaced.orientation
    var growRev = custom ? (raw.growReverse === true) : autoPlaced.growReverse
    var edgeOff = custom ? num(raw.edgeOffset, -1) : -1

    var hideMode = pick(HIDE_MODES, raw.hideMode, d.hideMode)
    var reserve = raw.reserveSpace === true && hideMode === "off"
    var alwaysOnTop = reserve ? true : (raw.alwaysOnTop !== undefined ? raw.alwaysOnTop === true : d.alwaysOnTop)

    return {
        screen: String(raw.screen || d.screen),
        corner: corner,
        position: pos,
        orientation: orient,
        growReverse: growRev,
        edgeOffset: edgeOff,
        scale: Math.max(0, num(raw.scale, 0)),
        customPlaced: custom,
        iconSize: Math.round(clamp(num(raw.iconSize, d.iconSize), MIN_ICON_SIZE, MAX_ICON_SIZE)),
        style: pick(STYLES, raw.style, d.style),
        hideMode: hideMode,
        hideHoverDelayMs: Math.round(clamp(num(raw.hideHoverDelayMs, d.hideHoverDelayMs), MIN_HIDE_HOVER_MS, MAX_HIDE_HOVER_MS)),
        hideDelayMs: Math.round(clamp(num(raw.hideDelayMs, d.hideDelayMs), MIN_HIDE_DELAY_MS, MAX_HIDE_DELAY_MS)),
        idleFade: raw.idleFade !== undefined ? raw.idleFade === true : d.idleFade,
        idleFadeDelayMs: Math.round(clamp(num(raw.idleFadeDelayMs, d.idleFadeDelayMs), MIN_IDLE_FADE_DELAY_MS, MAX_IDLE_FADE_DELAY_MS)),
        idleFadeTransparency: Math.round(clamp(num(raw.idleFadeTransparency, d.idleFadeTransparency), MIN_IDLE_FADE_TRANSPARENCY, MAX_IDLE_FADE_TRANSPARENCY)),
        alwaysOnTop: alwaysOnTop,
        reserveSpace: reserve,
        autoShrink: raw.autoShrink !== undefined ? raw.autoShrink === true : d.autoShrink,
        shrinkHoverOpen: raw.shrinkHoverOpen !== undefined ? raw.shrinkHoverOpen === true : d.shrinkHoverOpen,
        shrinkHoverDelayMs: Math.round(clamp(num(raw.shrinkHoverDelayMs, d.shrinkHoverDelayMs), MIN_SHRINK_HOVER_MS, MAX_SHRINK_HOVER_MS)),
        shrinkStayMs: Math.round(clamp(num(raw.shrinkStayMs, d.shrinkStayMs), MIN_SHRINK_STAY_MS, MAX_SHRINK_STAY_MS)),
        collapsed: raw.collapsed === true
    }
}
