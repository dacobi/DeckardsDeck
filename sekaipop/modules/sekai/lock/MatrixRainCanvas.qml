import QtQuick
import qs.modules.common
import qs.services
import "../../common/functions/MatrixRainMath.js" as MRM

// High-FPS GPU Matrix rain renderer (3-layer 3D parallax + unlock-window incineration).
// Pre-bakes a 64-glyph Katakana/alphanumeric texture atlas ONCE, then renders all 3
// depth layers and incineration embers completely on the GPU via shaders/matrix_rain.frag
// at native monitor refresh rate with ~0% CPU load.
//
// Shares a single monotonic clock & per-monitor seed through MatrixRainMath (.pragma library)
// so ScreensaverOverlay, LockMatrixSurface, and LockRing's unlock texture stay 100%
// pixel-identical with zero flicker or rain reset across hand-offs.
Item {
    id: root
    clip: true

    property string screenName: ""
    property real uiScale: 1
    // "green" (classic #00ff41) | "theme" (active Deckard's Deck accent)
    property string colorMode: SettingsService.get("screensaver.color") || "green"
    // "slow" | "normal" | "fast"
    property string speedMode: SettingsService.get("screensaver.speed") || "normal"
    // When active, all 3 layers strictly clip above avoidRect.y and incinerate into GPU sparks.
    property var avoidRect: ({ active: false, x: 0, y: 0, w: 0, h: 0 })
    // Expanding radial incineration shockwave on unlock (reveals transparent live desktop inside).
    property bool unlockActive: false
    property real unlockCenterX: width * 0.5
    property real unlockCenterY: height * 0.5
    property real unlockRadius: 0
    // Animate while active. Kept API-compatible with LockMatrixSurface & ScreensaverOverlay.
    property bool running: true
    property bool stepOwner: true

    readonly property var pal: MRM.paletteFor(root.colorMode, String(Theme.accentCyan))
    readonly property real speedMult: MRM.speedMultiplier(root.speedMode)
    readonly property real monitorSeed: MRM.screenSeed(root.screenName)
    readonly property bool avoidOn: !!(root.avoidRect
        && root.avoidRect.active
        && (Number(root.avoidRect.w) || 0) > 0
        && (Number(root.avoidRect.h) || 0) > 0)

    property real simTime: MRM.currentTime()
    property real avoidBurst: 0

    // Pre-baked 512x512 (8x8 = 64 glyphs) monochrome Noto Sans Mono CJK JP Bold atlas.
    // Decoded synchronously once (<0.5ms) and shared across all monitors via Qt's image
    // cache (zero per-monitor CPU Canvas fillText work). Kept outside the clipped viewport
    // (-1024, -1024) so it never peeks through the transparent unlock shockwave hole.
    Image {
        id: atlasImage
        x: -1024
        y: -1024
        width: 512
        height: 512
        z: -1
        source: "file://" + Directories.asset("images/matrix-glyphs.png")
        asynchronous: false
        cache: true
        smooth: true
        mipmap: true
        layer.enabled: true
        layer.smooth: true
    }

    // Opaque deep Matrix backdrop (hidden during unlock shockwave so live desktop shows through).
    Rectangle {
        anchors.fill: parent
        z: 0
        visible: !root.unlockActive
        color: root.pal.bg
    }

    // Full-screen GPU 3-layer 3D parallax Matrix rain + incineration shader.
    ShaderEffect {
        id: rainShader
        anchors.fill: parent
        z: 1

        property var glyphAtlas: atlasImage
        property color primaryColor: Qt.color(root.pal.primary)
        property color headColor: Qt.color(root.pal.head)
        property color bgColor: Qt.color(root.pal.bg)
        property vector4d avoidRect: Qt.vector4d(
            root.avoidOn ? (Number(root.avoidRect.x) || 0) : 0,
            root.avoidOn ? (Number(root.avoidRect.y) || 0) : 0,
            root.avoidOn ? (Number(root.avoidRect.w) || 0) : 0,
            root.avoidOn ? (Number(root.avoidRect.h) || 0) : 0
        )
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d unlockCenter: Qt.vector2d(root.unlockCenterX, root.unlockCenterY)
        property real time: root.simTime
        property real uiScale: root.uiScale
        property real screenSeed: root.monitorSeed
        property real avoidActive: root.avoidOn ? 1.0 : 0.0
        property real avoidBurst: root.avoidBurst
        property real unlockRadius: root.unlockRadius
        property real unlockActive: root.unlockActive ? 1.0 : 0.0

        vertexShader: Directories.shader("matrix_rain.vert.qsb")
        fragmentShader: Directories.shader("matrix_rain.frag.qsb")

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("MatrixRainCanvas: matrix_rain shader failed to load (run shaders/compile-shaders.sh): " + log)
            }
        }
    }

    // Pop-in incineration burst flash whenever the unlock window appears.
    NumberAnimation {
        id: burstAnim
        target: root
        property: "avoidBurst"
        from: 1.0
        to: 0.0
        duration: 520
        easing.type: Easing.OutCubic
    }

    onAvoidOnChanged: {
        if (avoidOn) {
            burstAnim.restart()
        } else {
            burstAnim.stop()
            root.avoidBurst = 0
        }
    }

    // Native compositor-vsync clock driver (updates only 1 float uniform per frame).
    // Pauses immediately while LockState.renderPaused is true (suspend, inactive VT,
    // or post-wake DRM settle) so zero GPU flips collide with nvidia_drm modesetting.
    FrameAnimation {
        running: root.running && !LockState.renderPaused && root.width >= 16 && root.height >= 16
        onTriggered: {
            root.simTime = MRM.advanceTime(Date.now(), root.speedMult)
        }
    }

    Connections {
        target: LockState
        function onRenderPausedChanged() {
            if (!LockState.renderPaused && root.running)
                root.kick()
        }
    }

    function kick() {
        root.simTime = MRM.advanceTime(Date.now(), root.speedMult)
    }

    onRunningChanged: {
        if (running)
            root.kick()
    }

    Component.onCompleted: {
        root.simTime = MRM.advanceTime(Date.now(), root.speedMult)
    }
}
