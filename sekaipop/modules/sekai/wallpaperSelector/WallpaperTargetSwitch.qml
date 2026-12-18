import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// The "which wallpaper am I choosing?" switch in the wallpaper header:
// Desktop | Lockscreen. Chamfered dark HUD segmented switch with a sliding
// cyan (Desktop) or yellow (Lockscreen) CyberBox thumb.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string current: "desktop"      // "desktop" | "lock"
    signal picked(string id)

    readonly property bool lock: root.current === "lock"
    readonly property real slot: (root.width - 6) / 2

    property color thumbAccent: root.lock ? mt.accentYellow : mt.accentCyan
    Behavior on thumbAccent { ColorAnimation { duration: 200 } }

    width: 292
    height: 40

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

    CyberBox {
        anchors.fill: parent
        cutTR: 10
        cutBL: 8
        fillColor: Qt.alpha(mt.hudSurface, 0.92)
        borderWidth: 1.8
        borderColor: mt.hudBorder
    }

    CyberBox {
        y: 3
        height: root.height - 6
        width: root.slot
        x: 3 + (root.lock ? root.slot : 0)
        cutTR: 7
        cutBL: 6
        fillColor: Qt.tint(Qt.alpha(mt.hudSurface, 0.96),
                           Qt.rgba(root.thumbAccent.r, root.thumbAccent.g, root.thumbAccent.b, 0.28))
        borderWidth: 1.6
        borderColor: root.thumbAccent

        Rectangle {
            x: 0
            y: 0
            width: 14
            height: 2
            color: root.thumbAccent
        }

        Behavior on x {
            NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
        }
    }

    Repeater {
        model: [
            { id: "desktop", label: "DESKTOP", icon: "desktop_windows" },
            { id: "lock", label: "LOCKSCREEN", icon: "lock" }
        ]

        delegate: Item {
            id: seg
            required property var modelData
            required property int index
            readonly property bool on: seg.modelData.id === root.current

            x: 3 + seg.index * root.slot
            y: 0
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
                    color: seg.on ? root.thumbAccent : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: seg.modelData.label
                    color: seg.on ? root.thumbAccent : "#c8d6e8"
                    font.family: mt.monoFontFamily
                    font.weight: Font.Bold
                    font.pixelSize: 12
                    font.letterSpacing: 0.9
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
