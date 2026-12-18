import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/KeyBinds.js" as KB

// The keys of a shortcut, as sharp chamfered dark HUD keycaps: modifiers on a
// cyan-tinted cap, primary keys on dark smoked glass, several combinations side
// by side with "or" between them.
Row {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property var combos: []
    property bool large: false
    property bool held: false
    property string waiting: ""
    property string noneText: "No key"
    property bool onColour: false

    spacing: large ? 12 : 6

    // [{ k, mod }] per combination, plus the separators.
    readonly property var items: {
        const out = []
        const list = root.combos || []
        for (let i = 0; i < list.length; i++) {
            if (i > 0)
                out.push({ k: "or", sep: true })
            const caps = KB.caps(list[i])
            for (const c of caps)
                out.push({ k: c.k, mod: c.mod })
            if (list[i].key === "" && root.waiting !== "")
                out.push({ k: root.waiting, wait: true })
        }
        if (out.length === 0)
            out.push(root.waiting !== "" ? { k: root.waiting, wait: true } : { k: root.noneText, none: true })
        return out
    }

    Repeater {
        model: root.items

        delegate: Item {
            id: cap
            required property var modelData

            readonly property bool sep: modelData.sep === true
            readonly property bool none: modelData.none === true || modelData.wait === true
            readonly property bool lit: root.held && modelData.mod === true
            readonly property real h: root.large ? 54 : 30
            readonly property real drop: root.large ? 4 : 2

            width: sep ? sepText.implicitWidth : Math.max(root.large ? 64 : 32, label.implicitWidth + (root.large ? 40 : 18))
            height: h + drop
            anchors.verticalCenter: parent.verticalCenter

            Text {
                id: sepText
                visible: cap.sep
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -cap.drop / 2
                text: "OR"
                color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.72)
                font.family: mt.monoFontFamily
                font.pixelSize: root.large ? 14 : 11
                font.weight: Font.Bold
            }

            // Ghost shadow under solid keycaps
            CyberBox {
                visible: !cap.sep && !cap.none && !cap.lit
                y: cap.drop
                width: parent.width
                height: cap.h
                cutTR: root.large ? 8 : 5
                cutBL: root.large ? 7 : 4
                fillColor: Qt.rgba(0.02, 0.02, 0.05, 0.70)
            }

            // Main chamfered dark HUD keycap
            CyberBox {
                id: face
                visible: !cap.sep
                y: cap.lit ? cap.drop - 1 : 0
                width: parent.width
                height: cap.h
                cutTR: root.large ? 8 : 5
                cutBL: root.large ? 7 : 4
                fillColor: cap.none
                    ? Qt.alpha(mt.hudSurface, 0.35)
                    : (cap.lit
                        ? Qt.tint(Qt.alpha(mt.hudSurface, 0.96),
                                  Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.36))
                        : (cap.modelData.mod
                            ? Qt.tint(Qt.alpha(mt.hudSurface, 0.94),
                                      Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.20))
                            : Qt.darker(mt.hudSurface, 1.12)))
                borderWidth: cap.lit ? 2.0 : (cap.none ? 1.2 : 1.4)
                borderColor: cap.none
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.45)
                    : ((cap.lit || cap.modelData.mod) ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.85))
            }

            Text {
                id: label
                visible: !cap.sep
                anchors.centerIn: face
                text: cap.modelData.k
                color: cap.none
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.75)
                    : ((cap.lit || cap.modelData.mod) ? mt.accentCyan : "#eef6ff")
                font.family: mt.monoFontFamily
                font.pixelSize: root.large ? 18 : 12
                font.weight: Font.Bold
            }
        }
    }
}
