import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.common

// The Deckard's Deck Matrix rain lockscreen face (mounted per monitor by LockHost.qml).
// Runs pure Matrix rain across all monitors until mouse or keyboard input occurs, then
// opens the cyberpunk LockUnlockCard centered on the monitor holding the cursor while
// incinerating any Matrix rain characters that touch the unlock window.
Item {
    id: root

    required property var context
    property real uiScale: 1
    property string screenName: ""
    // True on the real WlSessionLockSurface; false on LockRing's transition texture copy.
    property bool interactive: true

    // No async wallpaper decode needed: LockRing can begin transitions immediately.
    readonly property bool wallpaperReady: true

    readonly property var currentScreen: {
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === root.screenName)
                return Quickshell.screens[i]
        }
        return null
    }
    readonly property real screenX: currentScreen ? (Number(currentScreen.x) || 0) : 0
    readonly property real screenY: currentScreen ? (Number(currentScreen.y) || 0) : 0

    readonly property bool isFallbackScreen: Quickshell.screens.length > 0
        && Quickshell.screens[0].name === root.screenName

    readonly property bool promptHere: root.interactive
        && root.context.promptVisible
        && (root.context.promptScreen === root.screenName
            || (root.context.promptScreen === "" && root.isFallbackScreen))

    // Track pointer rest position so tiny initial/desk jitter doesn't false-wake the prompt.
    property bool hasPointerBase: false
    property real pointerBaseX: 0
    property real pointerBaseY: 0

    // Incremented on ACTIVE=true / discrete wake pulses while renderPaused so Qt
    // forces a fresh wl_surface.commit of LockStandbyOverlay onto the active DRM output.
    property int standbyCommitTick: 0

    // Lazy-instantiate LockUnlockCard only on the monitor where input wakes it
    // (saves ~1,500 lines of QML instantiation across 3 monitors at lock time).
    property bool unlockCardLoaded: false
    onPromptHereChanged: {
        if (promptHere)
            unlockCardLoaded = true
    }

    // On manual lock from idle, fade the live Matrix rain cleanly in from #030604
    // right inside WlSessionLockSurface (zero mid-rain window swap).
    property real entryOpacity: (root.interactive && LockState.fadeInOnLock) ? 0.0 : 1.0
    NumberAnimation {
        id: entryFadeAnim
        target: root
        property: "entryOpacity"
        from: 0.0
        to: 1.0
        duration: LockState.lockFadeMs
        easing.type: Easing.OutCubic
    }

    function grabKeys() {
        if (root.interactive && LockState.locked)
            keyScope.forceActiveFocus()
    }

    Connections {
        target: root.context
        function onFocusRequested() { root.grabKeys() }
        function onResumed() {
            root.grabKeys()
            if (LockState.renderPaused) {
                root.standbyCommitTick++
                if (Window.window)
                    Window.window.update()
            } else if (rainLoader.item) {
                rainLoader.item.kick()
            }
        }
    }

    // Signals LockState once Hyprland + NVIDIA have finished modesetting this monitor
    // and actually swapped the static wake/resume HUD frame to the display.
    Connections {
        target: Window.window
        function onFrameSwapped() {
            if (root.interactive && LockState.wakeAwaitingFrame)
                LockState.notifyWakeFrameSwapped(root.screenName)
        }
    }

    Component.onCompleted: {
        if (root.interactive) {
            root.grabKeys()
            if (LockState.fadeInOnLock)
                entryFadeAnim.restart()
        }
    }

    Connections {
        target: LockState
        function onRenderPausedChanged() {
            if (LockState.renderPaused) {
                entryFadeAnim.stop()
                root.entryOpacity = 1.0
            }
        }
    }

    // Matrix rain lockscreen background (active when lock.background === "matrix").
    Loader {
        id: rainLoader
        anchors.fill: parent
        visible: !LockState.renderPaused
        active: !LockState.useTextureBackground

        sourceComponent: MatrixRainCanvas {
            opacity: root.entryOpacity
            screenName: root.screenName
            uiScale: root.uiScale
            running: root.interactive
                ? (root.visible && LockState.locked && !LockState.renderPaused)
                : (LockState.phase === "locking" || LockState.phase === "unlocking")
            // Real lock surface owns stepping while locked; LockRing only steps during
            // "locking" / "unlocking" when WlSessionLockSurface is not mapped.
            stepOwner: root.interactive || LockState.phase === "locking" || LockState.phase === "unlocking"
            avoidRect: ({
                active: root.promptHere && unlockCardLoader.item !== null && unlockCardLoader.item.visible,
                x: unlockCardLoader.x,
                y: unlockCardLoader.y,
                w: unlockCardLoader.item ? unlockCardLoader.item.width : 0,
                h: unlockCardLoader.item ? unlockCardLoader.item.height : 0
            })
        }
    }

    // Textured (or cleared pure-black) lockscreen background with pond-ripple shockwave
    // when the login window opens (active when lock.background === "texture").
    Loader {
        id: textureLoader
        anchors.fill: parent
        visible: !LockState.renderPaused
        active: LockState.useTextureBackground

        sourceComponent: LockTextureCanvas {
            opacity: root.entryOpacity
            screenName: root.screenName
            uiScale: root.uiScale
            screenX: root.screenX
            screenY: root.screenY
            rippleEnabled: root.interactive
        }
    }

    // Full-screen pointer & keyboard capture on real lock surfaces.
    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: root.promptHere ? Qt.ArrowCursor : Qt.BlankCursor

        onPositionChanged: mouse => {
            if (!root.interactive || !LockState.locked || LockState.renderPaused)
                return
            if (!root.hasPointerBase) {
                root.hasPointerBase = true
                root.pointerBaseX = mouse.x
                root.pointerBaseY = mouse.y
                if (root.context.promptVisible && root.context.promptScreen !== root.screenName)
                    root.context.wakePrompt(root.screenName)
                return
            }
            if (Math.hypot(mouse.x - root.pointerBaseX, mouse.y - root.pointerBaseY) > 6) {
                root.pointerBaseX = mouse.x
                root.pointerBaseY = mouse.y
                root.context.wakePrompt(root.screenName)
                root.grabKeys()
            }
        }

        onPressed: {
            if (!root.interactive || !LockState.locked || LockState.renderPaused)
                return
            root.context.wakePrompt(root.screenName)
            root.grabKeys()
        }
    }

    FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: root.interactive

        Keys.onPressed: event => {
            if (!root.interactive || !LockState.locked || LockState.renderPaused)
                return

            const targetScreen = root.context.promptScreen !== "" ? root.context.promptScreen : root.screenName

            if (event.key === Qt.Key_Control) {
                root.context.ctrlHeld = true
                if (!root.context.promptVisible)
                    root.context.wakePrompt(targetScreen)
                return
            }

            if (event.key === Qt.Key_Escape) {
                event.accepted = true
                if (root.context.currentText.length > 0)
                    root.context.clearText()
                else
                    root.context.hidePrompt()
                return
            }

            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                event.accepted = true
                if (event.modifiers & Qt.ControlModifier) {
                    root.context.sleep()
                    return
                }
                if (!root.context.promptVisible) {
                    root.context.wakePrompt(targetScreen)
                    return
                }
                root.context.tryUnlock()
                return
            }

            if (event.key === Qt.Key_Backspace) {
                event.accepted = true
                root.context.wakePrompt(targetScreen)
                root.context.backspace()
                return
            }

            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
                event.accepted = true
                root.context.wakePrompt(targetScreen)
                root.context.selectAll()
                return
            }

            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U) {
                event.accepted = true
                root.context.wakePrompt(targetScreen)
                root.context.clearText()
                return
            }

            // Printable character: wake the prompt on the cursor's screen and keep the first keystroke!
            if (event.text && event.text.length > 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                const code = event.text.charCodeAt(0)
                if (code >= 32 && code !== 127) {
                    event.accepted = true
                    root.context.wakePrompt(targetScreen)
                    root.context.typeText(event.text)
                    return
                }
            }

            // Any other navigation/modifier key still wakes the unlock window cleanly
            if (!root.context.promptVisible)
                root.context.wakePrompt(targetScreen)
        }

        Keys.onReleased: event => {
            if (event.key === Qt.Key_Control)
                root.context.ctrlHeld = false
        }
    }

    // Centered cyberpunk unlock / password window (lazy-loaded only on the cursor's monitor)
    Loader {
        id: unlockCardLoader
        anchors.centerIn: parent
        z: 10
        active: root.interactive && (root.promptHere || root.unlockCardLoaded)

        sourceComponent: LockUnlockCard {
            context: root.context
            overlay: root
            uiScale: root.uiScale
            screenName: root.screenName
            shown: root.promptHere && !LockState.renderPaused
            onFocusRequested: root.grabKeys()
        }
    }

    // 100% static cyberpunk Standby / Resume HUD shown across all monitors while
    // entering sleep, parked on an inactive VT, or settling after wake / VT return.
    Loader {
        id: standbyLoader
        anchors.fill: parent
        z: 20
        active: root.interactive && LockState.renderPaused

        sourceComponent: LockStandbyOverlay {
            uiScale: root.uiScale
            screenName: root.screenName
            mode: LockState.standbyMode || "sleep"
            commitTick: root.standbyCommitTick
        }
    }
}
