import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Cyberpunk smoked-glass HUD frame every launcher extras card sits in (Calculator,
// Clipboard, Color, Emoji, Web). Cards put their content inside `inner` and pop in
// with a short fade + rise. Compatibility properties (`radius`, `tape`, `tapeLeft`,
// `tapeRight`) are retained for callers that still specify them.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    default property alias content: inner.data
    property real radius: 24
    property bool tape: true
    property color tapeLeft: ScrapbookTheme.tapeTeal
    property color tapeRight: ScrapbookTheme.tapeMint

    // 0 -> 1 when the card appears (see the animation below).
    property real appear: 0

    opacity: appear
    transform: Translate { y: (1 - root.appear) * 10 }

    Component.onCompleted: appearAnim.start()

    NumberAnimation {
        id: appearAnim
        target: root
        property: "appear"
        from: 0
        to: 1
        duration: 200
        easing.type: Easing.OutCubic
    }

    CyberBox {
        id: face
        anchors.fill: parent
        cutTR: 14
        cutBL: 12
        fillColor: Qt.alpha(mt.hudSurface, 0.92)
        borderWidth: 2
        borderColor: mt.accentFrame

        CyberStripe {
            anchors.fill: parent
            anchors.margins: 10
            mode: "grid"
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.11)
            gridStep: 28
            crossSize: 3
        }

        // Cyberdeck corner accent ticks.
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
            height: 3
            color: mt.accentYellow
        }

        // eats clicks on the card's own padding so they don't fall through
        // to the launcher's click-outside-to-close
        MouseArea {
            anchors.fill: parent
        }

        Item {
            id: inner
            anchors.fill: parent
            anchors.margins: 4
        }
    }
}
