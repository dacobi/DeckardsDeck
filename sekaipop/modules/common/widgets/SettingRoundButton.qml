import QtQuick
import Quickshell
import qs.modules.common

// A diamond icon button, the Settings Panel's small round key turned on its
// corner: the close button and the − / + of its steppers. Same behaviour as
// the Quick Panel's keys: hover lights it up with the accent gradient, it
// pushes into its hard shadow on press and springs back on release.
//
// `size` is the diamond's width across its points. `autoRepeat` makes
// holding it repeat clicked(), for the steppers.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string icon: ""
    property real size: 50
    property bool on: false
    property bool autoRepeat: false

    signal clicked()

    readonly property bool hovered: area.containsMouse
    readonly property bool lit: on || hovered
    readonly property bool edgy: mt.settingsEdgy

    property real litP: lit ? 1 : 0
    Behavior on litP {
        NumberAnimation {
            duration: 170
            easing.type: Easing.OutCubic
        }
    }

    readonly property color inkNow: root.edgy
        ? (root.litP > 0.5 ? mt.accentCyan : mt.pInk)
        : Qt.tint(mt.pInk, Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, litP))

    // The side of the square that, turned 45 degrees, is `size` across.
    readonly property real side: root.edgy ? size * 0.82 : size * 0.7
    readonly property real cutTR: Math.max(6, Math.round(root.side * 0.22))
    readonly property real cutBL: Math.max(5, Math.round(root.side * 0.18))
    readonly property real shadowDx: mt.settingsFlat ? 0 : (3 + 2 * litP)
    readonly property real shadowDy: 3 + 1 * litP

    implicitWidth: size + 5
    implicitHeight: size + 5

    // Legacy diamond shadow (SekaiPop)
    Rectangle {
        visible: !root.edgy
        x: (root.size - root.side) / 2 + root.shadowDx
        y: (root.size - root.side) / 2 + root.shadowDy
        width: root.side
        height: root.side
        radius: root.side * 0.3
        rotation: 45
        color: mt.pLineShadow
        antialiasing: true
    }

    // Cyberpunk chamfered ghost shadow
    CyberBox {
        visible: root.edgy
        x: (root.size - root.side) / 2 + root.shadowDx
        y: (root.size - root.side) / 2 + root.shadowDy
        width: root.side
        height: root.side
        cutTR: root.cutTR
        cutBL: root.cutBL
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.78 : 0.28)
        borderWidth: 1.2
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.72 : 0.38)
    }

    Item {
        id: cap

        width: root.size
        height: root.size
        x: area.pressed ? root.shadowDx : 0
        y: area.pressed ? root.shadowDy : 0

        Behavior on x {
            NumberAnimation {
                duration: area.pressed ? 80 : 260
                easing.type: area.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: area.pressed ? 0 : 2.2
            }
        }

        Behavior on y {
            NumberAnimation {
                duration: area.pressed ? 80 : 260
                easing.type: area.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: area.pressed ? 0 : 2.2
            }
        }

        // Cyberpunk cut-corner cap
        CyberBox {
            visible: root.edgy
            anchors.centerIn: parent
            width: root.side
            height: root.side
            cutTR: root.cutTR
            cutBL: root.cutBL
            fillColor: root.litP > 0.05
                ? Qt.tint(mt.hudSurface, Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22 * root.litP))
                : mt.hudSurface
            borderWidth: 2
            borderColor: root.litP > 0.5 ? mt.accentCyan : mt.hudBorder

            Rectangle {
                x: 0
                y: 0
                width: Math.max(6, Math.round(root.side * 0.26))
                height: 2
                color: mt.accentCyan
                opacity: 0.45 + 0.55 * root.litP
            }
        }

        // Legacy diamond cap (SekaiPop)
        Rectangle {
            id: outline
            visible: !root.edgy
            anchors.centerIn: parent
            width: root.side
            height: root.side
            radius: root.side * 0.3
            rotation: 45
            color: mt.pRingWhite
            border.width: 3 + 1 * root.litP
            border.color: mt.pLine
            antialiasing: true

            Rectangle {
                anchors.fill: parent
                anchors.margins: outline.border.width + 3 * root.litP
                radius: Math.max(0, outline.radius - anchors.margins)
                color: root.hovered && !root.on ? mt.pSurfaceHover : mt.pSurface
                antialiasing: true
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: outline.border.width + 3
                radius: Math.max(0, outline.radius - anchors.margins)
                opacity: root.litP
                antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0.0; color: mt.accentMint }
                    GradientStop { position: 1.0; color: mt.accentCyan }
                }
            }
        }

        MaterialIcon {
            anchors.centerIn: parent
            size: Math.round(root.size * 0.46)
            name: root.icon
            weight: 550
            color: root.inkNow
        }
    }

    // True once the hold has started repeating, so the release that ends the
    // hold isn't counted as one more click.
    property bool repeated: false

    Timer {
        id: repeatTimer
        interval: 380
        repeat: true
        onTriggered: {
            root.repeated = true
            interval = 70
            root.clicked()
        }
    }

    MouseArea {
        id: area
        x: 0
        y: 0
        width: root.size
        height: root.size
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: {
            root.repeated = false
            if (root.autoRepeat) {
                repeatTimer.interval = 380
                repeatTimer.restart()
            }
        }
        onReleased: repeatTimer.stop()
        onCanceled: repeatTimer.stop()
        onClicked: {
            if (!root.repeated)
                root.clicked()
        }
    }
}
