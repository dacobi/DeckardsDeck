import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.modules.common

// Standalone flat 2D cyberpunk overlay hosting Settings and the Wallpaper
// gallery. Completely decoupled from the Bar Control Center / Notifications
// popouts, with a crisp pure-2D zoom + fade entrance and exit.
Scope {
    id: root

    property var source: null
    property var notificationSource: null

    signal desktopEditRequested()
    signal keybindsRequested()

    property bool open: false
    property bool shown: false
    property bool warm: false
    property string content: "settings"      // "settings" | "wallpapers"
    property string initialTarget: "desktop" // "desktop" | "lock"
    property var targetScreen: null

    // Animation state driven on SettingsStage
    property real pop: 0
    property real alpha: 0

    readonly property bool settingsOpen: root.open && root.content === "settings"
    readonly property bool wallpapersOpen: root.open && root.content === "wallpapers"
    readonly property bool up: root.open
    readonly property bool onScreen: root.shown
    readonly property bool moving: openAnim.running || closeAnim.running
    readonly property bool settled: root.open && !openAnim.running

    // Silently pre-warm the resident Wayland surface 2s after shell startup so
    // even the very first Settings/Wallpapers click has zero EGL cold-start delay.
    Timer {
        id: prewarmTimer
        interval: 2000
        repeat: false
        running: !root.warm && !WelcomeService.active && LockState.phase === "idle" && !GameModeService.enabled
        onTriggered: {
            if (!root.targetScreen)
                root.targetScreen = root.focusedScreen()
            root.warm = true
        }
    }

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
            root._show()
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
            root._show()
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

    function _show() {
        closeAnim.stop()
        openAnim.stop()
        root.warm = true
        root.open = true
        root.shown = true
        root.pop = 0
        root.alpha = 0.12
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

    // Crisp pure-2D zoom + fade animation (no rotation, wobble, or bounce).
    ParallelAnimation {
        id: openAnim

        NumberAnimation {
            target: root; property: "alpha"
            to: 1; duration: 120; easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root; property: "pop"
            to: 1; duration: 140; easing.type: Easing.OutQuart
        }
    }

    SequentialAnimation {
        id: closeAnim

        ParallelAnimation {
            NumberAnimation {
                target: root; property: "alpha"
                to: 0; duration: 120; easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: root; property: "pop"
                to: 0; duration: 130; easing.type: Easing.InCubic
            }
        }
        ScriptAction {
            script: {
                root.shown = false
            }
        }
    }

    PanelWindow {
        id: win

        screen: root.targetScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
        // Stay resident once warmed so EGL swapchain & GPU textures survive across closes,
        // avoiding Wayland surface teardown/re-upload latency on open. Unmaps during
        // Welcome, Lockscreen, and Game Mode.
        visible: (root.shown || root.warm) && !WelcomeService.active && LockState.phase === "idle" && !GameModeService.enabled
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // 0x0 click-through mask while closed; full screen capture only while shown.
        Item { id: emptyMask; width: 0; height: 0 }
        Item { id: fullMask; anchors.fill: parent }
        mask: Region {
            item: root.shown ? fullMask : emptyMask
        }

        WlrLayershell.namespace: "sekaipop-settings"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: (root.open && !WelcomeService.active)
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        // Scrim & click-away behind the centered panel
        Rectangle {
            anchors.fill: parent
            visible: root.shown
            color: Qt.rgba(0, 0, 0, 0.34 * root.alpha)

            MouseArea {
                anchors.fill: parent
                enabled: root.shown
                onClicked: root.close()
            }
        }

        Item {
            id: keyHost
            anchors.fill: parent
            // Keep mounted at visible: true (with opacity 0 inside pivot when closed)
            // so QtQuick keeps QSGNode trees warm and avoids frame-0 rebuild lag on open.
            visible: true
            enabled: root.open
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
                active: root.settled

                fit: keyHost.fit
                centerX: width * 0.5
                centerY: height * 0.5
                pixelRatio: win.screen ? (win.screen.devicePixelRatio || 1) : 1

                pop: root.pop
                alpha: root.alpha
                moving: root.moving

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
