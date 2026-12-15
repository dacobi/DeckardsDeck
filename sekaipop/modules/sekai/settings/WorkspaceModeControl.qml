import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import "../../common/functions/DisplayMath.js" as DM

// Workspace mode picker + interactive monitor layout selector for Partial Combine.
// Used in both Settings -> Hyprland (Workspaces & layout) and Settings -> Bar.
Column {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property bool edgy: mt.settingsEdgy
    readonly property string mode: WorkspaceSyncService.mode
    readonly property bool partialMode: root.mode === "partial"

    readonly property var modeOptions: [
        { id: "default", label: "Shared pool", icon: "workspaces" },
        { id: "combined", label: "Combine all", icon: "desktop_windows" },
        { id: "separate", label: "Separate per monitor", icon: "view_week" },
        { id: "partial", label: "Partial combine", icon: "dashboard_customize" }
    ]

    readonly property string modeSublabel: {
        if (root.mode === "combined")
            return "All monitors switch workspaces 1–N together"
        if (root.mode === "separate")
            return "Each monitor has its own independent 1–N workspaces"
        if (root.mode === "partial")
            return "Combined monitors switch together; excluded monitors stay independent"
        return "Hyprland default: one shared 1–N pool across screens"
    }

    // Active monitors in logical desktop coordinates: [{ name, x, y, w, h, desc }].
    // Uses DisplayService.live when available, falling back to Hyprland.monitors.
    readonly property var screens: {
        const live = DisplayService.live || []
        const enabled = live.filter(m => m && m.on)
        if (enabled.length > 0) {
            return enabled.map(m => {
                const sz = DM.logicalSize(m.w, m.h, m.scale, m.transform)
                return {
                    name: String(m.name || ""),
                    desc: String(m.desc || ""),
                    x: Number(m.x) || 0,
                    y: Number(m.y) || 0,
                    w: Math.max(1, Math.ceil(sz.w - 1e-6)),
                    h: Math.max(1, Math.ceil(sz.h - 1e-6))
                }
            })
        }
        const hMons = Hyprland.monitors?.values ? Array.from(Hyprland.monitors.values) : []
        return hMons
            .slice()
            .sort((a, b) => (a.id ?? 0) - (b.id ?? 0))
            .map(m => {
                const sc = Number(m.scale) > 0 ? Number(m.scale) : 1
                const rawW = Number(m.width) || 1920
                const rawH = Number(m.height) || 1080
                const tr = Number(m.transform) || 0
                const sz = DM.logicalSize(rawW, rawH, sc, tr)
                return {
                    name: String(m.name || ""),
                    desc: String(m.description || ""),
                    x: Number(m.x) || 0,
                    y: Number(m.y) || 0,
                    w: Math.max(1, Math.ceil(sz.w - 1e-6)),
                    h: Math.max(1, Math.ceil(sz.h - 1e-6))
                }
            })
    }

    readonly property var combinedNames: root.screens
        .filter(s => !WorkspaceSyncService.isMonitorExcluded(s.name))
        .map(s => s.name)
    readonly property var excludedNames: root.screens
        .filter(s => WorkspaceSyncService.isMonitorExcluded(s.name))
        .map(s => s.name)

    readonly property string summaryText: {
        if (root.screens.length <= 1)
            return "Only 1 monitor detected — connect another screen to combine workspaces."
        if (root.excludedNames.length === 0)
            return "All monitors combined (" + root.combinedNames.join(", ") + ") — click any screen above to exclude it."
        if (root.combinedNames.length === 0)
            return "All monitors excluded — every screen behaves independently."
        return "Combined: " + root.combinedNames.join(", ") + "  \u00b7  Excluded: " + root.excludedNames.join(", ")
    }

    width: parent ? parent.width : 600
    spacing: 14

    function refreshDisplaysIfNeeded() {
        if (root.visible && root.partialMode)
            DisplayService.refresh()
    }

    onVisibleChanged: root.refreshDisplaysIfNeeded()
    onPartialModeChanged: root.refreshDisplaysIfNeeded()
    Component.onCompleted: root.refreshDisplaysIfNeeded()

    SettingChoice {
        width: root.width
        label: "Workspace mode"
        sublabel: root.modeSublabel
        current: root.mode
        options: root.modeOptions
        onPicked: id => WorkspaceSyncService.setMode(id)
    }

    Column {
        id: partialBox
        visible: root.partialMode
        width: root.width
        spacing: 10

        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Click a monitor to exclude it from the Combined Workspace, or click again to include it."
            color: mt.pInkSub
            font.family: mt.fontFamily
            font.pixelSize: 15
        }

        Item {
            id: canvas
            width: parent.width
            height: 210

            readonly property real pad: 14
            readonly property var vw: DM.view(root.screens, width - pad * 2, height - pad * 2)

            Rectangle {
                anchors.fill: parent
                radius: root.edgy ? 10 : 22
                color: mt.pSurfaceHover
                border.width: 2
                border.color: root.edgy
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28)
                    : mt.pSurfaceDivider
                antialiasing: true
            }

            Text {
                anchors.centerIn: parent
                visible: root.screens.length === 0
                text: "No active monitor detected"
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 16
            }

            Repeater {
                model: root.screens

                Item {
                    id: tile

                    required property var modelData
                    readonly property var r: modelData
                    readonly property bool excluded: WorkspaceSyncService.isMonitorExcluded(r.name)
                    readonly property bool hovered: area.containsMouse

                    x: canvas.pad + canvas.vw.ox + r.x * canvas.vw.scale
                    y: canvas.pad + canvas.vw.oy + r.y * canvas.vw.scale
                    width: Math.max(40, r.w * canvas.vw.scale)
                    height: Math.max(32, r.h * canvas.vw.scale)
                    scale: area.pressed ? 0.97 : 1.0

                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                    // Hard shadow under each monitor tile.
                    Rectangle {
                        x: 2
                        y: 3
                        width: tile.width
                        height: tile.height
                        radius: root.edgy ? 6 : 12
                        color: mt.pLineShadow
                        opacity: tile.excluded ? 0.45 : 0.85
                        antialiasing: true
                    }

                    Rectangle {
                        id: face
                        anchors.fill: parent
                        radius: root.edgy ? 6 : 12
                        antialiasing: true
                        border.width: tile.excluded ? 2 : mt.borderWidth
                        border.color: tile.excluded
                            ? (tile.hovered ? mt.accentPink : mt.pSurfaceDivider)
                            : (root.edgy ? mt.accentCyan : mt.pLine)
                        gradient: (!tile.excluded && !root.edgy) ? combinedFill : null
                        color: tile.excluded
                            ? (tile.hovered ? mt.pSurfaceHover : mt.pSurface)
                            : (root.edgy
                                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, tile.hovered ? 0.30 : 0.20)
                                : mt.accentCyan)

                        Gradient {
                            id: combinedFill
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: mt.accentCyan }
                            GradientStop { position: 1; color: mt.accentMint }
                        }

                        // Top accent bar in cyberpunk mode for Combined monitors.
                        Rectangle {
                            visible: root.edgy && !tile.excluded
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 2
                            height: 3
                            radius: 1
                            color: mt.accentCyan
                        }

                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 12
                            spacing: 3

                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: tile.r.name
                                color: tile.excluded ? mt.pInkSub : (root.edgy ? mt.pInk : mt.colBorder)
                                font.family: mt.fontFamily
                                font.pixelSize: Math.max(11, Math.min(17, tile.height / 4.8))
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                            }

                            Text {
                                visible: tile.height > 78
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: Math.round(tile.r.w) + " \u00d7 " + Math.round(tile.r.h)
                                color: tile.excluded
                                    ? mt.pInkSub
                                    : (root.edgy ? mt.pInkSub : Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.8))
                                font.family: mt.fontFamily
                                font.pixelSize: Math.max(9, Math.min(12, tile.height / 7.5))
                            }

                            // Status pill: COMBINED vs EXCLUDED.
                            Rectangle {
                                visible: tile.height > 46
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(parent.width, badgeText.implicitWidth + 14)
                                height: badgeText.implicitHeight + 4
                                radius: root.edgy ? 4 : height / 2
                                color: tile.excluded
                                    ? Qt.rgba(mt.accentPink.r, mt.accentPink.g, mt.accentPink.b, 0.18)
                                    : (root.edgy
                                        ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.26)
                                        : Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.14))
                                border.width: 1
                                border.color: tile.excluded
                                    ? Qt.rgba(mt.accentPink.r, mt.accentPink.g, mt.accentPink.b, 0.55)
                                    : (root.edgy ? mt.accentCyan : Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.35))

                                Text {
                                    id: badgeText
                                    anchors.centerIn: parent
                                    text: tile.excluded ? "EXCLUDED" : "COMBINED"
                                    color: tile.excluded ? mt.accentPink : (root.edgy ? mt.accentCyan : mt.colBorder)
                                    font.family: mt.fontFamily
                                    font.pixelSize: Math.max(9, Math.min(11, tile.height / 8))
                                    font.weight: Font.ExtraBold
                                    font.letterSpacing: 0.6
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: WorkspaceSyncService.toggleExcludedMonitor(tile.r.name)
                    }
                }
            }
        }

        Row {
            width: parent.width
            spacing: 12

            Text {
                width: Math.max(120, parent.width - (includeAllChip.visible ? includeAllChip.implicitWidth + 12 : 0))
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.WordWrap
                text: root.summaryText
                color: mt.pInkSub
                font.family: mt.fontFamily
                font.pixelSize: 14
            }

            SettingChip {
                id: includeAllChip
                visible: WorkspaceSyncService.excludedMonitors.length > 0
                capH: 36
                fontSize: 15
                icon: "select_all"
                label: "Include all"
                selected: false
                onClicked: WorkspaceSyncService.clearExcludedMonitors()
            }
        }
    }
}
