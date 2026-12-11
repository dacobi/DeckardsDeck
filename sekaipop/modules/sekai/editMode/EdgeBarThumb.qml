import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Static miniature cyberpunk representation of the edge-docked Launcher widget
// for Edit Desktop's widget shelf (EditTraySlot.qml) and shelf drag ghost (EditDragGhost.qml).
// Avoids competing per-instance EditPreview snapshots when 0 or 2+ Launchers exist.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    implicitWidth: 148
    implicitHeight: 52

    readonly property real pad: Math.max(4, Math.round(height * 0.14))
    readonly property real anchorW: Math.max(12, Math.round(height / 3))
    readonly property real keySz: Math.max(16, Math.round(height - pad * 2))
    readonly property real gap: Math.max(4, Math.round((width - anchorW - pad * 2 - keySz * 3) / 3))

    Pill {
        anchors.fill: parent
        cornerRadius: mt.edgy ? 6 : 12
        ringWidth: 2
        fillColor: mt.edgy ? mt.hudSurface : mt.barFill
        ringColorTop: mt.edgy ? mt.accentFrame : mt.ringWhite
        ringColorBottom: ringColorTop
        shadowDx: 0
        shadowDy: 2
    }

    // 1/3-thickness cyberpunk Anchor Strip on the left end
    Rectangle {
        id: anchorCap
        x: 2
        y: 2
        width: root.anchorW - 2
        height: root.height - 4
        radius: mt.edgy ? 4 : 8
        color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22)
        border.width: 2
        border.color: mt.accentCyan
        antialiasing: true

        CyberStripe {
            anchors.centerIn: parent
            width: Math.max(8, parent.height - 12)
            height: Math.max(4, parent.width - 6)
            rotation: 90
            barWidth: 2
            gap: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.72)
        }

        Rectangle {
            x: 2
            y: (parent.height - height) / 2
            width: 4
            height: 4
            radius: 2
            color: mt.accentCyan
        }
    }

    // Three static cyberpunk app keycaps beside the Anchor Strip
    Row {
        x: root.anchorW + Math.max(5, root.gap)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.max(4, root.gap)

        Repeater {
            model: [
                { icon: "terminal", tint: mt.accentCyan },
                { icon: "language", tint: mt.accentMint },
                { icon: "folder", tint: mt.accentYellow }
            ]

            delegate: Rectangle {
                required property var modelData
                required property int index

                width: root.keySz
                height: root.keySz
                radius: mt.edgy ? 4 : 9
                color: mt.edgy ? Qt.darker(mt.hudSurface, 1.15) : mt.surface
                border.width: 1.5
                border.color: index === 0 ? mt.accentCyan : (mt.edgy ? mt.accentFrame : mt.ringWhite)
                antialiasing: true

                MaterialIcon {
                    anchors.centerIn: parent
                    name: modelData.icon
                    size: Math.round(root.keySz * 0.56)
                    weight: 600
                    color: modelData.tint
                }
            }
        }
    }
}
