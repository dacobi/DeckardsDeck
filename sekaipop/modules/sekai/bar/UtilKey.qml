import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// One utility button *inside* the long bar of UtilButtons.qml: just a
// Material Symbols glyph, no pill of its own (the bar is the pill).
// `active` lights it up (a rounded highlight filled with `activeFill`,
// dark glyph) for the ones that have a state: muted mic, performance
// profile, recording. Hover and press get a soft white wash, and the
// glyph dips slightly while pressed.
//
//   UtilKey { icon: "mic"; active: muted; onClicked: toggleMic() }
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string icon: ""
    property string textLabel: ""
    property bool active: false
    property color activeFill: mt.accentCyan

    // The key's name (the flyout's caption shows it while the pointer is over it)
    // and whether the pointer is over it right now.
    property string label: ""
    readonly property bool rawHovered: hover.hovered || area.containsMouse
    readonly property bool hovered: root.rawHovered && (!root.tip || barTip.pointerOver)

    // The bar's own pill shows the key's name as a hover tag (tip: true, with the bar's edge so
    // it opens towards the screen). The flyout keypad has a caption for that instead.
    property bool tip: false
    property string barPosition: "top"

    // The bar's pill uses 30 x 24 and a 20 px glyph; the flyout's keypad bigger ones.
    property real keyWidth: 30
    property real keyHeight: 24
    property int iconSize: 20

    signal clicked()

    implicitWidth: root.keyWidth
    implicitHeight: root.keyHeight

    // Highlight behind the glyph: cyberpunk chamfered backdrop when edgy, otherwise
    // rounded fill when active / subtle wash on hover or press.
    CyberBox {
        visible: mt.edgy
        anchors.fill: parent
        anchors.margins: 2
        cutTR: 5
        cutBL: 4
        fillColor: root.active ? root.activeFill : mt.chipInk
        borderWidth: root.active ? 1 : 0
        borderColor: mt.accentCyan
        opacity: root.active ? 1
            : (area.pressed ? 0.24 : (root.hovered ? 0.12 : 0))

        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    Rectangle {
        visible: !mt.edgy
        anchors.fill: parent
        anchors.margins: 2
        radius: 8
        antialiasing: true
        color: root.active ? root.activeFill : mt.chipInk
        opacity: root.active ? 1
            : (area.pressed ? 0.24 : (root.hovered ? 0.12 : 0))

        Behavior on opacity { NumberAnimation { duration: 120 } }
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    MaterialIcon {
        visible: root.textLabel === ""
        anchors.centerIn: parent
        name: root.icon
        size: root.iconSize
        color: root.active ? mt.colBorder : mt.chipInk
        scale: area.pressed ? 0.84 : 1

        Behavior on scale {
            NumberAnimation {
                duration: area.pressed ? 70 : 220
                easing.type: area.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: 2.2
            }
        }
    }

    Text {
        visible: root.textLabel !== ""
        anchors.centerIn: parent
        text: root.textLabel
        color: root.active ? mt.colBorder : mt.chipInk
        font.family: mt.fontFamily
        font.pixelSize: Math.max(10, Math.round(root.iconSize * 0.6))
        font.weight: Font.ExtraBold
        font.styleName: mt.fontStyleBold
        scale: area.pressed ? 0.84 : 1

        Behavior on scale {
            NumberAnimation {
                duration: area.pressed ? 70 : 220
                easing.type: area.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: 2.2
            }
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
        id: barTip
        shown: root.tip && root.rawHovered
        pressed: area.pressed
        text: root.label
        barPosition: root.barPosition
    }
}
