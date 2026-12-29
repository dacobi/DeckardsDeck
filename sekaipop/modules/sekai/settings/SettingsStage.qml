import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.wallpaperSelector

// Flat 2D cyberpunk stage hosting SettingsFace.qml and WallpaperFace.qml.
// Zero 2.5D perspective, rotation, or wobble; uses a crisp pure-2D zoom + fade
// entrance and exit (`pop` + `alpha`).
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    // "settings" or "wallpapers"
    property string content: "settings"
    property string initialTarget: "desktop"
    property var source: null
    property var notificationSource: null
    property string screenName: ""
    property string clockText: "00:00"
    property string dateText: "Sun, 20  Sep"
    property bool active: false

    property real faceWidth: 1440
    property real faceHeight: 760
    property real cornerRadius: mt.settingsCornerRadius
    property real popFrom: 0.90

    property real fit: 1
    property real centerX: width * 0.5
    property real centerY: height * 0.5
    property real pixelRatio: 1

    // Pure 2D zoom + fade animation properties driven by SettingsOverlay
    property real pop: 1
    property real alpha: 1
    property bool moving: false

    readonly property alias face: face
    readonly property var wallpaperFace: wallLoader.item
    readonly property bool wallpapersUp: root.content === "wallpapers"

    property real contentK: root.content === "wallpapers" ? 1 : 0
    Behavior on contentK {
        enabled: root.active && !root.moving && root.pop >= 1 && root.alpha >= 1
        NumberAnimation {
            duration: 220
            easing.type: Easing.OutCubic
        }
    }

    signal closeRequested()
    signal wallpapersRequested()
    signal lockWallpapersRequested()
    signal desktopEditRequested()
    signal keybindsRequested()
    signal searchLeft()
    signal wallpapersCloseRequested()
    signal wallpapersLoaded()

    function openSection(pageId, sectionTitle) {
        face.openSection(pageId, sectionTitle)
    }

    function focusWallpapers() {
        if (root.wallpaperFace)
            root.wallpaperFace.forceActiveFocus()
    }

    function setTarget(which) {
        root.initialTarget = which === "lock" ? "lock" : "desktop"
        if (root.wallpaperFace) {
            root.wallpaperFace.target = root.initialTarget
            root.wallpaperFace.setSource(WallhavenService.takeSource())
        }
    }

    // Centered pivot with crisp pure-2D zoom + fade (zero rotation/wobble/3D).
    // Kept visible: true so QtQuick retains QSGNode trees while closed at opacity 0
    // (0 GPU draw calls when opacity == 0, instant frame-0 open).
    Item {
        id: pivot

        x: Math.round(root.centerX)
        y: Math.round(root.centerY)
        opacity: root.alpha
        scale: (root.popFrom + (1 - root.popFrom) * root.pop) * root.fit

        Item {
            id: panelLayer
            readonly property real pad: 16
            x: -(root.faceWidth * 0.5 + pad)
            y: -(root.faceHeight * 0.5 + pad)
            width: root.faceWidth + pad * 2
            height: root.faceHeight + pad * 2
            // Snapshot the entire 600-node panel to one 1x GPU texture only while
            // zooming/fading so it composites as a single quad at full refresh rate.
            layer.enabled: root.moving
            layer.smooth: true
            layer.textureSize: Qt.size(
                Math.max(1, Math.ceil(width * root.fit * root.pixelRatio)),
                Math.max(1, Math.ceil(height * root.fit * root.pixelRatio))
            )

            Item {
                id: panelFrame

                x: panelLayer.pad
                y: panelLayer.pad
                width: root.faceWidth
                height: root.faceHeight

            // Consume clicks inside the panel so they don't hit the background click-away scrim.
            MouseArea {
                anchors.fill: parent
                z: -20
            }

            // Flat 2D chamfered drop shadow
            CyberBox {
                anchors.fill: parent
                anchors.margins: -8
                anchors.topMargin: -2
                anchors.bottomMargin: -14
                cutTR: 22
                cutBL: 20
                fillColor: Qt.rgba(0, 0, 0, 0.48)
                borderWidth: 0
                z: -12
            }

            // Flat 2D cyberpunk HUD outer frame (sharp TL & BR, 45° chamfered TR & BL)
            CyberBox {
                anchors.fill: parent
                anchors.margins: -6
                cutTR: 20
                cutBL: 18
                fillColor: root.mt.hudSurface
                borderColor: root.mt.accentCyan
                borderWidth: 2
                z: -11
            }

            // Inner Settings face
            SettingsFace {
                id: face

                anchors.fill: parent
                opacity: 1 - root.contentK
                visible: opacity > 0.001
                enabled: !root.wallpapersUp

                source: root.source
                notificationSource: root.notificationSource
                screenName: root.screenName
                clockText: root.clockText
                dateText: root.dateText
                active: root.active
                calm: !root.moving && !root.wallpapersUp
                screenInset: 8
                cornerRadius: root.cornerRadius
                renderScale: root.fit * root.pixelRatio

                onCloseRequested: root.closeRequested()
                onWallpapersRequested: root.wallpapersRequested()
                onLockWallpapersRequested: root.lockWallpapersRequested()
                onDesktopEditRequested: root.desktopEditRequested()
                onKeybindsRequested: root.keybindsRequested()
                onSearchLeft: root.searchLeft()
            }

            // Inner Wallpapers gallery face
            Loader {
                id: wallLoader

                anchors.fill: parent
                active: (root.active || root.moving) && (root.wallpapersUp || root.contentK > 0.001)
                asynchronous: true

                readonly property real ready: wallLoader.status === Loader.Ready ? 1 : 0
                property real arrive: wallLoader.ready
                Behavior on arrive {
                    NumberAnimation {
                        duration: 120
                        easing.type: Easing.OutQuad
                    }
                }

                opacity: root.contentK * wallLoader.arrive
                visible: opacity > 0.001
                enabled: root.wallpapersUp

                onLoaded: {
                    root.setTarget(root.initialTarget)
                    root.wallpapersLoaded()
                }

                sourceComponent: Component {
                    WallpaperFace {
                        screenName: root.screenName
                        clockText: root.clockText
                        dateText: root.dateText
                        screenInset: 8
                        cornerRadius: root.cornerRadius
                        renderScale: root.fit * root.pixelRatio

                        onCloseRequested: root.wallpapersCloseRequested()
                    }
                }
            }
            }
        }
    }
}
