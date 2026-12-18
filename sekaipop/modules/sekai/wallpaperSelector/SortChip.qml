import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// The sort control in the wallpaper board's toolbar: a chamfered dark HUD CyberBox
// with sort icon, current order's short name, and expand chevron.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string label: ""
    property bool active: false

    signal clicked()

    width: Math.max(152, Math.ceil(labelMetrics.advanceWidth) + 44 + 36 + 8)
    height: 40

    TextMetrics {
        id: labelMetrics
        text: root.label.toUpperCase()
        font.family: mt.monoFontFamily
        font.weight: Font.Bold
        font.pixelSize: 12
        font.letterSpacing: 0.8
    }

    readonly property bool hot: area.containsMouse
    readonly property real press: area.pressed ? 1 : 0

    CyberBox {
        x: mt.shadowOffset - 1 - root.press
        y: mt.shadowOffset - 1 - root.press
        width: root.width
        height: root.height
        cutTR: 8
        cutBL: 7
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    CyberBox {
        x: root.press
        y: root.press
        width: root.width
        height: root.height
        cutTR: 8
        cutBL: 7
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
            width: 12
            height: 2
            color: root.active ? mt.accentYellow : mt.accentCyan
            opacity: (root.active || root.hot) ? 1.0 : 0.5
        }

        MaterialIcon {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "sort"
            size: 20
            weight: 550
            color: mt.accentCyan
        }

        Text {
            x: 40
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 40 - 34
            elide: Text.ElideRight
            text: root.label.toUpperCase()
            color: root.active ? mt.accentCyan : "#eef6ff"
            font: labelMetrics.font
        }

        MaterialIcon {
            x: parent.width - width - 10
            anchors.verticalCenter: parent.verticalCenter
            name: "expand_more"
            size: 20
            weight: 600
            color: root.active ? mt.accentCyan : "#c8d6e8"
            rotation: root.active ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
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
