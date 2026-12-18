import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.dock
import "../../common/functions/LauncherBarMath.js" as LBM

// Right-click settings popup anchored to a Launcher widget's cyberpunk Anchor Strip.
// Exposes per-instance settings: Lock, Alignment (Up/Down/Left/Right), Hiding mode
// (Always/Auto/Smart), Always on Top, Reserve Space, Style, Icon Size, Add-button
// Hover Delay, Clear Icons, and Delete Launcher.
DockCard {
    id: root

    property string launcherId: ""
    property var rec: null
    property bool snappedToClip: false
    signal growReversePicked(bool reverse)
    signal detachClipRequested()
    signal closeRequested()

    readonly property real menuW: 256
    readonly property string curPos: root.rec ? root.rec.position : "left"
    readonly property string curOrientation: root.rec ? root.rec.orientation : LBM.defaultOrientation(root.curPos)
    readonly property bool curGrowReverse: root.rec ? root.rec.growReverse : false
    readonly property bool curParallel: LBM.isEdgeVertical(root.curPos) === (root.curOrientation === "vertical")
    readonly property string curHide: root.rec ? root.rec.hideMode : "off"
    readonly property string curStyle: root.rec ? root.rec.style : "float"
    readonly property bool curLocked: root.rec ? root.rec.locked : false
    readonly property bool curAutoShrink: root.rec ? root.rec.autoShrink : false
    readonly property bool curShrinkHoverOpen: root.rec ? root.rec.shrinkHoverOpen : false
    readonly property int curShrinkHoverMs: root.rec ? root.rec.shrinkHoverDelayMs : LBM.DEFAULT_SHRINK_HOVER_MS
    readonly property int curShrinkStayMs: root.rec ? root.rec.shrinkStayMs : LBM.DEFAULT_SHRINK_STAY_MS
    readonly property bool curOnTop: root.rec ? root.rec.alwaysOnTop : true
    readonly property bool curReserve: root.rec ? root.rec.reserveSpace : false
    readonly property int curIconSize: root.rec ? root.rec.iconSize : LBM.DEFAULT_ICON_SIZE
    readonly property int curHoverMs: root.rec ? root.rec.addHoverDelayMs : LBM.DEFAULT_HOVER_DELAY_MS
    readonly property int appCount: root.rec && Array.isArray(root.rec.apps) ? root.rec.apps.length : 0

    contentWidth: root.menuW
    contentHeight: col.implicitHeight

    function patch(obj) {
        if (root.launcherId !== "")
            LauncherBarService.updateLauncher(root.launcherId, obj, true)
    }

    component ChoiceChip: Rectangle {
        id: chip
        property string label: ""
        property bool active: false
        signal clicked()

        height: 28
        radius: mt.edgy ? 5 : 9
        color: chip.active
            ? (mt.edgy ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28) : mt.accentMint)
            : (chipArea.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14) : "transparent")
        border.width: chip.active ? 2 : 1
        border.color: chip.active
            ? (mt.edgy ? mt.accentCyan : mt.colBorder)
            : mt.surfaceDivider
        antialiasing: true

        Text {
            anchors.centerIn: parent
            text: chip.label
            color: chip.active ? (mt.edgy ? mt.accentCyan : mt.colBorder) : mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
        }

        MouseArea {
            id: chipArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    component ToggleRow: Rectangle {
        id: trow
        property string label: ""
        property string icon: ""
        property bool checked: false
        signal toggled()

        width: root.menuW
        height: 34
        radius: mt.edgy ? 5 : 10
        color: tArea.containsMouse
            ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, tArea.pressed ? 0.30 : 0.16)
            : "transparent"
        antialiasing: true

        MaterialIcon {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            name: trow.icon
            size: 18
            color: trow.checked ? mt.accentCyan : mt.ink
        }

        Text {
            x: 34
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 84
            elide: Text.ElideRight
            text: trow.label
            color: mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
        }

        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 20
            radius: mt.edgy ? 4 : 10
            color: trow.checked ? mt.accentCyan : mt.surfaceDivider
            border.width: 1
            border.color: trow.checked ? mt.line : mt.surfaceDivider

            Rectangle {
                x: trow.checked ? parent.width - width - 3 : 3
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                radius: mt.edgy ? 2 : 7
                color: trow.checked ? mt.colBorder : mt.surface
                Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            id: tArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: trow.toggled()
        }
    }

    component StepRow: Item {
        id: srow
        property string label: ""
        property string icon: ""
        property string valueText: ""
        signal dec()
        signal inc()

        width: root.menuW
        height: 34

        MaterialIcon {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            name: srow.icon
            size: 18
            color: mt.ink
        }

        Text {
            x: 34
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 134
            elide: Text.ElideRight
            text: srow.label
            color: mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Rectangle {
                width: 24
                height: 24
                radius: mt.edgy ? 4 : 8
                color: decArea.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.25) : mt.surfaceDivider
                MaterialIcon { anchors.centerIn: parent; name: "remove"; size: 15; color: mt.ink }
                MouseArea {
                    id: decArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: srow.dec()
                }
            }

            Text {
                width: 44
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
                text: srow.valueText
                color: mt.accentCyan
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.ExtraBold
            }

            Rectangle {
                width: 24
                height: 24
                radius: mt.edgy ? 4 : 8
                color: incArea.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.25) : mt.surfaceDivider
                MaterialIcon { anchors.centerIn: parent; name: "add"; size: 15; color: mt.ink }
                MouseArea {
                    id: incArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: srow.inc()
                }
            }
        }
    }

    Column {
        id: col
        x: root.pad
        y: root.pad
        width: root.menuW
        spacing: 6

        // Title header
        Row {
            spacing: 8
            height: 22

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 2
                rotation: 45
                color: root.curLocked ? mt.accentYellow : mt.accentCyan
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.snappedToClip ? "LAUNCHER · SNAPPED TO CLIP" : "LAUNCHER SETTINGS"
                color: root.snappedToClip ? mt.accentCyan : mt.inkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
                font.letterSpacing: 0.9
            }
        }

        // Clip attachment info + Detach action when snapped to a Workspace Clip
        Rectangle {
            visible: root.snappedToClip
            width: root.menuW
            height: 36
            radius: mt.edgy ? 5 : 10
            color: detachArea.containsMouse
                ? Qt.rgba(mt.accentAmber.r, mt.accentAmber.g, mt.accentAmber.b, detachArea.pressed ? 0.34 : 0.22)
                : Qt.rgba(mt.accentAmber.r, mt.accentAmber.g, mt.accentAmber.b, 0.12)
            border.width: 1
            border.color: detachArea.containsMouse ? mt.accentAmber : Qt.rgba(mt.accentAmber.r, mt.accentAmber.g, mt.accentAmber.b, 0.45)
            antialiasing: true

            MaterialIcon {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "link_off"
                size: 18
                color: mt.accentAmber
            }

            Text {
                x: 36
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 46
                elide: Text.ElideRight
                text: "Detach from Clip"
                color: mt.accentAmber
                font.family: mt.fontFamily
                font.pixelSize: 13
                font.weight: Font.ExtraBold
            }

            MouseArea {
                id: detachArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.closeRequested()
                    root.detachClipRequested()
                }
            }
        }

        Text {
            visible: root.snappedToClip
            x: 8
            width: root.menuW - 16
            wrapMode: Text.WordWrap
            text: "Position, orientation, size, style, hiding & auto-shrink follow the Clip."
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        // Lock Launcher
        ToggleRow {
            icon: root.curLocked ? "lock" : "lock_open"
            label: "Lock Launcher"
            checked: root.curLocked
            onToggled: root.patch({ locked: !root.curLocked })
        }

        // Auto-shrink (available when standalone Launcher is locked; inherited when snapped to Clip)
        ToggleRow {
            visible: !root.snappedToClip && root.curLocked
            icon: "unfold_less"
            label: "Auto-shrink"
            checked: root.curAutoShrink
            onToggled: root.patch({ autoShrink: !root.curAutoShrink })
        }

        ToggleRow {
            visible: !root.snappedToClip && root.curLocked && root.curAutoShrink
            icon: "ads_click"
            label: "Hover to open"
            checked: root.curShrinkHoverOpen
            onToggled: root.patch({ shrinkHoverOpen: !root.curShrinkHoverOpen })
        }

        StepRow {
            visible: !root.snappedToClip && root.curLocked && root.curAutoShrink && root.curShrinkHoverOpen
            icon: "hourglass_top"
            label: "Open hover"
            valueText: root.curShrinkHoverMs === 0 ? "0.0s" : (root.curShrinkHoverMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ shrinkHoverDelayMs: Math.max(LBM.MIN_SHRINK_HOVER_MS, root.curShrinkHoverMs - 200) })
            onInc: root.patch({ shrinkHoverDelayMs: Math.min(LBM.MAX_SHRINK_HOVER_MS, root.curShrinkHoverMs + 200) })
        }

        StepRow {
            visible: !root.snappedToClip && root.curLocked && root.curAutoShrink
            icon: "schedule"
            label: "Stay visible"
            valueText: (root.curShrinkStayMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ shrinkStayMs: Math.max(LBM.MIN_SHRINK_STAY_MS, root.curShrinkStayMs - 200) })
            onInc: root.patch({ shrinkStayMs: Math.min(LBM.MAX_SHRINK_STAY_MS, root.curShrinkStayMs + 200) })
        }

        Rectangle { visible: !root.snappedToClip; width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Alignment: Up / Down / Left / Right
        Text {
            visible: !root.snappedToClip
            x: 8
            text: "Alignment"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: !root.snappedToClip
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 12) / 4)

            ChoiceChip {
                width: parent.cw; label: "Up"; active: root.curPos === "top"
                onClicked: root.patch({ position: "top", edgeOffset: -1 })
            }
            ChoiceChip {
                width: parent.cw; label: "Down"; active: root.curPos === "bottom"
                onClicked: root.patch({ position: "bottom", edgeOffset: -1 })
            }
            ChoiceChip {
                width: parent.cw; label: "Left"; active: root.curPos === "left"
                onClicked: root.patch({ position: "left", edgeOffset: -1 })
            }
            ChoiceChip {
                width: parent.cw; label: "Right"; active: root.curPos === "right"
                onClicked: root.patch({ position: "right", edgeOffset: -1 })
            }
        }

        // Orientation: Horizontal / Vertical
        Text {
            visible: !root.snappedToClip
            x: 8
            text: "Orientation"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: !root.snappedToClip
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 4) / 2)

            ChoiceChip {
                width: parent.cw; label: "Horizontal"; active: root.curOrientation === "horizontal"
                onClicked: root.patch({ orientation: "horizontal" })
            }
            ChoiceChip {
                width: parent.cw; label: "Vertical"; active: root.curOrientation === "vertical"
                onClicked: root.patch({ orientation: "vertical" })
            }
        }

        // Growth direction when oriented parallel to the docked screen edge
        Text {
            visible: !root.snappedToClip && root.curParallel
            x: 8
            text: "Growth direction"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: !root.snappedToClip && root.curParallel
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 4) / 2)
            readonly property bool isVert: root.curOrientation === "vertical"

            ChoiceChip {
                width: parent.cw
                label: parent.isVert ? "Down" : "Right"
                active: !root.curGrowReverse
                onClicked: root.growReversePicked(false)
            }
            ChoiceChip {
                width: parent.cw
                label: parent.isVert ? "Up" : "Left"
                active: root.curGrowReverse
                onClicked: root.growReversePicked(true)
            }
        }

        // Hiding mode (Always / Auto-hide / Smart hide)
        Text {
            visible: !root.snappedToClip
            x: 8
            text: "Hiding"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: !root.snappedToClip
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 8) / 3)

            ChoiceChip {
                width: parent.cw; label: "Always"; active: root.curHide === "off"
                onClicked: root.patch({ hideMode: "off" })
            }
            ChoiceChip {
                width: parent.cw; label: "Auto-hide"; active: root.curHide === "auto"
                onClicked: root.patch({ hideMode: "auto", reserveSpace: false })
            }
            ChoiceChip {
                width: parent.cw; label: "Smart"; active: root.curHide === "smart"
                onClicked: root.patch({ hideMode: "smart", reserveSpace: false })
            }
        }

        ToggleRow {
            visible: !root.snappedToClip
            icon: "flip_to_front"
            label: "Always on top"
            checked: root.curOnTop
            onToggled: root.patch({ alwaysOnTop: !root.curOnTop })
        }

        ToggleRow {
            visible: !root.snappedToClip
            icon: "space_dashboard"
            label: "Reserve space"
            checked: root.curReserve
            onToggled: {
                const next = !root.curReserve
                root.patch(next ? { reserveSpace: true, hideMode: "off", alwaysOnTop: true } : { reserveSpace: false })
            }
        }

        // Style
        Text {
            visible: !root.snappedToClip
            x: 8
            text: "Style"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: !root.snappedToClip
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 12) / 4)

            ChoiceChip {
                width: parent.cw; label: "Float"; active: root.curStyle === "float"
                onClicked: root.patch({ style: "float" })
            }
            ChoiceChip {
                width: parent.cw; label: "Bar"; active: root.curStyle === "bar"
                onClicked: root.patch({ style: "bar" })
            }
            ChoiceChip {
                width: parent.cw; label: "Cap"; active: root.curStyle === "capsule"
                onClicked: root.patch({ style: "capsule" })
            }
            ChoiceChip {
                width: parent.cw; label: "Clear"; active: root.curStyle === "transparent"
                onClicked: root.patch({ style: "transparent" })
            }
        }

        Rectangle { width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Size & Hover Delay steppers
        StepRow {
            visible: !root.snappedToClip
            icon: "format_size"
            label: "Icon size"
            valueText: root.curIconSize + "px"
            onDec: root.patch({ iconSize: Math.max(LBM.MIN_ICON_SIZE, root.curIconSize - 2) })
            onInc: root.patch({ iconSize: Math.min(LBM.MAX_ICON_SIZE, root.curIconSize + 2) })
        }

        StepRow {
            visible: !root.curLocked
            icon: "timer"
            label: "+ Hover delay"
            valueText: (root.curHoverMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ addHoverDelayMs: Math.max(LBM.MIN_HOVER_DELAY_MS, root.curHoverMs - 200) })
            onInc: root.patch({ addHoverDelayMs: Math.min(LBM.MAX_HOVER_DELAY_MS, root.curHoverMs + 200) })
        }

        Rectangle { width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Clear icons
        Rectangle {
            visible: root.appCount > 0 && !root.curLocked
            width: root.menuW
            height: 34
            radius: mt.edgy ? 5 : 10
            color: clearArea.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16) : "transparent"

            MaterialIcon { x: 8; anchors.verticalCenter: parent.verticalCenter; name: "delete_sweep"; size: 18; color: mt.ink }
            Text {
                x: 34; anchors.verticalCenter: parent.verticalCenter
                text: "Clear icons (" + root.appCount + ")"
                color: mt.ink; font.family: mt.fontFamily; font.pixelSize: 13; font.weight: Font.Bold
            }
            MouseArea {
                id: clearArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    LauncherBarService.clearApps(root.launcherId)
                    root.closeRequested()
                }
            }
        }

        // Delete Launcher
        Rectangle {
            width: root.menuW
            height: 34
            radius: mt.edgy ? 5 : 10
            color: delArea.containsMouse ? Qt.rgba(0.88, 0.34, 0.36, 0.22) : "transparent"

            MaterialIcon { x: 8; anchors.verticalCenter: parent.verticalCenter; name: "delete"; size: 18; color: "#e0575b" }
            Text {
                x: 34; anchors.verticalCenter: parent.verticalCenter
                text: "Delete Launcher"
                color: "#e0575b"; font.family: mt.fontFamily; font.pixelSize: 13; font.weight: Font.ExtraBold
            }
            MouseArea {
                id: delArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    const id = root.launcherId
                    root.closeRequested()
                    LauncherBarService.removeLauncher(id)
                }
            }
        }
    }
}
