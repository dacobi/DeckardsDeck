import QtQuick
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

    function grabKeys() {
        if (root.interactive && LockState.locked)
            keyScope.forceActiveFocus()
    }

    Connections {
        target: root.context
        function onFocusRequested() { root.grabKeys() }
        function onResumed() {
            root.grabKeys()
            rain.kick()
        }
    }

    Component.onCompleted: {
        if (root.interactive)
            root.grabKeys()
    }

    MatrixRainCanvas {
        id: rain
        anchors.fill: parent
        screenName: root.screenName
        uiScale: root.uiScale
        running: root.interactive
            ? (root.visible && LockState.locked)
            : (LockState.phase === "locking" || LockState.phase === "unlocking")
        // Real lock surface owns stepping while locked; LockRing only steps during
        // "locking" / "unlocking" when WlSessionLockSurface is not mapped.
        stepOwner: root.interactive || LockState.phase === "locking" || LockState.phase === "unlocking"
        avoidRect: ({
            active: root.promptHere && unlockCard.visible,
            x: unlockCard.x,
            y: unlockCard.y,
            w: unlockCard.width,
            h: unlockCard.height
        })
    }

    // Full-screen pointer & keyboard capture on real lock surfaces.
    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: root.promptHere ? Qt.ArrowCursor : Qt.BlankCursor

        onPositionChanged: mouse => {
            if (!root.interactive || !LockState.locked)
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
            if (!root.interactive || !LockState.locked)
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
            if (!root.interactive || !LockState.locked)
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

    // Centered cyberpunk unlock / password window (only visible on the cursor's monitor)
    LockUnlockCard {
        id: unlockCard
        anchors.centerIn: parent
        z: 10
        context: root.context
        overlay: root
        uiScale: root.uiScale
        shown: root.promptHere
        onFocusRequested: root.grabKeys()
    }
}
