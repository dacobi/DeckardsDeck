import QtQuick
import Quickshell
import qs.modules.common

// A tiny drawing of a screen with the bar/dock on it, for position and style choices:
//   edge:    "top" | "right" | "bottom" | "left" | "decked"
//   align:   "center" | "start" (left/up) | "end" (right/down)
//   variant: "float"       a short rounded strip, inset from the edges
//            "straight"    a strip flush with the edges, square corners
//            "transparent" no strip, just the pills floating
//            "capsule"     a short, fully rounded strip, inset from the edges
//            ""            the plain strip (position choices)
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string edge: "top"
    property string align: "center"
    property string variant: ""
    property color color: mt.pInk

    implicitWidth: 40
    implicitHeight: 28

    readonly property bool decked: root.edge === "decked"
    readonly property bool vertical: root.edge === "left" || root.edge === "right"

    Rectangle {
        anchors.fill: parent
        radius: Math.min(7, root.height / 4)
        color: "transparent"
        border.width: 2
        border.color: root.color
        antialiasing: true
    }

    // Special "Decked" glyph: compact cyberdeck card in the screen with an attached strip.
    Item {
        visible: root.decked
        anchors.centerIn: parent
        width: Math.round(root.width * 0.62)
        height: Math.round(root.height * 0.62)

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.max(4, Math.round(parent.height * 0.54))
            radius: 2
            color: "transparent"
            border.width: 1.5
            border.color: root.color
            antialiasing: true
        }

        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.max(3, Math.round(parent.height * 0.30))
            radius: 1.5
            color: root.color
            antialiasing: true
        }
    }

    // The strip (or, when transparent, three pills where it would be).
    Item {
        id: strip
        visible: !root.decked
        readonly property real t: Math.max(4, Math.round(root.height * 0.27))
        readonly property real fullSpan: root.vertical ? parent.height : parent.width
        readonly property real inset: (root.variant === "float" || root.variant === "capsule") ? 5 : 0
        readonly property bool alignedShort: root.align === "start" || root.align === "end"
        readonly property real span: alignedShort
            ? Math.max(8, Math.round((fullSpan - 6) * 0.52))
            : Math.max(4, fullSpan - inset * 2)
        readonly property real alongPos: root.align === "start"
            ? 3
            : (root.align === "end" ? fullSpan - span - 3 : (fullSpan - span) / 2)

        x: root.edge === "right" ? parent.width - t : (root.vertical ? 0 : alongPos)
        y: root.edge === "bottom" ? parent.height - t : (root.vertical ? alongPos : 0)
        width: root.vertical ? t : span
        height: root.vertical ? span : t

        Rectangle {
            visible: root.variant !== "transparent"
            anchors.fill: parent
            radius: root.variant === "straight" ? 0 : (root.variant === "capsule" ? Math.min(width, height) / 2 : 3)
            color: root.color
            antialiasing: true
        }

        Repeater {
            model: root.variant === "transparent" ? 3 : 0

            delegate: Rectangle {
                required property int index
                width: root.vertical ? strip.t * 0.55 : strip.t * 0.9
                height: root.vertical ? strip.t * 0.9 : strip.t * 0.55
                radius: 2
                color: root.color
                x: root.vertical ? (strip.width - width) / 2 : strip.width * 0.10 + index * strip.width * 0.30
                y: root.vertical ? strip.height * 0.10 + index * strip.height * 0.30 : (strip.height - height) / 2
            }
        }
    }
}
