import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// One choice in the Wallhaven sort menu (Top ranges), Filters card (categories,
// shape, minimum size), and message actions: chamfered dark HUD CyberBox chip.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string text: ""
    property string icon: ""
    property bool on: false
    property bool available: true

    signal clicked()

    readonly property real keyH: 30

    width: Math.ceil(row.implicitWidth) + 24
    height: root.keyH + 3
    opacity: root.available ? 1 : 0.45

    CyberBox {
        y: area.pressed ? 2 : 0
        width: parent.width
        height: root.keyH
        cutTR: 6
        cutBL: 5
        fillColor: root.on
            ? Qt.tint(Qt.alpha(mt.hudSurface, 0.96),
                      Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28))
            : (area.containsMouse
                ? Qt.tint(Qt.alpha(mt.hudSurface, 0.92),
                          Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.12))
                : Qt.darker(mt.hudSurface, 1.12))
        borderWidth: (root.on || area.containsMouse) ? 1.6 : 1.2
        borderColor: (root.on || area.containsMouse) ? mt.accentCyan : mt.hudBorder
    }

    Row {
        id: row
        x: 12
        y: (root.keyH - height) / 2 + (area.pressed ? 2 : 0)
        spacing: 5

        MaterialIcon {
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.icon
            size: 15
            weight: 700
            color: root.on ? mt.accentCyan : "#d8e6f6"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.on ? mt.accentCyan : "#eef6ff"
            font.family: mt.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Bold
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.available
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
