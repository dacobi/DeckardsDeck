import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.services
import qs.modules.common

// Full-screen Matrix rain screensaver overlay (one per monitor).
// Shares live MatrixRainMath timing & seeds per monitor with LockMatrixSurface
// so that when Idle & sleep's lock timer fires and WlSessionLock engages, the
// rain continues seamlessly without flickering or resetting.
//
// When dismissed before locking, plays the same single-pass GPU expanding
// incineration circle directly inside this overlay (zero window swap), erupting
// from the center of the display holding the mouse cursor and sweeping across
// all monitors to reveal the live desktop underneath.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    readonly property bool activeSaver: LockState.phase === "screensaver"
    readonly property bool exitingSaver: LockState.phase === "screensaver_exiting"
    visible: win.activeSaver || win.exitingSaver || LockState.screensaverHolding
    // Transparent so the expanding incineration shockwave reveals the live desktop
    // inside the cleared circle; MatrixRainCanvas draws its own opaque backdrop
    // while activeSaver is running.
    color: "transparent"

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

    readonly property bool isPrimary: win.modelData === Quickshell.screens[0]
    readonly property real uiScale: ShellScale.forScreen(win.modelData)
    readonly property string screenName: win.modelData ? win.modelData.name : ""
    readonly property real screenX: win.modelData ? (Number(win.modelData.x) || 0) : 0
    readonly property real screenY: win.modelData ? (Number(win.modelData.y) || 0) : 0

    property real exitProgress: 0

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

    NumberAnimation {
        id: exitBlastAnim
        target: win
        property: "exitProgress"
        from: 0.0
        to: 1.0
        duration: LockState.unlockBlastMs
        easing.type: LockState.unlockEasingMode === "linear"
            ? Easing.Linear
            : (LockState.unlockEasingMode === "inOutCubic" ? Easing.InOutCubic : Easing.OutCubic)
        onFinished: {
            if (win.isPrimary && LockState.phase === "screensaver_exiting")
                LockState.finishScreensaverExit()
        }
    }

    onActiveSaverChanged: {
        win.armed = false
        win.hasOrigin = false
        if (win.activeSaver) {
            exitBlastAnim.stop()
            win.exitProgress = 0
            armTimer.restart()
            keyCatcher.forceActiveFocus()
        } else {
            armTimer.stop()
        }
    }

    onExitingSaverChanged: {
        if (win.exitingSaver) {
            win.exitProgress = 0
            exitBlastAnim.restart()
        } else {
            exitBlastAnim.stop()
            win.exitProgress = 0
        }
    }

    MatrixRainCanvas {
        anchors.fill: parent
        screenName: win.screenName
        uiScale: win.uiScale
        running: win.visible
        stepOwner: win.activeSaver || win.exitingSaver
        unlockActive: win.exitingSaver
        unlockCenterX: LockState.unlockOriginX - win.screenX
        unlockCenterY: LockState.unlockOriginY - win.screenY
        unlockRadius: LockState.unlockStartRadius
            + (LockState.unlockMaxRadius - LockState.unlockStartRadius) * win.exitProgress
    }

    FocusScope {
        id: keyCatcher
        anchors.fill: parent
        focus: win.activeSaver

        Keys.onPressed: event => {
            if (win.activeSaver && win.armed) {
                event.accepted = true
                LockState.stopScreensaver(LockState.screensaverCursorScreen || win.screenName)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: win.activeSaver
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor

        onEntered: {
            if (win.screenName !== "")
                LockState.screensaverCursorScreen = win.screenName
        }

        onPositionChanged: mouse => {
            if (win.screenName !== "")
                LockState.screensaverCursorScreen = win.screenName
            if (!win.activeSaver || !win.armed)
                return
            if (!win.hasOrigin) {
                win.hasOrigin = true
                win.originX = mouse.x
                win.originY = mouse.y
                return
            }
            if (Math.hypot(mouse.x - win.originX, mouse.y - win.originY) > 8)
                LockState.stopScreensaver(win.screenName)
        }

        onPressed: {
            if (win.activeSaver && win.armed)
                LockState.stopScreensaver(win.screenName)
        }

        onWheel: {
            if (win.activeSaver && win.armed)
                LockState.stopScreensaver(win.screenName)
        }
    }
}
