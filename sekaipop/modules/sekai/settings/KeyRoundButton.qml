import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// The 44 px chamfered HUD icon button used in Keybinds & Plugin rows (close,
// edit, reset): smoked-glass CyberBox with cyan hover glow and a chamfered
// tooltip plate above it on hover. `flat` draws just the icon (padlock).
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string icon: ""
    property string tip: ""
    property bool flat: false
    property bool lit: false
    readonly property bool hovered: area.containsMouse

    signal clicked()

    width: 44
    height: 47

    Behavior on opacity {
        NumberAnimation { duration: 90 }
    }

    CyberBox {
        visible: !root.flat
        y: area.pressed ? 0 : 3
        width: 44
        height: 44
        cutTR: 7
        cutBL: 6
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.55 : 0.30)
    }

    CyberBox {
        id: face
        y: area.pressed ? 2 : 0
        width: 44
        height: 44
        cutTR: 7
        cutBL: 6
        fillColor: root.flat
            ? "transparent"
            : ((root.lit || root.hovered)
                ? Qt.tint(Qt.alpha(mt.hudSurface, 0.94),
                          Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24))
                : Qt.alpha(mt.hudSurface, 0.90))
        borderWidth: root.flat ? 0 : ((root.lit || root.hovered) ? 1.8 : 1.4)
        borderColor: (root.lit || root.hovered) ? mt.accentCyan : mt.hudBorder

        Rectangle {
            visible: !root.flat
            x: 0
            y: 0
            width: 10
            height: 2
            color: mt.accentCyan
            opacity: (root.lit || root.hovered) ? 1.0 : 0.45
        }

        MaterialIcon {
            anchors.centerIn: parent
            name: root.icon
            size: 20
            color: root.flat ? mt.pInkSub : ((root.lit || root.hovered) ? mt.accentCyan : "#eef6ff")
        }
    }

    MouseArea {
        id: area
        anchors.fill: face
        enabled: !root.flat
        hoverEnabled: true
        cursorShape: root.flat ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    // The chamfered tooltip plate above the button.
    CyberBox {
        visible: root.tip !== "" && root.hovered
        z: 10
        anchors.bottom: face.top
        anchors.bottomMargin: 10
        anchors.right: face.right
        anchors.rightMargin: -10
        width: tipText.implicitWidth + 24
        height: 32
        cutTR: 6
        cutBL: 5
        fillColor: Qt.alpha(mt.hudSurface, 0.95)
        borderWidth: 1.5
        borderColor: mt.accentCyan

        Text {
            id: tipText
            anchors.centerIn: parent
            text: root.tip.toUpperCase()
            color: mt.accentCyan
            font.family: mt.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 0.8
        }
    }
}
