import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Static miniature cyberpunk representation of the Echoes Of XMMS (EOX) player
// for Edit Desktop's widget shelf (EditTraySlot.qml) and shelf drag ghost (EditDragGhost.qml).
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    implicitWidth: 148
    implicitHeight: 66

    // Outer chamfered cyberpunk deck chassis
    CyberBox {
        anchors.fill: parent
        cutTR: 9
        cutBL: 9
        fillColor: mt.edgy ? mt.hudSurface : mt.barFill
        borderWidth: 1.8
        borderColor: mt.edgy ? mt.hudBorder : mt.ringWhite
    }

    // Mini titlebar strip
    Rectangle {
        id: miniBar
        x: 5
        y: 4
        width: root.width - 14
        height: 8
        color: Qt.darker(mt.hudSurface, 1.3)
        border.width: 1
        border.color: Qt.alpha(mt.hudBorder, 0.7)

        CyberStripe {
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 4
            barWidth: 2
            gap: 2
            color: Qt.alpha(mt.accentCyan, 0.75)
        }

        Text {
            anchors.centerIn: parent
            text: "EOX"
            color: mt.accentCyan
            font.family: mt.fontFamily
            font.pixelSize: 6
            font.weight: Font.Black
            font.letterSpacing: 1.4
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Rectangle { width: 4; height: 4; color: mt.accentYellow }
            Rectangle { width: 4; height: 4; color: mt.accentCyan }
            Rectangle { width: 4; height: 4; color: mt.accentRed }
        }
    }

    // Left LCD: time + mini spectrum analyzer bars
    Rectangle {
        id: leftLcd
        x: 5
        y: 15
        width: Math.round((root.width - 14) * 0.40)
        height: Math.round(root.height * 0.42)
        color: "#050912"
        border.width: 1
        border.color: Qt.alpha(mt.accentCyan, 0.7)

        Text {
            x: 4
            y: 2
            text: "02:47"
            color: mt.accentMint
            font.family: "monospace"
            font.pixelSize: 8
            font.weight: Font.Black
        }

        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 3
            height: 11
            spacing: 1.5

            Repeater {
                model: [0.35, 0.75, 0.95, 0.65, 0.85, 0.50, 0.90, 0.45, 0.70, 0.30]

                delegate: Item {
                    required property real modelData
                    required property int index
                    width: Math.max(2, (parent.width - 14) / 10)
                    height: parent.height

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(2, Math.round(parent.height * modelData))
                        color: index % 3 === 0 ? mt.accentCyan : (index % 3 === 1 ? mt.accentMint : mt.accentYellow)
                    }
                }
            }
        }
    }

    // Right LCD: track marquee + EQ / PL badges + volume bar
    Item {
        x: leftLcd.x + leftLcd.width + 4
        y: 15
        width: root.width - x - 5
        height: leftLcd.height

        Rectangle {
            width: parent.width
            height: 10
            color: "#050912"
            border.width: 1
            border.color: Qt.alpha(mt.hudBorder, 0.75)

            Rectangle {
                x: 3
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.68
                height: 3
                color: mt.accentCyan
                opacity: 0.85
            }
        }

        // Volume track + EQ/PL pills
        Row {
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 3

            Rectangle {
                width: Math.max(18, parent.width - 30)
                height: 6
                anchors.verticalCenter: parent.verticalCenter
                color: "#050912"
                border.width: 1
                border.color: Qt.alpha(mt.hudBorder, 0.65)

                Rectangle {
                    x: 1
                    y: 1
                    width: (parent.width - 2) * 0.72
                    height: parent.height - 2
                    color: mt.accentMint
                }
            }

            Rectangle {
                width: 12
                height: 9
                color: Qt.alpha(mt.accentYellow, 0.25)
                border.width: 1
                border.color: mt.accentYellow
                Text {
                    anchors.centerIn: parent
                    text: "EQ"
                    color: mt.accentYellow
                    font.pixelSize: 5
                    font.weight: Font.Black
                }
            }

            Rectangle {
                width: 12
                height: 9
                color: Qt.alpha(mt.accentCyan, 0.25)
                border.width: 1
                border.color: mt.accentCyan
                Text {
                    anchors.centerIn: parent
                    text: "PL"
                    color: mt.accentCyan
                    font.pixelSize: 5
                    font.weight: Font.Black
                }
            }
        }
    }

    // Seek rail
    Rectangle {
        x: 5
        y: leftLcd.y + leftLcd.height + 4
        width: root.width - 10
        height: 4
        color: "#050912"
        border.width: 1
        border.color: Qt.alpha(mt.hudBorder, 0.7)

        Rectangle {
            x: 1
            y: 1
            width: (parent.width - 2) * 0.46
            height: 2
            color: mt.accentCyan
        }

        Rectangle {
            x: Math.round((parent.width - 8) * 0.46)
            y: -1
            width: 8
            height: 6
            color: mt.accentYellow
        }
    }

    // Bottom transport keys strip
    Row {
        x: 6
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 5
        spacing: 3

        Repeater {
            model: 5

            delegate: Rectangle {
                required property int index
                width: 13
                height: 9
                color: index === 1 ? Qt.alpha(mt.accentMint, 0.28) : Qt.darker(mt.hudSurface, 1.35)
                border.width: 1
                border.color: index === 1 ? mt.accentMint : Qt.alpha(mt.hudBorder, 0.8)
            }
        }
    }
}
