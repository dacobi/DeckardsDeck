import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.settings
import "../../common/functions/KeyBinds.js" as KB
import "KeybindsLayout.js" as KL

// The List view: the groups down the left as tall keys, the actions of the chosen group in a
// card on the right (all groups at once while something is searched for). A row is the
// action's name, its keys, a "changed" mark and a reset button; click it to choose it, then
// use the strip's Press keys. SekaiPop's own actions only: window and workspace keys are
// Hyprland's. "Open apps" is the modifier tap (Super by default); it can be moved to an Alt
// or Ctrl tap or cleared like any other.
Item {
    id: root

    required property var panel

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    readonly property bool searching: root.panel.query.trim() !== ""
    readonly property var shownRows: KL.listRows(KeybindService.rows, root.panel.group, root.panel.query)
    readonly property var listModel: root.shownRows
    readonly property real railW: 200
    readonly property real cardR: 30

    implicitHeight: 476

    // ===== the groups =====
    Column {
        id: rail
        width: root.railW
        spacing: 18
        opacity: root.searching ? 0.45 : 1

        Repeater {
            model: KB.GROUPS

            delegate: SlabKey {
                required property string modelData

                width: rail.width - 14
                keyHeight: 46
                label: modelData.toUpperCase()
                labelSize: 14
                fill: root.mt.hudSurface
                accent: KL.themeColorOf(modelData, root.mt)
                selected: !root.searching && root.panel.group === modelData
                onClicked: {
                    root.panel.query = ""
                    root.panel.clearSearchField()
                    root.panel.group = modelData
                }
            }
        }
    }

    // ===== the card =====
    Item {
        id: card
        x: root.railW + 16
        width: root.width - x
        height: root.height - root.mt.shadowOffset - 2

        CyberBox {
            y: root.mt.shadowOffset
            width: parent.width
            height: parent.height
            cutTR: 14
            cutBL: 12
            fillColor: Qt.rgba(0.02, 0.02, 0.05, 0.72)
            borderWidth: 1.2
            borderColor: Qt.rgba(root.mt.line.r, root.mt.line.g, root.mt.line.b, 0.45)
        }

        CyberBox {
            id: face
            anchors.fill: parent
            cutTR: 14
            cutBL: 12
            fillColor: Qt.alpha(root.mt.hudSurface, 0.92)
            borderWidth: 1.8
            borderColor: root.mt.accentFrame

            CyberStripe {
                anchors.fill: parent
                anchors.margins: 10
                mode: "grid"
                gridStep: 32
                crossSize: 2.5
                color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.08)
            }

            Rectangle {
                x: 0
                y: 0
                width: 24
                height: 3
                color: root.mt.accentCyan
            }
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: 26
                height: 3
                color: root.mt.accentYellow
            }

            Text {
                x: 32
                y: 14
                text: "ACTION"
                color: root.mt.accentCyan
                font.family: root.mt.monoFontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.5
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 40
                y: 14
                text: "KEYS"
                color: root.mt.accentCyan
                font.family: root.mt.monoFontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.5
            }

            ListView {
                id: list
                x: 14
                y: 40
                width: face.width - 28
                height: face.height - 40 - 14
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.listModel

                delegate: Item {
                    id: row
                    required property var modelData

                    readonly property bool sel: modelData.id === root.panel.selectedId
                    readonly property bool changed: modelData.changed === true
                    readonly property color groupAccent: KL.themeColorOf(row.modelData.group, root.mt)

                    width: list.width - 14
                    height: 54

                    CyberBox {
                        anchors.fill: parent
                        anchors.margins: 2
                        cutTR: 8
                        cutBL: 7
                        fillColor: row.sel
                            ? Qt.tint(Qt.alpha(root.mt.hudSurface, 0.94),
                                      Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.22))
                            : (rowArea.containsMouse
                                ? Qt.tint(Qt.alpha(root.mt.hudSurface, 0.85),
                                          Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.10))
                                : "transparent")
                        borderWidth: row.sel ? 2.0 : (rowArea.containsMouse ? 1.2 : 0)
                        borderColor: row.sel ? root.mt.accentCyan : Qt.alpha(root.mt.hudBorder, 0.72)
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        x: 18
                        width: parent.width - 36
                        height: 1
                        color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.12)
                        opacity: row.sel ? 0 : 1
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.panel.select(row.modelData.id)
                    }

                    // Sharp vertical category indicator bar
                    Rectangle {
                        id: bar
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        width: 4
                        height: 26
                        color: row.groupAccent
                    }

                    Column {
                        anchors.left: bar.right
                        anchors.leftMargin: 14
                        anchors.right: rightRow.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: row.modelData.name
                            color: row.sel ? root.mt.accentCyan : "#eef6ff"
                            font.family: root.mt.fontFamily
                            font.pixelSize: 17
                            font.weight: Font.Bold
                        }
                        Text {
                            visible: root.searching || row.modelData.custom === true
                            width: parent.width
                            elide: Text.ElideRight
                            text: row.modelData.custom === true
                                ? ((row.modelData.terminal ? "[terminal] " : "") + row.modelData.rawCmd)
                                : row.modelData.group.toUpperCase()
                            color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.70)
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    Row {
                        id: rightRow
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        CyberBox {
                            visible: row.changed
                            anchors.verticalCenter: parent.verticalCenter
                            width: changedText.implicitWidth + 18
                            height: 22
                            cutTR: 5
                            cutBL: 4
                            fillColor: Qt.rgba(root.mt.accentYellow.r, root.mt.accentYellow.g, root.mt.accentYellow.b, 0.18)
                            borderWidth: 1.3
                            borderColor: root.mt.accentYellow

                            Text {
                                id: changedText
                                anchors.centerIn: parent
                                text: "CHANGED"
                                color: root.mt.accentYellow
                                font.family: root.mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 0.6
                            }
                        }

                        KeyCaps {
                            anchors.verticalCenter: parent.verticalCenter
                            combos: row.modelData.combos
                        }

                        KeyRoundButton {
                            visible: row.modelData.custom === true
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "edit"
                            tip: "Edit custom action"
                            onClicked: root.panel.openEditCustom(row.modelData.id)
                        }

                        KeyRoundButton {
                            visible: row.changed
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "restart_alt"
                            tip: row.modelData.before && row.modelData.before.length > 0
                                 ? "Back to " + KB.showCombo(row.modelData.before[0]) : "Back to no key"
                            onClicked: KeybindService.reset(row.modelData.id)
                        }
                    }
                }

                SekaiScrollBar {}
            }

            Column {
                visible: root.listModel.length === 0
                anchors.centerIn: parent
                spacing: 14

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: (!root.searching && root.panel.group === "Custom")
                        ? "NO CUSTOM SHELL ACTIONS YET"
                        : "NO ACTION OR KEY MATCHES \u201c" + root.panel.query.trim().toUpperCase() + "\u201d"
                    color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.78)
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                }

                SlabButton {
                    visible: !root.searching && root.panel.group === "Custom"
                    anchors.horizontalCenter: parent.horizontalCenter
                    label: "+ Add custom shell action"
                    fill: root.mt.accentCyan
                    onClicked: root.panel.openNewCustom()
                }
            }
        }
    }
}
