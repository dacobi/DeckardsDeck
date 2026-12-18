import QtQuick
import QtQuick.Shapes

// Lightweight reusable Cyberpunk 45° chamfered rectangle (sharp top-left &
// bottom-right, 45° cut top-right and bottom-left) rendered via CurveRenderer
// so fills, gradients, and borders stay razor-sharp and react cleanly to live
// theme / hover / active state changes.
// Rooted in Item so child elements sit cleanly on top of the chamfered Shape,
// behaving as a drop-in replacement for Rectangle containers.
Item {
    id: root

    property real cutTR: 8
    property real cutBL: 7
    property color fillColor: "transparent"
    property bool useGradient: false
    property color gradientStart: "transparent"
    property color gradientEnd: "transparent"
    property color borderColor: "transparent"
    property real borderWidth: 0

    readonly property real effTR: Math.max(0, Math.min(root.cutTR, Math.min(root.width, root.height) * 0.45))
    readonly property real effBL: Math.max(0, Math.min(root.cutBL, Math.min(root.width, root.height) * 0.45))

    Shape {
        id: shape
        anchors.fill: parent
        z: -1
        visible: width > 2 && height > 2
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true

        readonly property LinearGradient grad: LinearGradient {
            x1: 0
            y1: 0
            x2: shape.width
            y2: shape.height
            GradientStop { position: 0.0; color: root.gradientStart }
            GradientStop { position: 1.0; color: root.gradientEnd }
        }

        ShapePath {
            strokeWidth: root.borderWidth > 0 ? root.borderWidth : -1
            strokeColor: root.borderWidth > 0 ? root.borderColor : "transparent"
            fillColor: root.useGradient ? root.gradientStart : root.fillColor
            fillGradient: root.useGradient ? shape.grad : null

            startX: 0
            startY: 0
            PathLine { x: Math.max(0, root.width - root.effTR); y: 0 }
            PathLine { x: root.width; y: root.effTR }
            PathLine { x: root.width; y: root.height }
            PathLine { x: root.effBL; y: root.height }
            PathLine { x: 0; y: Math.max(0, root.height - root.effBL) }
            PathLine { x: 0; y: 0 }
        }
    }
}
