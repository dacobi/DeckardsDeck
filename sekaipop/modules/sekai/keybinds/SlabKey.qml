import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// One key of the keybinds slab: a sharp chamfered dark HUD CyberBox keycap.
//   label / sub   the primary key legend and short action name beneath it
//   accent        theme-derived category accent (transparent = free key)
//   active        modifier layer currently ON (glowing cyan)
//   selected      chosen action key (rises with cyan chamfered target-lock frame)
//   dim           non-bindable key (muted, non-interactive)
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string label: ""
    property string sub: ""
    property color fill: mt.hudSurface
    property color accent: "transparent"
    property color ink: "#eef6ff"
    property bool active: false
    property bool selected: false
    property bool dim: false
    property real labelSize: 20
    property real keyHeight: 62
    property real ringWidth: 8

    readonly property bool hasAccent: root.accent.a > 0.01
    readonly property bool down: area.pressed
    readonly property bool hot: area.containsMouse && !root.dim

    signal clicked()

    height: root.keyHeight + mt.shadowOffset
    opacity: root.dim ? 0.42 : 1

    // The chosen key rises slightly with a crisp settle.
    property real lift: root.selected ? -7 : 0
    Behavior on lift {
        NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.5 }
    }
    transform: Translate { y: root.lift }

    // Chamfered cyan target-lock frame around the chosen key.
    CyberBox {
        visible: root.selected
        anchors.fill: parent
        anchors.margins: -4
        anchors.bottomMargin: mt.shadowOffset - 4
        cutTR: 10
        cutBL: 9
        fillColor: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.12)
        borderWidth: 2.5
        borderColor: mt.accentCyan
    }

    // Wireframe ghost shadow
    CyberBox {
        y: mt.shadowOffset
        width: parent.width
        height: root.keyHeight
        cutTR: 7
        cutBL: 6
        fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.72 : 0.30)
        borderWidth: 1.0
        borderColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, 0.45)
    }

    // Main chamfered keycap
    CyberBox {
        id: cap
        y: (area.pressed && !root.dim) ? mt.shadowOffset - 1 : 0
        width: parent.width
        height: root.keyHeight
        cutTR: 7
        cutBL: 6
        scale: root.active ? 1.04 : 1.0
        Behavior on scale {
            NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        }
        fillColor: root.active
            ? Qt.tint(Qt.alpha(mt.hudSurface, 0.96),
                      Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34))
            : (root.hasAccent
                ? Qt.tint(Qt.alpha(mt.hudSurface, 0.94),
                          Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.hot ? 0.34 : 0.22))
                : (root.hot
                    ? Qt.tint(Qt.alpha(mt.hudSurface, 0.92),
                              Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14))
                    : Qt.alpha(root.fill, 0.88)))
        borderWidth: (root.active || root.selected || root.hot) ? 2.0 : (root.hasAccent ? 1.6 : 1.1)
        borderColor: (root.active || root.selected)
            ? mt.accentCyan
            : (root.hasAccent ? root.accent : (root.hot ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.72)))

        // Top-left category / active indicator bar.
        Rectangle {
            visible: root.active || root.hasAccent
            x: 0
            y: 0
            width: Math.min(parent.width - 10, 14)
            height: 2
            color: root.active ? mt.accentCyan : root.accent
        }

        Column {
            anchors.centerIn: parent
            spacing: 1

            Text {
                visible: root.label !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, root.width - 12)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: root.label
                color: root.active ? mt.accentCyan : (root.hasAccent ? "#ffffff" : root.ink)
                font.family: mt.monoFontFamily
                font.pixelSize: root.labelSize
                font.weight: Font.Bold
            }

            Text {
                visible: root.sub !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, root.width - 10)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: root.sub.toUpperCase()
                color: root.active ? mt.accentYellow : (root.hasAccent ? root.accent : mt.accentCyan)
                font.family: mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: !root.dim
        hoverEnabled: true
        cursorShape: root.dim ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
