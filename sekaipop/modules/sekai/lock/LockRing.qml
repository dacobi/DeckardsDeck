import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.services
import qs.modules.common

// Full-screen transparent overlay (Overlay layer, one per monitor) that plays:
//   - locking:    crisp 350ms Matrix rain fade-in over the live desktop before
//                 WlSessionLock engages.
//   - locked:     sits mapped underneath WlSessionLockSurface (paused, 0% GPU)
//                 so there is zero desktop flash the instant WlSessionLock releases.
//   - unlocking:  single-pass 650ms expanding radial incineration shockwave inside
//                 matrix_rain.frag, erupting from the unlock card's center and
//                 sweeping continuously across monitors while revealing the live
//                 desktop transparently inside the circle.
//
// Renders MatrixRainCanvas directly (no offscreen FBO double-pass) at native
// monitor refresh rate.
PanelWindow {
    id: win

    required property var modelData
    // Kept for API symmetry with Lockscreen.qml.
    required property var context

    screen: modelData

    // Mapped only during locking / locked / unlocking — never during idle or screensaver.
    readonly property bool ringActive: LockState.phase === "locking"
        || LockState.phase === "locked"
        || LockState.phase === "unlocking"

    visible: win.ringActive

    // Transparent: inside the expanding incineration circle (and during fade-in),
    // the live desktop shows straight through.
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sekaipop-lock-ring"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Only one overlay drives phase completion; all other monitors follow in lockstep.
    readonly property bool isPrimary: win.modelData === Quickshell.screens[0]

    property real fadeOpacity: 0
    property real unlockProgress: 0
    // Keeps LockRing smoothly ticking for ~350ms right after locking -> locked so
    // the rain never visibly freezes while WlSessionLockSurface maps over it.
    property bool handoffRunning: false
    property string lastPhase: "idle"

    Timer {
        id: lockHandoffTimer
        interval: 350
        onTriggered: win.handoffRunning = false
    }

    readonly property real screenX: win.modelData ? (Number(win.modelData.x) || 0) : 0
    readonly property real screenY: win.modelData ? (Number(win.modelData.y) || 0) : 0

    // Direct single-pass GPU Matrix rain renderer (zero offscreen FBO copy).
    // Destroyed while idle/screensaver so it holds zero GPU resources until needed.
    Loader {
        id: rainLoader
        anchors.fill: parent
        active: win.ringActive

        sourceComponent: MatrixRainCanvas {
            screenName: win.modelData ? win.modelData.name : ""
            uiScale: ShellScale.forScreen(win.modelData)
            opacity: win.fadeOpacity
            running: LockState.phase === "locking" || LockState.phase === "unlocking" || win.handoffRunning
            stepOwner: win.isPrimary
            unlockActive: LockState.phase === "unlocking"
            unlockCenterX: LockState.unlockOriginX - win.screenX
            unlockCenterY: LockState.unlockOriginY - win.screenY
            unlockRadius: LockState.unlockStartRadius
                + (LockState.unlockMaxRadius - LockState.unlockStartRadius) * win.unlockProgress
        }
    }

    NumberAnimation {
        id: lockFadeAnim
        target: win
        property: "fadeOpacity"
        from: 0.0
        to: 1.0
        duration: LockState.lockFadeMs
        easing.type: Easing.OutCubic
        onFinished: {
            if (win.isPrimary && LockState.phase === "locking")
                LockState.engage()
        }
    }

    NumberAnimation {
        id: unlockBlastAnim
        target: win
        property: "unlockProgress"
        from: 0.0
        to: 1.0
        duration: LockState.unlockBlastMs
        easing.type: LockState.unlockEasingMode === "linear"
            ? Easing.Linear
            : (LockState.unlockEasingMode === "inOutCubic" ? Easing.InOutCubic : Easing.OutCubic)
        onFinished: {
            if (win.isPrimary && LockState.phase === "unlocking")
                LockState.finishUnlock()
        }
    }

    function syncPhase() {
        const prev = win.lastPhase
        const ph = LockState.phase
        win.lastPhase = ph
        lockFadeAnim.stop()
        unlockBlastAnim.stop()

        if (ph === "locking") {
            win.handoffRunning = false
            lockHandoffTimer.stop()
            win.unlockProgress = 0
            win.fadeOpacity = 0
            lockFadeAnim.restart()
        } else if (ph === "locked") {
            win.unlockProgress = 0
            win.fadeOpacity = 1
            if (prev === "locking") {
                win.handoffRunning = true
                lockHandoffTimer.restart()
            } else {
                win.handoffRunning = false
                lockHandoffTimer.stop()
            }
        } else if (ph === "unlocking") {
            win.handoffRunning = false
            lockHandoffTimer.stop()
            win.fadeOpacity = 1
            win.unlockProgress = 0
            unlockBlastAnim.restart()
        } else {
            win.handoffRunning = false
            lockHandoffTimer.stop()
            win.fadeOpacity = 0
            win.unlockProgress = 0
        }
    }

    Connections {
        target: LockState
        function onPhaseChanged() {
            win.syncPhase()
        }
    }

    Component.onCompleted: win.syncPhase()
}
