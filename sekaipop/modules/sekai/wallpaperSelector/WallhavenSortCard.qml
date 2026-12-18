import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/WallhavenMath.js" as WH

// The sort menu while the gallery is on Wallhaven: chamfered smoked-glass HUD card.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string sort: "toplist"
    property string range: "1M"
    property bool hasQuery: false
    property bool shown: false

    signal selected(string sort, string range)

    readonly property real rowH: 36
    readonly property real headH: 30
    readonly property var notes: ({ relevance: "needs a search", random: "new each time" })

    width: Math.ceil(Math.max(220, widest.width + 36 + 16 + 12, rangesSize.implicitWidth + 30 + 6 + 12))
    height: headH + WH.SORTS.length * rowH + rangesSize.implicitHeight + 6 + 12

    visible: opacity > 0.01
    opacity: root.shown ? 1 : 0
    scale: root.shown ? 1 : 0.94
    transformOrigin: Item.Top

    Behavior on opacity { NumberAnimation { duration: 120 } }
    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    Row {
        id: rangesSize
        visible: false
        spacing: 4
        Repeater {
            model: WH.TOP_RANGES
            delegate: WallhavenChip {
                required property var modelData
                text: modelData.id.toUpperCase()
            }
        }
    }

    TextMetrics {
        id: widest
        font.family: mt.fontFamily
        font.pixelSize: 13
        font.weight: Font.Bold
        text: "Relevance          needs a search"
    }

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

        MouseArea { anchors.fill: parent }

        Text {
            x: 16
            y: 9
            text: "SORT WALLHAVEN BY"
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
                model: WH.SORTS

                delegate: Column {
                    id: entry
                    required property var modelData
                    readonly property bool active: modelData.id === root.sort
                    readonly property bool usable: modelData.id !== "relevance" || root.hasQuery
                    width: parent.width

                    CyberBox {
                        id: row
                        width: parent.width
                        height: root.rowH
                        cutTR: 6
                        cutBL: 5
                        fillColor: entry.active
                            ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                            : (rowArea.containsMouse && entry.usable
                                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.09)
                                : "transparent")
                        borderWidth: entry.active ? 1.2 : 0
                        borderColor: mt.accentCyan
                        opacity: entry.usable ? 1 : 0.45

                        MaterialIcon {
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            name: "check"
                            size: 18
                            weight: 600
                            color: mt.accentCyan
                            visible: entry.active
                        }

                        Text {
                            x: 34
                            anchors.verticalCenter: parent.verticalCenter
                            text: entry.modelData.label
                            color: entry.active ? mt.accentCyan : "#eef6ff"
                            font.family: mt.fontFamily
                            font.weight: entry.active ? Font.Bold : Font.Medium
                            font.pixelSize: 13
                        }

                        Text {
                            visible: root.notes[entry.modelData.id] !== undefined
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.notes[entry.modelData.id] || ""
                            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.58)
                            font.family: mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            enabled: entry.usable
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selected(entry.modelData.id, root.range)
                        }
                    }

                    Item {
                        visible: entry.modelData.id === "toplist"
                        width: parent.width
                        height: visible ? rangesSize.implicitHeight + 6 : 0

                        Row {
                            x: 30
                            spacing: 4

                            Repeater {
                                model: WH.TOP_RANGES
                                delegate: WallhavenChip {
                                    required property var modelData
                                    text: modelData.id.toUpperCase()
                                    on: root.sort === "toplist" && root.range === modelData.id
                                    onClicked: root.selected("toplist", modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
