import QtQuick
import Quickshell
import qs.modules.common

// The search field in the wallpaper board's header: a white pill that's
// always there (no toggle), with the shell's outline + hard shadow and a
// cyan ring while it's focused. Only reports the typed text (`text`); the
// filtering happens in WallpaperFace.qml, which owns the list.
//
// Escape clears a non-empty field first; with nothing typed it isn't
// accepted, so it carries on up to the gallery (closes the sort card, then
// the picker). Enter / Down hand the keyboard back to the gallery
// (leave()), so Left/Right scroll the row again.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)
    property bool edgy: mt.edgy

    property alias text: input.text
    property string placeholder: "Search"
    readonly property bool focused: input.activeFocus

    signal leave()

    // true = Up / Down report stepped(-1 / 1) instead of Down handing the
    // keyboard back (leave()).
    property bool stepKeys: false
    signal stepped(int direction)

    width: 240
    height: 40

    // Put the cursor in the field (optionally starting with a typed
    // character — the gallery uses this for "just start typing").
    function begin(seed) {
        input.forceActiveFocus();
        if (seed && seed.length > 0)
            input.text = input.text + seed;
        input.cursorPosition = input.text.length;
    }

    function clear() {
        input.text = "";
    }

    readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")
    readonly property real cutTR: Math.min(12, Math.round(root.height * 0.24))
    readonly property real cutBL: Math.min(10, Math.round(root.height * 0.20))

    // hard shadow (legacy SekaiPop only)
    Rectangle {
        visible: !root.edgy
        x: mt.shadowOffset - 1
        y: mt.shadowOffset - 1
        width: root.width
        height: root.height
        radius: height / 2
        color: mt.lineShadow
        antialiasing: true
    }

    // Legacy rounded body (when !root.edgy)
    Rectangle {
        visible: !root.edgy
        anchors.fill: parent
        radius: height / 2
        color: mt.surface
        border.width: mt.borderWidth
        border.color: mt.line
        antialiasing: true

        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: mt.accentCyan
            visible: input.activeFocus
            antialiasing: true
        }
    }

    // Cyberpunk smoked-glass chamfered search bar (matches Cyberdeck App Search)
    CyberBox {
        visible: root.edgy
        anchors.fill: parent
        cutTR: root.cutTR
        cutBL: root.cutBL
        fillColor: Qt.alpha(mt.hudSurface, 0.88)
        borderWidth: 2
        borderColor: input.activeFocus ? mt.accentCyan : mt.hudBorder

        // Subtle smoked-glass micro-dot mesh inset inside the chamfered corners.
        Image {
            anchors.fill: parent
            anchors.leftMargin: 5
            anchors.rightMargin: root.cutTR + 2
            anchors.topMargin: 5
            anchors.bottomMargin: 6
            source: root.hudDotTile
            fillMode: Image.Tile
            mipmap: true
            opacity: 0.24
        }

        // Left cyan edge accent + top-right yellow micro-tick.
        Rectangle {
            x: 0
            y: 5
            width: 3
            height: Math.max(0, parent.height - 12)
            color: mt.accentCyan
        }
        Rectangle {
            x: Math.max(0, parent.width - root.cutTR - 16)
            y: 0
            width: 14
            height: 2
            color: mt.accentYellow
        }
    }

    Item {
        anchors.fill: parent

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.IBeamCursor
            onClicked: input.forceActiveFocus()
        }

        MaterialIcon {
            id: glass
            x: root.edgy ? 16 : 13
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            size: root.edgy ? Math.max(20, Math.round(root.height * 0.46)) : 22
            weight: 550
            color: root.edgy ? mt.accentCyan : mt.ink
        }

        // Ends in "..." at the field's edge rather than running past it, whatever it says.
        Text {
            visible: input.text.length === 0
            anchors.left: glass.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: root.edgy ? root.placeholder.toUpperCase() : root.placeholder
            color: root.edgy
                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.62)
                : ScrapbookTheme.inkSoft
            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
            font.pixelSize: root.edgy ? Math.max(12, Math.round(root.height * 0.29)) : 14
            font.weight: root.edgy ? Font.Bold : Font.Normal
            font.letterSpacing: root.edgy ? 1.2 : 0
        }

        TextInput {
            id: input
            anchors.left: glass.right
            anchors.leftMargin: 10
            anchors.right: clearBtn.visible ? clearBtn.left : parent.right
            anchors.rightMargin: clearBtn.visible ? 8 : 16
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            selectByMouse: true
            color: root.edgy ? "#eef6ff" : mt.ink
            selectionColor: mt.accentCyan
            selectedTextColor: root.edgy ? "#060a12" : mt.ink
            font.family: mt.fontFamily
            font.pixelSize: root.edgy ? Math.max(14, Math.round(root.height * 0.35)) : 15
            font.weight: root.edgy ? Font.Bold : Font.Normal

            Keys.onEscapePressed: event => {
                if (input.text.length > 0) {
                    input.text = "";
                    event.accepted = true;
                } else {
                    event.accepted = false;
                }
            }
            Keys.onReturnPressed: root.leave()
            Keys.onEnterPressed: root.leave()
            Keys.onDownPressed: root.stepKeys ? root.stepped(1) : root.leave()
            Keys.onUpPressed: event => {
                if (root.stepKeys)
                    root.stepped(-1)
                else
                    event.accepted = false
            }
        }

        CyberBox {
            id: clearBtn
            visible: input.text.length > 0
            anchors.right: parent.right
            anchors.rightMargin: root.edgy ? 10 : 10
            anchors.verticalCenter: parent.verticalCenter
            width: root.edgy ? Math.max(24, Math.round(root.height * 0.56)) : 22
            height: width
            cutTR: root.edgy ? 5 : 0
            cutBL: root.edgy ? 5 : 0
            fillColor: root.edgy
                ? (clearArea.containsMouse
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28)
                    : Qt.alpha(mt.hudSurface, 0.68))
                : (clearArea.containsMouse ? mt.surfaceTint : mt.surfaceDivider)
            borderWidth: root.edgy ? 1.5 : 0
            borderColor: clearArea.containsMouse ? mt.accentCyan : mt.hudBorder

            MaterialIcon {
                anchors.centerIn: parent
                name: "close"
                size: root.edgy ? Math.max(15, Math.round(clearBtn.width * 0.62)) : 15
                weight: 600
                color: root.edgy ? (clearArea.containsMouse ? mt.accentCyan : "#eef6ff") : mt.ink
            }

            MouseArea {
                id: clearArea
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    input.text = "";
                    input.forceActiveFocus();
                }
            }
        }
    }
}
