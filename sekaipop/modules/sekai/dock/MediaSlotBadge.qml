import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.modules.common
import qs.modules.common.widgets

// Compact interactive Play/Pause corner badge for WorkspaceClip / LauncherBar
// app icons coinhabited by a playing/paused media player when Dock is Decked.
// Clicking the badge toggles playback directly without focusing/minimizing the app.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property var player: null
    property bool capsule: false
    property real keySize: 48

    readonly property bool active: root.player !== null
    readonly property bool playing: root.player !== null
        && root.player.playbackState === MprisPlaybackState.Playing
    readonly property bool hovered: badgeArea.containsMouse

    readonly property real badgeSize: Math.max(18, Math.min(24, Math.round(root.keySize * 0.38)))

    visible: root.active
    width: root.badgeSize
    height: root.badgeSize
    z: 10

    // Pulsing outer neon halo while actively playing
    Rectangle {
        id: pulseHalo
        anchors.centerIn: parent
        width: root.badgeSize
        height: root.badgeSize
        radius: width / 2
        visible: root.playing
        color: "transparent"
        border.width: 2
        border.color: mt.edgy ? mt.accentCyan : mt.accentMint
        antialiasing: true
        scale: 1.0
        opacity: 0.0

        SequentialAnimation {
            running: root.visible && root.playing
            loops: Animation.Infinite

            ParallelAnimation {
                NumberAnimation {
                    target: pulseHalo
                    property: "scale"
                    from: 0.96
                    to: 1.48
                    duration: 1200
                    easing.type: Easing.OutCubic
                }
                SequentialAnimation {
                    NumberAnimation {
                        target: pulseHalo
                        property: "opacity"
                        from: 0.0
                        to: 0.78
                        duration: 240
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: pulseHalo
                        property: "opacity"
                        from: 0.78
                        to: 0.0
                        duration: 960
                        easing.type: Easing.InQuad
                    }
                }
            }
            PauseAnimation { duration: 260 }
        }
    }

    // Badge body
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: badgeArea.pressed
            ? mt.accentCyan
            : (badgeArea.containsMouse
                ? (mt.edgy ? mt.accentCyan : mt.accentMint)
                : (root.playing
                    ? (mt.edgy ? Qt.rgba(0.04, 0.08, 0.14, 0.94) : (root.capsule ? mt.capBody : mt.surface))
                    : (mt.edgy ? Qt.rgba(0.05, 0.06, 0.10, 0.84) : (root.capsule ? mt.capBody : mt.surface))))
        border.width: 1.6
        border.color: badgeArea.containsMouse
            ? mt.accentYellow
            : (root.playing
                ? (mt.edgy ? mt.accentCyan : mt.accentMint)
                : (root.capsule ? mt.capRim : (mt.edgy ? mt.hudBorder : mt.line)))
        opacity: root.playing || badgeArea.containsMouse ? 1.0 : 0.84
        antialiasing: true
        scale: badgeArea.pressed ? 0.9 : (badgeArea.containsMouse ? 1.08 : 1.0)

        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 120 } }

        MaterialIcon {
            anchors.centerIn: parent
            name: root.playing ? "pause" : "play_arrow"
            size: Math.max(11, Math.round(root.badgeSize * 0.62))
            fill: 1
            color: (badgeArea.containsMouse || badgeArea.pressed)
                ? "#050a10"
                : (root.playing
                    ? (mt.edgy ? mt.accentCyan : mt.ink)
                    : (root.capsule ? mt.capInk : mt.inkSub))
        }
    }

    MouseArea {
        id: badgeArea
        anchors.fill: parent
        anchors.margins: -2
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            mouse.accepted = true
            if (root.player && root.player.canTogglePlaying)
                root.player.togglePlaying()
        }
    }
}
