import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.dock
import "../../common/functions/ClipMath.js" as CM

// Right-click menu anchored to a Workspace Clip's square Anchor.
// Exposes Save Workspace / Restore Workspace (hyprflow) at the top, followed
// by Auto-shrink, Orientation & Growth direction, Hiding, Style, Icon size,
// and Reset to Default Corner.
DockCard {
    id: root

    property string screenName: ""
    property var rec: null
    property int workspaceNumber: 1
    property int visibleWinCount: 0
    property int hiddenWinCount: 0
    signal saveWorkspaceRequested()
    signal restoreWorkspaceRequested()
    signal hideAllRequested()
    signal showAllRequested()
    signal growReversePicked(bool reverse)
    signal resetCornerRequested()
    signal closeRequested()

    readonly property real menuW: 260
    readonly property string curPos: root.rec ? root.rec.position : "right"
    readonly property string curOrientation: root.rec ? root.rec.orientation : "vertical"
    readonly property bool curGrowReverse: root.rec ? root.rec.growReverse : false
    readonly property bool curParallel: CM.isEdgeVertical(root.curPos) === (root.curOrientation === "vertical")
    readonly property string curHide: root.rec ? root.rec.hideMode : "off"
    readonly property int curHideHoverMs: root.rec ? root.rec.hideHoverDelayMs : CM.DEFAULT_HIDE_HOVER_MS
    readonly property int curHideDelayMs: root.rec ? root.rec.hideDelayMs : CM.DEFAULT_HIDE_DELAY_MS
    readonly property bool curIdleFade: root.rec ? root.rec.idleFade === true : false
    readonly property int curIdleFadeDelayMs: root.rec ? root.rec.idleFadeDelayMs : CM.DEFAULT_IDLE_FADE_DELAY_MS
    readonly property int curIdleFadeTransparency: root.rec ? root.rec.idleFadeTransparency : CM.DEFAULT_IDLE_FADE_TRANSPARENCY
    readonly property string curStyle: root.rec ? root.rec.style : "float"
    readonly property bool curAutoShrink: root.rec ? root.rec.autoShrink : false
    readonly property bool curShrinkHoverOpen: root.rec ? root.rec.shrinkHoverOpen : true
    readonly property int curShrinkHoverMs: root.rec ? root.rec.shrinkHoverDelayMs : CM.DEFAULT_SHRINK_HOVER_MS
    readonly property int curShrinkStayMs: root.rec ? root.rec.shrinkStayMs : CM.DEFAULT_SHRINK_STAY_MS
    readonly property bool curOnTop: root.rec ? root.rec.alwaysOnTop : true
    readonly property bool curReserve: root.rec ? root.rec.reserveSpace : false
    readonly property int curIconSize: root.rec ? root.rec.iconSize : CM.DEFAULT_ICON_SIZE

    contentWidth: root.menuW
    contentHeight: col.implicitHeight

    function patch(obj) {
        if (root.screenName !== "")
            ClipService.updateScreen(root.screenName, obj, true)
    }

    component ActionRow: Rectangle {
        id: arow
        property string label: ""
        property string icon: ""
        property bool accent: false
        signal clicked()

        width: root.menuW
        height: 36
        radius: mt.edgy ? 5 : 10
        color: aArea.containsMouse
            ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, aArea.pressed ? 0.34 : 0.20)
            : (arow.accent ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.10) : "transparent")
        border.width: arow.accent ? 1 : 0
        border.color: aArea.containsMouse ? mt.accentCyan : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.35)
        antialiasing: true

        MaterialIcon {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            name: arow.icon
            size: 18
            color: arow.accent ? mt.accentCyan : mt.ink
        }

        Text {
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 46
            elide: Text.ElideRight
            text: arow.label
            color: arow.accent ? (mt.edgy ? mt.accentCyan : mt.ink) : mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.ExtraBold
        }

        MouseArea {
            id: aArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: arow.clicked()
        }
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

    component SliderRow: Item {
        id: slrow
        property string label: ""
        property string icon: ""
        property int value: 0
        property int from: 0
        property int to: 100
        property int step: 5
        property string suffix: "%"
        signal moved(int val)

        width: root.menuW
        height: 46

        readonly property real ratio: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0

        MaterialIcon {
            x: 8
            y: 4
            name: slrow.icon
            size: 16
            color: mt.ink
        }

        Text {
            x: 30
            y: 4
            width: parent.width - 78
            elide: Text.ElideRight
            text: slrow.label
            color: mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.Bold
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 4
            text: slrow.value + slrow.suffix
            color: mt.accentCyan
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.ExtraBold
        }

        Item {
            id: trackHit
            x: 8
            y: 24
            width: parent.width - 16
            height: 20

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 6
                radius: mt.edgy ? 2 : 3
                color: mt.surfaceDivider

                Rectangle {
                    width: Math.round(parent.width * slrow.ratio)
                    height: parent.height
                    radius: parent.radius
                    color: mt.accentCyan
                }
            }

            Rectangle {
                x: Math.round((parent.width - width) * slrow.ratio)
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                radius: mt.edgy ? 3 : 7
                color: slArea.pressed ? mt.accentCyan : mt.surface
                border.width: 2
                border.color: mt.accentCyan
                antialiasing: true
            }

            MouseArea {
                id: slArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                function pickAt(mx) {
                    const r = Math.max(0, Math.min(1, mx / Math.max(1, width)))
                    const raw = slrow.from + r * (slrow.to - slrow.from)
                    const snapped = Math.round(raw / Math.max(1, slrow.step)) * Math.max(1, slrow.step)
                    const clamped = Math.max(slrow.from, Math.min(slrow.to, snapped))
                    if (clamped !== slrow.value)
                        slrow.moved(clamped)
                }
                onPressed: mouse => pickAt(mouse.x)
                onPositionChanged: mouse => { if (pressed) pickAt(mouse.x) }
            }
        }
    }

    Column {
        id: col
        x: root.pad
        y: root.pad
        width: root.menuW
        spacing: 6

        // Header
        Row {
            spacing: 8
            height: 22

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 2
                rotation: 45
                color: mt.accentCyan
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: root.menuW - 16
                elide: Text.ElideRight
                text: "CLIP · WORKSPACE " + root.workspaceNumber
                    + (root.screenName !== "" ? " · " + root.screenName : "")
                color: mt.inkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
                font.letterSpacing: 0.9
            }
        }

        // Workspace Session Actions (hyprflow)
        ActionRow {
            icon: "save"
            label: "Save Workspace"
            accent: true
            onClicked: {
                root.closeRequested()
                root.saveWorkspaceRequested()
            }
        }

        ActionRow {
            icon: "restore"
            label: "Restore Workspace"
            accent: true
            onClicked: {
                root.closeRequested()
                root.restoreWorkspaceRequested()
            }
        }

        // Bulk window visibility (minimize all / restore all to prior layout)
        Row {
            width: root.menuW
            spacing: 6
            readonly property real bw: Math.floor((root.menuW - 6) / 2)

            Rectangle {
                id: hideAllBtn
                readonly property bool canRun: root.visibleWinCount > 0
                width: parent.bw
                height: 34
                radius: mt.edgy ? 5 : 10
                opacity: canRun ? 1.0 : 0.42
                color: (canRun && hideAllArea.containsMouse)
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, hideAllArea.pressed ? 0.34 : 0.20)
                    : (canRun ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08) : "transparent")
                border.width: 1
                border.color: (canRun && hideAllArea.containsMouse)
                    ? mt.accentCyan
                    : (canRun ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.32) : mt.surfaceDivider)
                antialiasing: true

                Row {
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "visibility_off"
                        size: 16
                        color: hideAllBtn.canRun ? mt.accentCyan : mt.inkSub
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Hide All"
                        color: hideAllBtn.canRun ? mt.ink : mt.inkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.ExtraBold
                    }
                }

                MouseArea {
                    id: hideAllArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: hideAllBtn.canRun
                    cursorShape: hideAllBtn.canRun ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        root.closeRequested()
                        root.hideAllRequested()
                    }
                }
            }

            Rectangle {
                id: showAllBtn
                readonly property bool canRun: root.hiddenWinCount > 0
                width: parent.bw
                height: 34
                radius: mt.edgy ? 5 : 10
                opacity: canRun ? 1.0 : 0.42
                color: (canRun && showAllArea.containsMouse)
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, showAllArea.pressed ? 0.34 : 0.20)
                    : (canRun ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08) : "transparent")
                border.width: 1
                border.color: (canRun && showAllArea.containsMouse)
                    ? mt.accentCyan
                    : (canRun ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.32) : mt.surfaceDivider)
                antialiasing: true

                Row {
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "visibility"
                        size: 16
                        color: showAllBtn.canRun ? mt.accentCyan : mt.inkSub
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Show All"
                        color: showAllBtn.canRun ? mt.ink : mt.inkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.ExtraBold
                    }
                }

                MouseArea {
                    id: showAllArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: showAllBtn.canRun
                    cursorShape: showAllBtn.canRun ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        root.closeRequested()
                        root.showAllRequested()
                    }
                }
            }
        }

        ToggleRow {
            icon: "autorenew"
            label: "Auto recreate on first create"
            checked: SettingsService.flag("workspaces.autoRecreate")
            onToggled: SettingsService.toggle("workspaces.autoRecreate")
        }

        Rectangle { width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Auto-shrink controls (no Lock requirement on Clip)
        ToggleRow {
            icon: "unfold_less"
            label: "Auto-shrink"
            checked: root.curAutoShrink
            onToggled: root.patch({ autoShrink: !root.curAutoShrink })
        }

        ToggleRow {
            visible: root.curAutoShrink
            icon: "ads_click"
            label: "Hover to open"
            checked: root.curShrinkHoverOpen
            onToggled: root.patch({ shrinkHoverOpen: !root.curShrinkHoverOpen })
        }

        StepRow {
            visible: root.curAutoShrink && root.curShrinkHoverOpen
            icon: "hourglass_top"
            label: "Open hover"
            valueText: root.curShrinkHoverMs === 0 ? "0.0s" : (root.curShrinkHoverMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ shrinkHoverDelayMs: Math.max(CM.MIN_SHRINK_HOVER_MS, root.curShrinkHoverMs - 200) })
            onInc: root.patch({ shrinkHoverDelayMs: Math.min(CM.MAX_SHRINK_HOVER_MS, root.curShrinkHoverMs + 200) })
        }

        StepRow {
            visible: root.curAutoShrink
            icon: "schedule"
            label: "Stay visible"
            valueText: (root.curShrinkStayMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ shrinkStayMs: Math.max(CM.MIN_SHRINK_STAY_MS, root.curShrinkStayMs - 200) })
            onInc: root.patch({ shrinkStayMs: Math.min(CM.MAX_SHRINK_STAY_MS, root.curShrinkStayMs + 200) })
        }

        Rectangle { width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Orientation: Horizontal / Vertical
        Text {
            x: 8
            text: "Orientation"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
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

        // Growth direction when oriented parallel to the docked edge
        Text {
            visible: root.curParallel
            x: 8
            text: "Growth direction"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            visible: root.curParallel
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

        // Hiding mode
        Text {
            x: 8
            text: "Hiding"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
            width: root.menuW
            spacing: 4
            readonly property real cw: Math.floor((root.menuW - 8) / 3)

            ChoiceChip {
                width: parent.cw; label: "Never hide"; active: root.curHide === "off"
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

        StepRow {
            visible: root.curHide !== "off"
            icon: "hourglass_top"
            label: "Hover appear"
            valueText: root.curHideHoverMs === 0 ? "0 ms" : (root.curHideHoverMs < 1000 ? root.curHideHoverMs + " ms" : (root.curHideHoverMs / 1000).toFixed(2) + "s")
            onDec: root.patch({ hideHoverDelayMs: Math.max(CM.MIN_HIDE_HOVER_MS, root.curHideHoverMs - 50) })
            onInc: root.patch({ hideHoverDelayMs: Math.min(CM.MAX_HIDE_HOVER_MS, root.curHideHoverMs + 50) })
        }

        StepRow {
            visible: root.curHide !== "off"
            icon: "schedule"
            label: "Hide delay"
            valueText: (root.curHideDelayMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ hideDelayMs: Math.max(CM.MIN_HIDE_DELAY_MS, root.curHideDelayMs - 200) })
            onInc: root.patch({ hideDelayMs: Math.min(CM.MAX_HIDE_DELAY_MS, root.curHideDelayMs + 200) })
        }

        ToggleRow {
            visible: root.curHide === "off"
            icon: "opacity"
            label: "Fade enabled"
            checked: root.curIdleFade
            onToggled: root.patch({ idleFade: !root.curIdleFade })
        }

        StepRow {
            visible: root.curHide === "off" && root.curIdleFade
            icon: "hourglass_top"
            label: "Fade delay"
            valueText: (root.curIdleFadeDelayMs / 1000).toFixed(1) + "s"
            onDec: root.patch({ idleFadeDelayMs: Math.max(CM.MIN_IDLE_FADE_DELAY_MS, root.curIdleFadeDelayMs - 500) })
            onInc: root.patch({ idleFadeDelayMs: Math.min(CM.MAX_IDLE_FADE_DELAY_MS, root.curIdleFadeDelayMs + 500) })
        }

        SliderRow {
            visible: root.curHide === "off" && root.curIdleFade
            icon: "opacity"
            label: "Final transparency"
            from: CM.MIN_IDLE_FADE_TRANSPARENCY
            to: CM.MAX_IDLE_FADE_TRANSPARENCY
            step: 5
            suffix: "%"
            value: root.curIdleFadeTransparency
            onMoved: v => root.patch({ idleFadeTransparency: v })
        }

        ToggleRow {
            icon: "space_dashboard"
            label: "Reserve space"
            checked: root.curReserve
            onToggled: {
                const next = !root.curReserve
                root.patch(next ? { reserveSpace: true, hideMode: "off" } : { reserveSpace: false })
            }
        }

        // Style
        Text {
            x: 8
            text: "Style"
            color: mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
        }

        Row {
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
                width: parent.cw; label: "Caps"; active: root.curStyle === "capsule"
                onClicked: root.patch({ style: "capsule" })
            }
            ChoiceChip {
                width: parent.cw; label: "Clear"; active: root.curStyle === "transparent"
                onClicked: root.patch({ style: "transparent" })
            }
        }

        // Icon size
        StepRow {
            icon: "format_size"
            label: "Icon size"
            valueText: root.curIconSize + "px"
            onDec: root.patch({ iconSize: Math.max(CM.MIN_ICON_SIZE, root.curIconSize - 2) })
            onInc: root.patch({ iconSize: Math.min(CM.MAX_ICON_SIZE, root.curIconSize + 2) })
        }

        Rectangle { width: root.menuW; height: 2; radius: 1; color: mt.surfaceDivider }

        // Snap back to default corner
        ActionRow {
            icon: "restart_alt"
            label: "Reset to Default Corner"
            onClicked: {
                root.closeRequested()
                root.resetCornerRequested()
            }
        }
    }
}
