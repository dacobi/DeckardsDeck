import Quickshell
import Quickshell.Io
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// A small hover tag for a bar module: dark rounded label that opens towards
// the inside of the screen, whichever edge the bar is on.
//
//   BarTip { shown: area.containsMouse; text: "12 updates"; barPosition: "top" }
//
// Declare it as a child of the module (the module's own box is what it hangs
// off), exactly as before.
//
// The tag is its OWN small window (a PopupWindow), not a picture inside the bar's
// window. Why: the bar's window is only the strip plus ~24 px of room (Bar.qml
// `compactWindow`, kept small so Hyprland does not re-composite the whole
// screen for every frame the bar draws), so anything drawn inside it that is
// wider or taller than that room was cut off at the window's edge. A popup is
// a separate surface: it can be any size and sit anywhere on screen, and the
// bar's window does not change at all. It is click-through (empty mask), so it
// never steals the hover from the pill under it.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property bool shown: false
    // Bind to the module's MouseArea.pressed: the tag is for hovering only, so any press
    // (click, right-click, middle-click) puts it away, and it stays away until the pointer
    // has left the module and come back.
    property bool pressed: false
    property string text: ""
    property string barPosition: "top"

    readonly property Item host: parent

    // The bar's PanelWindow this module lives in (null until it is on screen).
    readonly property var barWindow: QsWindow.window
    readonly property real uiScale: root.barWindow && root.barWindow.uiScale ? root.barWindow.uiScale : 1

    // Gap between the module and the tag, in design pixels. (Bigger = the tag sits
    // further from the pill. It is empty room inside the tag's own window, so it
    // never needs the bar's window to be any bigger.)
    readonly property real gap: 10
    readonly property real gapPx: Math.round(root.gap * root.uiScale)
    readonly property bool facingVertical: root.barPosition === "left" || root.barPosition === "right"


    // `shown` comes from a MouseArea's containsMouse, and that can stay true after the
    // pointer has really left (a press that opens a popup / focus grab moves the pointer
    // to another surface, and the bar never gets the hover-leave). The tag is its own
    // window, so it then stays up until the shell is restarted. So while the tag is up
    // the real cursor position is asked of Hyprland and checked against the module's box;
    // the moment the pointer is outside it, the tag goes. Coming back brings it back.
    // (If hyprctl is unavailable the answer is never read and `shown` rules, as before.)
    property bool pointerOver: true
    property bool dismissed: false
    readonly property bool isBarWin: root.barWindow !== null && root.barWindow.barPosition !== undefined
    readonly property bool probeHovered: root.isBarWin && root.host !== null
        && typeof root.barWindow.hoverProbeContains === "function"
        && root.barWindow.hoverProbeContains(root.host)
    readonly property bool effectiveShown: root.shown || (root.isBarWin && (moveTracker.hovered || root.probeHovered))
    readonly property bool pointerActive: root.effectiveShown && root.pointerOver
    readonly property bool wantVisible: root.effectiveShown && root.pointerOver && !root.dismissed && root.text !== ""
    property bool lingering: false
    property bool snapOut: false

    Timer {
        id: lingerTimer
        interval: 350
        repeat: false
        onTriggered: root.lingering = false
    }

    onProbeHoveredChanged: {
        if (root.probeHovered) {
            root.dismissed = false
            root.pointerOver = true
        }
    }

    onWantVisibleChanged: {
        if (root.wantVisible) {
            root.snapOut = false
            lingerTimer.stop()
            root.lingering = true
            PopupHandoff.claimTip(root)
        } else if (root.dismissed || root.text === "") {
            lingerTimer.stop()
            root.lingering = false
        } else if (root.lingering) {
            lingerTimer.restart()
        }
    }

    Connections {
        target: PopupHandoff
        function onTipSerialChanged() {
            if (PopupHandoff.activeTip !== root && (root.lingering || root.fade > 0)) {
                root.snapOut = true
                lingerTimer.stop()
                root.lingering = false
                Qt.callLater(() => root.snapOut = false)
            }
        }
    }

    onEffectiveShownChanged: {
        if (effectiveShown) {
            root.pointerOver = true   // a fresh hover: the pointer is on the module
        } else {
            root.dismissed = false    // a real leave (or overlay opened): next hover shows it again
            root.lastMoveX = -99999
            root.lastMoveY = -99999
        }
    }

    onPressedChanged: {
        if (pressed)
            root.dismissed = true
    }

    // Once the cursor has been seen outside the module, a press-dismissal is over too:
    // coming back is a new hover (this is what lets a stale `shown` recover).
    onPointerOverChanged: {
        if (!pointerOver) {
            root.dismissed = false
            if (root.probeHovered && root.barWindow && typeof root.barWindow.clearHoverProbe === "function")
                root.barWindow.clearHoverProbe()
        }
    }

    function checkPointer(raw) {
        if (!root.effectiveShown || !root.host)
            return
        let p
        try {
            p = JSON.parse(raw)
        } catch (e) {
            return
        }
        const win = root.barWindow
        const scr = win ? win.screen : null
        if (!scr || p.x === undefined || p.y === undefined)
            return
        // Hyprland gives the cursor in layout coordinates. Account for both
        // edge-anchored windows (bottom/right) and compositor-applied exclusive
        // zone offsets (e.g. a top Bar shifting a left/right ExclusionMode.Normal
        // PanelWindow down by `windowOffsetY`), WITHOUT shifting the Top/Left Bar itself.
        let ox = scr.x
        let oy = scr.y
        if (win.windowOffsetX !== undefined && win.windowOffsetY !== undefined) {
            ox += Number(win.windowOffsetX) || 0
            oy += Number(win.windowOffsetY) || 0
        } else {
            if (root.barPosition === "right")
                ox += Math.max(0, scr.width - win.width)
            else if (root.barPosition !== "left" && win.width < scr.width && BarPositionService.position === "left")
                ox += Math.min(scr.width - win.width, Math.round(BarPositionService.reserved * root.uiScale))

            if (root.barPosition === "bottom")
                oy += Math.max(0, scr.height - win.height)
            else if (root.barPosition !== "top" && win.height < scr.height && BarPositionService.position === "top")
                oy += Math.min(scr.height - win.height, Math.round(BarPositionService.reserved * root.uiScale))
        }
        const a = root.host.mapToItem(null, 0, 0)
        const b = root.host.mapToItem(null, root.host.width, root.host.height)
        const m = 2
        const inside = p.x >= ox + a.x - m && p.x <= ox + b.x + m
                    && p.y >= oy + a.y - m && p.y <= oy + b.y + m
        // The module's own hover area only gets moves while the pointer really is on it,
        // so a move a moment ago beats this guess (which can be off by a pixel or two, or
        // read just before the pointer arrived): the tag is never taken away from a
        // pointer that is visibly moving over the module.
        root.pointerOver = inside || (Date.now() - root.lastMove < 350)
    }

    // When the pointer last moved over the module. Attached directly to `root.host`
    // (NOT inside a sibling Item stacked above the module's MouseArea) so Qt Quick
    // delivers hover events to both this HoverHandler and the module's MouseArea.
    // Ignores stationary synthetic enter/motion events (e.g. when a PopupWindow unmaps)
    // so a stationary pointer can never trigger an infinite fade-in/out blink loop.
    property double lastMove: 0
    property real lastMoveX: -99999
    property real lastMoveY: -99999

    HoverHandler {
        id: moveTracker
        parent: root.host
        onHoveredChanged: {
            if (!hovered)
                root.dismissed = false
        }
        onPointChanged: {
            const px = point.position.x
            const py = point.position.y
            if (Math.abs(px - root.lastMoveX) >= 1 || Math.abs(py - root.lastMoveY) >= 1) {
                root.lastMoveX = px
                root.lastMoveY = py
                root.lastMove = Date.now()
            }
        }
    }

    Timer {
        interval: root.pointerOver ? 70 : 220
        repeat: true
        running: root.effectiveShown && root.text !== ""
        onTriggered: {
            if (!cursorProbe.running)
                cursorProbe.running = true
        }
    }

    Process {
        id: cursorProbe
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: root.checkPointer(text)
        }
    }

    // Fades in and out cleanly; lingers 350ms after hover leaves unless another pill
    // claims the active tooltip (which snaps this one away in 0ms with zero overlap).
    property real fade: (root.wantVisible || root.lingering) && !root.dismissed && root.text !== "" ? 1 : 0
    Behavior on fade {
        enabled: !root.snapOut
        NumberAnimation { duration: 120 }
    }

    // The module's box in the bar window's real pixels (mapToItem folds in the
    // ScaleHost scale). The tag is centred on the middle of the side that faces the
    // inside of the screen. `void root.effectiveShown` re-reads it each time the tag is about
    // to show, because the module can have moved since the last time.
    readonly property rect hostRect: {
        void root.effectiveShown
        void root.text
        if (!root.host)
            return Qt.rect(0, 0, 0, 0)
        const a = root.host.mapToItem(null, 0, 0)
        const b = root.host.mapToItem(null, root.host.width, root.host.height)
        return Qt.rect(Math.round(a.x), Math.round(a.y), Math.round(b.x - a.x), Math.round(b.y - a.y))
    }

    PopupWindow {
        id: popup
        visible: root.fade > 0.01 && root.barWindow !== null && root.text !== ""

        anchor.window: root.barWindow
        anchor.rect: root.hostRect
        // Centred on the module's side that faces the inside of the screen.
        anchor.edges: root.barPosition === "bottom" ? Edges.Top
                    : (root.barPosition === "left" ? Edges.Right
                    : (root.barPosition === "right" ? Edges.Left : Edges.Bottom))
        anchor.gravity: anchor.edges
        // Near a screen corner it slides along the edge instead of running off.
        anchor.adjustment: PopupAdjustment.Slide

        // The window is the label plus the gap, on the side that faces the pill.
        implicitWidth: Math.ceil((label.implicitWidth + 16) * root.uiScale) + (root.facingVertical ? root.gapPx : 0)
        implicitHeight: Math.ceil((label.implicitHeight + 10) * root.uiScale) + (root.facingVertical ? 0 : root.gapPx)
        color: "transparent"

        // Click-through: an empty region takes no input.
        mask: Region {}

        ScaleHost {
            anchors.fill: parent
            factor: root.uiScale
            opacity: root.fade

            Item {
                // Pushed away from the pill by the gap (top bar: down; bottom bar: stays
                // at the top of the window; left bar: right; right bar: stays left).
                x: root.barPosition === "left" ? root.gap : 0
                y: root.barPosition === "top" ? root.gap : 0
                width: label.implicitWidth + 16
                height: label.implicitHeight + 10

                CyberBox {
                    visible: mt.edgy
                    anchors.fill: parent
                    cutTR: 6
                    cutBL: 5
                    fillColor: Qt.alpha(mt.hudSurface, 0.94)
                    borderWidth: 1.4
                    borderColor: mt.hudBorder
                }

                Rectangle {
                    visible: !mt.edgy
                    anchors.fill: parent
                    radius: 8
                    color: mt.colBorder
                }

                Text {
                    id: label
                    anchors.centerIn: parent
                    text: root.text
                    color: mt.edgy ? mt.ink : mt.textWhite
                    font.family: mt.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
