import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/WallhavenMath.js" as WH

// The Filters card under the gallery's Filters key while on Wallhaven:
// smoked-glass CyberBox HUD card with quick tags, categories, shape, size, and colour swatches.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property string query: ""
    property var filters: WH.DEFAULT_FILTERS
    property string screenLabel: ""
    property bool shown: false

    signal queryPicked(string query)
    signal categoriesPicked(var categories)
    signal picked(string key, string value)
    signal resetRequested()

    readonly property real pad: 16
    readonly property real swatch: 20
    readonly property int perRow: 15

    width: Math.ceil(Math.max(tags.implicitWidth, cats.implicitWidth, shapes.implicitWidth, sizes.implicitWidth,
                              colours.implicitWidth, foot.implicitWidth) + 2 * root.pad)
    height: col.implicitHeight + 2 * 14

    visible: opacity > 0.01
    opacity: root.shown ? 1 : 0
    scale: root.shown ? 1 : 0.94
    transformOrigin: Item.Top

    Behavior on opacity { NumberAnimation { duration: 120 } }
    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    component Head: Text {
        readonly property var mt: Theme.of(QsWindow.window)
        color: mt.accentCyan
        font.family: mt.monoFontFamily
        font.weight: Font.Bold
        font.pixelSize: 10
        font.letterSpacing: 1.4
    }

    CyberBox {
        x: mt.shadowOffset
        y: mt.shadowOffset
        width: parent.width
        height: parent.height
        cutTR: 14
        cutBL: 12
        fillColor: Qt.rgba(0.02, 0.02, 0.05, 0.74)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    CyberBox {
        anchors.fill: parent
        cutTR: 14
        cutBL: 12
        fillColor: Qt.alpha(mt.hudSurface, 0.96)
        borderWidth: 1.8
        borderColor: mt.accentFrame

        CyberStripe {
            anchors.fill: parent
            anchors.margins: 10
            mode: "grid"
            gridStep: 28
            crossSize: 2.5
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08)
        }

        Rectangle {
            x: 0
            y: 0
            width: 22
            height: 3
            color: mt.accentCyan
        }
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 24
            height: 2
            color: mt.accentYellow
        }

        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: root.pad
            y: 14
            spacing: 7

            Head { text: "QUICK TAGS" }
            Row {
                id: tags
                spacing: 5
                Repeater {
                    model: WH.QUICK_TAGS
                    delegate: WallhavenChip {
                        required property var modelData
                        text: modelData.label
                        on: WH.hasQuickTag(root.query, modelData.id)
                        onClicked: root.queryPicked(WH.toggleQuickTag(root.query, modelData.id))
                    }
                }
            }

            Head { text: "CATEGORIES"; topPadding: 4 }
            Row {
                id: cats
                spacing: 5
                Repeater {
                    model: WH.CATEGORIES
                    delegate: WallhavenChip {
                        required property string modelData
                        readonly property var list: Array.isArray(root.filters.categories) && root.filters.categories.length > 0
                            ? root.filters.categories : WH.DEFAULT_FILTERS.categories
                        text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                        on: list.indexOf(modelData) >= 0
                        onClicked: {
                            const next = on ? list.filter(c => c !== modelData) : list.concat([modelData])
                            if (next.length > 0)
                                root.categoriesPicked(next)
                        }
                    }
                }
            }

            Head { text: "SHAPE"; topPadding: 4 }
            Row {
                id: shapes
                spacing: 5
                Repeater {
                    model: WH.SHAPES
                    delegate: WallhavenChip {
                        required property var modelData
                        text: modelData.label
                        on: (root.filters.shape || WH.DEFAULT_FILTERS.shape) === modelData.id
                        onClicked: root.picked("shape", modelData.id)
                    }
                }
            }

            Head { text: "AT LEAST"; topPadding: 4 }
            Row {
                id: sizes
                spacing: 5
                Repeater {
                    model: WH.AT_LEAST
                    delegate: WallhavenChip {
                        required property var modelData
                        icon: modelData.id === "screen" ? "desktop_windows" : ""
                        text: modelData.id === "screen" && root.screenLabel !== ""
                            ? "This screen · " + root.screenLabel : modelData.label
                        on: (root.filters.atLeast || WH.DEFAULT_FILTERS.atLeast) === modelData.id
                        onClicked: root.picked("atLeast", modelData.id)
                    }
                }
            }

            Head { text: "COLOUR"; topPadding: 4 }
            Row {
                id: colours
                spacing: 8

                WallhavenChip {
                    text: "Any"
                    on: (root.filters.colour || "") === ""
                    onClicked: root.picked("colour", "")
                }

                Grid {
                    columns: root.perRow
                    spacing: 4

                    Repeater {
                        model: WH.COLOURS
                        delegate: Rectangle {
                            id: sw
                            required property string modelData
                            readonly property bool on: root.filters.colour === modelData
                            width: root.swatch
                            height: root.swatch
                            radius: 0
                            color: modelData
                            border.width: sw.on ? 2.5 : 1.2
                            border.color: sw.on ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.72)

                            MaterialIcon {
                                visible: sw.on
                                anchors.centerIn: parent
                                name: "check"
                                size: 12
                                weight: 700
                                color: Qt.color(sw.modelData).hslLightness > 0.55 ? "#000000" : "#ffffff"
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.picked("colour", sw.on ? "" : sw.modelData)
                            }
                        }
                    }
                }
            }

            Item {
                id: foot
                width: Math.max(implicitWidth, root.width - 2 * root.pad)
                implicitWidth: applies.implicitWidth + 24 + resetChip.width
                height: resetChip.height

                Text {
                    id: applies
                    anchors.verticalCenter: parent.verticalCenter
                    text: "APPLIES IN REALTIME"
                    color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.62)
                    font.family: mt.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.9
                }

                WallhavenChip {
                    id: resetChip
                    anchors.right: parent.right
                    text: "Reset filters"
                    available: WH.filterCount(root.filters) > 0 || !WH.isDefaultQuery(root.query)
                    onClicked: root.resetRequested()
                }
            }
        }
    }
}
