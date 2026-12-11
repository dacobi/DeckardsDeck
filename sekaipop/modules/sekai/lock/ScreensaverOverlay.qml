import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.services
import qs.modules.common

// Full-screen Matrix rain screensaver overlay (one per monitor).
// Shares live MatrixRainMath state per monitor with LockMatrixSurface so that
// when Idle & sleep's lock timer fires and WlSessionLock engages, the rain
// continues seamlessly without flickering or resetting.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    readonly property bool activeSaver: LockState.phase === "screensaver"
    visible: win.activeSaver || LockState.screensaverHolding
    color: "#030604"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sekaipop-screensaver"
    WlrLayershell.keyboardFocus: win.activeSaver ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property real uiScale: ShellScale.forScreen(win.modelData)
    readonly property string screenName: win.modelData ? win.modelData.name : ""

    // Ignore initial pointer placement events right as the overlay maps so
    // starting the screensaver doesn't instantly self-dismiss.
    property bool armed: false
    property bool hasOrigin: false
    property real originX: 0
    property real originY: 0

    Timer {
        id: armTimer
        interval: 400
        onTriggered: win.armed = true
    }

    onActiveSaverChanged: {
        win.armed = false
        win.hasOrigin = false
        if (win.activeSaver) {
            armTimer.restart()
            keyCatcher.forceActiveFocus()
        } else {
            armTimer.stop()
        }
    }

    MatrixRainCanvas {
        anchors.fill: parent
        screenName: win.screenName
        uiScale: win.uiScale
        running: win.visible
        // Once locked, LockMatrixSurface owns stepping the shared screen state.
        stepOwner: win.activeSaver
    }

    FocusScope {
        id: keyCatcher
        anchors.fill: parent
        focus: win.activeSaver

        Keys.onPressed: event => {
            if (win.activeSaver && win.armed) {
                event.accepted = true
                LockState.stopScreensaver()
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: win.activeSaver
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor

        onPositionChanged: mouse => {
            if (!win.activeSaver || !win.armed)
                return
            if (!win.hasOrigin) {
                win.hasOrigin = true
                win.originX = mouse.x
                win.originY = mouse.y
                return
            }
            if (Math.hypot(mouse.x - win.originX, mouse.y - win.originY) > 8)
                LockState.stopScreensaver()
        }

        onPressed: {
            if (win.activeSaver && win.armed)
                LockState.stopScreensaver()
        }

        onWheel: {
            if (win.activeSaver && win.armed)
                LockState.stopScreensaver()
        }
    }
}
