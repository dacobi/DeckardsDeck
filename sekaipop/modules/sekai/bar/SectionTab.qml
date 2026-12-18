import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// A small slanted label tab with a diamond, the way the game's menus name
// their sections ("FORECAST", "POWER MODE"). The popups use it to give every
// block of a card a heading, in the same plate shape.
//
//   SectionTab { text: "forecast" }
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string text: ""
    property color tabColor: mt.chipFill
    property color inkColor: mt.chipInk
    property color gemColor: mt.dark ? mt.accentMint : mt.colBorder

    implicitWidth: Math.ceil(label.implicitWidth + 36)
    implicitHeight: 24

    CyberBox {
        id: tab
        anchors.fill: parent
        cutTR: 6
        cutBL: 5
        fillColor: root.tabColor
        borderColor: mt.line
        borderWidth: 1.5
    }

    DiamondDot {
        x: 10
        y: (root.height - height) / 2
        size: 7
        lit: true
        litColor: root.gemColor
        lineColor: root.tabColor
    }

    Text {
        id: label
        x: 24
        anchors.verticalCenter: parent.verticalCenter
        text: root.text.toUpperCase()
        color: root.inkColor
        font.family: mt.fontFamily
        font.pixelSize: 10
        font.weight: Font.ExtraBold
        font.styleName: mt.fontStyleBold
        font.letterSpacing: 1.2
    }
}
