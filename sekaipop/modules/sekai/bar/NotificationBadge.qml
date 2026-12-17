import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Pure UI. Same 36px square-cle as the tray button, since it's the
// same kind of thing — a toggle-ish button that lives in the bar. Reuses
// the bell icons the Quick Panel's Notifications tile uses
// (notifications_active / notifications_off, Material Symbols Rounded)
// rather than drawing a third bell from scratch. Click opens the Quick
// Panel — the notification list lives
// there, this is just "is anything waiting, and is do-not-disturb on".
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property int count: 0
    property bool doNotDisturb: false

    // Which edge the bar is on, so the hover tag opens towards the screen.
    property string barPosition: "top"

    // What the hover tag says.
    readonly property string tipText: (root.count === 0 ? "No notifications" : root.count + (root.count === 1 ? " notification" : " notifications")) + (root.doNotDisturb ? " · do not disturb" : "")

    readonly property bool hasNotifications: !root.doNotDisturb && root.count > 0
    readonly property real idleSize: mt.pillHeight
    readonly property real activeSize: 42
    readonly property real activeZoom: root.activeSize / root.idleSize

    signal clicked()

    implicitWidth: mt.pillHeight
    implicitHeight: mt.pillHeight + mt.shadowOffset

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        ringWidth: mt.edgy ? 6 : 8
        capKeepsFill: root.hasNotifications
        ringColorTop: mt.edgy
            ? (root.hasNotifications ? mt.accentCyan : mt.hudBorder)
            : mt.ringWhite
        ringColorBottom: ringColorTop
        fillColor: mt.edgy
            ? (root.hasNotifications ? mt.accentCyan : mt.chipFill)
            : (root.doNotDisturb ? mt.surface : mt.accentCyan)
        pressed: area.pressed
        scale: mt.edgy && !pill.capsule && root.hasNotifications ? root.activeZoom : 1.0

        Behavior on fillColor {
            ColorAnimation { duration: 220 }
        }
        Behavior on scale {
            NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        }

        MaterialIcon {
            // (Capsule: the chip is dark, so the ink is the chip's own.)
            color: pill.capsule
                ? mt.capInk
                : (mt.edgy
                    ? (root.hasNotifications ? Qt.color("#07080e") : mt.chipInk)
                    : (root.doNotDisturb ? mt.ink : mt.colBorder))
            opacity: mt.edgy && root.doNotDisturb ? 0.55 : 1.0
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: mt.edgy && root.hasNotifications ? -5 : 0
            anchors.verticalCenterOffset: mt.edgy && root.hasNotifications ? 4 : 0
            size: mt.edgy && root.hasNotifications ? 15 : 18
            name: root.doNotDisturb ? "notifications_off" : "notifications_active"

            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        // Cyberpunk bare count (no colorful badge box around the number).
        Text {
            visible: mt.edgy && opacity > 0.01
            opacity: root.hasNotifications ? 1 : 0
            anchors {
                top: parent.top
                right: parent.right
                topMargin: 2
                rightMargin: 5
            }
            text: root.count > 99 ? "99+" : root.count
            color: Qt.color("#07080e")
            font.family: mt.fontFamily
            font.pixelSize: root.count > 99 ? 8 : 10
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }

        // Classic SekaiPop floating red pill badge (disabled in Cyberpunk mode).
        Rectangle {
            visible: !mt.edgy && root.hasNotifications
            anchors {
                top: parent.top
                right: parent.right
                topMargin: -2
                rightMargin: -2
            }
            radius: 8
            color: "#e0575b"
            border.width: 2
            border.color: mt.ringWhite
            implicitWidth: Math.max(16, countLabel.implicitWidth + 8)
            implicitHeight: 16

            Text {
                id: countLabel
                anchors.centerIn: parent
                text: root.count > 9 ? "9+" : root.count
                color: "#ffffff"
                font.family: mt.fontFamily
                font.pixelSize: 9
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
            antialiasing: true
        }
    }

    MouseArea {
        id: area
        anchors.centerIn: parent
        width: (mt.edgy && !pill.capsule && root.hasNotifications) ? root.activeSize : root.width
        height: (mt.edgy && !pill.capsule && root.hasNotifications) ? (root.activeSize + mt.shadowOffset) : root.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    // The hover tag (BarTip.qml): what the popup behind the click would tell you, at a glance.
    BarTip {
        shown: area.containsMouse
        pressed: area.pressed
        text: root.tipText
        barPosition: root.barPosition
    }
}
