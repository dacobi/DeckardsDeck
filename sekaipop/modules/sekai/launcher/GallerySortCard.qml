import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// The sort menu: a chamfered smoked-glass HUD card that drops down under the
// header's Sort chip — six orders, with a cyan check beside the active one.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string sortMode: "date_desc"
    property var options: []     // [{ mode, label, short }]
    property bool shown: false

    signal selected(string mode)

    readonly property real rowH: 36
    readonly property real headH: 30

    width: 250
    height: headH + options.length * rowH + 12

    visible: opacity > 0.01
    opacity: root.shown ? 1 : 0
    scale: root.shown ? 1 : 0.94
    transformOrigin: Item.Top

    Behavior on opacity { NumberAnimation { duration: 120 } }
    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    CyberBox {
        x: mt.shadowOffset
        y: mt.shadowOffset
        width: parent.width
        height: parent.height
        cutTR: 12
        cutBL: 10
        fillColor: Qt.rgba(0.02, 0.02, 0.05, 0.74)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 10
        fillColor: Qt.alpha(mt.hudSurface, 0.95)
        borderWidth: 1.8
        borderColor: mt.accentFrame

        CyberStripe {
            anchors.fill: parent
            anchors.margins: 8
            mode: "grid"
            gridStep: 28
            crossSize: 2.5
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08)
        }

        Rectangle {
            x: 0
            y: 0
            width: 18
            height: 3
            color: mt.accentCyan
        }
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 20
            height: 2
            color: mt.accentYellow
        }

        // eats clicks on the card's own padding
        MouseArea { anchors.fill: parent }

        Text {
            x: 16
            y: 9
            text: "SORT BY"
            color: mt.accentCyan
            font.family: mt.monoFontFamily
            font.weight: Font.Bold
            font.pixelSize: 10
            font.letterSpacing: 1.4
        }

        Column {
            x: 6
            y: root.headH
            width: parent.width - 12

            Repeater {
                model: root.options
                delegate: CyberBox {
                    id: row
                    required property var modelData
                    readonly property bool active: modelData.mode === root.sortMode

                    width: parent.width
                    height: root.rowH
                    cutTR: 6
                    cutBL: 5
                    fillColor: row.active
                        ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                        : (rowArea.containsMouse
                            ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.09)
                            : "transparent")
                    borderWidth: row.active ? 1.2 : 0
                    borderColor: mt.accentCyan

                    MaterialIcon {
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: 18
                        weight: 600
                        color: mt.accentCyan
                        visible: row.active
                    }

                    Text {
                        x: 34
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.label
                        color: row.active ? mt.accentCyan : "#eef6ff"
                        font.family: mt.fontFamily
                        font.weight: row.active ? Font.Bold : Font.Medium
                        font.pixelSize: 13
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selected(row.modelData.mode)
                    }
                }
            }
        }
    }
}
