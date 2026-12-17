import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Pure UI notification pill in the bar.
// Idle (0 unread or Do Not Disturb): compact 36px square matching the utility
// pill's colors. When unread notifications arrive: switches to active-workspace
// cyan, grows cleanly in layout space (42px tall, wide enough for icon + count
// centered inline like ResourceIndicator's CPU/RAM pills) with zero bouncing.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property int count: 0
    property bool doNotDisturb: false
    property bool vertical: false

    // Which edge the bar is on, so the hover tag opens towards the screen.
    property string barPosition: "top"

    // What the hover tag says.
    readonly property string tipText: (root.count === 0 ? "No notifications" : root.count + (root.count === 1 ? " notification" : " notifications")) + (root.doNotDisturb ? " · do not disturb" : "")

    readonly property bool hasNotifications: !root.doNotDisturb && root.count > 0
    readonly property real activeSize: 42
    readonly property color activeInk: Qt.color("#07080e")
    readonly property string countText: root.count > 99 ? "99+" : String(root.count)

    readonly property real targetWidth: root.vertical
        ? pill.barVWidth
        : (root.hasNotifications
            ? Math.max(root.activeSize, row.implicitWidth + (pill.capsule ? 20 : 24))
            : mt.pillHeight)
    readonly property real targetHeight: root.vertical
        ? (root.hasNotifications
            ? Math.max(root.activeSize, vcol.implicitHeight + (pill.capsule ? 4 : 2 * pill.ringWidth) + 12) + mt.shadowOffset
            : mt.pillHeight + mt.shadowOffset)
        : ((root.hasNotifications && !pill.capsule ? root.activeSize : mt.pillHeight) + mt.shadowOffset)

    signal clicked()

    implicitWidth: root.targetWidth
    implicitHeight: root.targetHeight

    Behavior on implicitWidth {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on implicitHeight {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        ringWidth: 6
        capKeepsFill: root.hasNotifications
        ringColorTop: root.hasNotifications ? mt.accentCyan : mt.hudBorder
        ringColorBottom: ringColorTop
        fillColor: root.hasNotifications ? mt.accentCyan : mt.chipFill
        pressed: area.pressed

        Behavior on fillColor {
            ColorAnimation { duration: 220 }
        }

        // Standing bar layout: icon centered above count (matches ResourceIndicator).
        Column {
            id: vcol
            visible: root.vertical
            anchors.centerIn: parent
            spacing: 1

            MaterialIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: root.doNotDisturb ? "notifications_off" : "notifications_active"
                size: 18
                color: pill.capsule ? mt.capInk : (root.hasNotifications ? root.activeInk : mt.chipInk)
                opacity: root.doNotDisturb ? 0.55 : 1.0
            }

            Text {
                visible: root.hasNotifications
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.countText
                color: pill.capsule ? mt.capInk : root.activeInk
                font.family: mt.fontFamily
                font.pixelSize: mt.fontSizeInfo
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }

        // Flat bar layout: icon + count centered inline (matches ResourceIndicator CPU/RAM pills).
        RowLayout {
            id: row
            visible: !root.vertical
            anchors.centerIn: parent
            spacing: 5

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                name: root.doNotDisturb ? "notifications_off" : "notifications_active"
                size: 18
                color: pill.capsule ? mt.capInk : (root.hasNotifications ? root.activeInk : mt.chipInk)
                opacity: root.doNotDisturb ? 0.55 : 1.0
            }

            Text {
                visible: root.hasNotifications
                Layout.alignment: Qt.AlignVCenter
                text: root.countText
                color: pill.capsule ? mt.capInk : root.activeInk
                font.family: mt.fontFamily
                font.pixelSize: mt.fontSizeInfo
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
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
