import QtQuick
import Quickshell
import qs.modules.common

// Cyberpunk smoked-glass tactical HUD board backdrop (used by CheatSheet.qml).
// Replaces the legacy wooden corkboard with a chamfered CyberBox frame,
// '+' calibration reticle grid, and cyan/yellow corner accent markers.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property real frameWidth: 12
    property real radius: 20

    // Wireframe ghost shadow behind the HUD board.
    CyberBox {
        x: 5
        y: 6
        width: root.width
        height: root.height
        cutTR: 16
        cutBL: 16
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.55 : 0.30)
    }

    CyberBox {
        anchors.fill: parent
        cutTR: 16
        cutBL: 16
        fillColor: Qt.alpha(mt.hudSurface, 0.92)
        borderWidth: 2
        borderColor: mt.accentFrame

        CyberStripe {
            anchors.fill: parent
            anchors.margins: 12
            mode: "grid"
            gridStep: 32
            crossSize: 3
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.11)
        }

        // Cyberdeck corner accent bars.
        Rectangle {
            x: 0
            y: 0
            width: 28
            height: 3
            color: mt.accentCyan
        }
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 32
            height: 3
            color: mt.accentYellow
        }
    }
}
