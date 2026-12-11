import QtQuick
import qs.modules.common
import qs.services
import "../../common/functions/MatrixRainMath.js" as MRM

// High-FPS Matrix rain renderer with unlock-window incineration physics.
// Shares per-monitor column & ember state through MatrixRainMath (.pragma library)
// so ScreensaverOverlay, LockMatrixSurface, and LockRing's unlock texture stay
// 100% continuous with zero flicker or rain reset on hand-off.
Item {
    id: root

    property string screenName: ""
    property real uiScale: 1
    // "green" (classic #00FF41) | "theme" (active Deckard's Deck accent)
    property string colorMode: SettingsService.get("screensaver.color") || "green"
    // When active, characters touching the top edge incinerate into embers and
    // zero glyphs are drawn over or below this rectangle.
    property var avoidRect: ({ active: false, x: 0, y: 0, w: 0, h: 0 })
    // Animate & repaint while visible. Set `stepOwner: false` on secondary copies
    // (like LockRing's texture snapshot) so only one surface steps physics per monitor.
    property bool running: true
    property bool stepOwner: true

    readonly property int cellW: Math.max(14, Math.round(18 * root.uiScale))
    readonly property int cellH: Math.max(16, Math.round(21 * root.uiScale))
    readonly property int fontPx: Math.max(12, Math.round(16 * root.uiScale))
    readonly property var pal: MRM.paletteFor(root.colorMode, String(Theme.accentCyan))
    readonly property color primaryCol: Qt.color(root.pal.primary)

    Rectangle {
        anchors.fill: parent
        color: root.pal.bg
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative

        property var simState: null
        property double lastTickMs: 0

        function ensureState() {
            if (width < 16 || height < 16)
                return null
            const s = MRM.getState(root.screenName, width, height, root.cellW, root.cellH)
            canvas.simState = s
            return s
        }

        onWidthChanged: {
            ensureState()
            requestPaint()
        }
        onHeightChanged: {
            ensureState()
            requestPaint()
        }

        onPaint: {
            const ctx = getContext("2d")
            const w = width
            const h = height
            if (w < 16 || h < 16)
                return
            const st = ensureState()
            if (!st)
                return

            ctx.fillStyle = root.pal.bg
            ctx.fillRect(0, 0, w, h)

            const avoid = root.avoidRect
            const avoidActive = !!(avoid && avoid.active && (Number(avoid.w) || 0) > 0 && (Number(avoid.h) || 0) > 0)
            const stopRow = avoidActive ? MRM.stopRowFor(avoid, st.cellH) : st.rowCount + 10
            const pc = root.primaryCol
            const pr = Math.round(pc.r * 255)
            const pg = Math.round(pc.g * 255)
            const pb = Math.round(pc.b * 255)

            ctx.font = "700 " + root.fontPx + "px \"" + Theme.monoFontFamily + "\", monospace"
            ctx.textAlign = "center"
            ctx.textBaseline = "top"

            for (let i = 0; i < st.cols.length; i++) {
                const col = st.cols[i]
                const blocked = avoidActive && MRM.columnOverlapsRect(col.x, st.cellW, avoid)
                const range = MRM.visibleCellRange(col, stopRow, blocked, st.rowCount)
                if (!range)
                    continue

                const cx = col.x + st.cellW * 0.5
                const charsLen = col.chars.length
                for (let row = range.minRow; row <= range.maxRow; row++) {
                    const distFromHead = range.headInt - row
                    const ch = col.chars[((row % charsLen) + charsLen) % charsLen]
                    const y = row * st.cellH

                    if (blocked && row === stopRow && col.searing > 0.08) {
                        // Searing contact glyph incinerating right on the unlock window's top edge
                        const heat = col.searing
                        ctx.fillStyle = heat > 0.65
                            ? root.pal.emberHot
                            : (heat > 0.35 ? root.pal.emberMid : root.pal.emberCool)
                        ctx.fillText(ch, cx, y)
                    } else if (distFromHead === 0) {
                        // Bright white-tinted Matrix lead glyph
                        ctx.fillStyle = root.pal.head
                        ctx.fillText(ch, cx, y)
                    } else {
                        const frac = 1.0 - (distFromHead / Math.max(1, col.trailLen))
                        const alpha = Math.max(0.05, Math.min(0.95, frac * frac * col.brightness))
                        ctx.fillStyle = "rgba(" + pr + "," + pg + "," + pb + "," + alpha.toFixed(3) + ")"
                        ctx.fillText(ch, cx, y)
                    }
                }
            }

            // Draw incineration embers & sparks along the unlock window edge
            if (st.embers.length > 0) {
                for (let eIdx = 0; eIdx < st.embers.length; eIdx++) {
                    const e = st.embers[eIdx]
                    const t = e.life / Math.max(0.01, e.maxLife)
                    const a = Math.max(0, 1.0 - t)
                    if (a <= 0.02)
                        continue
                    let colStr
                    if (t < 0.25)
                        colStr = "rgba(255,255,255," + a.toFixed(3) + ")"
                    else if (t < 0.62)
                        colStr = "rgba(255,176,0," + a.toFixed(3) + ")"
                    else
                        colStr = "rgba(255,42,85," + (a * 0.85).toFixed(3) + ")"

                    ctx.fillStyle = colStr
                    if (e.char && t < 0.55) {
                        ctx.fillText(e.char, e.x, e.y - root.fontPx * 0.5)
                    } else {
                        const sz = Math.max(1.2, e.size * (1.0 - t * 0.55))
                        ctx.fillRect(e.x - sz * 0.5, e.y - sz * 0.5, sz, sz)
                    }
                }
            }
        }
    }

    Timer {
        id: ticker
        interval: 33 // ~30 fps: silky Matrix rain with low GPU overhead across multi-monitor setups
        repeat: true
        running: root.running && canvas.width >= 16 && canvas.height >= 16
        onTriggered: {
            const now = Date.now()
            const dt = canvas.lastTickMs > 0 ? (now - canvas.lastTickMs) / 1000.0 : 0.033
            canvas.lastTickMs = now
            const st = canvas.ensureState()
            if (st && root.stepOwner)
                MRM.stepState(st, dt, root.avoidRect, now)
            canvas.requestPaint()
        }
    }

    onRunningChanged: {
        if (running) {
            canvas.lastTickMs = Date.now()
            canvas.ensureState()
            canvas.requestPaint()
        }
    }

    onVisibleChanged: {
        if (visible) {
            canvas.lastTickMs = Date.now()
            canvas.ensureState()
            canvas.requestPaint()
        }
    }

    Component.onCompleted: {
        canvas.ensureState()
        canvas.requestPaint()
    }
}
