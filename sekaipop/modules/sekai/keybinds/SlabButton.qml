import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// A chamfered cyberpunk HUD button for the keybinds slab's strip and footer
// (Press keys, Reset, Take them, Cancel...).
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string label: ""
    property color fill: mt.hudSurface
    property color ink: "transparent"
    property real btnHeight: 38
    property real labelSize: 13

    readonly property bool isBrightFill: Qt.color(root.fill).hslLightness > 0.46
    readonly property color resolvedInk: root.ink.a > 0
        ? root.ink
        : (root.isBrightFill ? "#060a12" : (area.containsMouse ? mt.accentCyan : "#eef6ff"))

    signal clicked()

    implicitWidth: Math.ceil(txt.implicitWidth) + 34
    width: implicitWidth
    height: root.btnHeight + mt.shadowOffset

    CyberBox {
        y: area.pressed ? 2 : mt.shadowOffset
        width: parent.width
        height: root.btnHeight
        cutTR: 8
        cutBL: 7
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.55 : 0.30)
    }

    CyberBox {
        y: area.pressed ? mt.shadowOffset - 1 : 0
        width: parent.width
        height: root.btnHeight
        cutTR: 8
        cutBL: 7
        fillColor: root.isBrightFill
            ? (area.containsMouse ? Qt.lighter(root.fill, 1.08) : root.fill)
            : (area.containsMouse
                ? Qt.tint(Qt.alpha(root.fill, 0.94),
                          Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22))
                : Qt.alpha(root.fill, 0.92))
        borderWidth: (area.containsMouse || root.isBrightFill) ? 1.8 : 1.4
        borderColor: (area.containsMouse || root.isBrightFill) ? mt.accentCyan : mt.hudBorder

        Rectangle {
            x: 0
            y: 0
            width: 12
            height: 2
            color: root.isBrightFill ? mt.accentYellow : mt.accentCyan
            opacity: area.containsMouse ? 1.0 : 0.6
        }

        Text {
            id: txt
            anchors.centerIn: parent
            text: root.label.toUpperCase()
            color: root.resolvedInk
            font.family: mt.monoFontFamily
            font.pixelSize: root.labelSize
            font.weight: Font.Bold
            font.letterSpacing: 0.8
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
