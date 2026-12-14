import QtQuick
import qs.modules.common
import qs.services
import "../../common/functions/MatrixRainMath.js" as MRM

// High-FPS GPU textured (or cleared pure-black) lockscreen renderer.
// Renders the monitor's chosen lockscreen wallpaper (aspect-cropped once into a
// non-live ShaderEffectSource, 0% idle GPU) or a pure #000000 screen when cleared:
//   - Pond-ripple wake shockwave (`rippleEnabled`): when user input opens or moves
//     the login window, radiates concentric water ripples continuously across every
//     monitor from `LockState.rippleOriginX/Y` via `shaders/lock_texture.frag`.
//   - Expanding radial incineration (`unlockActive`): burns away the texture with
//     the same white->amber->crimson fire rim & radial sparks as MatrixRainCanvas,
//     revealing the live desktop transparently inside the expanding circle.
Item {
    id: root
    clip: true

    property string screenName: ""
    property real uiScale: 1
    // Monitor origin in global desktop coordinates (matches LockState.rippleOriginX/Y).
    property real screenX: 0
    property real screenY: 0
    // True on real WlSessionLockSurface; false on LockRing's unlock handoff copy.
    property bool rippleEnabled: true

    // Expanding radial incineration shockwave on unlock (reveals transparent live desktop inside).
    property bool unlockActive: false
    property real unlockCenterX: width * 0.5
    property real unlockCenterY: height * 0.5
    property real unlockRadius: 0

    readonly property string texturePath: WallpaperService.lockTexturePathFor(root.screenName)
    readonly property bool hasTexture: root.texturePath !== "" && bgImg.status === Image.Ready
    readonly property var texColors: root.hasTexture ? ThemeService.lockHudColorsFor(root.screenName) : null
    readonly property real monitorSeed: MRM.screenSeed(root.screenName)

    property real rippleTime: 0.0
    property bool rippleRunning: false

    function refreshSource() {
        if (root.width > 0 && root.height > 0)
            texSource.scheduleUpdate()
    }

    // Offscreen source captured once per texture/size change (live: false -> zero per-frame FBO cost).
    Item {
        id: bgSourceItem
        anchors.fill: parent
        z: -2

        Rectangle {
            anchors.fill: parent
            color: "#000000"
        }

        Image {
            id: bgImg
            anchors.fill: parent
            visible: root.texturePath !== ""
            source: root.texturePath !== "" ? ("file://" + root.texturePath) : ""
            fillMode: Image.PreserveAspectCrop
            clip: true
            asynchronous: false
            cache: true
            smooth: true
            mipmap: true

            onStatusChanged: {
                if (status === Image.Ready)
                    root.refreshSource()
            }
        }
    }

    ShaderEffectSource {
        id: texSource
        sourceItem: bgSourceItem
        hideSource: true
        visible: false
        live: false
        smooth: true
    }

    onTexturePathChanged: root.refreshSource()
    onWidthChanged: root.refreshSource()
    onHeightChanged: root.refreshSource()

    // Opaque pure-black backdrop behind the shader while locked (hidden during unlock
    // shockwave so the live desktop shows straight through the expanding circle).
    Rectangle {
        anchors.fill: parent
        z: 0
        visible: !root.unlockActive
        color: "#000000"
    }

    // Full-screen GPU pond-ripple & radial unlock incineration shader.
    ShaderEffect {
        id: textureShader
        anchors.fill: parent
        z: 1

        property var source: texSource
        property color accentColor: root.texColors ? root.texColors.accent : Qt.color(String(Theme.accentCyan))
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d rippleCenter: Qt.vector2d(
            LockState.rippleOriginX - root.screenX,
            LockState.rippleOriginY - root.screenY
        )
        property vector2d unlockCenter: Qt.vector2d(root.unlockCenterX, root.unlockCenterY)
        property real uiScale: root.uiScale
        property real screenSeed: root.monitorSeed
        property real hasTexture: root.hasTexture ? 1.0 : 0.0
        property real rippleTime: root.rippleTime
        property real rippleActive: (root.rippleRunning && !root.unlockActive && !LockState.renderPaused) ? 1.0 : 0.0
        property real unlockRadius: root.unlockRadius
        property real unlockActive: root.unlockActive ? 1.0 : 0.0

        vertexShader: Directories.shader("lock_texture.vert.qsb")
        fragmentShader: Directories.shader("lock_texture.frag.qsb")

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("LockTextureCanvas: lock_texture shader failed to load (run shaders/compile-shaders.sh): " + log)
            }
        }
    }

    // Stone-in-a-pond water-ripple shockwave across all monitors when the login card opens.
    NumberAnimation {
        id: rippleAnim
        target: root
        property: "rippleTime"
        from: 0.0
        to: 2.6
        duration: 2600
        easing.type: Easing.Linear
        onFinished: root.rippleRunning = false
    }

    function stopRipple() {
        rippleAnim.stop()
        root.rippleRunning = false
        root.rippleTime = 0.0
    }

    Connections {
        target: LockState
        function onRippleTriggerChanged() {
            if (root.rippleEnabled && !LockState.renderPaused && !root.unlockActive && LockState.locked) {
                root.rippleRunning = true
                rippleAnim.restart()
            }
        }
        function onRenderPausedChanged() {
            if (LockState.renderPaused)
                root.stopRipple()
        }
    }

    onUnlockActiveChanged: {
        if (unlockActive)
            root.stopRipple()
    }

    Component.onCompleted: {
        root.refreshSource()
        Qt.callLater(root.refreshSource)
    }
}
