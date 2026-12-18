import QtQuick
import Quickshell
import "CheatBinds.js" as CB
import qs.modules.common
import qs.modules.common.widgets

// One smoked-glass tactical HUD category card on the cheatsheet matrix:
// a category's binds as rows of sharp chamfered dark HUD keycaps + labels.
// While searching, non-matching rows dim and empty cards fade back.
//
// Size comes from CheatBinds.js, which CheatSheet uses to lay the board out.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)
    readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")

    property var note: ({ title: "", kind: "sticky", icon: "", rows: [] })
    property int slot: 0
    property string query: ""
    property int modFilter: 0

    readonly property var accents: [
        mt.accentCyan,
        mt.accentYellow,
        mt.accentFrame,
        mt.accentGreen,
        mt.attributeColors[0],
        mt.attributeColors[1],
        mt.attributeColors[2],
        mt.attributeColors[3]
    ]
    readonly property color accent: accents[root.slot % accents.length]

    readonly property real padL: 16
    readonly property real padTop: 14
    readonly property real rowsTop: padTop + 36

    readonly property var rows: note.rows
    readonly property var flags: rows.map(r => CB.matches(r, root.query, root.modFilter))
    readonly property bool filtering: query.length > 0 || modFilter !== 0
    readonly property bool hit: flags.indexOf(true) >= 0

    width: CB.NOTE_W
    height: CB.noteHeight(note)
    z: hover.hovered ? 10 : 0
    opacity: (!filtering || hit) ? 1 : 0.22
    Behavior on opacity { NumberAnimation { duration: 160 } }

    HoverHandler { id: hover }

    Item {
        id: sheet
        anchors.fill: parent
        scale: hover.hovered ? 1.015 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        CyberBox {
            id: cardFace
            anchors.fill: parent
            cutTR: 12
            cutBL: 10
            fillColor: Qt.tint(
                Qt.alpha(mt.hudSurface, 0.86),
                Qt.rgba(root.accent.r, root.accent.g, root.accent.b, hover.hovered ? 0.12 : 0.05)
            )
            borderWidth: hover.hovered ? 2.0 : 1.4
            borderColor: hover.hovered ? root.accent : Qt.alpha(mt.hudBorder, 0.78)

            // Shared GPU micro-dot mesh inset cleanly inside chamfered corners.
            Image {
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 12
                anchors.topMargin: 6
                anchors.bottomMargin: 8
                source: root.hudDotTile
                fillMode: Image.Tile
                mipmap: true
                opacity: hover.hovered ? 0.34 : 0.22
            }

            // Category accent bar top-left + yellow micro-tick bottom-right.
            Rectangle {
                x: 0
                y: 0
                width: 28
                height: 3
                color: root.accent
            }
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: 16
                height: 2
                color: mt.accentYellow
                opacity: hover.hovered ? 1.0 : 0.55
            }

            // Header divider hairline.
            Rectangle {
                x: root.padL
                y: root.padTop + 30
                width: parent.width - root.padL * 2
                height: 1
                color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.38)
            }

            // Subtle row separator hairlines.
            Repeater {
                model: Math.max(0, root.rows.length - 1)
                delegate: Rectangle {
                    required property int index
                    x: root.padL
                    y: root.rowsTop + (index + 1) * CB.ROW_H - 1
                    width: cardFace.width - root.padL * 2
                    height: 1
                    color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08)
                }
            }
        }

        // ===== title =====
        Row {
            x: root.padL
            y: root.padTop
            spacing: 8

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: root.note.icon
                size: 19
                color: root.accent
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.note.title || "").toUpperCase()
                font.family: mt.monoFontFamily
                font.pixelSize: 14
                font.bold: true
                font.letterSpacing: 1.2
                color: root.accent
            }
        }

        // ===== rows =====
        Repeater {
            model: root.rows
            delegate: Item {
                id: rowItem
                required property var modelData
                required property int index

                x: root.padL
                y: root.rowsTop + index * CB.ROW_H
                width: sheet.width - root.padL * 2
                height: CB.ROW_H
                opacity: (!root.filtering || root.flags[index]) ? 1 : 0.28
                Behavior on opacity { NumberAnimation { duration: 140 } }

                Row {
                    id: capRow
                    spacing: 4
                    anchors.verticalCenter: parent.verticalCenter

                    Repeater {
                        model: rowItem.modelData.mods.concat(rowItem.modelData.caps)
                        delegate: Item {
                            id: capItem
                            required property string modelData
                            readonly property bool dots: modelData === "…"
                            readonly property bool isMod: CB.MODS.some(m => m[0] === modelData)

                            width: dots ? 12 : Math.max(22, capText.implicitWidth + 12)
                            height: 22

                            CyberBox {
                                visible: !capItem.dots
                                anchors.fill: parent
                                cutTR: 4
                                cutBL: 3
                                fillColor: capItem.isMod
                                    ? Qt.tint(Qt.alpha(mt.hudSurface, 0.95),
                                              Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22))
                                    : Qt.darker(mt.hudSurface, 1.15)
                                borderWidth: 1.2
                                borderColor: capItem.isMod ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.85)
                            }
                            Text {
                                id: capText
                                anchors.centerIn: parent
                                text: capItem.modelData
                                font.family: mt.monoFontFamily
                                font.pixelSize: capItem.dots ? 13 : 10
                                font.bold: true
                                color: capItem.dots ? mt.accentCyan : (capItem.isMod ? mt.accentCyan : "#eef6ff")
                            }
                        }
                    }
                }

                Text {
                    anchors.left: capRow.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: rowItem.modelData.dup ? 62 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: rowItem.modelData.label
                    elide: Text.ElideRight
                    font.family: mt.fontFamily
                    font.pixelSize: 13
                    color: "#e6effa"
                }

                // two binds share this combo (straight crisp warning tag)
                CyberBox {
                    visible: rowItem.modelData.dup
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 56
                    height: 19
                    cutTR: 4
                    cutBL: 4
                    fillColor: Qt.rgba(1.0, 0.28, 0.22, 0.16)
                    borderWidth: 1.4
                    borderColor: mt.accentYellow

                    Text {
                        anchors.centerIn: parent
                        text: "DOUBLE"
                        font.family: mt.monoFontFamily
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 0.6
                        color: mt.accentYellow
                    }
                }
            }
        }
    }
}
