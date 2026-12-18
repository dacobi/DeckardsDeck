import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Chamfered dark HUD icon button in the wallpaper toolbar (folder, jump, shuffle,
// refresh, wheel/grid) with a chamfered tooltip below on hover.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string icon: ""
    property string label: ""       // tooltip
    property bool active: false
    property bool badge: false

    signal clicked()

    width: 40
    height: 40

    readonly property bool hot: area.containsMouse
    readonly property real press: area.pressed ? 1 : 0

    CyberBox {
        x: mt.shadowOffset - 1 - root.press
        y: mt.shadowOffset - 1 - root.press
        width: root.width
        height: root.height
        cutTR: 7
        cutBL: 6
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    CyberBox {
        id: face
        x: root.press
        y: root.press
        width: root.width
        height: root.height
        cutTR: 7
        cutBL: 6
        fillColor: root.active
            ? Qt.tint(Qt.alpha(mt.hudSurface, 0.95),
                      Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28))
            : (root.hot
                ? Qt.tint(Qt.alpha(mt.hudSurface, 0.92),
                          Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14))
                : Qt.alpha(mt.hudSurface, 0.90))
        borderWidth: (root.active || root.hot) ? 1.8 : 1.4
        borderColor: (root.active || root.hot) ? mt.accentCyan : mt.hudBorder

        Rectangle {
            x: 0
            y: 0
            width: 9
            height: 2
            color: root.active ? mt.accentYellow : mt.accentCyan
            opacity: (root.active || root.hot) ? 1.0 : 0.45
        }

        MaterialIcon {
            anchors.centerIn: parent
            name: root.icon
            size: 22
            weight: 550
            color: (root.active || root.hot) ? mt.accentCyan : "#eef6ff"
        }

        // Notification pip (sharp yellow HUD indicator)
        Rectangle {
            visible: root.badge
            x: parent.width - 11
            y: -2
            width: 9
            height: 9
            color: mt.accentYellow
            border.width: 1.5
            border.color: "#060a12"
        }
    }

    // Chamfered HUD tooltip
    CyberBox {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height + 10
        z: 10
        width: tipText.implicitWidth + 20
        height: 26
        cutTR: 5
        cutBL: 4
        fillColor: Qt.alpha(mt.hudSurface, 0.96)
        borderWidth: 1.4
        borderColor: mt.accentCyan
        opacity: root.hot && root.label !== "" ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Text {
            id: tipText
            anchors.centerIn: parent
            text: root.label.toUpperCase()
            color: mt.accentCyan
            font.family: mt.monoFontFamily
            font.weight: Font.Bold
            font.pixelSize: 10
            font.letterSpacing: 0.7
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
