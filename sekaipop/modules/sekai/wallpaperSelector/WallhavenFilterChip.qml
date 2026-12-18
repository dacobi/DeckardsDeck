import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The Filters key in the gallery's toolbar while on Wallhaven: chamfered dark HUD
// CyberBox with active filter count badge.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property int count: 0
    property bool active: false

    signal clicked()

    readonly property bool hot: area.containsMouse
    readonly property real press: area.pressed ? 1 : 0

    width: 12 + 20 + 8 + Math.ceil(label.implicitWidth) + 8 + 24 + 12
    height: 40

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
        borderWidth: (root.active || root.hot || root.count > 0) ? 1.8 : 1.4
        borderColor: (root.active || root.hot) ? mt.accentCyan : (root.count > 0 ? mt.accentYellow : mt.hudBorder)

        MaterialIcon {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "tune"
            size: 20
            weight: 550
            color: mt.accentCyan
        }

        Text {
            id: label
            x: 12 + 20 + 8
            anchors.verticalCenter: parent.verticalCenter
            text: "FILTERS"
            color: root.active ? mt.accentCyan : "#eef6ff"
            font.family: mt.monoFontFamily
            font.weight: Font.Bold
            font.pixelSize: 12
            font.letterSpacing: 0.8
        }

        // Active filter count tag (chamfered)
        CyberBox {
            x: label.x + label.implicitWidth + 8
            anchors.verticalCenter: parent.verticalCenter
            width: 22
            height: 22
            cutTR: 4
            cutBL: 4
            fillColor: root.count > 0
                ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.22)
                : Qt.darker(mt.hudSurface, 1.2)
            borderWidth: 1.3
            borderColor: root.count > 0 ? mt.accentYellow : mt.hudBorder

            Text {
                anchors.centerIn: parent
                text: String(root.count)
                color: root.count > 0 ? mt.accentYellow : "#c8d6e8"
                font.family: mt.monoFontFamily
                font.weight: Font.Bold
                font.pixelSize: 11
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
}
