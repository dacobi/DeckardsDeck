import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Compact square icon pill for bar quick-action modules (Power, Settings, Dock).
// Matches NotificationBadge.qml's resting geometry, Capsule chip behavior, active
// accent highlight, press depression, and hover BarTip.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string icon: "circle"
    property string tipText: ""
    property bool active: false
    property bool dangerTint: false
    property bool vertical: false
    property string barPosition: "top"

    signal clicked()

    readonly property color activeFill: root.dangerTint ? mt.accentFrame : mt.accentCyan
    readonly property color activeRing: root.dangerTint ? mt.accentYellow : mt.accentCyan
    readonly property color activeInk: root.dangerTint ? Qt.color("#ffffff") : Qt.color("#07080e")
    readonly property var barWin: QsWindow.window
    readonly property bool probeHovered: root.barWin !== null
        && typeof root.barWin.hoverProbeContains === "function"
        && root.barWin.hoverProbeContains(root)
    readonly property bool hovered: hover.hovered || area.containsMouse || root.probeHovered

    implicitWidth: root.vertical ? pill.barVWidth : mt.pillHeight
    implicitHeight: mt.pillHeight + mt.shadowOffset

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        ringWidth: 6
        capKeepsFill: root.active
        ringColorTop: root.active ? root.activeRing
            : (root.hovered ? mt.accentCyan : mt.hudBorder)
        ringColorBottom: ringColorTop
        fillColor: root.active ? root.activeFill : mt.chipFill
        pressed: area.pressed

        Behavior on fillColor {
            ColorAnimation { duration: 180 }
        }

        MaterialIcon {
            anchors.centerIn: parent
            name: root.icon
            size: 18
            color: root.active ? root.activeInk
                : (pill.capsule ? mt.capInk : mt.chipInk)
        }
    }

    HoverHandler {
        id: hover
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    BarTip {
        shown: root.hovered && root.tipText !== ""
        pressed: area.pressed
        text: root.tipText
        barPosition: root.barPosition
    }
}
