import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Fallback icon an app gets when its .desktop entry has no icon (or fails to load):
// a crisp chamfered cyberpunk monogram badge with dark HUD surface fill, attribute-coloured
// border + corner tick, and bold first-letter glyph.
//
//   AppPlaceholder { size: 72; name: "Some App" }
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string name: ""
    property real size: 72

    // First letter or digit of the name (so "(Beta) Foo" is still "B"); "?" when there is none.
    readonly property string letter: {
        const m = /[\p{L}\p{N}]/u.exec(root.name || "")
        return m ? m[0].toUpperCase() : "?"
    }

    // Same name, same colour: a small string hash over the five attribute colours.
    readonly property int kind: {
        const s = root.name || ""
        let h = 0
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) | 0
        return Math.abs(h) % mt.attributeColors.length
    }
    readonly property color accent: mt.attributeColors[root.kind]
    readonly property real outline: Math.max(1.5, root.size * 0.032)

    width: root.size
    height: root.size

    CyberBox {
        anchors.fill: parent
        cutTR: Math.max(5, Math.round(root.size * 0.16))
        cutBL: Math.max(4, Math.round(root.size * 0.14))
        fillColor: Qt.tint(Qt.alpha(mt.hudSurface, 0.90), Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22))
        borderWidth: root.outline
        borderColor: root.accent

        // Top-left crisp HUD corner bar (straight, zero tilt).
        Rectangle {
            x: 0
            y: 0
            width: Math.max(6, Math.round(root.size * 0.28))
            height: Math.max(2, Math.round(root.size * 0.045))
            color: root.accent
        }
    }

    Text {
        anchors.centerIn: parent
        text: root.letter
        color: "#eef6ff"
        font.family: mt.monoFontFamily
        font.pixelSize: Math.round(root.size * 0.48)
        font.weight: Font.ExtraBold
    }
}
