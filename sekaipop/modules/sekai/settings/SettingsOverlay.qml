import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.modules.common

// Standalone flat 2D cyberpunk overlay hosting Settings and the Wallpaper
// gallery. Completely decoupled from the Bar Control Center / Notifications
// popouts, with zero 2.5D perspective or PhoneBody chassis, while keeping the
// crisp 2D flip-turn entrance/exit animation on Settings.
Scope {
    id: root

    property var source: null
    property var notificationSource: null

    signal desktopEditRequested()
    signal keybindsRequested()

    property bool open: false
    property bool shown: false
    property string content: "settings"      // "settings" | "wallpapers"
    property string initialTarget: "desktop" // "desktop" | "lock"
    property var targetScreen: null

    // Animation state driven on SettingsStage
    property real pop: 0
    property real alpha: 0
    property real flipAngle: -24
    property real wob: 0

    readonly property bool settingsOpen: root.open && root.content === "settings"
    readonly property bool wallpapersOpen: root.open && root.content === "wallpapers"
    readonly property bool up: root.open
    readonly property bool onScreen: root.shown

    function focusedScreen() {
        const screens = Quickshell.screens
        if (!screens || screens.length === 0)
            return null
        const f = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : ""
        if (f !== "") {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i] && screens[i].name === f)
                    return screens[i]
            }
        }
        return screens[0]
    }

    function openSettings(screen) {
        if (WelcomeService.active || LockState.phase !== "idle")
            return
        const s = screen || root.focusedScreen()
        if (!s)
            return
        root.targetScreen = s
        const wasOpen = root.open
        root.content = "settings"
        if (!wasOpen) {
            root._show(true)
        }
    }

    function toggleSettings(screen) {
        if (root.open && root.content === "settings")
            root.close()
        else
            root.openSettings(screen)
    }

    function openSettingsPage(screen, pageId) {
        root.openSettings(screen)
        Qt.callLater(() => {
            if (stage.face && stage.face.openPage)
                stage.face.openPage(pageId)
            else if (stage.face)
                stage.face.page = pageId
        })
    }

    function openSettingsAt(screen, pageId, sectionTitle) {
        root.openSettings(screen)
        Qt.callLater(() => {
            if (stage && stage.openSection)
                stage.openSection(pageId, sectionTitle)
        })
    }

    function openWallpapers(screen, target) {
        if (WelcomeService.active || LockState.phase !== "idle")
            return
        const s = screen || root.focusedScreen()
        if (!s)
            return
        root.targetScreen = s
        root.initialTarget = target === "lock" ? "lock" : "desktop"
        const wasOpen = root.open
        root.content = "wallpapers"
        if (stage)
            stage.setTarget(root.initialTarget)
        if (!wasOpen) {
            root._show(false)
        } else if (stage) {
            Qt.callLater(() => stage.focusWallpapers())
        }
    }

    function toggleWallpapers(screen, target) {
        const want = target === "lock" ? "lock" : "desktop"
        if (root.open && root.content === "wallpapers" && root.initialTarget === want)
            root.close()
        else
            root.openWallpapers(screen, want)
    }

    function openWallhaven(screen) {
        WallhavenService.requestSource("wallhaven")
        root.openWallpapers(screen, "desktop")
    }

    function _show(useFlipTurn) {
        closeAnim.stop()
        root.open = true
        root.shown = true
        root.pop = 0
        root.alpha = 0
        root.wob = 0
        root.flipAngle = useFlipTurn ? -24 : 0
        openAnim.restart()
    }

    function close() {
        if (!root.open)
            return
        openAnim.stop()
        root.open = false
        closeAnim.restart()
    }

    // Close automatically on lock/screensaver or when Welcome Tour activates.
    Connections {
        target: LockState
        function onPhaseChanged() {
            if (LockState.phase !== "idle")
                root.close()
        }
    }

    Connections {
        target: WelcomeService
        function onActiveChanged() {
            if (WelcomeService.active)
                root.close()
        }
    }

    Connections {
        target: EqualizerService
        function onOpenRequested() {
            root.openSettingsAt(root.focusedScreen(), "hyprland", "Sound")
        }
    }

    Connections {
        target: PluginService
        function onSettingsWanted() {
            root.openSettingsPage(root.focusedScreen(), "desktop")
        }
    }

    // Clock text for SettingsFace / WallpaperFace header chip
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    readonly property string clockText: {
        const use24 = SettingsService.flag("time.use24h")
        return Qt.formatTime(clock.date, use24 ? "HH:mm" : "h:mmAP")
    }
    readonly property string dateText: Qt.formatDate(clock.date, "ddd, dd  MMM")

    // Pure 2D flip-turn + pop-in animation (Settings flips in flat 2D; Wallpapers pops cleanly).
    ParallelAnimation {
        id: openAnim

        NumberAnimation {
            target: root; property: "alpha"
            to: 1; duration: 200; easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root; property: "pop"
            to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.12
        }
        NumberAnimation {
            target: root; property: "flipAngle"
            to: 0; duration: 420; easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            PauseAnimation { duration: 150 }
            NumberAnimation { target: root; property: "wob"; from: 0; to: -1.8; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "wob"; to: 0.7; duration: 110; easing.type: Easing.InOutQuad }
            NumberAnimation { target: root; property: "wob"; to: 0; duration: 120; easing.type: Easing.OutQuad }
        }
    }

    SequentialAnimation {
        id: closeAnim

        ParallelAnimation {
            NumberAnimation {
                target: root; property: "alpha"
                to: 0; duration: 200; easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: root; property: "pop"
                to: 0; duration: 240; easing.type: Easing.InBack; easing.overshoot: 0.85
            }
            NumberAnimation {
                target: root; property: "flipAngle"
                to: root.content === "settings" ? 18 : 0
                duration: 240; easing.type: Easing.InCubic
            }
        }
        ScriptAction {
            script: {
                root.shown = false
                root.wob = 0
            }
        }
    }

    PanelWindow {
        id: win

        screen: root.targetScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
        visible: root.shown && !WelcomeService.active
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.namespace: "sekaipop-settings"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: (root.open && !WelcomeService.active)
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        // Scrim & click-away behind the centered panel
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.34 * root.alpha)

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }
        }

        Item {
            id: keyHost
            anchors.fill: parent
            focus: root.open
            Keys.onEscapePressed: root.close()

            readonly property real uiScale: ShellScale.forScreen(win.screen)
            readonly property real fit: Math.min(
                (width - 48) / (stage.faceWidth + 24),
                (height - 48) / (stage.faceHeight + 24),
                uiScale
            )

            SettingsStage {
                id: stage
                anchors.fill: parent

                content: root.content
                initialTarget: root.initialTarget
                source: root.source
                notificationSource: root.notificationSource
                screenName: win.screen ? String(win.screen.name || "") : ""
                clockText: root.clockText
                dateText: root.dateText
                active: root.shown

                fit: keyHost.fit
                centerX: width * 0.5
                centerY: height * 0.5
                pixelRatio: win.screen ? (win.screen.devicePixelRatio || 1) : 1

                pop: root.pop
                alpha: root.alpha
                flipAngle: root.flipAngle
                wob: root.wob
                moving: openAnim.running || closeAnim.running

                onCloseRequested: root.close()
                onWallpapersCloseRequested: root.close()
                onWallpapersRequested: root.openWallpapers(win.screen, "desktop")
                onLockWallpapersRequested: root.openWallpapers(win.screen, "lock")
                onDesktopEditRequested: {
                    root.close()
                    root.desktopEditRequested()
                }
                onKeybindsRequested: {
                    root.close()
                    root.keybindsRequested()
                }
                onWallpapersLoaded: {
                    if (root.wallpapersOpen)
                        stage.focusWallpapers()
                }
            }
        }
    }

    // ===== IPC Handlers =====
    IpcHandler {
        target: "settings"

        function toggle(): void { root.toggleSettings(root.focusedScreen()) }
        function show(): void { root.openSettings(root.focusedScreen()) }
        function open(): void { root.openSettings(root.focusedScreen()) }
        function hide(): void { root.close() }
        function close(): void { root.close() }
        function page(name: string): void { root.openSettingsPage(root.focusedScreen(), name) }
    }

    IpcHandler {
        target: "wallpaperpicker"

        function toggle(): void { root.toggleWallpapers(root.focusedScreen(), "desktop") }
        function show(): void { root.openWallpapers(root.focusedScreen(), "desktop") }
        function open(): void { root.openWallpapers(root.focusedScreen(), "desktop") }
        function hide(): void { root.close() }
        function close(): void { root.close() }
        function togglelock(): void { root.toggleWallpapers(root.focusedScreen(), "lock") }
        function showlock(): void { root.openWallpapers(root.focusedScreen(), "lock") }
        function openlock(): void { root.openWallpapers(root.focusedScreen(), "lock") }
        function wallhaven(): void { root.openWallhaven(root.focusedScreen()) }
    }

    IpcHandler {
        target: "wallpaperphone"

        function toggle(): void { root.toggleWallpapers(root.focusedScreen(), "desktop") }
        function show(): void { root.openWallpapers(root.focusedScreen(), "desktop") }
        function open(): void { root.openWallpapers(root.focusedScreen(), "desktop") }
        function hide(): void { root.close() }
        function close(): void { root.close() }
    }
}
