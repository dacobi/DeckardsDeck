import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// One row in the App Launcher's results card: icon, name, and (if the
// .desktop entry has one) its short description. `app` is normally a
// desktop entry; it can also be one of the extras' plain entries
// (`isAction: true` -- a system action like "Lock screen" or a shell command,
// see ExtrasSource.qml), which draw a Material glyph and their own title /
// subtitle, and turn coral with "Press Enter again to confirm" while
// `confirming` (the destructive ones) — the same hover-pill
// language as TrayMenuRow.qml, just bigger. `selected` is driven by
// Overview.qml's arrow-key navigation, independent of mouse hover,
// so keyboard-only use always shows exactly one row picked out even if
// the mouse is sitting somewhere else entirely.
Item {
    id: row

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property var app: null
    property bool selected: false
    property bool confirming: false

    readonly property bool isAction: app !== null && app.isAction === true

    signal activated()

    readonly property int iconSize: 34
    readonly property int leftPad: 12
    readonly property int rightPad: 16

    implicitHeight: 58

    // Cyberpunk smoked-glass row surface with sharp chamfered corners.
    CyberBox {
        anchors.fill: parent
        cutTR: 8
        cutBL: 8
        fillColor: row.confirming
            ? Qt.tint(Qt.alpha(mt.hudSurface, 0.90), Qt.rgba(1.0, 0.35, 0.25, 0.28))
            : row.selected
                ? Qt.tint(Qt.alpha(mt.hudSurface, 0.88), Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22))
                : (area.containsMouse
                    ? Qt.tint(Qt.alpha(mt.hudSurface, 0.84), Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.10))
                    : Qt.alpha(mt.hudSurface, 0.72))
        borderWidth: (row.selected || row.confirming || area.containsMouse) ? 1.8 : 1.0
        borderColor: row.confirming
            ? mt.accentYellow
            : ((row.selected || area.containsMouse) ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.65))
        Behavior on fillColor { ColorAnimation { duration: 100 } }
    }

    // Sharp chamfered backing behind the icon.
    CyberBox {
        anchors.left: parent.left
        anchors.leftMargin: row.leftPad
        anchors.verticalCenter: parent.verticalCenter
        width: row.iconSize
        height: row.iconSize
        cutTR: 5
        cutBL: 5
        fillColor: Qt.darker(mt.hudSurface, 1.25)
        borderWidth: 1
        borderColor: Qt.alpha(mt.hudBorder, 0.55)
    }

    // An app with no icon (none named, none in the theme, or one that fails to load) gets
    // the coloured first-letter key instead of an empty square.
    readonly property string iconPath: (row.app && !row.isAction) ? IconCursorService.path(row.app.icon, true) : ""
    readonly property bool noIcon: !row.isAction && row.app !== null && (row.iconPath === "" || rowIcon.status === Image.Error)

    IconImage {
        id: rowIcon

        anchors.left: parent.left
        anchors.leftMargin: row.leftPad
        anchors.verticalCenter: parent.verticalCenter
        width: row.iconSize
        height: row.iconSize
        asynchronous: true
        visible: !row.isAction && !row.noIcon
        source: row.iconPath
    }

    Loader {
        active: row.noIcon
        anchors.left: parent.left
        anchors.leftMargin: row.leftPad
        anchors.verticalCenter: parent.verticalCenter
        width: row.iconSize
        height: row.iconSize
        sourceComponent: AppPlaceholder {
            size: row.iconSize - 2
            name: row.app ? row.app.name : ""
        }
    }

    // an action's icon is a Material glyph on the same chamfered bay
    MaterialIcon {
        anchors.left: parent.left
        anchors.leftMargin: row.leftPad + (row.iconSize - size) / 2
        anchors.verticalCenter: parent.verticalCenter
        visible: row.isAction
        name: row.isAction ? row.app.glyph : ""
        size: 24
        weight: 600
        color: row.confirming ? mt.accentYellow : mt.accentCyan
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: row.leftPad + row.iconSize + 12
        anchors.right: parent.right
        anchors.rightMargin: row.rightPad
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Text {
            width: parent.width
            text: row.isAction ? row.app.title : (row.app ? row.app.name : "")
            elide: Text.ElideRight
            color: row.confirming ? mt.accentYellow : "#eef6ff"
            font.family: mt.fontFamily
            font.pixelSize: mt.fontSizeTitle + 2
            font.weight: Font.DemiBold
        }

        Text {
            width: parent.width
            text: row.isAction ? (row.confirming ? "PRESS ENTER AGAIN TO CONFIRM" : row.app.sub)
                : (row.app ? row.app.genericName : "")
            visible: text !== ""
            elide: Text.ElideRight
            color: row.confirming ? mt.accentYellow : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.72)
            font.family: row.confirming ? mt.monoFontFamily : mt.fontFamily
            font.pixelSize: mt.fontSizeSub + 1
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: area.draggingApp ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        property real pressX: 0
        property real pressY: 0
        property bool draggingApp: false

        onPressed: mouse => {
            area.pressX = mouse.x
            area.pressY = mouse.y
            area.draggingApp = false
        }
        onPositionChanged: mouse => {
            if (!(mouse.buttons & Qt.LeftButton) || row.isAction || !row.app)
                return
            const dx = mouse.x - area.pressX
            const dy = mouse.y - area.pressY
            if (!area.draggingApp && Math.hypot(dx, dy) > 12) {
                const sp = AppDragService.toScreenPoint(row, mouse.x, mouse.y)
                const sName = (QsWindow.window && QsWindow.window.screen) ? QsWindow.window.screen.name : ""
                if (AppDragService.startDrag(row.app, sName, sp.x, sp.y))
                    area.draggingApp = true
            } else if (area.draggingApp) {
                const sp = AppDragService.toScreenPoint(row, mouse.x, mouse.y)
                AppDragService.updateDrag(sp.x, sp.y)
            }
        }
        onReleased: mouse => {
            if (area.draggingApp) {
                const sp = AppDragService.toScreenPoint(row, mouse.x, mouse.y)
                AppDragService.updateDrag(sp.x, sp.y)
                AppDragService.endDrag()
                area.draggingApp = false
            } else {
                row.activated()
            }
        }
        onCanceled: {
            if (area.draggingApp) {
                AppDragService.cancelDrag()
                area.draggingApp = false
            }
        }
    }
}
