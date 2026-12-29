import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.bar
import qs.modules.sekai.dock
import qs.modules.sekai.editMode
import qs.modules.sekai.launcher
import "../../common/functions/ClipMath.js" as CM

// Built-in per-monitor Workspace Clip widget (WindowMaker Clip inspired).
// Matches LauncherBar's cyberpunk look/layout while replacing the narrow Anchor Strip
// with a complete chamfered square Anchor containing:
//   - Top-left triangular button (cyan outline, dim->bright magenta hover, cyan click) -> Next workspace
//   - Bottom-right triangular button (cyan outline, dim->bright magenta hover, cyan click) -> Previous workspace
//   - 45° cyberpunk cut corners on top-right & bottom-left with parallel corner accent ticks
//   - Centered logical workspace number; outer edges aligned flush with tiled Hyprland windows
//   - Click center to toggle open/close; Auto-shrink + Hover-to-open & Never-hide Idle Fade supported
//   - Right-click Anchor -> Save Workspace / Restore Workspace (hyprflow) + settings
//   - Dynamic icons for open apps on this workspace (grouped by app class)
//   - Edit Desktop: resize, alignment toolbar, plus drag-to-break-loose from walls
//     with live corner auto-snap (applying corner/bar orientation rules) or smooth
//     spring-back to its previous position if released outside a corner.
PanelWindow {
    id: clipWin

    required property var modelData
    screen: clipWin.modelData ? clipWin.modelData.screen : null

    readonly property var mt: Theme.of(clipWin.screen)
    readonly property real uiScale: ShellScale.forScreen(clipWin.screen)
    readonly property string screenName: clipWin.screen ? clipWin.screen.name : ""
    readonly property string widgetId: "clip:" + clipWin.screenName

    readonly property var rec: {
        const _rev = ClipService.rev
        return ClipService.recFor(clipWin.screenName)
    }

    readonly property var hyprMonitor: clipWin.screen ? Hyprland.monitorFor(clipWin.screen) : null

    readonly property real fullW: clipWin.screen ? clipWin.screen.width : 1920
    readonly property real fullH: clipWin.screen ? clipWin.screen.height : 1080
    readonly property real screenW: clipWin.fullW / Math.max(0.25, clipWin.uiScale)
    readonly property real screenH: clipWin.fullH / Math.max(0.25, clipWin.uiScale)
    readonly property real actualW: clipWin.width > 0 ? clipWin.width : clipWin.fullW
    readonly property real actualH: clipWin.height > 0 ? clipWin.height : clipWin.fullH
    readonly property real winW: clipWin.actualW / Math.max(0.25, clipWin.uiScale)
    readonly property real winH: clipWin.actualH / Math.max(0.25, clipWin.uiScale)

    // ===== per-monitor Clip config =====
    readonly property string corner: clipWin.rec ? clipWin.rec.corner : ClipService.defaultCorner
    readonly property bool customPlaced: clipWin.rec ? clipWin.rec.customPlaced === true : false
    readonly property string position: clipWin.rec ? clipWin.rec.position : "right"
    readonly property string orientation: clipWin.rec ? clipWin.rec.orientation : "vertical"
    readonly property bool growReverse: clipWin.rec ? clipWin.rec.growReverse === true : false
    readonly property bool edgeVertical: CM.isEdgeVertical(clipWin.position)
    readonly property bool vertical: CM.isVertical(clipWin.position, clipWin.orientation)
    readonly property bool parallel: clipWin.edgeVertical === clipWin.vertical
    readonly property bool anchorAtEnd: CM.isAnchorAtEnd(clipWin.position, clipWin.orientation, clipWin.growReverse)
    readonly property bool pinFarEdge: clipWin.anchorAtEnd && clipWin.parallel

    readonly property string look: clipWin.rec ? clipWin.rec.style : "float"
    readonly property bool fullBar: clipWin.look === "bar"
    readonly property bool capKeys: clipWin.look === "capsule"
    readonly property string hideMode: clipWin.rec ? clipWin.rec.hideMode : "off"
    readonly property int hideHoverDelayMs: clipWin.rec ? clipWin.rec.hideHoverDelayMs : CM.DEFAULT_HIDE_HOVER_MS
    readonly property int hideDelayMs: clipWin.rec ? clipWin.rec.hideDelayMs : CM.DEFAULT_HIDE_DELAY_MS
    readonly property bool idleFade: clipWin.rec ? clipWin.rec.idleFade === true : false
    readonly property int idleFadeDelayMs: clipWin.rec ? clipWin.rec.idleFadeDelayMs : CM.DEFAULT_IDLE_FADE_DELAY_MS
    readonly property int idleFadeTransparency: clipWin.rec ? clipWin.rec.idleFadeTransparency : CM.DEFAULT_IDLE_FADE_TRANSPARENCY
    readonly property bool alwaysOnTop: clipWin.rec ? clipWin.rec.alwaysOnTop : true
    readonly property bool reserveSpace: clipWin.rec ? clipWin.rec.reserveSpace : false
    readonly property bool autoShrink: clipWin.rec ? clipWin.rec.autoShrink : false
    readonly property bool shrinkHoverOpen: clipWin.rec ? clipWin.rec.shrinkHoverOpen : true
    readonly property int shrinkHoverDelayMs: clipWin.rec ? clipWin.rec.shrinkHoverDelayMs : CM.DEFAULT_SHRINK_HOVER_MS
    readonly property int shrinkStayMs: clipWin.rec ? clipWin.rec.shrinkStayMs : CM.DEFAULT_SHRINK_STAY_MS
    readonly property bool collapsed: clipWin.rec ? clipWin.rec.collapsed : false

    // Live resize state while dragging the inner-edge resize handle in Edit Desktop.
    property bool sizing: false
    property int liveIconSize: CM.DEFAULT_ICON_SIZE
    readonly property int iconSize: clipWin.sizing
        ? clipWin.liveIconSize
        : (clipWin.rec ? clipWin.rec.iconSize : CM.DEFAULT_ICON_SIZE)

    readonly property real keyPad: Math.max(4, Math.round(clipWin.iconSize * 0.14))
    readonly property real keySize: clipWin.iconSize + clipWin.keyPad * 2
    readonly property real iconGap: Math.max(6, Math.round(clipWin.iconSize * 0.18))
    readonly property real padAcross: clipWin.fullBar ? 6 : 8
    readonly property real padEnd: clipWin.fullBar ? 6 : 8
    readonly property real pillThickness: clipWin.keySize + clipWin.padAcross * 2
    // Complete square Anchor (pillThickness x pillThickness).
    readonly property real anchorLength: clipWin.pillThickness
    readonly property real anchorGap: Math.max(6, Math.round(clipWin.iconSize * 0.16))

    readonly property real barClearance: SettingsService.flag("bar.visible") ? BarPositionService.reserved : 0
    readonly property real hyprGapsOutPx: Math.max(0, HyprlandSettings.num("general.gaps_out", 14))
    readonly property real ownExclusivePx: (clipWin.reserveSpace && !clipWin.editing)
        ? Math.max(0, Number(clipWin.exclusiveZone) || 0)
        : 0

    // Monitor reserved insets from other layer surfaces (subtracting Clip's own
    // exclusiveZone on its docked edge to avoid feedback loops when reserveSpace is on).
    // Quickshell's HyprlandMonitor.lastIpcObject.reserved is not pushed on layer-shell
    // exclusiveZone changes (e.g. pinning/unpinning the Dock), so `layoutWatchKey`
    // triggers a debounced `Hyprland.refreshMonitors()` whenever Dock/Bar layout changes.
    property int reservedRev: 0
    property int reservedFollowUp: 0
    readonly property string layoutWatchKey: String(PinnedAppsService.dockPinned)
        + "|" + String(SettingsService.flag("dock.visible"))
        + "|" + String(SettingsService.flag("dock.perMonitor"))
        + "|" + String(SettingsService.get("dock.screen") || "")
        + "|" + String(SettingsService.get("dock.position") || "")
        + "|" + String(SettingsService.get("dock.iconSize") || "")
        + "|" + String(SettingsService.get("dock.style") || "")
        + "|" + String(SettingsService.flag("bar.visible"))
        + "|" + String(BarPositionService.position)
        + "|" + String(BarPositionService.reserved)

    Timer {
        id: reservedRefreshTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (!NiriWorkspaces.running)
                Hyprland.refreshMonitors()
            clipWin.reservedRev++
            if (clipWin.reservedFollowUp > 0) {
                clipWin.reservedFollowUp--
                reservedRefreshTimer.interval = 240
                reservedRefreshTimer.restart()
            }
        }
    }

    function scheduleReservedRefresh() {
        clipWin.reservedFollowUp = 1
        reservedRefreshTimer.interval = 90
        reservedRefreshTimer.restart()
    }

    onLayoutWatchKeyChanged: clipWin.scheduleReservedRefresh()
    onWidthChanged: clipWin.scheduleReservedRefresh()
    onHeightChanged: clipWin.scheduleReservedRefresh()

    readonly property var otherReserved: {
        const _rev = clipWin.reservedRev
        const rawRes = clipWin.hyprMonitor?.lastIpcObject?.reserved
        if (!rawRes || rawRes.length < 4)
            return null
        return [
            Math.max(0, Number(rawRes[0]) - (clipWin.position === "left" ? clipWin.ownExclusivePx : 0)),
            Math.max(0, Number(rawRes[1]) - (clipWin.position === "top" ? clipWin.ownExclusivePx : 0)),
            Math.max(0, Number(rawRes[2]) - (clipWin.position === "right" ? clipWin.ownExclusivePx : 0)),
            Math.max(0, Number(rawRes[3]) - (clipWin.position === "bottom" ? clipWin.ownExclusivePx : 0))
        ]
    }
    readonly property var compInsets: CM.compositorWindowInsets(
        clipWin.fullW,
        clipWin.fullH,
        clipWin.actualW,
        clipWin.actualH,
        clipWin.otherReserved,
        BarPositionService.position,
        clipWin.barClearance * clipWin.uiScale
    )
    // Physical-pixel offset of this PanelWindow's top-left corner relative to its
    // monitor's top-left corner (non-zero when ExclusionMode.Normal shrinks the
    // layer surface below a top/left Bar's exclusive zone). Used by BarTip & EditStage.
    readonly property real windowOffsetX: clipWin.compInsets.left
    readonly property real windowOffsetY: clipWin.compInsets.top

    // Exact per-edge outer visual insets of Hyprland tiled windows in window-local
    // design pixels (`monitor.reserved + general:gaps_out`, minus any compositor-applied
    // inset already baked into this PanelWindow's origin).
    readonly property var winInsets: CM.localWindowEdgeInsets(
        clipWin.otherReserved,
        clipWin.hyprGapsOutPx,
        clipWin.uiScale,
        clipWin.compInsets,
        BarPositionService.position,
        clipWin.barClearance
    )
    readonly property real edgeMargin: {
        if (clipWin.fullBar)
            return 0
        if (clipWin.position === "left") return clipWin.winInsets.left
        if (clipWin.position === "right") return clipWin.winInsets.right
        if (clipWin.position === "top") return clipWin.winInsets.top
        return clipWin.winInsets.bottom
    }
    // Perpendicular window-edge insets along the docked wall (top/bottom on left/right walls; left/right on top/bottom walls).
    readonly property real wallMinPad: clipWin.edgeVertical ? clipWin.winInsets.top : clipWin.winInsets.left
    readonly property real wallMaxPad: clipWin.edgeVertical ? clipWin.winInsets.bottom : clipWin.winInsets.right

    // ===== Workspace tracking & open apps =====
    readonly property bool usingLua: Hyprland.usingLua !== false
    readonly property int activeLogicalWs: {
        const _mode = WorkspaceSyncService.mode
        const _cur = WorkspaceSyncService.currentLogicalWorkspace
        const _raw = clipWin.hyprMonitor?.activeWorkspace?.id ?? 1
        return WorkspaceSyncService.activeWorkspaceFor(clipWin.hyprMonitor)
    }
    readonly property int myPhysicalWs: {
        const mon = clipWin.hyprMonitor
        if (mon && mon.activeWorkspace && mon.activeWorkspace.id > 0)
            return mon.activeWorkspace.id
        return WorkspaceSyncService.physicalIdFor(mon || clipWin.screenName, clipWin.activeLogicalWs)
    }

    function toplevelClass(t) {
        const title = String(t?.title || "")
        if (title === "Echoes Of XMMS" || title === "EOX Playlist")
            return EoxService.isLiveWindow(t) ? "eox" : ""
        return t.wayland?.appId
            || t.lastIpcObject?.class
            || t.lastIpcObject?.initialClass
            || ""
    }

    function windowInScope(t) {
        if (!t)
            return false
        const isMin = DockService.isMinimized(t)
        const wsId = isMin ? Number(DockService.origins[t.address] ?? -1) : Number(t.workspace?.id ?? -1)
        if (!Number.isFinite(wsId) || wsId <= 0)
            return false

        const mode = WorkspaceSyncService.mode
        const monRef = clipWin.hyprMonitor || clipWin.screenName
        const combinedMon = (mode === "combined") || (mode === "partial" && WorkspaceSyncService.isMonitorCombined(monRef))
        if (combinedMon && !ClipService.splitCombined) {
            return WorkspaceSyncService.belongsToScope(wsId, monRef)
                && WorkspaceSyncService.logicalId(wsId) === clipWin.activeLogicalWs
        }
        return wsId === clipWin.myPhysicalWs
    }

    // Stable per-workspace class ordering so icons never jump when focus changes.
    property var orderByWs: ({})

    readonly property var workspaceRunning: {
        const _origins = DockService.origins
        const _eoxShown = EoxService.shown
        const _eoxLive = EoxService.liveClientAddrs
        const _lbRev = LauncherBarService.ownershipRev
        const _lbShown = LauncherBarService.shown
        const _split = ClipService.splitCombined
        const _mode = WorkspaceSyncService.mode
        const _ws = clipWin.myPhysicalWs
        const _lws = clipWin.activeLogicalWs

        const byClass = {}
        let focusedCls = ""
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (!clipWin.windowInScope(t))
                continue
            const cls = clipWin.toplevelClass(t)
            if (cls === "")
                continue
            // Any app owned by an active Launcher (or launched from a Launcher icon)
            // keeps its running-app indicator in that Launcher and is never sucked up by Clip.
            if (LauncherBarService.ownsRunningClass(cls) || LauncherBarService.ownsWindowAddress(t.address))
                continue
            const min = DockService.isMinimized(t)
            const wsId = min ? (DockService.origins[t.address] ?? clipWin.myPhysicalWs) : (t.workspace?.id ?? clipWin.myPhysicalWs)
            let e = byClass[cls]
            if (!e) {
                e = {
                    class: cls,
                    address: t.address,
                    workspaceId: wsId,
                    count: 0,
                    minCount: 0,
                    min: min,
                    toplevel: t,
                    wins: []
                }
                byClass[cls] = e
            }
            e.count += 1
            if (min)
                e.minCount += 1
            e.wins.push({ address: t.address, workspaceId: wsId, active: t.activated === true, min: min, toplevel: t })
            if (t.activated || (e.min && !min)) {
                e.address = t.address
                e.workspaceId = wsId
                e.min = min
                e.toplevel = t
            }
            if (t.activated)
                focusedCls = cls
        }
        return { byClass: byClass, focused: focusedCls }
    }

    readonly property int visibleWinCount: {
        const byClass = clipWin.workspaceRunning.byClass
        let n = 0
        for (const cls in byClass) {
            const e = byClass[cls]
            if (e)
                n += Math.max(0, e.count - e.minCount)
        }
        return n
    }

    readonly property int hiddenWinCount: {
        const byClass = clipWin.workspaceRunning.byClass
        let n = 0
        for (const cls in byClass) {
            const e = byClass[cls]
            if (e)
                n += Math.max(0, e.minCount)
        }
        return n
    }

    // Physical workspace IDs belonging to this Clip's current scope
    // (single monitor slice or all combined monitors when !splitCombined).
    function scopedWorkspaceIds() {
        const mode = WorkspaceSyncService.mode
        const monRef = clipWin.hyprMonitor || clipWin.screenName
        const combinedMon = (mode === "combined") || (mode === "partial" && WorkspaceSyncService.isMonitorCombined(monRef))
        if (combinedMon && !ClipService.splitCombined) {
            const mons = WorkspaceSyncService.sortedMonitors()
            const ids = []
            const k = clipWin.activeLogicalWs
            for (let i = 0; i < mons.length; i++) {
                const m = mons[i]
                if (!m || !m.name || !WorkspaceSyncService.isMonitorCombined(m))
                    continue
                const phys = WorkspaceSyncService.monitorIndex(m) * 10 + k
                if (phys > 0)
                    ids.push(phys)
            }
            if (ids.length > 0)
                return ids
        }
        return clipWin.myPhysicalWs > 0 ? [clipWin.myPhysicalWs] : []
    }

    property var openApps: []

    function refreshOpenApps() {
        const byClass = clipWin.workspaceRunning.byClass
        const live = Object.keys(byClass)
        const wsKey = String(clipWin.myPhysicalWs)
        const prevOrder = clipWin.orderByWs[wsKey] || []
        const kept = prevOrder.filter(c => live.indexOf(c) >= 0)
        const nextOrder = kept.concat(live.filter(c => kept.indexOf(c) < 0))

        if (nextOrder.length !== prevOrder.length || !nextOrder.every((c, i) => prevOrder[i] === c)) {
            const map = Object.assign({}, clipWin.orderByWs)
            map[wsKey] = nextOrder
            clipWin.orderByWs = map
        }

        const prevApps = clipWin.openApps
        if (nextOrder.length === prevApps.length && nextOrder.every((c, i) => prevApps[i].class === c))
            return

        clipWin.openApps = nextOrder.map(cls => {
            let entry = null
            try {
                entry = DesktopEntries.heuristicLookup(cls)
            } catch (e) {}
            return {
                class: cls,
                id: (entry && entry.id) || cls,
                name: (entry && entry.name) || cls,
                icon: (entry && entry.icon) || cls,
                entry: entry
            }
        })
    }

    onWorkspaceRunningChanged: clipWin.refreshOpenApps()

    // ===== Auto-shrink & collapse behavior (no Lock prerequisite) =====
    property real anchorCharge: 0
    readonly property bool anchorHovered: anchorHover.hovered
    readonly property bool barPointerInside: stripHover.hovered
        || anchorHover.hovered
        || (clipWin.anchorMenuOpen && anchorMenu.hovered)
        || (clipWin.appMenuOpen && appMenu.hovered)
        || (mediaCard.visible && (clipWin.mediaCardHovered || mediaCard.hovered))
    readonly property bool shrinkHoverCharging: clipWin.autoShrink && clipWin.shrinkHoverOpen
        && clipWin.collapsed && clipWin.anchorHovered && !clipWin.editing && clipWin.shrinkHoverDelayMs > 0
    readonly property bool iconsHidden: clipWin.collapsed && !clipWin.editing

    function setCollapsed(next) {
        const val = next === true
        if (clipWin.collapsed === val)
            return
        Qt.callLater(() => ClipService.updateScreen(clipWin.screenName, { collapsed: val }, false))
    }

    NumberAnimation {
        id: chargeAnim
        target: clipWin
        property: "anchorCharge"
        from: 0
        to: 1
        duration: Math.max(1, clipWin.shrinkHoverDelayMs)
    }

    Timer {
        id: shrinkExpandTimer
        interval: Math.max(1, clipWin.shrinkHoverDelayMs)
        onTriggered: {
            if (clipWin.autoShrink && clipWin.shrinkHoverOpen && clipWin.collapsed && clipWin.anchorHovered && !clipWin.editing) {
                clipWin.setCollapsed(false)
                clipWin.anchorCharge = 0
            }
        }
    }

    Timer {
        id: autoShrinkTimer
        interval: clipWin.shrinkStayMs
        onTriggered: {
            if (clipWin.autoShrink && !clipWin.collapsed && !clipWin.editing
                    && !clipWin.barPointerInside && !clipWin.anchorMenuOpen && !clipWin.appMenuOpen) {
                clipWin.setCollapsed(true)
            }
        }
    }

    function updateAutoShrink() {
        if (!clipWin.autoShrink || clipWin.editing) {
            shrinkExpandTimer.stop()
            autoShrinkTimer.stop()
            chargeAnim.stop()
            clipWin.anchorCharge = 0
            return
        }
        if (clipWin.collapsed) {
            autoShrinkTimer.stop()
            if (clipWin.shrinkHoverOpen && clipWin.anchorHovered && clipWin.openApps.length > 0) {
                if (clipWin.shrinkHoverDelayMs <= 0) {
                    shrinkExpandTimer.stop()
                    chargeAnim.stop()
                    clipWin.anchorCharge = 0
                    clipWin.setCollapsed(false)
                } else if (!shrinkExpandTimer.running) {
                    shrinkExpandTimer.restart()
                    chargeAnim.restart()
                }
            } else {
                shrinkExpandTimer.stop()
                chargeAnim.stop()
                clipWin.anchorCharge = 0
            }
        } else {
            shrinkExpandTimer.stop()
            if (clipWin.barPointerInside || clipWin.anchorMenuOpen || clipWin.appMenuOpen)
                autoShrinkTimer.stop()
            else
                autoShrinkTimer.restart()
        }
    }

    onAnchorHoveredChanged: clipWin.updateAutoShrink()
    onAnchorMenuOpenChanged: clipWin.updateAutoShrink()
    onAppMenuOpenChanged: clipWin.updateAutoShrink()
    onEditingChanged: clipWin.updateAutoShrink()
    onCollapsedChanged: clipWin.updateAutoShrink()
    onAutoShrinkChanged: clipWin.updateAutoShrink()
    onShrinkHoverOpenChanged: clipWin.updateAutoShrink()
    onBarPointerInsideChanged: clipWin.updateAutoShrink()

    // ===== Popup menus =====
    property bool anchorMenuOpen: false
    property real anchorMenuAnchorX: -1
    property real anchorMenuAnchorY: -1
    property bool appMenuOpen: false
    property string appMenuClass: ""
    property var appMenuRows: []
    property real appMenuAnchorX: 0
    property real appMenuAnchorY: 0

    function toggleAnchorMenuAt(ax, ay, forceOpen) {
        const wasOpen = clipWin.anchorMenuOpen
        clipWin.closePopups()
        if (!wasOpen || forceOpen) {
            clipWin.anchorMenuAnchorX = ax
            clipWin.anchorMenuAnchorY = ay
            clipWin.anchorMenuOpen = true
        }
    }

    function closePopups() {
        clipWin.anchorMenuOpen = false
        clipWin.appMenuOpen = false
        clipWin.appMenuClass = ""
        clipWin.mediaCardOn = false
        clipWin.mediaKeyHot = false
        mediaOpenTimer.stop()
        mediaCloseTimer.stop()
    }

    // ===== Coinhabited Media Applet (Decked Dock mode) =====
    MediaSlotAdapter {
        id: mediaAdapter
    }

    property bool mediaKeyHot: false
    property bool mediaCardOn: false
    property bool mediaCardHovered: false
    property var mediaSlotItem: null
    property real mediaAnchorX: 0
    property real mediaAnchorY: 0

    function placeMediaCard() {
        if (!clipWin.mediaSlotItem)
            return
        const pt = clipWin.mediaSlotItem.mapToItem(overlay, clipWin.mediaSlotItem.width / 2, clipWin.mediaSlotItem.height / 2)
        clipWin.mediaAnchorX = pt.x
        clipWin.mediaAnchorY = pt.y
    }

    function mediaSlotHover(slotItem, playerObj, on) {
        if (on && playerObj && mediaAdapter.active) {
            clipWin.mediaSlotItem = slotItem
            mediaAdapter.player = playerObj
            clipWin.mediaKeyHot = true
            mediaCloseTimer.stop()
            if (clipWin.mediaCardOn)
                clipWin.placeMediaCard()
            else
                mediaOpenTimer.restart()
        } else if (!on && (!slotItem || clipWin.mediaSlotItem === slotItem)) {
            clipWin.mediaKeyHot = false
            mediaOpenTimer.stop()
            mediaCloseTimer.restart()
        }
    }

    Timer {
        id: mediaOpenTimer
        interval: 180
        onTriggered: {
            if (clipWin.mediaKeyHot && mediaAdapter.player !== null && mediaAdapter.active) {
                clipWin.placeMediaCard()
                clipWin.mediaCardOn = true
            }
        }
    }

    Timer {
        id: mediaCloseTimer
        interval: 300
        onTriggered: {
            if (!clipWin.mediaCardHovered && !clipWin.mediaKeyHot)
                clipWin.mediaCardOn = false
        }
    }

    readonly property bool mediaCardVisible: clipWin.mediaCardOn
        && mediaAdapter.active
        && mediaAdapter.present
        && !clipWin.editing
        && !clipWin.tucked
        && !clipWin.iconsHidden
        && !clipWin.anchorMenuOpen
        && !clipWin.appMenuOpen

    HyprlandFocusGrab {
        windows: [clipWin]
        active: clipWin.anchorMenuOpen || clipWin.appMenuOpen
        onCleared: clipWin.closePopups()
    }

    // ===== Window control helpers =====
    function focusWin(w) {
        if (!w || !w.address)
            return
        if (w.min === true) {
            DockService.restore(w.toplevel, true)
            return
        }
        DockService.focusAddress(w.address, w.workspaceId)
    }

    function minimizeAll(info) {
        if (!info)
            return
        for (const w of info.wins)
            if (!w.min)
                DockService.minimize(w.toplevel)
    }

    function restoreAll(info) {
        if (!info)
            return
        let first = true
        for (const w of info.wins) {
            if (w.min) {
                DockService.restore(w.toplevel, first)
                first = false
            }
        }
    }

    function closeWin(rawAddress) {
        const address = DockService.hexAddr(rawAddress)
        if (address === "")
            return
        Hyprland.dispatch(clipWin.usingLua
            ? "hl.dsp.window.close({ window = \"address:" + address + "\" })"
            : "closewindow address:" + address)
    }

    function closeAll(info) {
        if (!info)
            return
        for (const w of info.wins)
            clipWin.closeWin(w.address)
    }

    function cycleWindows(info, dir) {
        if (!info || !info.wins || info.wins.length < 2)
            return
        const n = info.wins.length
        let cur = info.wins.findIndex(w => w.active)
        if (cur < 0)
            cur = dir > 0 ? -1 : 0
        clipWin.focusWin(info.wins[(cur + dir + n) % n])
    }

    function launchNewInstance(app) {
        if (!app)
            return
        if (app.entry) {
            DefaultAppsService.launchDesktopEntry(app.entry)
            return
        }
        try {
            const entry = DesktopEntries.heuristicLookup(app.class)
            if (entry)
                DefaultAppsService.launchDesktopEntry(entry)
        } catch (e) {}
    }

    function activateApp(app, info) {
        if (!info || info.count <= 0)
            return
        const isFocused = clipWin.workspaceRunning.focused === app.class
        if (isFocused && !info.min && SettingsService.flag("dock.clickMinimizes"))
            DockService.minimize(info.toplevel)
        else
            clipWin.focusWin(info)
    }

    function openAppMenu(app, slotItem) {
        if (!app || !slotItem)
            return
        const info = clipWin.workspaceRunning.byClass[app.class]
        if (!info)
            return
        const rows = []
        rows.push({ header: app.name || app.class })
        rows.push({ id: "open", label: "New window", icon: "open_in_new" })
        if (DefaultAppsService.supportsProfilePicker(app.entry || app.class))
            rows.push({ id: "profilepicker", label: "Profile picker", icon: "account_circle" })
        if (info.count - info.minCount > 0)
            rows.push({ id: "minimize", label: "Minimize", icon: "minimize" })
        if (info.minCount > 0)
            rows.push({ id: "restore", label: "Show windows", icon: "open_in_full" })
        rows.push({ id: "closeall", label: info.count > 1 ? "Close all windows" : "Close window", icon: "close", danger: true })
        clipWin.closePopups()
        const pt = slotItem.mapToItem(overlay, slotItem.width / 2, slotItem.height / 2)
        clipWin.appMenuAnchorX = pt.x
        clipWin.appMenuAnchorY = pt.y
        clipWin.appMenuClass = app.class
        clipWin.appMenuRows = rows
        clipWin.appMenuOpen = true
    }

    function appMenuPicked(actionId) {
        const cls = clipWin.appMenuClass
        clipWin.appMenuOpen = false
        clipWin.appMenuClass = ""
        if (cls === "")
            return
        const app = clipWin.openApps.find(a => a.class === cls) || { class: cls }
        const info = clipWin.workspaceRunning.byClass[cls]
        if (actionId === "open")
            clipWin.launchNewInstance(app)
        else if (actionId === "profilepicker")
            DefaultAppsService.launchProfilePicker(app.entry || app.class)
        else if (actionId === "minimize")
            clipWin.minimizeAll(info)
        else if (actionId === "restore")
            clipWin.restoreAll(info)
        else if (actionId === "closeall")
            clipWin.closeAll(info)
    }

    // ===== Hiding (Always / Auto-hide / Smart hide) =====
    readonly property bool editing: clipWin.screen !== null && EditMode.editing(clipWin.screen.name)
    readonly property bool autoHideOn: clipWin.hideMode !== "off" && !clipWin.reserveSpace
    readonly property bool smartOn: clipWin.hideMode === "smart" && !clipWin.reserveSpace

    property string holdKey: ""
    onSmartOnChanged: {
        if (clipWin.holdKey !== "")
            DockService.hold(clipWin.holdKey, clipWin.smartOn)
    }

    property bool peeked: false
    Timer {
        id: peekTimer
        interval: 2200
        onTriggered: clipWin.peeked = false
    }
    function peek() {
        clipWin.peeked = true
        peekTimer.restart()
    }

    readonly property var smartRect: {
        const s = clipWin.screen
        if (!s)
            return { x: 0, y: 0, w: 0, h: 0 }
        const sc = clipWin.uiScale
        const bx = Math.round(clipWin.baseX * sc + clipWin.windowOffsetX)
        const by = Math.round(clipWin.baseY * sc + clipWin.windowOffsetY)
        const bw = Math.ceil(clipWin.pillW * sc)
        const bh = Math.ceil(clipWin.pillH * sc)
        const pad = Math.round(clipWin.edgeMargin * sc) + 4
        if (clipWin.position === "left")
            return { x: 0, y: by, w: bw + pad, h: bh }
        if (clipWin.position === "right")
            return { x: Math.max(0, s.width - bw - pad), y: by, w: bw + pad, h: bh }
        if (clipWin.position === "top")
            return { x: bx, y: 0, w: bw, h: bh + pad }
        return { x: bx, y: Math.max(0, s.height - bh - pad), w: bw, h: bh + pad }
    }
    readonly property bool smartCovered: clipWin.smartOn && clipWin.screen
        ? DockService.covers(clipWin.screen.name, clipWin.smartRect) : false
    readonly property bool wantsHidden: clipWin.hideMode === "auto" || clipWin.smartCovered

    property bool edgeRevealed: false
    Timer {
        id: edgeRevealTimer
        interval: Math.max(1, clipWin.hideHoverDelayMs)
        onTriggered: {
            if (edgeHover.hovered)
                clipWin.edgeRevealed = true
        }
    }

    Connections {
        target: edgeHover
        function onHoveredChanged() {
            if (edgeHover.hovered) {
                if (!clipWin.tucked || clipWin.hideHoverDelayMs <= 0) {
                    edgeRevealTimer.stop()
                    clipWin.edgeRevealed = true
                } else {
                    edgeRevealTimer.restart()
                }
            } else {
                edgeRevealTimer.stop()
                clipWin.edgeRevealed = false
            }
        }
    }

    Timer {
        id: hideGrace
        interval: clipWin.hideDelayMs
    }
    readonly property bool attachedLauncherHover: ClipService.attachedHoverFor(clipWin.screenName)
    readonly property bool anyHover: stripHover.hovered || clipWin.edgeRevealed || anchorMenu.hovered || appMenu.hovered || clipWin.attachedLauncherHover
    onAnyHoverChanged: {
        if (!clipWin.anyHover && clipWin.autoHideOn && clipWin.wantsHidden)
            hideGrace.restart()
    }
    onWantsHiddenChanged: {
        if (clipWin.wantsHidden && clipWin.autoHideOn && clipWin.animReady && !clipWin.editing)
            hideGrace.restart()
    }

    readonly property bool revealed: !clipWin.autoHideOn
        || !clipWin.wantsHidden
        || clipWin.editing
        || clipWin.peeked
        || clipWin.anyHover
        || hideGrace.running
        || clipWin.anchorMenuOpen
        || clipWin.appMenuOpen
        || clipWin.mediaCardVisible

    property bool animReady: false
    Timer {
        interval: 450
        running: clipWin.visible && !clipWin.animReady
        onTriggered: clipWin.animReady = true
    }

    property real hideSlide: clipWin.revealed ? 0 : 1
    Behavior on hideSlide {
        enabled: clipWin.animReady
        NumberAnimation {
            duration: 220
            easing.type: clipWin.revealed ? Easing.OutCubic : Easing.InCubic
        }
    }
    readonly property bool tucked: clipWin.autoHideOn && !clipWin.revealed && clipWin.hideSlide > 0.95

    // ===== Never-hide Hover Fade (counts down the instant hover leaves; instant unfade on hover) =====
    readonly property bool idleFadeActive: clipWin.hideMode === "off"
        && clipWin.idleFade
        && clipWin.idleFadeTransparency > 0
    readonly property bool idleFadeBusy: clipWin.barPointerInside
        || clipWin.attachedLauncherHover
        || clipWin.anchorMenuOpen
        || clipWin.appMenuOpen
        || clipWin.mediaCardVisible
        || clipWin.editing
        || clipWin.peeked
    property bool idleFaded: false
    readonly property real idleTargetOpacity: clipWin.idleFaded
        ? Math.max(0, Math.min(1, 1.0 - clipWin.idleFadeTransparency / 100.0))
        : 1.0

    Timer {
        id: idleFadeTimer
        interval: Math.max(1, clipWin.idleFadeDelayMs)
        repeat: false
        onTriggered: {
            if (clipWin.idleFadeActive && !clipWin.idleFadeBusy)
                clipWin.idleFaded = true
        }
    }

    function updateIdleFade() {
        if (!clipWin.idleFadeActive || clipWin.idleFadeBusy) {
            idleFadeTimer.stop()
            clipWin.idleFaded = false
            return
        }
        if (clipWin.idleFadeDelayMs <= 0) {
            idleFadeTimer.stop()
            clipWin.idleFaded = true
        } else if (!clipWin.idleFaded) {
            idleFadeTimer.restart()
        }
    }

    onIdleFadeActiveChanged: clipWin.updateIdleFade()
    onIdleFadeBusyChanged: clipWin.updateIdleFade()
    onIdleFadeDelayMsChanged: {
        if (clipWin.idleFadeActive && !clipWin.idleFadeBusy && !clipWin.idleFaded)
            clipWin.updateIdleFade()
    }
    onAnimReadyChanged: {
        if (clipWin.animReady)
            clipWin.updateIdleFade()
    }

    // ===== Geometry =====
    readonly property int appCount: clipWin.openApps.length
    readonly property real appBlockLength: clipWin.appCount > 0
        ? (clipWin.appCount * clipWin.keySize + (clipWin.appCount - 1) * clipWin.iconGap)
        : 0
    readonly property bool hasAnySlots: !clipWin.iconsHidden && clipWin.appCount > 0

    // When collapsed or empty, the Clip reduces cleanly to its exact square Anchor.
    readonly property real naturalLength: clipWin.hasAnySlots
        ? (clipWin.anchorLength + clipWin.anchorGap + clipWin.appBlockLength + clipWin.padEnd)
        : clipWin.anchorLength
    readonly property real edgeLen: clipWin.edgeVertical ? clipWin.winH : clipWin.winW
    readonly property bool stretchEdge: clipWin.fullBar && clipWin.parallel && !clipWin.iconsHidden
    readonly property real pillLength: clipWin.stretchEdge
        ? Math.max(clipWin.anchorLength, clipWin.edgeLen - clipWin.wallMinPad - clipWin.wallMaxPad)
        : clipWin.naturalLength

    readonly property real pillW: clipWin.vertical ? clipWin.pillThickness : clipWin.pillLength
    readonly property real pillH: clipWin.vertical ? clipWin.pillLength : clipWin.pillThickness

    readonly property real autoCornerOffset: {
        const placed = CM.autoPlacementForCorner(
            clipWin.corner,
            BarPositionService.position,
            clipWin.winW,
            clipWin.winH,
            clipWin.barClearance,
            clipWin.fullBar ? 0 : 8,
            clipWin.winInsets
        )
        return placed.edgeOffset
    }

    readonly property real scaledEdgeOffset: {
        if (!clipWin.customPlaced || !clipWin.rec || clipWin.rec.edgeOffset < 0)
            return clipWin.autoCornerOffset
        if (clipWin.rec.scale > 0 && clipWin.uiScale > 0)
            return clipWin.rec.edgeOffset * (clipWin.rec.scale / clipWin.uiScale)
        return clipWin.rec.edgeOffset
    }

    readonly property real alongEdgeSpan: clipWin.edgeVertical ? clipWin.pillH : clipWin.pillW
    readonly property real clampedEdgeOffset: {
        if (clipWin.stretchEdge)
            return Math.round(clipWin.wallMinPad)
        const rawOff = clipWin.scaledEdgeOffset
        const startOff = clipWin.pinFarEdge ? (rawOff - clipWin.alongEdgeSpan) : rawOff
        return CM.clampEdgeOffset(startOff, clipWin.alongEdgeSpan, clipWin.edgeLen, clipWin.wallMinPad, clipWin.wallMaxPad)
    }

    readonly property real edgeFixedX: clipWin.position === "left"
        ? clipWin.edgeMargin
        : (clipWin.position === "right" ? clipWin.winW - clipWin.pillW - clipWin.edgeMargin : 0)
    readonly property real edgeFixedY: clipWin.position === "top"
        ? clipWin.edgeMargin
        : (clipWin.position === "bottom" ? clipWin.winH - clipWin.pillH - clipWin.edgeMargin : 0)

    readonly property real baseX: clipWin.edgeVertical ? clipWin.edgeFixedX : clipWin.clampedEdgeOffset
    readonly property real baseY: clipWin.edgeVertical ? clipWin.clampedEdgeOffset : clipWin.edgeFixedY

    // Live animated dimensions & far-edge-anchored origin so open-app count changes
    // across workspace switches NEVER shift the square Anchor out from under the cursor.
    readonly property real livePillLen: clipWin.vertical ? pillBox.height : pillBox.width
    readonly property real liveAlongEdgeSpan: clipWin.edgeVertical ? pillBox.height : pillBox.width
    readonly property real liveClampedEdgeOffset: {
        if (clipWin.stretchEdge)
            return Math.round(clipWin.wallMinPad)
        const rawOff = clipWin.scaledEdgeOffset
        const startOff = clipWin.pinFarEdge ? (rawOff - clipWin.liveAlongEdgeSpan) : rawOff
        return CM.clampEdgeOffset(startOff, clipWin.liveAlongEdgeSpan, clipWin.edgeLen, clipWin.wallMinPad, clipWin.wallMaxPad)
    }
    readonly property real liveEdgeFixedX: clipWin.position === "left"
        ? clipWin.edgeMargin
        : (clipWin.position === "right" ? clipWin.winW - pillBox.width - clipWin.edgeMargin : 0)
    readonly property real liveEdgeFixedY: clipWin.position === "top"
        ? clipWin.edgeMargin
        : (clipWin.position === "bottom" ? clipWin.winH - pillBox.height - clipWin.edgeMargin : 0)
    readonly property real liveBaseX: clipWin.edgeVertical ? clipWin.liveEdgeFixedX : clipWin.liveClampedEdgeOffset
    readonly property real liveBaseY: clipWin.edgeVertical ? clipWin.liveClampedEdgeOffset : clipWin.liveEdgeFixedY

    readonly property real slideDist: (clipWin.edgeVertical ? clipWin.pillW : clipWin.pillH) + clipWin.edgeMargin + 12
    readonly property real slideDx: clipWin.position === "left" ? -clipWin.slideDist * clipWin.hideSlide
        : (clipWin.position === "right" ? clipWin.slideDist * clipWin.hideSlide : 0)
    readonly property real slideDy: clipWin.position === "top" ? -clipWin.slideDist * clipWin.hideSlide
        : (clipWin.position === "bottom" ? clipWin.slideDist * clipWin.hideSlide : 0)

    readonly property real appRowStartOffset: clipWin.anchorLength + clipWin.anchorGap

    function axisCoord(distFromAnchor, itemLen) {
        return clipWin.anchorAtEnd
            ? (clipWin.pillLength - distFromAnchor - itemLen)
            : distFromAnchor
    }

    function liveAxisCoord(distFromAnchor, itemLen) {
        return clipWin.anchorAtEnd
            ? (clipWin.livePillLen - distFromAnchor - itemLen)
            : distFromAnchor
    }

    function slotOffset(idx) {
        return clipWin.appRowStartOffset + idx * (clipWin.keySize + clipWin.iconGap)
    }

    // ===== Edit Desktop Drag-to-Break-Loose, Corner Snap & Spring-Back =====
    property bool editDragging: false
    property bool freeDragging: false
    property string hoveredCorner: ""
    property real dragOriginX: 0
    property real dragOriginY: 0

    function beginEditDrag() {
        springBackAnim.stop()
        clipWin.editDragging = true
        clipWin.freeDragging = false
        clipWin.hoveredCorner = ""
        clipWin.dragOriginX = pillBox.x
        clipWin.dragOriginY = pillBox.y
        pillBox.breakPullX = 0
        pillBox.breakPullY = 0
    }

    function finishEditDrag() {
        if (!clipWin.editDragging)
            return
        const wasFree = clipWin.freeDragging
        const targetCorner = clipWin.hoveredCorner
        clipWin.editDragging = false
        clipWin.freeDragging = false
        clipWin.hoveredCorner = ""

        if (wasFree) {
            if (targetCorner !== "") {
                ClipService.snapToCorner(clipWin.screenName, targetCorner, true)
                snapAnim.toX = clipWin.baseX + clipWin.slideDx
                snapAnim.toY = clipWin.baseY + clipWin.slideDy
                snapAnim.restart()
            } else {
                // Released outside any corner snap zone -> zoom back smoothly to previous position.
                springBackAnim.toX = clipWin.dragOriginX
                springBackAnim.toY = clipWin.dragOriginY
                springBackAnim.restart()
            }
            return
        }

        // Slid along the docked wall without breaking loose -> persist custom wall offset.
        if (clipWin.stretchEdge)
            return
        const base = clipWin.edgeVertical ? pillBox.y : pillBox.x
        const span = clipWin.edgeVertical ? pillBox.height : pillBox.width
        const off = Math.round(clipWin.pinFarEdge ? (base + span) : base)
        ClipService.updateScreen(clipWin.screenName, {
            customPlaced: true,
            edgeOffset: off,
            scale: clipWin.uiScale
        }, true)
    }

    function setGrowReverse(rev) {
        const nextRev = rev === true
        const patch = { growReverse: nextRev, customPlaced: true }
        if (clipWin.parallel) {
            const base = clipWin.edgeVertical ? pillBox.y : pillBox.x
            const span = clipWin.edgeVertical ? pillBox.height : pillBox.width
            patch.edgeOffset = Math.round(nextRev ? (base + span) : base)
            patch.scale = clipWin.uiScale
        }
        ClipService.updateScreen(clipWin.screenName, patch, true)
    }

    function syncPillPosition() {
        if (clipWin.editDragging || chrome.gripped || deskDrag.drag.active || springBackAnim.running || snapAnim.running)
            return
        pillBox.x = clipWin.liveBaseX + clipWin.slideDx
        pillBox.y = clipWin.liveBaseY + clipWin.slideDy
    }

    onLiveBaseXChanged: clipWin.syncPillPosition()
    onLiveBaseYChanged: clipWin.syncPillPosition()
    onSlideDxChanged: clipWin.syncPillPosition()
    onSlideDyChanged: clipWin.syncPillPosition()

    // Re-sync Wayland wl_pointer hover onto Clip's Anchor Strip if Hyprland drops
    // layer-surface pointer focus during a workspace switch while the cursor stays put.
    // Triggers reactively when hover drops within 900 ms of a workspace step (or when
    // the workspace actually switches), verifies cursorpos against anchorStrip's exact
    // screen rect, and uses a 1-frame-separated 1px-and-back nudge so Hyprland flushes
    // a genuine wl_pointer::enter event back to sekaipop-clip.
    property double _recentWsStepUntil: 0
    property double _lastNudgeAt: 0
    property int _nudgeReturnX: 0
    property int _nudgeReturnY: 0

    function scheduleAnchorPointerResync() {
        clipWin._recentWsStepUntil = Date.now() + 900
        anchorPointerResyncTimer.interval = 60
        anchorPointerResyncTimer.restart()
    }

    function onAnchorHoverDropped() {
        if (Date.now() < clipWin._recentWsStepUntil && !anchorHover.hovered && !anchorArea.containsMouse) {
            anchorPointerResyncTimer.interval = 16
            anchorPointerResyncTimer.restart()
        }
    }

    onMyPhysicalWsChanged: {
        if (Date.now() < clipWin._recentWsStepUntil) {
            anchorPointerResyncTimer.interval = 45
            anchorPointerResyncTimer.restart()
        }
    }

    Timer {
        id: anchorPointerResyncTimer
        interval: 45
        repeat: false
        onTriggered: {
            if (!clipWin.visible || clipWin.tucked || clipWin.editing)
                return
            if (anchorHover.hovered || anchorArea.containsMouse) {
                anchorStrip.refreshZoneFromPointer()
                return
            }
            if (Date.now() - clipWin._lastNudgeAt < 120)
                return
            if (!anchorCursorProc.running)
                anchorCursorProc.running = true
        }
    }

    Timer {
        id: anchorNudgeReturnTimer
        interval: 18
        repeat: false
        onTriggered: {
            const x = clipWin._nudgeReturnX
            const y = clipWin._nudgeReturnY
            Hyprland.dispatch(clipWin.usingLua
                ? ("hl.dsp.cursor.move({ x = " + x + ", y = " + y + " })")
                : ("movecursor " + x + " " + y))
        }
    }

    Process {
        id: anchorCursorProc
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!clipWin.visible || clipWin.tucked || clipWin.editing)
                    return
                if (anchorHover.hovered || anchorArea.containsMouse) {
                    anchorStrip.refreshZoneFromPointer()
                    return
                }
                if (Date.now() - clipWin._lastNudgeAt < 120)
                    return
                let p = null
                try { p = JSON.parse(String(text || "")) } catch (e) {}
                if (!p || typeof p.x !== "number" || typeof p.y !== "number")
                    return
                const scr = clipWin.screen
                const mon = clipWin.hyprMonitor
                const ox = (scr ? Number(scr.x || 0) : (mon ? Number(mon.x || 0) : 0)) + clipWin.windowOffsetX
                const oy = (scr ? Number(scr.y || 0) : (mon ? Number(mon.y || 0) : 0)) + clipWin.windowOffsetY
                const tl = anchorStrip.mapToItem(null, 0, 0)
                const br = anchorStrip.mapToItem(null, anchorStrip.width, anchorStrip.height)
                const ax = ox + tl.x
                const ay = oy + tl.y
                const bx = ox + br.x
                const by = oy + br.y
                if (p.x < ax - 4 || p.x > bx + 4 || p.y < ay - 4 || p.y > by + 4)
                    return
                const x = Math.round(p.x)
                const y = Math.round(p.y)
                const nx = (x + 1 <= bx - 1) ? (x + 1) : (x - 1)
                clipWin._lastNudgeAt = Date.now()
                clipWin._nudgeReturnX = x
                clipWin._nudgeReturnY = y
                Hyprland.dispatch(clipWin.usingLua
                    ? ("hl.dsp.cursor.move({ x = " + nx + ", y = " + y + " })")
                    : ("movecursor " + nx + " " + y))
                anchorNudgeReturnTimer.restart()
            }
        }
    }

    ParallelAnimation {
        id: springBackAnim
        property real toX: 0
        property real toY: 0
        NumberAnimation {
            target: pillBox
            property: "x"
            to: springBackAnim.toX
            duration: 280
            easing.type: Easing.OutBack
            easing.overshoot: 1.35
        }
        NumberAnimation {
            target: pillBox
            property: "y"
            to: springBackAnim.toY
            duration: 280
            easing.type: Easing.OutBack
            easing.overshoot: 1.35
        }
        onFinished: clipWin.syncPillPosition()
    }

    ParallelAnimation {
        id: snapAnim
        property real toX: 0
        property real toY: 0
        NumberAnimation {
            target: pillBox
            property: "x"
            to: snapAnim.toX
            duration: 220
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: pillBox
            property: "y"
            to: snapAnim.toY
            duration: 220
            easing.type: Easing.OutCubic
        }
        onFinished: clipWin.syncPillPosition()
    }

    // Publish live monitor-relative design-pixel Anchor geometry & hide/fade state
    // so Launchers snapped to this Clip align flush to the exact pixel and inherit settings live.
    readonly property real liveAnchorLocalX: clipWin.vertical ? 0 : clipWin.axisCoord(0, clipWin.anchorLength)
    readonly property real liveAnchorLocalY: clipWin.vertical ? clipWin.axisCoord(0, clipWin.anchorLength) : 0
    readonly property var liveAnchorSnapshot: {
        if (!clipWin.visible || clipWin.screenName === "")
            return null
        const sc = Math.max(0.25, clipWin.uiScale)
        const bx = clipWin.editDragging ? pillBox.x : clipWin.baseX
        const by = clipWin.editDragging ? pillBox.y : clipWin.baseY
        return {
            screen: clipWin.screenName,
            anchorX: bx + clipWin.liveAnchorLocalX + clipWin.windowOffsetX / sc,
            anchorY: by + clipWin.liveAnchorLocalY + clipWin.windowOffsetY / sc,
            anchorSize: clipWin.anchorLength,
            position: clipWin.position,
            orientation: clipWin.orientation,
            vertical: clipWin.vertical,
            growReverse: clipWin.growReverse,
            anchorAtEnd: clipWin.anchorAtEnd,
            corner: clipWin.corner,
            iconSize: clipWin.iconSize,
            keyPad: clipWin.keyPad,
            keySize: clipWin.keySize,
            iconGap: clipWin.iconGap,
            padAcross: clipWin.padAcross,
            padEnd: clipWin.padEnd,
            style: clipWin.look,
            hideMode: clipWin.hideMode,
            hideHoverDelayMs: clipWin.hideHoverDelayMs,
            hideDelayMs: clipWin.hideDelayMs,
            idleFade: clipWin.idleFade,
            idleFadeDelayMs: clipWin.idleFadeDelayMs,
            idleFadeTransparency: clipWin.idleFadeTransparency,
            alwaysOnTop: clipWin.alwaysOnTop,
            autoShrink: clipWin.autoShrink,
            shrinkHoverOpen: clipWin.shrinkHoverOpen,
            shrinkHoverDelayMs: clipWin.shrinkHoverDelayMs,
            shrinkStayMs: clipWin.shrinkStayMs,
            revealed: clipWin.revealed,
            idleFaded: clipWin.idleFaded,
            idleTargetOpacity: clipWin.idleTargetOpacity
        }
    }

    function syncLiveAnchor() {
        if (clipWin.liveAnchorSnapshot)
            ClipService.publishLiveAnchor(clipWin.screenName, clipWin.liveAnchorSnapshot)
        else if (clipWin.screenName !== "")
            ClipService.clearLiveAnchor(clipWin.screenName)
    }

    onLiveAnchorSnapshotChanged: clipWin.syncLiveAnchor()

    Component.onCompleted: {
        clipWin.holdKey = DockService.newHoldKey("clip-" + clipWin.screenName)
        DockService.hold(clipWin.holdKey, clipWin.smartOn)
        clipWin.refreshOpenApps()
        clipWin.syncPillPosition()
        clipWin.updateAutoShrink()
        clipWin.scheduleReservedRefresh()
        clipWin.syncLiveAnchor()
    }
    Component.onDestruction: {
        if (clipWin.holdKey !== "")
            DockService.hold(clipWin.holdKey, false)
        if (clipWin.screenName !== "")
            ClipService.clearLiveAnchor(clipWin.screenName)
    }

    // ===== Layer-shell configuration =====
    visible: clipWin.screen !== null && ClipService.loaded && ClipService.active

    anchors {
        left: clipWin.position !== "right"
        right: clipWin.position !== "left"
        top: clipWin.edgeVertical || clipWin.position === "top"
        bottom: clipWin.edgeVertical || clipWin.position === "bottom"
    }
    implicitWidth: clipWin.edgeVertical ? clipWin.fullW : 0
    implicitHeight: clipWin.edgeVertical ? 0 : clipWin.fullH

    WlrLayershell.namespace: "sekaipop-clip"
    // Built-in Clip stays on the Top layer across all hiding modes ("Never hide", "Auto-hide", "Smart hide").
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: (clipWin.reserveSpace && !clipWin.editing)
        ? ExclusionMode.Normal : ExclusionMode.Ignore
    Binding {
        target: clipWin
        property: "exclusiveZone"
        value: Math.max(1, Math.round(((clipWin.edgeVertical ? clipWin.pillW : clipWin.pillH) + (clipWin.stretchEdge ? 0 : 8)) * clipWin.uiScale))
        when: clipWin.reserveSpace && !clipWin.editing
        restoreMode: Binding.RestoreNone
    }
    color: "transparent"

    // Input masks
    Item {
        id: anchorMask
        readonly property real m: 6
        readonly property real k: clipWin.uiScale * stage.scale
        x: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(0, Math.round(stage.x + (pillBox.x + anchorStrip.x - m) * k)))
        y: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(0, Math.round(stage.y + (pillBox.y + anchorStrip.y - m) * k)))
        width: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(1, Math.ceil((anchorStrip.width + m * 2) * k)))
        height: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(1, Math.ceil((anchorStrip.height + m * 2) * k)))
    }

    Item {
        id: pillMask
        readonly property real m: stage.editing ? 56 : 8
        readonly property real k: clipWin.uiScale * stage.scale
        x: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(0, Math.round(stage.x + (pillBox.x - m) * k)))
        y: clipWin.editDragging ? 0 : (clipWin.tucked ? 0 : Math.max(0, Math.round(stage.y + (pillBox.y - m) * k)))
        width: clipWin.editDragging ? clipWin.fullW : (clipWin.tucked ? 0 : Math.max(1, Math.ceil((pillBox.width + m * 2) * k)))
        height: clipWin.editDragging ? clipWin.fullH : (clipWin.tucked ? 0 : Math.max(1, Math.ceil((pillBox.height + m * 2) * k)))
    }

    Item {
        id: hotMask
        readonly property real d: Math.round(8 * clipWin.uiScale)
        x: !clipWin.tucked ? 0 : (clipWin.position === "right" ? clipWin.actualW - d : (clipWin.edgeVertical ? 0 : Math.max(0, Math.round(clipWin.baseX * clipWin.uiScale))))
        y: !clipWin.tucked ? 0 : (clipWin.position === "bottom" ? clipWin.actualH - d : (!clipWin.edgeVertical ? 0 : Math.max(0, Math.round(clipWin.baseY * clipWin.uiScale))))
        width: !clipWin.tucked ? 0 : (clipWin.edgeVertical ? d : Math.max(40, Math.round(clipWin.pillW * clipWin.uiScale)))
        height: !clipWin.tucked ? 0 : (clipWin.edgeVertical ? Math.max(40, Math.round(clipWin.pillH * clipWin.uiScale)) : d)
    }

    Item {
        id: anchorMenuMask
        x: anchorMenu.visible ? Math.max(0, Math.round(anchorMenu.maskX * clipWin.uiScale)) : 0
        y: anchorMenu.visible ? Math.max(0, Math.round(anchorMenu.maskY * clipWin.uiScale)) : 0
        width: anchorMenu.visible ? Math.max(0, Math.ceil(anchorMenu.maskW * clipWin.uiScale)) : 0
        height: anchorMenu.visible ? Math.max(0, Math.ceil(anchorMenu.maskH * clipWin.uiScale)) : 0
    }

    Item {
        id: appMenuMask
        x: appMenu.visible ? Math.max(0, Math.round(appMenu.maskX * clipWin.uiScale)) : 0
        y: appMenu.visible ? Math.max(0, Math.round(appMenu.maskY * clipWin.uiScale)) : 0
        width: appMenu.visible ? Math.max(0, Math.ceil(appMenu.maskW * clipWin.uiScale)) : 0
        height: appMenu.visible ? Math.max(0, Math.ceil(appMenu.maskH * clipWin.uiScale)) : 0
    }

    Item {
        id: mediaCardMask
        x: mediaCard.visible ? Math.max(0, Math.round(mediaCard.maskX * clipWin.uiScale)) : 0
        y: mediaCard.visible ? Math.max(0, Math.round(mediaCard.maskY * clipWin.uiScale)) : 0
        width: mediaCard.visible ? Math.max(0, Math.ceil(mediaCard.maskW * clipWin.uiScale)) : 0
        height: mediaCard.visible ? Math.max(0, Math.ceil(mediaCard.maskH * clipWin.uiScale)) : 0
    }

    Item {
        id: alignToolbarMask
        readonly property real k: clipWin.uiScale * stage.scale
        x: alignToolbar.visible ? Math.max(0, Math.round(stage.x + alignToolbar.x * k)) : 0
        y: alignToolbar.visible ? Math.max(0, Math.round(stage.y + alignToolbar.y * k)) : 0
        width: alignToolbar.visible ? Math.max(0, Math.ceil(alignToolbar.width * k)) : 0
        height: alignToolbar.visible ? Math.max(0, Math.ceil(alignToolbar.height * k)) : 0
    }

    Item { id: fallbackHole; width: 1; height: 1 }

    mask: Region {
        item: fallbackHole
        regions: [
            Region { item: anchorMask },
            Region { item: pillMask },
            Region { item: hotMask },
            Region { item: anchorMenuMask },
            Region { item: appMenuMask },
            Region { item: mediaCardMask },
            Region { item: alignToolbarMask }
        ]
    }

    EditStage {
        id: stage
        screenObj: clipWin.screen
        uiScale: clipWin.uiScale
        originX: clipWin.windowOffsetX
        originY: clipWin.windowOffsetY
        refWidth: clipWin.fullW
        refHeight: clipWin.fullH

        ScaleHost {
            anchors.fill: parent
            factor: clipWin.uiScale

            // Hot-edge hover sensor for Auto-hide / Smart hide mode.
            Item {
                id: hotEdgeSensor
                x: clipWin.position === "right" ? clipWin.winW - 8
                    : (clipWin.edgeVertical ? 0 : clipWin.baseX)
                y: clipWin.position === "bottom" ? clipWin.winH - 8
                    : (!clipWin.edgeVertical ? 0 : clipWin.baseY)
                width: clipWin.edgeVertical ? 8 : Math.max(40, clipWin.pillW)
                height: clipWin.edgeVertical ? Math.max(40, clipWin.pillH) : 8

                HoverHandler { id: edgeHover }
            }

            // ===== Live Corner Snap Zones (visible while Clip is broken loose in Edit Desktop) =====
            Repeater {
                model: (clipWin.editing && clipWin.freeDragging) ? CM.CORNERS : []

                delegate: Item {
                    id: cornerHint
                    required property string modelData
                    readonly property bool isHot: clipWin.hoveredCorner === modelData
                    readonly property var placement: CM.autoPlacementForCorner(
                        modelData,
                        BarPositionService.position,
                        clipWin.screenW,
                        clipWin.screenH,
                        clipWin.barClearance,
                        8,
                        clipWin.winInsets
                    )
                    readonly property bool previewVert: placement.orientation === "vertical"
                    readonly property real previewLen: Math.max(clipWin.pillThickness, Math.min(200, clipWin.pillLength))
                    readonly property real pw: previewVert ? clipWin.pillThickness : previewLen
                    readonly property real ph: previewVert ? previewLen : clipWin.pillThickness
                    readonly property real px: {
                        if (placement.position === "left")
                            return clipWin.winInsets.left
                        if (placement.position === "right")
                            return clipWin.screenW - pw - clipWin.winInsets.right
                        return placement.growReverse ? Math.max(clipWin.winInsets.left, placement.edgeOffset - pw) : placement.edgeOffset
                    }
                    readonly property real py: {
                        if (placement.position === "top")
                            return clipWin.winInsets.top
                        if (placement.position === "bottom")
                            return clipWin.screenH - ph - clipWin.winInsets.bottom
                        return placement.growReverse ? Math.max(clipWin.winInsets.top, placement.edgeOffset - ph) : placement.edgeOffset
                    }

                    z: 25
                    x: px
                    y: py
                    width: pw
                    height: ph

                    Rectangle {
                        anchors.fill: parent
                        radius: mt.edgy ? 6 : 12
                        color: cornerHint.isHot
                            ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28)
                            : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.09)
                        border.width: cornerHint.isHot ? 3 : 2
                        border.color: cornerHint.isHot ? mt.accentCyan : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.45)
                        antialiasing: true
                    }
                }
            }

            // ===== Main Clip Container =====
            Item {
                id: pillBox
                z: clipWin.freeDragging ? 35 : 10
                width: clipWin.pillW
                height: clipWin.pillH
                opacity: clipWin.idleTargetOpacity
                // Composite the entire Clip (anchor, tray, and all app icons) into a
                // single layer while faded so transparency applies uniformly without
                // inner frames/shadows/icons bleeding through one another.
                layer.enabled: pillBox.opacity < 0.999
                layer.smooth: true

                Behavior on opacity {
                    enabled: clipWin.animReady
                    NumberAnimation {
                        duration: clipWin.idleFaded ? 420 : 0
                        easing.type: Easing.OutCubic
                    }
                }

                property bool clamping: false
                property real breakPullX: 0
                property real breakPullY: 0

                function handleEditDragMove() {
                    if (pillBox.clamping)
                        return
                    if (!(chrome.gripped || deskDrag.drag.active))
                        return
                    if (!clipWin.editDragging)
                        clipWin.beginEditDrag()

                    pillBox.clamping = true
                    const rawX = pillBox.x
                    const rawY = pillBox.y

                    if (!clipWin.freeDragging) {
                        if (clipWin.edgeVertical) {
                            const dx = rawX - clipWin.edgeFixedX
                            pillBox.breakPullX += dx
                            if (clipWin.position === "left" && pillBox.breakPullX < 0)
                                pillBox.breakPullX = 0
                            if (clipWin.position === "right" && pillBox.breakPullX > 0)
                                pillBox.breakPullX = 0

                            if (CM.shouldBreakLoose(clipWin.position, clipWin.edgeFixedX + pillBox.breakPullX, rawY, clipWin.edgeFixedX, clipWin.edgeFixedY)) {
                                clipWin.freeDragging = true
                                pillBox.x = CM.clamp(clipWin.edgeFixedX + pillBox.breakPullX, 0, Math.max(0, clipWin.screenW - pillBox.width))
                                pillBox.y = CM.clamp(rawY, 0, Math.max(0, clipWin.screenH - pillBox.height))
                            } else {
                                pillBox.x = clipWin.edgeFixedX
                                pillBox.y = CM.clamp(rawY, clipWin.wallMinPad, Math.max(clipWin.wallMinPad, clipWin.screenH - pillBox.height - clipWin.wallMaxPad))
                            }
                        } else {
                            const dy = rawY - clipWin.edgeFixedY
                            pillBox.breakPullY += dy
                            if (clipWin.position === "top" && pillBox.breakPullY < 0)
                                pillBox.breakPullY = 0
                            if (clipWin.position === "bottom" && pillBox.breakPullY > 0)
                                pillBox.breakPullY = 0

                            if (CM.shouldBreakLoose(clipWin.position, rawX, clipWin.edgeFixedY + pillBox.breakPullY, clipWin.edgeFixedX, clipWin.edgeFixedY)) {
                                clipWin.freeDragging = true
                                pillBox.x = CM.clamp(rawX, 0, Math.max(0, clipWin.screenW - pillBox.width))
                                pillBox.y = CM.clamp(clipWin.edgeFixedY + pillBox.breakPullY, 0, Math.max(0, clipWin.screenH - pillBox.height))
                            } else {
                                pillBox.x = CM.clamp(rawX, clipWin.wallMinPad, Math.max(clipWin.wallMinPad, clipWin.screenW - pillBox.width - clipWin.wallMaxPad))
                                pillBox.y = clipWin.edgeFixedY
                            }
                        }
                    }

                    if (clipWin.freeDragging) {
                        const cx = pillBox.x + anchorStrip.x + anchorStrip.width / 2
                        const cy = pillBox.y + anchorStrip.y + anchorStrip.height / 2
                        clipWin.hoveredCorner = CM.detectCornerSnap(cx, cy, clipWin.screenW, clipWin.screenH)
                    }
                    pillBox.clamping = false
                }

                onXChanged: pillBox.handleEditDragMove()
                onYChanged: pillBox.handleEditDragMove()

                Behavior on width {
                    enabled: !clipWin.sizing
                    NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    enabled: !clipWin.sizing
                    NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                }

                HoverHandler { id: stripHover }

                // Palette-derived darker base fill so Clip follows the active theme palette
                // instead of always rendering obsidian black.
                readonly property color clipBaseFill: {
                    const wd = (mt.pal && mt.pal.wallDark) ? Qt.color(mt.pal.wallDark) : mt.surface
                    const tinted = Qt.tint(wd, Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.38))
                    return mt.darker ? Qt.darker(tinted, 1.18) : tinted
                }

                // Background tray behind open-app slots (extends cleanly beside the chamfered
                // square Anchor so the Anchor's 45° cut corners stay unobstructed and crisp).
                readonly property real appTraySpan: Math.max(0, clipWin.livePillLen - clipWin.anchorLength - clipWin.anchorGap + 4)
                readonly property real bodyShadowDx: clipWin.fullBar ? 0 : (mt.edgy ? 2 : 0)
                readonly property real bodyShadowDy: clipWin.fullBar ? 0 : mt.shadowOffset
                readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")
                readonly property bool barGlassOn: clipWin.fullBar && mt.edgy
                readonly property bool bodyVisible: clipWin.look !== "transparent" && !clipWin.iconsHidden && (clipWin.hasAnySlots || clipWin.stretchEdge) && pillBox.appTraySpan > 8

                Pill {
                    id: bodyPill
                    x: clipWin.vertical ? 0 : clipWin.liveAxisCoord(clipWin.anchorLength + clipWin.anchorGap - 4, pillBox.appTraySpan)
                    y: clipWin.vertical ? clipWin.liveAxisCoord(clipWin.anchorLength + clipWin.anchorGap - 4, pillBox.appTraySpan) : 0
                    width: (clipWin.vertical ? pillBox.width : pillBox.appTraySpan) + pillBox.bodyShadowDx
                    height: (clipWin.vertical ? pillBox.appTraySpan : pillBox.height) + pillBox.bodyShadowDy
                    visible: !pillBox.barGlassOn && pillBox.bodyVisible
                    capRim: clipWin.capKeys
                    flat: clipWin.capKeys
                    cornerRadius: clipWin.fullBar ? 0 : (mt.edgy ? mt.radiusInner : mt.radiusOuter)
                    ringWidth: clipWin.capKeys ? mt.capRing : (mt.edgy ? 2 : 5)
                    fillColor: clipWin.capKeys ? mt.capBody
                        : (mt.edgy ? pillBox.clipBaseFill : mt.barFill)
                    ringColorTop: clipWin.freeDragging
                        ? (clipWin.hoveredCorner !== "" ? mt.accentCyan : mt.accentAmber)
                        : (clipWin.capKeys ? mt.capRim : (mt.edgy ? mt.hudBorder : mt.ringWhite))
                    ringColorBottom: ringColorTop
                    shadowDx: pillBox.bodyShadowDx
                    shadowDy: pillBox.bodyShadowDy

                    MouseArea {
                        anchors.fill: parent
                        enabled: !clipWin.editing && clipWin.fullBar
                        acceptedButtons: Qt.RightButton
                        onClicked: mouse => {
                            if (mouse.button !== Qt.RightButton)
                                return
                            const ax = pillBox.x + bodyPill.x + mouse.x
                            const ay = pillBox.y + bodyPill.y + mouse.y
                            const moved = Math.abs(ax - clipWin.anchorMenuAnchorX) > 24 || Math.abs(ay - clipWin.anchorMenuAnchorY) > 24
                            clipWin.toggleAnchorMenuAt(ax, ay, moved)
                        }
                    }
                }

                // Cyberpunk transparent dotted smoked-glass rail for Bar mode.
                CyberBox {
                    id: barGlassBody
                    x: bodyPill.x
                    y: bodyPill.y
                    width: clipWin.vertical ? pillBox.width : pillBox.appTraySpan
                    height: clipWin.vertical ? pillBox.appTraySpan : pillBox.height
                    visible: pillBox.barGlassOn && pillBox.bodyVisible
                    cutTR: 10
                    cutBL: 8
                    fillColor: Qt.alpha(pillBox.clipBaseFill, 0.64)
                    borderWidth: 1.5
                    borderColor: clipWin.freeDragging
                        ? (clipWin.hoveredCorner !== "" ? mt.accentCyan : mt.accentAmber)
                        : Qt.alpha(mt.hudBorder, 0.85)

                    // Shared GPU micro-dot mesh inset strictly inside the TR/BL chamfer cuts.
                    Image {
                        anchors.fill: parent
                        anchors.margins: 6
                        source: pillBox.hudDotTile
                        fillMode: Image.Tile
                        mipmap: true
                        opacity: 0.34
                    }

                    // Corner micro-ticks on the sharp TL & BR corners (matches LauncherFace/SearchPill).
                    Rectangle {
                        x: 0
                        y: 0
                        width: clipWin.vertical ? 14 : 18
                        height: 2
                        color: mt.accentCyan
                        opacity: 0.85
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: clipWin.vertical ? 14 : 18
                        height: 2
                        color: mt.accentYellow
                        opacity: 0.85
                    }

                    // Right-clicking any empty part of the smoked-glass bar opens the Clip menu at the cursor.
                    MouseArea {
                        id: barGlassContextArea
                        anchors.fill: parent
                        enabled: !clipWin.editing && clipWin.fullBar
                        acceptedButtons: Qt.RightButton
                        onClicked: mouse => {
                            if (mouse.button !== Qt.RightButton)
                                return
                            const ax = pillBox.x + barGlassBody.x + mouse.x
                            const ay = pillBox.y + barGlassBody.y + mouse.y
                            const moved = Math.abs(ax - clipWin.anchorMenuAnchorX) > 24 || Math.abs(ay - clipWin.anchorMenuAnchorY) > 24
                            clipWin.toggleAnchorMenuAt(ax, ay, moved)
                        }
                    }
                }

                // ===== SQUARE CYBERPUNK CLIP ANCHOR =====
                // Top-left triangle -> Next workspace; Bottom-right triangle -> Previous workspace;
                // Top-right & bottom-left corners -> 45° cyberpunk chamfer cuts.
                Item {
                    id: anchorStrip
                    z: 12
                    x: clipWin.vertical ? 0 : clipWin.liveAxisCoord(0, clipWin.anchorLength)
                    y: clipWin.vertical ? clipWin.liveAxisCoord(0, clipWin.anchorLength) : 0
                    width: clipWin.anchorLength
                    height: clipWin.anchorLength

                    property string hoveredZone: ""
                    property string pressedZone: ""
                    property string clickedZone: ""

                    function refreshZoneFromPointer() {
                        if (anchorHover.hovered) {
                            const pt = anchorHover.point.position
                            anchorStrip.hoveredZone = anchorArea.zoneAt(pt.x, pt.y)
                        } else if (anchorArea.containsMouse) {
                            anchorStrip.hoveredZone = anchorArea.zoneAt(anchorArea.mouseX, anchorArea.mouseY)
                        } else {
                            anchorStrip.hoveredZone = ""
                        }
                    }

                    Timer {
                        id: clickFlashTimer
                        interval: 140
                        onTriggered: anchorStrip.clickedZone = ""
                    }

                    readonly property real anchorCut: mt.edgy
                        ? Math.max(8, Math.round(clipWin.anchorLength * 0.17))
                        : 0
                    readonly property bool anchorCenterHot: anchorStrip.hoveredZone === "center" || clipWin.anchorMenuOpen
                    readonly property color accentCol: clipWin.freeDragging
                        ? (clipWin.hoveredCorner !== "" ? mt.accentCyan : mt.accentAmber)
                        : ((clipWin.anchorHovered || clipWin.anchorMenuOpen) ? mt.accentCyan : mt.hudBorder)
                    readonly property color anchorRestFill: Qt.darker(pillBox.clipBaseFill, 1.16)
                    readonly property color anchorHoverFill: Qt.tint(pillBox.clipBaseFill, Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24))
                    readonly property color anchorFillCol: anchorStrip.anchorCenterHot
                        ? anchorStrip.anchorHoverFill
                        : anchorStrip.anchorRestFill
                    readonly property color triMagBase: mt.edgy ? mt.accentAmber : mt.accentFrame
                    readonly property color triMagHot: Qt.lighter(triMagBase, 1.32)

                    // Chamfered drop-shadow behind the square Anchor (extends outside so outer
                    // border edges align flush with tiled windows).
                    Shape {
                        id: anchorShadow
                        preferredRendererType: Shape.CurveRenderer
                        visible: mt.edgy && !clipWin.fullBar && !clipWin.capKeys && clipWin.look !== "transparent" && anchorStrip.width > 8
                        x: pillBox.bodyShadowDx
                        y: pillBox.bodyShadowDy
                        width: anchorStrip.width
                        height: anchorStrip.height

                        ShapePath {
                            strokeWidth: 1.2
                            strokeColor: Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.72 : 0.38)
                            fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.78 : 0.28)
                            startX: 0
                            startY: 0
                            PathLine { x: Math.max(0, anchorShadow.width - anchorStrip.anchorCut); y: 0 }
                            PathLine { x: anchorShadow.width; y: Math.min(anchorShadow.height, anchorStrip.anchorCut) }
                            PathLine { x: anchorShadow.width; y: anchorShadow.height }
                            PathLine { x: Math.min(anchorShadow.width, anchorStrip.anchorCut); y: anchorShadow.height }
                            PathLine { x: 0; y: Math.max(0, anchorShadow.height - anchorStrip.anchorCut) }
                            PathLine { x: 0; y: 0 }
                        }
                    }

                    // Outer square frame (cyberpunk 45° cut-corner HUD Shape in edgy mode;
                    // rounded Rectangle in classic SekaiPop mode).
                    Item {
                        id: anchorFrame
                        anchors.fill: parent

                        Shape {
                            id: anchorFrameShape
                            preferredRendererType: Shape.CurveRenderer
                            visible: mt.edgy && anchorFrame.width > 8 && anchorFrame.height > 8
                            anchors.fill: parent

                            ShapePath {
                                strokeWidth: 2
                                strokeColor: anchorStrip.accentCol
                                fillColor: anchorStrip.anchorFillCol
                                startX: 0
                                startY: 0
                                PathLine { x: Math.max(0, anchorFrameShape.width - anchorStrip.anchorCut); y: 0 }
                                PathLine { x: anchorFrameShape.width; y: Math.min(anchorFrameShape.height, anchorStrip.anchorCut) }
                                PathLine { x: anchorFrameShape.width; y: anchorFrameShape.height }
                                PathLine { x: Math.min(anchorFrameShape.width, anchorStrip.anchorCut); y: anchorFrameShape.height }
                                PathLine { x: 0; y: Math.max(0, anchorFrameShape.height - anchorStrip.anchorCut) }
                                PathLine { x: 0; y: 0 }
                            }
                        }

                        Rectangle {
                            visible: !mt.edgy
                            anchors.fill: parent
                            radius: clipWin.fullBar ? 2 : 10
                            color: anchorStrip.anchorFillCol
                            border.width: 2
                            border.color: anchorStrip.accentCol
                            antialiasing: true

                            Behavior on border.color { ColorAnimation { duration: 120 } }
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        // Canvas draws:
                        //   1. Decorative cyberpunk corner accents tucked along the top-right & bottom-left
                        //      45° cut corners (parallel to the chamfers).
                        //   2. Mirrored triangular workspace buttons:
                        //      - Top-left corner     -> Next workspace
                        //      - Bottom-right corner -> Previous workspace
                        //      Color scheme: cyan outer outline, dim magenta inner fill at rest,
                        //      lit-up bright magenta on hover, full cyan on press/click flash.
                        Canvas {
                            id: anchorArt
                            anchors.fill: parent
                            antialiasing: true

                            readonly property color cyanCol: mt.accentCyan
                            readonly property color magCol: anchorStrip.triMagBase
                            readonly property color magHot: anchorStrip.triMagHot
                            readonly property color lineCol: anchorStrip.accentCol
                            readonly property real cutLen: anchorStrip.anchorCut
                            readonly property bool centerHot: anchorStrip.anchorCenterHot
                            readonly property string hZone: anchorStrip.hoveredZone
                            readonly property string pZone: anchorStrip.pressedZone
                            readonly property string cZone: anchorStrip.clickedZone

                            onCyanColChanged: requestPaint()
                            onMagColChanged: requestPaint()
                            onMagHotChanged: requestPaint()
                            onLineColChanged: requestPaint()
                            onCutLenChanged: requestPaint()
                            onCenterHotChanged: requestPaint()
                            onHZoneChanged: requestPaint()
                            onPZoneChanged: requestPaint()
                            onCZoneChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()

                            onPaint: {
                                const ctx = getContext("2d")
                                const w = width
                                const h = height
                                ctx.clearRect(0, 0, w, h)
                                if (w < 16 || h < 16)
                                    return

                                const tri = CM.anchorTriangleMetrics(w)
                                const pad = tri.pad
                                const leg = tri.leg
                                const cut = Math.max(0, cutLen)

                                // --- Subtle inner cyan highlight rim when center is hovered / menu open ---
                                if (centerHot) {
                                    const inset = 3.5
                                    const innerCut = Math.max(0, cut - inset * 0.55)
                                    ctx.save()
                                    ctx.strokeStyle = Qt.rgba(cyanCol.r, cyanCol.g, cyanCol.b, 0.62)
                                    ctx.lineWidth = 1.25
                                    ctx.beginPath()
                                    ctx.moveTo(inset, inset)
                                    ctx.lineTo(w - inset - innerCut, inset)
                                    ctx.lineTo(w - inset, inset + innerCut)
                                    ctx.lineTo(w - inset, h - inset)
                                    ctx.lineTo(inset + innerCut, h - inset)
                                    ctx.lineTo(inset, h - inset - innerCut)
                                    ctx.closePath()
                                    ctx.stroke()
                                    ctx.restore()
                                }

                                // --- Decorative cyberpunk lines tucked along top-right & bottom-left cuts ---
                                ctx.save()
                                ctx.strokeStyle = Qt.rgba(lineCol.r, lineCol.g, lineCol.b, 0.58)
                                ctx.lineWidth = 1.5
                                ctx.lineCap = "square"

                                if (cut > 3) {
                                    // Parallel diagonal accents inside top-right & bottom-left 45° cuts
                                    const d1 = 4.2
                                    const d2 = 7.4
                                    const span1 = Math.max(4, cut - 1)
                                    ctx.beginPath()
                                    // Top-right inner chamfer echo
                                    ctx.moveTo(w - cut - d1 * 0.45, d1)
                                    ctx.lineTo(w - d1, cut + d1 * 0.45)
                                    if (cut >= 8) {
                                        ctx.moveTo(w - cut + 1.5, d2)
                                        ctx.lineTo(w - d2, cut - 1.5)
                                    }
                                    // Bottom-left inner chamfer echo
                                    ctx.moveTo(d1, h - cut - d1 * 0.45)
                                    ctx.lineTo(cut + d1 * 0.45, h - d1)
                                    if (cut >= 8 && span1 > 0) {
                                        ctx.moveTo(d2, h - cut + 1.5)
                                        ctx.lineTo(cut - 1.5, h - d2)
                                    }
                                    ctx.stroke()
                                } else {
                                    const tlLen = Math.max(6, Math.round(leg * 0.55))
                                    // Classic top-right & bottom-left stepped corner lines
                                    ctx.beginPath()
                                    ctx.moveTo(w - pad - tlLen, pad)
                                    ctx.lineTo(w - pad, pad)
                                    ctx.lineTo(w - pad, pad + tlLen)
                                    ctx.moveTo(pad, h - pad - tlLen)
                                    ctx.lineTo(pad, h - pad)
                                    ctx.lineTo(pad + tlLen, h - pad)
                                    ctx.stroke()
                                }
                                ctx.restore()

                                // Shared renderer for triangular buttons:
                                //   Rest  : cyan outer outline + dim magenta inner fill
                                //   Hover : cyan outer outline + lit-up bright magenta inner fill
                                //   Click : full cyan fill + cyan outer outline
                                const drawTri = (x1, y1, x2, y2, x3, y3, hot, full) => {
                                    ctx.save()
                                    ctx.beginPath()
                                    ctx.moveTo(x1, y1)
                                    ctx.lineTo(x2, y2)
                                    ctx.lineTo(x3, y3)
                                    ctx.closePath()
                                    if (full) {
                                        ctx.fillStyle = Qt.rgba(cyanCol.r, cyanCol.g, cyanCol.b, 0.95)
                                        ctx.fill()
                                        ctx.lineWidth = 2.2
                                        ctx.lineJoin = "miter"
                                        ctx.strokeStyle = cyanCol
                                        ctx.stroke()
                                    } else if (hot) {
                                        ctx.fillStyle = Qt.rgba(magHot.r, magHot.g, magHot.b, 0.86)
                                        ctx.fill()
                                        ctx.lineWidth = 2.0
                                        ctx.lineJoin = "miter"
                                        ctx.strokeStyle = cyanCol
                                        ctx.stroke()
                                    } else {
                                        ctx.fillStyle = Qt.rgba(magCol.r, magCol.g, magCol.b, 0.30)
                                        ctx.fill()
                                        ctx.lineWidth = 1.8
                                        ctx.lineJoin = "miter"
                                        ctx.strokeStyle = Qt.rgba(cyanCol.r, cyanCol.g, cyanCol.b, 0.88)
                                        ctx.stroke()
                                    }
                                    ctx.restore()
                                }

                                // --- Top-left triangular button (Next workspace) ---
                                drawTri(
                                    pad, pad,
                                    pad + leg, pad,
                                    pad, pad + leg,
                                    hZone === "next",
                                    pZone === "next" || cZone === "next"
                                )

                                // --- Bottom-right triangular button (Previous workspace) ---
                                drawTri(
                                    w - pad, h - pad,
                                    w - pad - leg, h - pad,
                                    w - pad, h - pad - leg,
                                    hZone === "prev",
                                    pZone === "prev" || cZone === "prev"
                                )
                            }
                        }

                        // Centered current logical workspace number
                        Text {
                            anchors.centerIn: parent
                            text: String(clipWin.activeLogicalWs)
                            color: anchorStrip.hoveredZone === "center" ? mt.accentCyan : mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: Math.max(13, Math.round(clipWin.iconSize * 0.44))
                            font.weight: Font.Black
                            font.styleName: mt.fontStyleBold
                            Behavior on color { ColorAnimation { duration: 100 } }
                        }

                        // Hover-delay charge bar (cyan while charging auto-shrink hover-open)
                        Rectangle {
                            visible: clipWin.anchorCharge > 0.01 && clipWin.shrinkHoverCharging
                            x: clipWin.vertical ? 2 : (clipWin.anchorAtEnd ? 1 : parent.width - 4)
                            y: clipWin.vertical ? (clipWin.anchorAtEnd ? 1 : parent.height - 4) : 2
                            width: clipWin.vertical ? (parent.width - 4) * clipWin.anchorCharge : 3
                            height: clipWin.vertical ? 3 : (parent.height - 4) * clipWin.anchorCharge
                            radius: 1
                            color: mt.accentCyan
                        }
                    }

                    HoverHandler {
                        id: anchorHover
                        enabled: !clipWin.editing
                        onHoveredChanged: {
                            anchorStrip.refreshZoneFromPointer()
                            if (!hovered)
                                clipWin.onAnchorHoverDropped()
                        }
                        onPointChanged: {
                            if (hovered)
                                anchorStrip.refreshZoneFromPointer()
                        }
                    }

                    BarTip {
                        z: -1
                        shown: anchorHover.hovered && !clipWin.anchorMenuOpen && !clipWin.editing
                        pressed: anchorArea.pressed
                        text: anchorStrip.hoveredZone === "next"
                            ? "Next workspace"
                            : (anchorStrip.hoveredZone === "prev"
                                ? "Previous workspace"
                                : ((clipWin.collapsed ? "Click: show apps" : "Click: hide apps")
                                    + " · Right-click: workspace & settings"))
                        barPosition: clipWin.position
                    }

                    MouseArea {
                        id: anchorArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !clipWin.editing
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor

                        property real wheelAcc: 0

                        function zoneAt(mx, my) {
                            const w = Math.max(1, anchorStrip.width)
                            const h = Math.max(1, anchorStrip.height)
                            const tri = CM.anchorTriangleMetrics(w)
                            return CM.anchorHitZone(mx / w, my / h, tri.hitHyp, tri.hitLeg)
                        }

                        onPositionChanged: mouse => {
                            anchorStrip.hoveredZone = anchorArea.zoneAt(mouse.x, mouse.y)
                        }
                        onEntered: {
                            anchorStrip.hoveredZone = anchorArea.zoneAt(mouseX, mouseY)
                        }
                        onContainsMouseChanged: {
                            if (containsMouse) {
                                anchorStrip.hoveredZone = anchorArea.zoneAt(mouseX, mouseY)
                            } else if (!anchorHover.hovered) {
                                anchorStrip.hoveredZone = ""
                                anchorStrip.pressedZone = ""
                                clipWin.onAnchorHoverDropped()
                            }
                        }
                        onExited: {
                            if (!anchorHover.hovered) {
                                anchorStrip.hoveredZone = ""
                                anchorStrip.pressedZone = ""
                                clipWin.onAnchorHoverDropped()
                            }
                        }
                        onPressed: mouse => {
                            if (mouse.button === Qt.LeftButton)
                                anchorStrip.pressedZone = anchorArea.zoneAt(mouse.x, mouse.y)
                        }
                        onReleased: {
                            anchorStrip.pressedZone = ""
                        }
                        onCanceled: {
                            anchorStrip.pressedZone = ""
                        }

                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                clipWin.toggleAnchorMenuAt(
                                    pillBox.x + anchorStrip.x + anchorStrip.width / 2,
                                    pillBox.y + anchorStrip.y + anchorStrip.height / 2,
                                    false
                                )
                                return
                            }
                            if (mouse.button !== Qt.LeftButton)
                                return
                            const zone = anchorArea.zoneAt(mouse.x, mouse.y)
                            clipWin.closePopups()
                            if (zone === "next") {
                                anchorStrip.clickedZone = "next"
                                clickFlashTimer.restart()
                                if (clipWin.autoHideOn)
                                    hideGrace.restart()
                                WorkspaceSyncService.stepWorkspaceFor(clipWin.screen, clipWin.hyprMonitor, 1, true)
                                clipWin.scheduleAnchorPointerResync()
                            } else if (zone === "prev") {
                                anchorStrip.clickedZone = "prev"
                                clickFlashTimer.restart()
                                if (clipWin.autoHideOn)
                                    hideGrace.restart()
                                WorkspaceSyncService.stepWorkspaceFor(clipWin.screen, clipWin.hyprMonitor, -1, true)
                                clipWin.scheduleAnchorPointerResync()
                            } else {
                                clipWin.setCollapsed(!clipWin.collapsed)
                            }
                        }

                        onWheel: wheel => {
                            wheel.accepted = true
                            anchorArea.wheelAcc += wheel.angleDelta.y
                            if (Math.abs(anchorArea.wheelAcc) >= 120) {
                                if (clipWin.autoHideOn)
                                    hideGrace.restart()
                                WorkspaceSyncService.stepWorkspaceFor(
                                    clipWin.screen,
                                    clipWin.hyprMonitor,
                                    anchorArea.wheelAcc < 0 ? 1 : -1,
                                    true
                                )
                                clipWin.scheduleAnchorPointerResync()
                                anchorArea.wheelAcc = 0
                            }
                        }
                    }
                }

                // ===== OPEN APPLICATION ICON KEYS (workspace-scoped, no drag/add/remove) =====
                Repeater {
                    model: clipWin.openApps

                    delegate: Item {
                        id: keySlot
                        required property var modelData
                        required property int index

                        readonly property var runInfo: clipWin.workspaceRunning.byClass[keySlot.modelData.class] ?? null
                        readonly property bool running: keySlot.runInfo !== null && keySlot.runInfo.count > 0
                        readonly property bool focused: keySlot.running && clipWin.workspaceRunning.focused === keySlot.modelData.class
                        readonly property bool allMin: keySlot.running && keySlot.runInfo.minCount === keySlot.runInfo.count
                        readonly property int winCount: keySlot.runInfo ? keySlot.runInfo.count : 0
                        readonly property var mediaPlayer: mediaAdapter.playerForSlot(keySlot.runInfo, keySlot.modelData, false)
                        readonly property bool mediaPlaying: keySlot.mediaPlayer !== null
                            && keySlot.mediaPlayer.playbackState === MprisPlaybackState.Playing
                        readonly property bool mediaHovering: keySlot.mediaPlayer !== null
                            && (keyHover.hovered || mediaBadge.hovered) && !clipWin.editing

                        onMediaHoveringChanged: clipWin.mediaSlotHover(keySlot, keySlot.mediaPlayer, keySlot.mediaHovering)
                        onMediaPlayerChanged: {
                            if (keySlot.mediaPlayer === null && clipWin.mediaSlotItem === keySlot)
                                clipWin.mediaSlotHover(keySlot, null, false)
                            else if (keySlot.mediaHovering)
                                clipWin.mediaSlotHover(keySlot, keySlot.mediaPlayer, true)
                        }

                        readonly property real restOffset: clipWin.liveAxisCoord(clipWin.slotOffset(keySlot.index), clipWin.keySize)

                        x: clipWin.vertical ? clipWin.padAcross : keySlot.restOffset
                        y: clipWin.vertical ? keySlot.restOffset : clipWin.padAcross
                        width: clipWin.keySize
                        height: clipWin.keySize
                        z: 1
                        visible: !clipWin.iconsHidden
                        opacity: clipWin.iconsHidden ? 0 : 1

                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        Behavior on x {
                            enabled: !clipWin.iconsHidden && Math.abs(clipWin.livePillLen - clipWin.pillLength) <= 0.5
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }
                        Behavior on y {
                            enabled: !clipWin.iconsHidden && Math.abs(clipWin.livePillLen - clipWin.pillLength) <= 0.5
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        readonly property string iconPath: keySlot.modelData && keySlot.modelData.icon
                            ? IconCursorService.path(keySlot.modelData.icon, true) : ""
                        readonly property bool noIcon: keySlot.iconPath === "" || keyIcon.status === Image.Error

                        // Multi-window peeking sheets
                        Rectangle {
                            z: -2
                            visible: keySlot.winCount > 2
                            x: -3; y: -2
                            width: keySlot.width; height: keySlot.height
                            radius: mt.edgy ? 5 : 12
                            color: clipWin.capKeys ? mt.capBody : mt.surface
                            border.width: 2
                            border.color: mt.edgy ? mt.hudBorder : mt.line
                            rotation: -9
                            antialiasing: true
                        }
                        Rectangle {
                            z: -1
                            visible: keySlot.winCount > 1
                            x: 2; y: -3
                            width: keySlot.width; height: keySlot.height
                            radius: mt.edgy ? 5 : 12
                            color: clipWin.capKeys ? mt.capBody : mt.surface
                            border.width: 2
                            border.color: mt.edgy ? mt.hudBorder : mt.line
                            rotation: 6
                            antialiasing: true
                        }

                        Pill {
                            id: keyCap
                            anchors.fill: parent
                            flat: clipWin.capKeys
                            cornerRadius: mt.edgy ? 5 : 12
                            ringWidth: clipWin.capKeys ? mt.capDotRing : (mt.edgy ? 2 : 5)
                            pressed: keyArea.pressed || keySlot.focused
                            fillColor: keySlot.focused
                                ? (mt.edgy ? Qt.tint(mt.chipFill, Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.26)) : mt.chipFill)
                                : (keyHover.hovered
                                    ? (mt.edgy ? Qt.tint(mt.chipFill, Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14)) : mt.chipFill)
                                    : (mt.edgy ? mt.chipFill : mt.surface))
                            ringColorTop: keySlot.focused ? mt.accentCyan
                                : (keySlot.mediaPlaying ? mt.accentCyan
                                    : (keyHover.hovered ? mt.accentCyan
                                        : (keySlot.mediaPlayer !== null ? Qt.alpha(mt.accentCyan, 0.58)
                                            : (keySlot.running ? mt.accentMint : (mt.edgy ? mt.hudBorder : mt.ringWhite)))))
                            ringColorBottom: ringColorTop
                            shadowDx: 0
                            shadowDy: mt.edgy ? 2 : 3
                            scale: keyHover.hovered ? 1.05 : 1.0

                            Behavior on scale {
                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                            }

                            IconImage {
                                id: keyIcon
                                anchors.centerIn: parent
                                width: clipWin.iconSize
                                height: clipWin.iconSize
                                implicitSize: clipWin.iconSize
                                asynchronous: true
                                visible: !keySlot.noIcon
                                source: keySlot.iconPath
                            }

                            Loader {
                                active: keySlot.noIcon
                                anchors.centerIn: parent
                                width: clipWin.iconSize
                                height: clipWin.iconSize
                                sourceComponent: AppPlaceholder {
                                    size: clipWin.iconSize
                                    name: keySlot.modelData ? keySlot.modelData.name : "App"
                                }
                            }
                        }

                        DockRunDot {
                            visible: keySlot.running
                            z: 5
                            x: clipWin.vertical
                                ? (clipWin.position === "right" ? keySlot.width : -10)
                                : (keySlot.width - width) / 2
                            y: !clipWin.vertical
                                ? (clipWin.position === "top" ? -10 : keySlot.height)
                                : (keySlot.height - height) / 2
                            capsule: clipWin.capKeys
                            mode: !keySlot.running ? "none"
                                : (keySlot.focused ? "focused" : (keySlot.allMin ? "hidden" : "running"))
                        }

                        HoverHandler {
                            id: keyHover
                            enabled: !clipWin.editing
                        }

                        BarTip {
                            z: -1
                            shown: keyHover.hovered && keySlot.mediaPlayer === null && !clipWin.appMenuOpen && !clipWin.editing
                            pressed: keyArea.pressed
                            text: (keySlot.modelData ? keySlot.modelData.name : "")
                                + (keySlot.winCount > 1 ? " (" + keySlot.winCount + ")" : "")
                            barPosition: clipWin.position
                        }

                        MediaSlotBadge {
                            id: mediaBadge
                            player: keySlot.mediaPlayer
                            capsule: clipWin.capKeys
                            keySize: clipWin.keySize
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: -2
                            anchors.bottomMargin: -2
                        }

                        MouseArea {
                            id: keyArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !clipWin.editing
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor

                            property real wheelAcc: 0

                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    clipWin.openAppMenu(keySlot.modelData, keySlot)
                                } else if (mouse.button === Qt.MiddleButton) {
                                    clipWin.launchNewInstance(keySlot.modelData)
                                } else if (mouse.button === Qt.LeftButton) {
                                    clipWin.activateApp(keySlot.modelData, keySlot.runInfo)
                                }
                            }

                            onWheel: wheel => {
                                if (!keySlot.running || keySlot.winCount < 2)
                                    return
                                wheel.accepted = true
                                keyArea.wheelAcc += wheel.angleDelta.y
                                if (Math.abs(keyArea.wheelAcc) >= 120) {
                                    clipWin.cycleWindows(keySlot.runInfo, keyArea.wheelAcc < 0 ? 1 : -1)
                                    keyArea.wheelAcc = 0
                                }
                            }
                        }
                    }
                }

                // ===== Edit Desktop Chrome (non-removable built-in; supports break-loose & corner snap) =====
                EditChrome {
                    id: chrome
                    widgetId: clipWin.widgetId
                    target: pillBox
                    roomW: clipWin.screenW
                    roomH: clipWin.screenH
                    screenName: clipWin.screenName
                    removable: false
                    snapToGrid: false
                    onGrippedChanged: {
                        if (chrome.gripped)
                            clipWin.beginEditDrag()
                    }
                    onMoved: clipWin.finishEditDrag()
                }

                // Selected-in-Edit-Desktop drag handle (XAndYAxis so break-loose & corner snap works when selected too)
                MouseArea {
                    id: deskDrag
                    z: 0
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    enabled: chrome.selected && !clipWin.stretchEdge
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    drag.target: pillBox
                    drag.axis: Drag.XAndYAxis
                    drag.minimumX: 0
                    drag.maximumX: Math.max(0, clipWin.screenW - pillBox.width)
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, clipWin.screenH - pillBox.height)
                    drag.onActiveChanged: {
                        chrome.ownDrag = drag.active
                        if (drag.active)
                            clipWin.beginEditDrag()
                        else
                            clipWin.finishEditDrag()
                    }
                }

                // ===== Inner-Edge Resize Handle (visible when selected in Edit Desktop) =====
                Item {
                    id: resizeHandle
                    z: 22
                    visible: chrome.selected && !clipWin.freeDragging
                    width: 34
                    height: 34
                    x: clipWin.position === "left" ? pillBox.width + 6 - width / 2
                        : (clipWin.position === "right" ? -6 - width / 2 : (pillBox.width - width) / 2)
                    y: clipWin.position === "top" ? pillBox.height + 6 - height / 2
                        : (clipWin.position === "bottom" ? -6 - height / 2 : (pillBox.height - height) / 2)

                    Rectangle {
                        anchors.centerIn: parent
                        width: resizeArea.containsMouse || resizeArea.pressed ? 22 : 18
                        height: width
                        radius: 5
                        rotation: 45
                        color: mt.accentMint
                        border.width: 3
                        border.color: mt.colBorder
                        antialiasing: true
                        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 2 } }
                    }

                    MouseArea {
                        id: resizeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: clipWin.edgeVertical ? Qt.SizeHorCursor : Qt.SizeVerCursor

                        property point p0
                        property int startSize: CM.DEFAULT_ICON_SIZE

                        onPressed: mouse => {
                            p0 = resizeArea.mapToItem(pillBox.parent, mouse.x, mouse.y)
                            startSize = clipWin.iconSize
                            clipWin.liveIconSize = startSize
                            clipWin.sizing = true
                        }

                        onPositionChanged: mouse => {
                            if (!pressed || !clipWin.sizing)
                                return
                            const p = resizeArea.mapToItem(pillBox.parent, mouse.x, mouse.y)
                            let delta = 0
                            if (clipWin.position === "left")
                                delta = p.x - p0.x
                            else if (clipWin.position === "right")
                                delta = p0.x - p.x
                            else if (clipWin.position === "top")
                                delta = p.y - p0.y
                            else
                                delta = p0.y - p.y
                            clipWin.liveIconSize = Math.round(CM.clamp(startSize + delta, CM.MIN_ICON_SIZE, CM.MAX_ICON_SIZE))
                        }

                        function finish() {
                            if (!clipWin.sizing)
                                return
                            const nextSz = clipWin.liveIconSize
                            clipWin.sizing = false
                            ClipService.updateScreen(clipWin.screenName, { iconSize: nextSz }, true)
                        }

                        onReleased: finish()
                        onCanceled: finish()
                    }
                }
            }

            // ===== Quick Alignment Toolbar (visible when selected in Edit Desktop) =====
            Pill {
                id: alignToolbar
                z: 30
                visible: chrome.selected && !clipWin.freeDragging
                cornerRadius: mt.edgy ? 6 : 12
                ringWidth: 3
                fillColor: mt.edgy ? pillBox.clipBaseFill : mt.surface
                ringColorTop: mt.accentMint
                ringColorBottom: mt.accentCyan
                width: alignRow.implicitWidth + 18
                height: 36

                x: {
                    if (clipWin.position === "left")
                        return Math.min(clipWin.screenW - width - 8, pillBox.x + pillBox.width + 26)
                    if (clipWin.position === "right")
                        return Math.max(8, pillBox.x - width - 26)
                    return CM.clamp(pillBox.x + (pillBox.width - width) / 2, 8, Math.max(8, clipWin.screenW - width - 8))
                }
                y: {
                    if (clipWin.position === "top")
                        return Math.min(clipWin.screenH - height - 8, pillBox.y + pillBox.height + 26)
                    if (clipWin.position === "bottom")
                        return Math.max(8, pillBox.y - height - 26)
                    return CM.clamp(pillBox.y + (pillBox.height - height) / 2, 8, Math.max(8, clipWin.screenH - height - 8))
                }

                Row {
                    id: alignRow
                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: [
                            { id: "top", label: "U" },
                            { id: "bottom", label: "D" },
                            { id: "left", label: "L" },
                            { id: "right", label: "R" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: clipWin.position === modelData.id
                            width: 26
                            height: 24
                            radius: mt.edgy ? 4 : 8
                            color: active ? mt.accentCyan : (aBtn.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.2) : "transparent")
                            border.width: 1
                            border.color: active ? mt.line : mt.surfaceDivider

                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: active ? mt.colBorder : mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.ExtraBold
                            }
                            MouseArea {
                                id: aBtn
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ClipService.updateScreen(clipWin.screenName, { position: modelData.id, customPlaced: true, edgeOffset: -1 }, true)
                            }
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: 18
                        radius: 1
                        color: mt.surfaceDivider
                    }

                    Repeater {
                        model: [
                            { id: "horizontal", label: "H" },
                            { id: "vertical", label: "V" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: clipWin.orientation === modelData.id
                            width: 26
                            height: 24
                            radius: mt.edgy ? 4 : 8
                            color: active ? mt.accentMint : (oBtn.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.2) : "transparent")
                            border.width: 1
                            border.color: active ? mt.line : mt.surfaceDivider

                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: active ? mt.colBorder : mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.ExtraBold
                            }
                            MouseArea {
                                id: oBtn
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ClipService.updateScreen(clipWin.screenName, { orientation: modelData.id, customPlaced: true }, true)
                            }
                        }
                    }
                }
            }

            // ===== Popups Overlay =====
            Item {
                id: overlay
                anchors.fill: parent

                ClipAnchorMenu {
                    id: anchorMenu
                    screenName: clipWin.screenName
                    rec: clipWin.rec
                    workspaceNumber: clipWin.activeLogicalWs
                    visibleWinCount: clipWin.visibleWinCount
                    hiddenWinCount: clipWin.hiddenWinCount
                    position: clipWin.position
                    dockPill: pillBox
                    anchorX: clipWin.anchorMenuAnchorX >= 0
                        ? clipWin.anchorMenuAnchorX
                        : (pillBox.x + anchorStrip.x + anchorStrip.width / 2)
                    anchorY: clipWin.anchorMenuAnchorY >= 0
                        ? clipWin.anchorMenuAnchorY
                        : (pillBox.y + anchorStrip.y + anchorStrip.height / 2)
                    open: clipWin.anchorMenuOpen && !clipWin.editing
                    onSaveWorkspaceRequested: WorkspaceSyncService.saveWorkspaceFor(clipWin.screen, clipWin.hyprMonitor)
                    onRestoreWorkspaceRequested: WorkspaceSyncService.restoreWorkspaceFor(clipWin.screen, clipWin.hyprMonitor)
                    onHideAllRequested: DockService.hideAllOnWorkspaces(clipWin.scopedWorkspaceIds())
                    onShowAllRequested: DockService.showAllOnWorkspaces(clipWin.scopedWorkspaceIds())
                    onGrowReversePicked: rev => clipWin.setGrowReverse(rev)
                    onResetCornerRequested: ClipService.snapToCorner(clipWin.screenName, ClipService.defaultCorner, true)
                    onCloseRequested: clipWin.anchorMenuOpen = false
                }

                DockMenu {
                    id: appMenu
                    position: clipWin.position
                    dockPill: pillBox
                    anchorX: clipWin.appMenuAnchorX
                    anchorY: clipWin.appMenuAnchorY
                    open: clipWin.appMenuOpen && !clipWin.editing
                    rows: clipWin.appMenuRows
                    onPicked: id => clipWin.appMenuPicked(id)
                }

                DockMediaCard {
                    id: mediaCard
                    position: clipWin.position
                    dockPill: pillBox
                    anchorX: clipWin.mediaAnchorX
                    anchorY: clipWin.mediaAnchorY
                    open: clipWin.mediaCardVisible
                    source: mediaAdapter
                    onHoverStateChanged: on => {
                        clipWin.mediaCardHovered = on
                        if (on)
                            mediaCloseTimer.stop()
                        else
                            mediaCloseTimer.restart()
                    }
                }
            }
        }
    }
}
