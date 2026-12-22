import QtQuick
import QtQuick.Shapes
import QtMultimedia
import qs.modules.common
import "../../common/functions/WelcomeTypewriter.js" as WT

// Page 2 of the Deckard's Deck Welcome Tour:
//   - Continues Page 1's pure black + semi-transparent charcoal DECKARDS DECK
//     ghost background (zero reliance on active desktop color scheme).
//   - Displays a centered cyberpunk monitor bezel whose inner viewport is
//     precisely 1920x1080 (FullHD at 1:1 on >1080p monitors; uniformly scaled
//     only if the host screen is smaller so internal 1080p layout stays exact).
//   - After 1.5s on the powered-off dark screen, plays tyrell-boot-sequence.mp4
//     with its stereo audio track.
//   - Just as the video finishes, smoothly fills the FullHD display with the
//     default Blade Runner wallpaper (`default-wallpaper.png`), ready for
//     upcoming virtual desktop tour overlays inside `desktopOverlayLayer`.
//
// Knows nothing about Quickshell or qs.services (stays standalone-testable).
Item {
    id: root

    property bool showContent: true
    property Component defaultsOverlayComponent: null
    property string screenName: ""
    property bool isFirstRun: false

    signal finishRequested()
    signal fakeXRootEntered(real centerX, real centerY)

    readonly property int bezelSide: 28
    readonly property int bezelTop: 26
    readonly property int bezelBottom: 44
    readonly property var layout: WT.bezelLayout(
        root.width, root.height,
        root.bezelSide, root.bezelTop, root.bezelBottom
    )

    // 0 = idle/dark, 1 = standby (1.5s countdown), 2 = booting video, 3 = wallpaper + interactive defaults/terminal
    property int phase: 0
    property bool wallpaperShown: false
    property bool defaultsOpened: false
    property bool triggerArmed: false
    property real triggerStartX: -1
    property real triggerStartY: -1
    property real xRootStartX: -1
    property real xRootStartY: -1
    readonly property real displayCenterX: root.width * 0.5
    readonly property real displayCenterY: root.height * 0.5 + (root.layout.bezelTop - root.layout.bezelBottom) * 0.5 * root.layout.scale
    property real xCursorX: root.displayCenterX
    property real xCursorY: root.displayCenterY
    readonly property bool inFakeXRoot: root.phase === 2 && bootPlayer.position >= WT.PAGE2_XROOT_START_MS
    readonly property bool fakeXRootArmed: root.phase === 2 && bootPlayer.position >= (WT.PAGE2_XROOT_START_MS + WT.PAGE2_XROOT_ARM_MS)
    readonly property bool interactiveActive: root.phase >= 3

    onInFakeXRootChanged: {
        if (inFakeXRoot && root.showContent) {
            const cx = root.displayCenterX;
            const cy = root.displayCenterY;
            root.xCursorX = cx;
            root.xCursorY = cy;
            root.xRootStartX = cx;
            root.xRootStartY = cy;
            root.fakeXRootEntered(cx, cy);
        }
    }

    onFakeXRootArmedChanged: {
        if (fakeXRootArmed) {
            root.xRootStartX = -1;
            root.xRootStartY = -1;
        }
    }

    readonly property color ledColor: {
        if (root.phase === 3) return "#2dd4bf"; // steady mint-cyan online
        if (root.phase === 2) return "#22d3ee"; // active cyan boot
        return "#d97706";                       // dim amber standby
    }
    readonly property string statusText: {
        if (root.phase === 3) return "ONLINE // 1920x1080 // 60HZ";
        if (root.phase === 2) return "BOOTING // TYRELL OS";
        return "STANDBY // SIGNAL LOCK";
    }

    function startSequence() {
        stopAll();
        if (!root.showContent)
            return;
        root.wallpaperShown = false;
        root.defaultsOpened = false;
        root.phase = 1;
        bootDelayTimer.restart();
    }

    function beginVideoPlayback() {
        if (!root.showContent || root.phase !== 1)
            return;
        root.phase = 2;
        bootPlayer.position = 0;
        bootPlayer.play();
    }

    function skipToWallpaper() {
        if (!root.showContent || root.phase >= 3)
            return;
        bootDelayTimer.stop();
        if (bootPlayer.playbackState !== MediaPlayer.StoppedState)
            bootPlayer.stop();
        root.revealWallpaper(false);
    }

    function interruptFakeXRoot() {
        if (!root.showContent || root.phase !== 2)
            return;
        bootDelayTimer.stop();
        if (bootPlayer.playbackState !== MediaPlayer.StoppedState)
            bootPlayer.stop();
        root.revealWallpaper(true);
    }

    function revealWallpaper(fromXRootInterrupt) {
        if (root.wallpaperShown)
            return;
        const fromXRoot = fromXRootInterrupt === true;
        root.wallpaperShown = true;
        root.phase = 3;
        root.triggerArmed = false;
        root.triggerStartX = -1;
        root.triggerStartY = -1;
        triggerArmTimer.interval = fromXRoot ? WT.PAGE2_XROOT_GRACE_MS : 220;
        defaultsDelayTimer.interval = fromXRoot ? WT.PAGE2_XROOT_DEFAULTS_DELAY_MS : WT.PAGE2_DEFAULTS_DELAY_MS;
        triggerArmTimer.restart();
        defaultsDelayTimer.restart();
    }

    function openDefaultsPanel() {
        if (!root.showContent || root.defaultsOpened || root.phase < 3)
            return;
        defaultsDelayTimer.stop();
        triggerArmTimer.stop();
        root.defaultsOpened = true;
        if (defaultsLoader.item && defaultsLoader.item.open) {
            defaultsLoader.item.isFirstRun = root.isFirstRun;
            defaultsLoader.item.open();
        }
    }

    // Returns true if Page 2 consumed the key event.
    function handleKey(event) {
        if (!root.showContent)
            return false;
        if (root.inFakeXRoot) {
            if (event.key === Qt.Key_Escape)
                return false;
            if (!root.fakeXRootArmed)
                return true;
            root.interruptFakeXRoot();
            return true;
        }
        if (root.phase < 3)
            return false;
        if (!root.defaultsOpened) {
            if (event.key === Qt.Key_Escape)
                return false;
            // During the 0.5s grace period after interrupting fake-X-root, wait before opening.
            if (!root.triggerArmed)
                return true;
            root.openDefaultsPanel();
            return true;
        }
        if (defaultsLoader.item && defaultsLoader.item.handleKey)
            return defaultsLoader.item.handleKey(event);
        return false;
    }

    function stopAll() {
        bootDelayTimer.stop();
        defaultsDelayTimer.stop();
        triggerArmTimer.stop();
        if (bootPlayer.playbackState !== MediaPlayer.StoppedState) {
            bootPlayer.stop();
        }
        bootPlayer.position = 0;
        if (defaultsLoader.item && defaultsLoader.item.reset)
            defaultsLoader.item.reset();
        root.wallpaperShown = false;
        root.defaultsOpened = false;
        root.triggerArmed = false;
        root.triggerStartX = -1;
        root.triggerStartY = -1;
        root.xRootStartX = -1;
        root.xRootStartY = -1;
        root.phase = 0;
    }

    Component.onDestruction: stopAll()

    Timer {
        id: bootDelayTimer
        interval: WT.PAGE2_BOOT_DELAY_MS
        repeat: false
        onTriggered: root.beginVideoPlayback()
    }

    Timer {
        id: triggerArmTimer
        interval: 220
        repeat: false
        onTriggered: {
            root.triggerStartX = -1;
            root.triggerStartY = -1;
            root.triggerArmed = true;
        }
    }

    Timer {
        id: defaultsDelayTimer
        interval: WT.PAGE2_DEFAULTS_DELAY_MS
        repeat: false
        onTriggered: root.openDefaultsPanel()
    }

    AudioOutput {
        id: bootAudio
        volume: 0.85
        muted: !root.showContent || root.phase === 0
    }

    MediaPlayer {
        id: bootPlayer
        source: root.showContent ? Qt.resolvedUrl(Directories.asset("video/tyrell-boot-sequence.mp4")) : ""
        audioOutput: bootAudio
        videoOutput: bootVideo

        onPositionChanged: {
            if (root.phase === 2 && duration > 0 && position >= duration - 180 && !root.wallpaperShown) {
                root.revealWallpaper();
            }
        }

        onMediaStatusChanged: {
            if (root.phase === 2 && mediaStatus === MediaPlayer.EndOfMedia) {
                root.revealWallpaper();
            }
        }

        onErrorOccurred: (error, errorString) => {
            if (root.phase === 2)
                root.revealWallpaper();
        }
    }

    // ---- Layer 0: Pure Black Background + Semi-Transparent Charcoal Ghost (matches Page 1) ----
    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    WelcomeGhost {
        anchors.fill: parent
        page: "#000000"
        rim: Qt.rgba(0.24, 0.24, 0.27, 0.34)
        inside: Qt.rgba(0.14, 0.14, 0.16, 0.22)
        shown: 1
    }

    // ---- Layer 1: Centered Cyberpunk Display Bezel (exact 1920x1080 interior) ----
    Item {
        id: displayRig

        visible: root.showContent
        anchors.centerIn: parent
        width: root.layout.outerWidth
        height: root.layout.outerHeight
        scale: root.layout.scale
        transformOrigin: Item.Center

        readonly property real cutTR: 24
        readonly property real cutBL: 24

        // Matching chamfered obsidian drop shadow behind bezel (TR & BL cut, TL & BR sharp 90°)
        Shape {
            id: chassisShadow
            anchors.fill: parent
            anchors.margins: -14
            preferredRendererType: Shape.CurveRenderer
            antialiasing: true

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: Qt.rgba(0, 0, 0, 0.58)
                startX: 0
                startY: 0
                PathLine { x: chassisShadow.width - (displayRig.cutTR + 6); y: 0 }
                PathLine { x: chassisShadow.width; y: displayRig.cutTR + 6 }
                PathLine { x: chassisShadow.width; y: chassisShadow.height }
                PathLine { x: displayRig.cutBL + 6; y: chassisShadow.height }
                PathLine { x: 0; y: chassisShadow.height - (displayRig.cutBL + 6) }
                PathLine { x: 0; y: 0 }
            }
        }

        // Main cyberpunk cut-corner chassis shell (sharp 90° TL & BR, 45° 24px cuts on TR & BL only)
        Shape {
            id: chassisShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            antialiasing: true

            ShapePath {
                strokeWidth: 2
                strokeColor: "#22d3ee"
                fillGradient: LinearGradient {
                    x1: 0; y1: 0
                    x2: displayRig.width; y2: displayRig.height
                    GradientStop { position: 0.0; color: "#111621" }
                    GradientStop { position: 0.45; color: "#0b0f17" }
                    GradientStop { position: 1.0; color: "#080b12" }
                }

                startX: 0
                startY: 0
                PathLine { x: displayRig.width - displayRig.cutTR; y: 0 }
                PathLine { x: displayRig.width; y: displayRig.cutTR }
                PathLine { x: displayRig.width; y: displayRig.height }
                PathLine { x: displayRig.cutBL; y: displayRig.height }
                PathLine { x: 0; y: displayRig.height - displayRig.cutBL }
                PathLine { x: 0; y: 0 }
            }
        }

        // Top glowing cyan telemetry bar
        Rectangle {
            x: 26
            y: 7
            width: 240
            height: 3
            color: "#22d3ee"
            opacity: 0.85
        }

        // Top-right dark magenta trim segment
        Rectangle {
            x: displayRig.width - displayRig.cutTR - 170
            y: 7
            width: 148
            height: 3
            color: "#c0268a"
            opacity: 0.88
        }

        // Left & right industrial side cooling-vent slits
        Column {
            x: 9
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -8
            spacing: 7
            Repeater {
                model: 10
                Rectangle {
                    width: 8
                    height: 2
                    color: Qt.rgba(0.13, 0.83, 0.93, 0.35)
                }
            }
        }

        Column {
            x: displayRig.width - 17
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -8
            spacing: 7
            Repeater {
                model: 10
                Rectangle {
                    width: 8
                    height: 2
                    color: Qt.rgba(0.75, 0.15, 0.54, 0.42)
                }
            }
        }

        // Recessed inner bezel trough around the exact 1920x1080 FullHD display
        Rectangle {
            x: root.bezelSide - 3
            y: root.bezelTop - 3
            width: WT.PAGE2_FHD_W + 6
            height: WT.PAGE2_FHD_H + 6
            color: "#020306"
            border.width: 1.5
            border.color: Qt.rgba(0.13, 0.83, 0.93, 0.42)
        }

        // Tactical corner L-brackets framing the FullHD screen opening
        // Top-Left
        Rectangle { x: root.bezelSide - 7; y: root.bezelTop - 7; width: 18; height: 2; color: "#22d3ee" }
        Rectangle { x: root.bezelSide - 7; y: root.bezelTop - 7; width: 2; height: 18; color: "#22d3ee" }
        // Top-Right
        Rectangle { x: root.bezelSide + WT.PAGE2_FHD_W - 11; y: root.bezelTop - 7; width: 18; height: 2; color: "#c0268a" }
        Rectangle { x: root.bezelSide + WT.PAGE2_FHD_W + 5; y: root.bezelTop - 7; width: 2; height: 18; color: "#c0268a" }
        // Bottom-Left
        Rectangle { x: root.bezelSide - 7; y: root.bezelTop + WT.PAGE2_FHD_H + 5; width: 18; height: 2; color: "#c0268a" }
        Rectangle { x: root.bezelSide - 7; y: root.bezelTop + WT.PAGE2_FHD_H - 11; width: 2; height: 18; color: "#c0268a" }
        // Bottom-Right
        Rectangle { x: root.bezelSide + WT.PAGE2_FHD_W - 11; y: root.bezelTop + WT.PAGE2_FHD_H + 5; width: 18; height: 2; color: "#22d3ee" }
        Rectangle { x: root.bezelSide + WT.PAGE2_FHD_W + 5; y: root.bezelTop + WT.PAGE2_FHD_H - 11; width: 2; height: 18; color: "#22d3ee" }

        // ---- Pixel-Exact 1920x1080 FullHD Interior Viewport ----
        Item {
            id: displayViewport

            x: root.bezelSide
            y: root.bezelTop
            width: WT.PAGE2_FHD_W
            height: WT.PAGE2_FHD_H
            clip: true

            // Powered-off OLED/CRT dark screen during 1.5s standby
            Rectangle {
                anchors.fill: parent
                color: "#020306"
            }

            // Tyrell OS boot sequence (1920x1080@60fps)
            VideoOutput {
                id: bootVideo
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectFit
                opacity: root.phase >= 2 ? 1.0 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                }
            }

            // Default Blade Runner wallpaper fading in cleanly just as the boot video ends
            Image {
                id: defaultWallpaperImg
                anchors.fill: parent
                source: Qt.resolvedUrl(Directories.asset("images/default-wallpaper.png"))
                fillMode: Image.PreserveAspectCrop
                smooth: true
                mipmap: true
                asynchronous: false
                opacity: root.wallpaperShown ? 1.0 : 0.0
                Behavior on opacity {
                    NumberAnimation { duration: WT.PAGE2_WALLPAPER_FADE_MS; easing.type: Easing.OutCubic }
                }
            }

            // Dedicated exact 1920x1080 overlay container holding the rotated
            // Defaults cyberpad, Apply/Cancel popup, and Baseline terminal.
            Item {
                id: desktopOverlayLayer
                anchors.fill: parent

                Loader {
                    id: defaultsLoader
                    anchors.fill: parent
                    active: root.showContent && root.defaultsOverlayComponent !== null && root.phase >= 2
                    sourceComponent: root.defaultsOverlayComponent
                    onLoaded: {
                        if (item) {
                            item.screenName = root.screenName;
                            item.isFirstRun = root.isFirstRun;
                            item.tourFinished.connect(root.finishRequested);
                            if (root.defaultsOpened && item.open)
                                item.open();
                        }
                    }
                }
            }
        }

        // ---- Lower Bezel Chin Telemetry Stencil & Status LED ----
        Item {
            id: bezelChin
            x: root.bezelSide
            y: root.bezelTop + WT.PAGE2_FHD_H + 6
            width: WT.PAGE2_FHD_W
            height: root.bezelBottom - 10

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TYRELL CORP // VK-1080P DISPLAY UNIT"
                color: Qt.rgba(0.68, 0.78, 0.86, 0.72)
                font.family: Theme.monoFontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
                font.letterSpacing: 1.4
            }

            // Center dual-tone cyberpunk trim divider
            Row {
                anchors.centerIn: parent
                spacing: 6
                Rectangle { width: 84; height: 2; color: "#c0268a"; opacity: 0.78 }
                Rectangle { width: 12; height: 2; color: "#e2e8f0"; opacity: 0.55 }
                Rectangle { width: 84; height: 2; color: "#22d3ee"; opacity: 0.78 }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.statusText
                    color: root.ledColor
                    font.family: Theme.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                }

                Rectangle {
                    id: statusLed
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 4
                    color: root.ledColor

                    SequentialAnimation on opacity {
                        running: root.showContent && root.visible && (root.phase === 1 || root.phase === 2)
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.35; to: 1.0; duration: 480; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.0; to: 0.35; duration: 480; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }

    // Detects any mouse input during the fake X root window part (immediately stops video
    // and starts the 1.0s delay + 0.5s grace period) and on the default wallpaper (opens
    // the Defaults cyberpad immediately once the grace/arm period has elapsed).
    MouseArea {
        id: wallpaperTriggerArea
        anchors.fill: parent
        z: 25
        hoverEnabled: true
        cursorShape: root.inFakeXRoot ? Qt.BlankCursor : Qt.ArrowCursor
        acceptedButtons: Qt.AllButtons
        enabled: root.showContent && (root.inFakeXRoot || (root.phase === 3 && !root.defaultsOpened))
        visible: enabled
        onPressed: mouse => {
            mouse.accepted = true;
            if (root.inFakeXRoot) {
                root.xCursorX = mouse.x;
                root.xCursorY = mouse.y;
                if (root.fakeXRootArmed)
                    root.interruptFakeXRoot();
                return;
            }
            if (root.triggerArmed)
                root.openDefaultsPanel();
        }
        onWheel: wheel => {
            wheel.accepted = true;
            if (root.inFakeXRoot) {
                if (root.fakeXRootArmed)
                    root.interruptFakeXRoot();
                return;
            }
            if (root.triggerArmed)
                root.openDefaultsPanel();
        }
        onPositionChanged: mouse => {
            if (root.inFakeXRoot) {
                root.xCursorX = mouse.x;
                root.xCursorY = mouse.y;
                if (!root.fakeXRootArmed)
                    return;
                if (root.xRootStartX < 0) {
                    root.xRootStartX = mouse.x;
                    root.xRootStartY = mouse.y;
                    return;
                }
                if (Math.hypot(mouse.x - root.xRootStartX, mouse.y - root.xRootStartY) > WT.PAGE2_XROOT_MOUSE_DEADZONE_PX)
                    root.interruptFakeXRoot();
                return;
            }
            if (!root.triggerArmed)
                return;
            if (root.triggerStartX < 0) {
                root.triggerStartX = mouse.x;
                root.triggerStartY = mouse.y;
                return;
            }
            if (Math.hypot(mouse.x - root.triggerStartX, mouse.y - root.triggerStartY) > 6)
                root.openDefaultsPanel();
        }
    }

    // Authentic X11/XFree86 XC_X_cursor (16x16 black X + 1-unit crisp white halo, scaled 2x with CRT)
    // tracking the live pointer while Fake X11 Root is active (real OS cursor hidden via Qt.BlankCursor).
    Canvas {
        id: xRootCursor
        z: 26
        visible: root.showContent && root.inFakeXRoot
        readonly property int pxStep: Math.max(1, Math.round(2 * root.layout.scale))
        width: 18 * pxStep
        height: 18 * pxStep
        x: Math.round(root.xCursorX - width * 0.5)
        y: Math.round(root.xCursorY - height * 0.5)

        readonly property var bitmap: [
            "###..........###",
            "####........####",
            "#####......#####",
            ".#####....#####.",
            "..#####..#####..",
            "...##########...",
            "....########....",
            ".....######.....",
            ".....######.....",
            "....########....",
            "...##########...",
            "..#####..#####..",
            ".#####....#####.",
            "#####......#####",
            "####........####",
            "###..........###"
        ]

        onPxStepChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const s = xRootCursor.pxStep;
            const rows = xRootCursor.bitmap;
            const black = [];
            for (let r = 0; r < 18; r++) {
                const row = [];
                for (let c = 0; c < 18; c++)
                    row.push(false);
                black.push(row);
            }
            for (let r = 0; r < 16; r++) {
                for (let c = 0; c < 16; c++) {
                    if (rows[r].charAt(c) === "#")
                        black[r + 1][c + 1] = true;
                }
            }
            // Pass 1: crisp 8-neighbor white halo
            ctx.fillStyle = "#ffffff";
            for (let r = 0; r < 18; r++) {
                for (let c = 0; c < 18; c++) {
                    if (black[r][c])
                        continue;
                    let adj = false;
                    for (let dr = -1; dr <= 1 && !adj; dr++) {
                        for (let dc = -1; dc <= 1 && !adj; dc++) {
                            const nr = r + dr;
                            const nc = c + dc;
                            if (nr >= 0 && nr < 18 && nc >= 0 && nc < 18 && black[nr][nc])
                                adj = true;
                        }
                    }
                    if (adj)
                        ctx.fillRect(c * s, r * s, s, s);
                }
            }
            // Pass 2: solid black X
            ctx.fillStyle = "#000000";
            for (let r = 0; r < 18; r++) {
                for (let c = 0; c < 18; c++) {
                    if (black[r][c])
                        ctx.fillRect(c * s, r * s, s, s);
                }
            }
        }
    }
}
