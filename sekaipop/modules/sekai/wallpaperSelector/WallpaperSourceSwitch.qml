import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Where the gallery's pictures come from: My folder | Wallhaven (WallhavenService.qml).
// Chamfered dark HUD segmented switch with a sliding cyan CyberBox thumb.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string current: "folder"      // "folder" | "wallhaven"
    signal picked(string id)

    readonly property var choices: [
        { id: "folder", label: "MY FOLDER", icon: "folder" },
        { id: "wallhaven", label: "WALLHAVEN", icon: "travel_explore" }
    ]
    readonly property int currentIndex: root.current === "wallhaven" ? 1 : 0

    // icon 18 + gap 7 + label, 16 each side
    readonly property real slot: Math.ceil(Math.max(m0.width, m1.width) + 18 + 7 + 34)

    width: 2 * root.slot + 6
    height: 40

    TextMetrics {
        id: m0
        text: root.choices[0].label
        font.family: mt.monoFontFamily
        font.weight: Font.Bold
        font.pixelSize: 12
        font.letterSpacing: 0.9
    }
    TextMetrics {
        id: m1
        text: root.choices[1].label
        font: m0.font
    }

    // Wireframe ghost shadow
    CyberBox {
        x: mt.shadowOffset - 1
        y: mt.shadowOffset - 1
        width: root.width
        height: root.height
        cutTR: 10
        cutBL: 8
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    // Smoked-glass track
    CyberBox {
        anchors.fill: parent
        cutTR: 10
        cutBL: 8
        fillColor: Qt.alpha(mt.hudSurface, 0.92)
        borderWidth: 1.8
        borderColor: mt.hudBorder
    }

    // Sliding chamfered cyan thumb
    CyberBox {
        y: 3
        height: root.height - 6
        width: root.slot
        x: 3 + root.currentIndex * root.slot
        cutTR: 7
        cutBL: 6
        fillColor: Qt.tint(Qt.alpha(mt.hudSurface, 0.96),
                           Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.32))
        borderWidth: 1.6
        borderColor: mt.accentCyan

        Rectangle {
            x: 0
            y: 0
            width: 14
            height: 2
            color: mt.accentYellow
        }

        Behavior on x {
            NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
        }
    }

    Repeater {
        model: root.choices

        delegate: Item {
            id: seg
            required property var modelData
            required property int index
            readonly property bool on: seg.index === root.currentIndex

            x: 3 + seg.index * root.slot
            width: root.slot
            height: root.height

            Row {
                anchors.centerIn: parent
                spacing: 7

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: seg.modelData.icon
                    size: 18
                    weight: 600
                    color: seg.on ? mt.accentCyan : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: seg.modelData.label
                    color: seg.on ? mt.accentCyan : "#c8d6e8"
                    font: m0.font
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.picked(seg.modelData.id)
            }
        }
    }
}
