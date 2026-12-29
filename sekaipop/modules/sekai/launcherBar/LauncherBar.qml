import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Widgets
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.bar
import qs.modules.sekai.dock
import qs.modules.sekai.editMode
import qs.modules.sekai.launcher
import "../../common/functions/LauncherBarMath.js" as LBM

// One instance of the redesigned "Launcher" widget: a screen-edge docked
// (Up / Down / Left / Right), placeable, resizable, erasable cyberpunk launcher
// bar with a 1/3-thickness cyberpunk Anchor Strip at its start end, hover-delayed
// "+" add button that transforms into an "X" delete target on icon drag, Dock-parity
// hiding/layer modes (Always on Top, Auto-hide, Smart hide, Reserve space), and
// running-app ownership so apps belonging to this Launcher show their open state
// here instead of in the Dock.
PanelWindow {
    id: launcherWin

    readonly property var mt: Theme.of(screen)

    // The Launcher slot ({ id, screen }) from Variants (LauncherBarService.slots).
    required property var modelData
    readonly property string launcherId: typeof launcherWin.modelData === "string"
        ? launcherWin.modelData
        : String(launcherWin.modelData?.id || "")
    readonly property string widgetId: "launcherbar:" + launcherWin.launcherId
    readonly property var rec: LauncherBarService.byId[launcherWin.launcherId] ?? null

    // AppSource reference from shell.qml so "+" opens the compact 2D cyberpunk App Picker.
    property var appSource: null
    property bool appPickerOpen: false
    onAppPickerOpenChanged: {
        launcherWin.updateAutoShrink()
        launcherWin.updateAnchorHover()
    }

    readonly property string wantedScreen: launcherWin.rec ? launcherWin.rec.screen : ""
    screen: (launcherWin.modelData && typeof launcherWin.modelData === "object" && launcherWin.modelData.screen)
        ? launcherWin.modelData.screen
        : (Quickshell.screens.find(s => s.name === launcherWin.wantedScreen) ?? DesktopMonitors.fallbackScreen)
    readonly property string screenName: launcherWin.screen ? launcherWin.screen.name : ""

    // ===== Workspace Clip live attachment =====
    readonly property var liveClip: {
        const _rev = ClipService.liveRev
        if (!ClipService.active || launcherWin.screenName === "")
            return null
        return ClipService.liveAnchorFor(launcherWin.screenName)
    }
    readonly property bool clipAttached: launcherWin.rec ? launcherWin.rec.clipAttached === true : false
    readonly property string clipEdgePref: launcherWin.rec ? launcherWin.rec.clipEdge : ""
    readonly property bool snappedToClip: launcherWin.clipAttached && launcherWin.liveClip !== null
    readonly property var snapGeo: launcherWin.snappedToClip
        ? LBM.clipSnapPlacement(
            launcherWin.liveClip,
            launcherWin.screenW,
            launcherWin.screenH,
            null,
            null,
            launcherWin.clipEdgePref
        )
        : null

    // ===== per-launcher settings (inherited live from Clip when snapped) =====
    readonly property string position: launcherWin.snapGeo
        ? launcherWin.snapGeo.position
        : (launcherWin.rec ? launcherWin.rec.position : "left")
    readonly property string orientation: launcherWin.snapGeo
        ? launcherWin.snapGeo.orientation
        : (launcherWin.rec ? launcherWin.rec.orientation : LBM.defaultOrientation(launcherWin.position))
    readonly property bool growReverse: launcherWin.snapGeo
        ? launcherWin.snapGeo.growReverse
        : (launcherWin.rec ? launcherWin.rec.growReverse : false)
    readonly property bool vertical: LBM.isVertical(launcherWin.position, launcherWin.orientation)
    readonly property bool edgeVertical: LBM.isEdgeVertical(launcherWin.position)
    readonly property bool parallel: launcherWin.vertical === launcherWin.edgeVertical
    readonly property bool anchorAtEnd: LBM.isAnchorAtEnd(launcherWin.position, launcherWin.orientation, launcherWin.growReverse)
    readonly property bool pinFarEdge: launcherWin.anchorAtEnd && launcherWin.parallel
    readonly property string look: launcherWin.snappedToClip
        ? launcherWin.liveClip.style
        : (launcherWin.rec ? launcherWin.rec.style : "float")
    readonly property bool fullBar: launcherWin.look === "bar"
    readonly property bool capKeys: launcherWin.look === "capsule"
    readonly property string hideMode: launcherWin.snappedToClip
        ? launcherWin.liveClip.hideMode
        : (launcherWin.rec ? launcherWin.rec.hideMode : "off")
    readonly property int hideHoverDelayMs: launcherWin.snappedToClip
        ? launcherWin.liveClip.hideHoverDelayMs : 0
    readonly property int hideDelayMs: launcherWin.snappedToClip
        ? launcherWin.liveClip.hideDelayMs : 400
    readonly property bool alwaysOnTop: launcherWin.snappedToClip
        ? launcherWin.liveClip.alwaysOnTop
        : (launcherWin.rec ? launcherWin.rec.alwaysOnTop : true)
    readonly property bool reserveSpace: launcherWin.snappedToClip
        ? false
        : (launcherWin.rec ? launcherWin.rec.reserveSpace : false)
    readonly property bool locked: launcherWin.rec ? launcherWin.rec.locked : false
    readonly property bool canShrink: launcherWin.locked || launcherWin.snappedToClip
    readonly property bool collapsed: launcherWin.rec ? launcherWin.rec.collapsed : false
    readonly property bool autoShrink: launcherWin.snappedToClip
        ? launcherWin.liveClip.autoShrink
        : (launcherWin.rec ? launcherWin.rec.autoShrink : false)
    readonly property bool shrinkHoverOpen: launcherWin.snappedToClip
        ? launcherWin.liveClip.shrinkHoverOpen
        : (launcherWin.rec ? launcherWin.rec.shrinkHoverOpen : false)
    readonly property int shrinkHoverDelayMs: launcherWin.snappedToClip
        ? launcherWin.liveClip.shrinkHoverDelayMs
        : (launcherWin.rec ? launcherWin.rec.shrinkHoverDelayMs : LBM.DEFAULT_SHRINK_HOVER_MS)
    readonly property int shrinkStayMs: launcherWin.snappedToClip
        ? launcherWin.liveClip.shrinkStayMs
        : (launcherWin.rec ? launcherWin.rec.shrinkStayMs : LBM.DEFAULT_SHRINK_STAY_MS)
    readonly property int addHoverDelayMs: launcherWin.rec ? launcherWin.rec.addHoverDelayMs : LBM.DEFAULT_HOVER_DELAY_MS
    readonly property var apps: launcherWin.rec ? launcherWin.rec.apps : []
    readonly property bool iconsHidden: launcherWin.canShrink && launcherWin.collapsed && !launcherWin.editing

    readonly property real uiScale: ShellScale.forScreen(launcherWin.screen)
    readonly property real fullW: launcherWin.screen ? launcherWin.screen.width : 1920
    readonly property real fullH: launcherWin.screen ? launcherWin.screen.height : 1080
    readonly property real screenW: launcherWin.fullW / launcherWin.uiScale
    readonly property real screenH: launcherWin.fullH / launcherWin.uiScale

    // Live resize in Edit Desktop overrides iconSize while dragging resize handle.
    property bool sizing: false
    property int liveIconSize: LBM.DEFAULT_ICON_SIZE
    readonly property int iconSize: launcherWin.snappedToClip
        ? launcherWin.liveClip.iconSize
        : (launcherWin.sizing
            ? launcherWin.liveIconSize
            : (launcherWin.rec ? launcherWin.rec.iconSize : LBM.DEFAULT_ICON_SIZE))
    readonly property real keySize: launcherWin.snappedToClip ? launcherWin.liveClip.keySize : (launcherWin.iconSize + 14)
    readonly property real iconGap: launcherWin.snappedToClip ? launcherWin.liveClip.iconGap : 10
    readonly property real padAcross: launcherWin.snappedToClip ? launcherWin.liveClip.padAcross : 12
    readonly property real anchorGap: launcherWin.snappedToClip ? Math.max(6, Math.round(launcherWin.iconSize * 0.16)) : 8
    readonly property real padEnd: launcherWin.snappedToClip ? launcherWin.liveClip.padEnd : 12
    readonly property real barClearance: (BarPositionService.position === launcherWin.position && SettingsService.flag("bar.visible"))
        ? BarPositionService.thickness : 0
    readonly property real edgeMargin: (launcherWin.fullBar ? 0 : 8) + launcherWin.barClearance

    // Cyberpunk Anchor Strip: 1/3 the cross-axis thickness of the launcher bar itself.
    // When snapped to a Clip, pillThickness locks exactly to the square Clip Anchor's side length.
    readonly property real pillThickness: launcherWin.snappedToClip
        ? launcherWin.liveClip.anchorSize
        : (launcherWin.keySize + launcherWin.padAcross * 2)
    readonly property real anchorLength: LBM.anchorThickness(launcherWin.pillThickness)

    // ===== Anchor Strip hover -> delayed "+" button, and hover-delayed drag-to-"X" removal =====
    property bool addRevealed: false
    readonly property bool anchorHovered: anchorHover.hovered
    readonly property bool actionHovered: actionHover.hovered
    readonly property bool pickingHere: launcherWin.appPickerOpen
        || LauncherBarService.pickingLauncherId === launcherWin.launcherId
    property real anchorCharge: 0

    // Internal drag (reorder or hold on anchor strip for hover delay -> X to remove)
    property bool dragging: false
    property int dragIdx: -1
    property real dragAlong: 0
    property int dragTarget: -1
    property bool dragOverAnchor: false
    property bool dragRemoveReady: false
    readonly property bool dragRemoveZoneOpen: launcherWin.dragging && !launcherWin.locked && launcherWin.dragRemoveReady
    readonly property bool dragRemove: launcherWin.dragRemoveZoneOpen
    readonly property bool dragChargingRemove: launcherWin.dragging && !launcherWin.locked && launcherWin.dragOverAnchor && !launcherWin.dragRemoveReady
    readonly property bool barPointerInside: stripHover.hovered || anchorHover.hovered
        || (mediaCard.visible && (launcherWin.mediaCardHovered || mediaCard.hovered))
    readonly property bool shrinkHoverCharging: launcherWin.iconsHidden && launcherWin.autoShrink && launcherWin.shrinkHoverOpen
        && launcherWin.shrinkHoverDelayMs > 0 && launcherWin.anchorHovered && !launcherWin.anchorMenuOpen

    // Palette-derived darker base fill shared with WorkspaceClip when snapped to a Clip.
    readonly property color clipBaseFill: {
        const wd = (mt.pal && mt.pal.wallDark) ? Qt.color(mt.pal.wallDark) : mt.surface
        const tinted = Qt.tint(wd, Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.38))
        return mt.darker ? Qt.darker(tinted, 1.18) : tinted
    }

    // The "+" / "X" dynamic slot (never shown while locked or while icons are collapsed/hidden).
    readonly property bool actionSlotVisible: !launcherWin.iconsHidden && !launcherWin.locked
        && (launcherWin.addRevealed || launcherWin.pickingHere || launcherWin.dragRemoveZoneOpen)
    readonly property bool actionSlotIsRemove: launcherWin.dragRemoveZoneOpen

    function setCollapsed(nextCollapsed) {
        if (!launcherWin.rec || !launcherWin.canShrink)
            return
        const val = nextCollapsed === true
        if (val) {
            addRevealTimer.stop()
            addGraceTimer.stop()
            chargeAnim.stop()
            launcherWin.anchorCharge = 0
            launcherWin.addRevealed = false
        }
        if (launcherWin.collapsed === val)
            return
        LauncherBarService.updateLauncher(launcherWin.launcherId, { collapsed: val }, true)
    }

    Timer {
        id: addRevealTimer
        interval: launcherWin.addHoverDelayMs
        onTriggered: {
            if (launcherWin.anchorHovered && !launcherWin.dragging && !launcherWin.anchorMenuOpen && !launcherWin.locked && !launcherWin.iconsHidden && !launcherWin.editing)
                launcherWin.addRevealed = true
        }
    }

    Timer {
        id: removeRevealTimer
        interval: launcherWin.addHoverDelayMs
        onTriggered: {
            if (launcherWin.dragging && !launcherWin.locked && launcherWin.dragOverAnchor)
                launcherWin.dragRemoveReady = true
        }
    }

    Timer {
        id: shrinkExpandTimer
        interval: Math.max(1, launcherWin.shrinkHoverDelayMs)
        onTriggered: {
            if (launcherWin.iconsHidden && launcherWin.autoShrink && launcherWin.shrinkHoverOpen
                    && launcherWin.anchorHovered && !launcherWin.anchorMenuOpen) {
                launcherWin.anchorCharge = 0
                launcherWin.setCollapsed(false)
            }
        }
    }

    Timer {
        id: autoShrinkTimer
        interval: launcherWin.shrinkStayMs
        onTriggered: {
            if (launcherWin.canShrink && launcherWin.autoShrink && !launcherWin.collapsed
                    && !launcherWin.barPointerInside && !launcherWin.anchorMenuOpen
                    && !launcherWin.appMenuOpen && !launcherWin.pickingHere && !launcherWin.editing)
                launcherWin.setCollapsed(true)
        }
    }

    Timer {
        id: addGraceTimer
        interval: 600
        onTriggered: {
            if (!launcherWin.barPointerInside && !launcherWin.actionHovered && !launcherWin.pickingHere)
                launcherWin.addRevealed = false
        }
    }

    NumberAnimation {
        id: chargeAnim
        target: launcherWin
        property: "anchorCharge"
        from: 0
        to: 1
        duration: launcherWin.shrinkHoverCharging ? launcherWin.shrinkHoverDelayMs : launcherWin.addHoverDelayMs
        easing.type: Easing.Linear
    }

    function updateAnchorHover() {
        if (launcherWin.anchorHovered && !launcherWin.dragging && !launcherWin.anchorMenuOpen && !launcherWin.editing && !launcherWin.locked && !launcherWin.iconsHidden) {
            addGraceTimer.stop()
            if (!launcherWin.addRevealed && !launcherWin.pickingHere) {
                addRevealTimer.restart()
                chargeAnim.restart()
            }
        } else {
            addRevealTimer.stop()
            if (!launcherWin.dragging && !launcherWin.shrinkHoverCharging) {
                chargeAnim.stop()
                launcherWin.anchorCharge = 0
            }
            if (launcherWin.locked || launcherWin.iconsHidden)
                launcherWin.addRevealed = false
            else if (launcherWin.addRevealed && !launcherWin.barPointerInside && !launcherWin.actionHovered && !launcherWin.pickingHere)
                addGraceTimer.restart()
        }
    }

    function updateAutoShrink() {
        if (!launcherWin.canShrink || !launcherWin.autoShrink || launcherWin.editing) {
            autoShrinkTimer.stop()
            shrinkExpandTimer.stop()
            return
        }
        if (launcherWin.iconsHidden) {
            autoShrinkTimer.stop()
            if (launcherWin.shrinkHoverOpen && launcherWin.anchorHovered && !launcherWin.anchorMenuOpen) {
                if (launcherWin.shrinkHoverDelayMs <= 0) {
                    shrinkExpandTimer.stop()
                    chargeAnim.stop()
                    launcherWin.anchorCharge = 0
                    launcherWin.setCollapsed(false)
                } else {
                    shrinkExpandTimer.restart()
                    chargeAnim.restart()
                }
            } else {
                shrinkExpandTimer.stop()
                if (!launcherWin.dragging) {
                    chargeAnim.stop()
                    launcherWin.anchorCharge = 0
                }
            }
        } else {
            shrinkExpandTimer.stop()
            if (launcherWin.barPointerInside || launcherWin.anchorMenuOpen || launcherWin.appMenuOpen || launcherWin.pickingHere)
                autoShrinkTimer.stop()
            else
                autoShrinkTimer.restart()
        }
    }

    onAnchorHoveredChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
    }
    onAnchorMenuOpenChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
    }
    onAppMenuOpenChanged: launcherWin.updateAutoShrink()
    onEditingChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
    }
    onLockedChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
    }
    onSnappedToClipChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
        launcherWin.syncAttachedHover()
    }
    onCollapsedChanged: {
        launcherWin.updateAnchorHover()
        launcherWin.updateAutoShrink()
    }
    onAutoShrinkChanged: launcherWin.updateAutoShrink()
    onShrinkHoverOpenChanged: launcherWin.updateAutoShrink()
    onBarPointerInsideChanged: {
        launcherWin.updateAutoShrink()
        if (launcherWin.barPointerInside)
            addGraceTimer.stop()
        else if (launcherWin.addRevealed && !launcherWin.actionHovered && !launcherWin.pickingHere)
            addGraceTimer.restart()
    }
    onPickingHereChanged: {
        if (!launcherWin.pickingHere && !launcherWin.barPointerInside && !launcherWin.actionHovered)
            launcherWin.addRevealed = false
    }
    onActionHoveredChanged: {
        if (launcherWin.actionHovered)
            addGraceTimer.stop()
        else if (launcherWin.addRevealed && !launcherWin.barPointerInside && !launcherWin.pickingHere)
            addGraceTimer.restart()
    }
    onDragOverAnchorChanged: {
        if (launcherWin.dragging && !launcherWin.locked && launcherWin.dragOverAnchor) {
            if (!launcherWin.dragRemoveReady) {
                removeRevealTimer.restart()
                chargeAnim.restart()
            }
        } else {
            removeRevealTimer.stop()
            if (launcherWin.dragging) {
                chargeAnim.stop()
                launcherWin.anchorCharge = 0
            }
            launcherWin.dragRemoveReady = false
        }
    }
    onDraggingChanged: {
        if (launcherWin.dragging) {
            addRevealTimer.stop()
            addGraceTimer.stop()
            removeRevealTimer.stop()
            chargeAnim.stop()
            launcherWin.anchorCharge = 0
            launcherWin.addRevealed = false
            launcherWin.dragOverAnchor = false
            launcherWin.dragRemoveReady = false
            launcherWin.closePopups()
        } else {
            removeRevealTimer.stop()
            chargeAnim.stop()
            launcherWin.anchorCharge = 0
            launcherWin.dragOverAnchor = false
            launcherWin.dragRemoveReady = false
        }
    }

    // ===== popup menus (Anchor Settings & App Context Menu) =====
    property bool anchorMenuOpen: false
    property bool appMenuOpen: false
    property int appMenuIdx: -1
    property var appMenuRows: []
    property real appMenuAnchorX: 0
    property real appMenuAnchorY: 0

    function closePopups() {
        launcherWin.anchorMenuOpen = false
        launcherWin.appMenuOpen = false
        launcherWin.appMenuIdx = -1
        launcherWin.mediaCardOn = false
        launcherWin.mediaKeyHot = false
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
        if (!launcherWin.mediaSlotItem)
            return
        const pt = launcherWin.mediaSlotItem.mapToItem(overlay, launcherWin.mediaSlotItem.width / 2, launcherWin.mediaSlotItem.height / 2)
        launcherWin.mediaAnchorX = pt.x
        launcherWin.mediaAnchorY = pt.y
    }

    function mediaSlotHover(slotItem, playerObj, on) {
        if (on && playerObj && mediaAdapter.active) {
            launcherWin.mediaSlotItem = slotItem
            mediaAdapter.player = playerObj
            launcherWin.mediaKeyHot = true
            mediaCloseTimer.stop()
            if (launcherWin.mediaCardOn)
                launcherWin.placeMediaCard()
            else
                mediaOpenTimer.restart()
        } else if (!on && (!slotItem || launcherWin.mediaSlotItem === slotItem)) {
            launcherWin.mediaKeyHot = false
            mediaOpenTimer.stop()
            mediaCloseTimer.restart()
        }
    }

    Timer {
        id: mediaOpenTimer
        interval: 180
        onTriggered: {
            if (launcherWin.mediaKeyHot && mediaAdapter.player !== null && mediaAdapter.active) {
                launcherWin.placeMediaCard()
                launcherWin.mediaCardOn = true
            }
        }
    }

    Timer {
        id: mediaCloseTimer
        interval: 300
        onTriggered: {
            if (!launcherWin.mediaCardHovered && !launcherWin.mediaKeyHot)
                launcherWin.mediaCardOn = false
        }
    }

    readonly property bool mediaCardVisible: launcherWin.mediaCardOn
        && mediaAdapter.active
        && mediaAdapter.present
        && !launcherWin.editing
        && !launcherWin.tucked
        && !launcherWin.iconsHidden
        && !launcherWin.dragging
        && !launcherWin.appPickerOpen
        && !launcherWin.anchorMenuOpen
        && !launcherWin.appMenuOpen

    HyprlandFocusGrab {
        windows: [launcherWin]
        active: launcherWin.anchorMenuOpen || launcherWin.appMenuOpen
        onCleared: launcherWin.closePopups()
    }

    // ===== incoming drag (from Dock, Cyberdeck Apps, or external DropArea) =====
    property bool externalDragOver: false
    property int externalInsertIdx: -1

    // ===== running windows (Dock-parity running state owned by this Launcher) =====
    readonly property bool usingLua: Hyprland.usingLua !== false

    function toplevelClass(t) {
        const title = String(t?.title || "")
        if (title === "Echoes Of XMMS" || title === "EOX Playlist")
            return EoxService.isLiveWindow(t) ? "eox" : ""
        return t.wayland?.appId
            || t.lastIpcObject?.class
            || t.lastIpcObject?.initialClass
            || ""
    }

    function addWin(map, cls, t) {
        const wsId = t.workspace?.id ?? null
        const min = DockService.isMinimized(t)
        let e = map[cls]
        if (!e) {
            e = { address: t.address, workspaceId: wsId, count: 0, minCount: 0, min: min, toplevel: t, wins: [] }
            map[cls] = e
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
    }

    readonly property var runningMaps: {
        const rev = LauncherBarService.ownershipRev
        const _eoxShown = EoxService.shown
        const _eoxLive = EoxService.liveClientAddrs
        const all = {}
        let focused = ""
        for (const t of Hyprland.toplevels.values) {
            const cls = launcherWin.toplevelClass(t)
            if (cls === "")
                continue
            launcherWin.addWin(all, cls, t)
            if (t.activated)
                focused = cls
        }
        return { all: all, focused: focused }
    }

    // Finds the aggregated running window info for `app` if owned by this Launcher.
    function runningInfoForApp(app) {
        const rev = LauncherBarService.ownershipRev
        if (!app)
            return null
        const all = launcherWin.runningMaps.all
        const focusedCls = launcherWin.runningMaps.focused
        let combined = null
        let isFocused = false
        for (const cls in all) {
            const info = all[cls]
            const classOwnedHere = LauncherBarService.ownerLauncherForClass(cls) === launcherWin.launcherId
                && LauncherBarService.matchesWindowClass(cls, app)
            const matchedWins = []
            for (let i = 0; i < info.wins.length; i++) {
                const w = info.wins[i]
                const addrOwner = LauncherBarService.ownerForWindowAddress(w.address)
                const boundHere = LauncherBarService.isWindowBoundToApp(w.address, cls, launcherWin.launcherId, app.id)
                if (boundHere) {
                    matchedWins.push(w)
                } else if (classOwnedHere && (!addrOwner || (addrOwner.launcherId === launcherWin.launcherId && addrOwner.appId === app.id))) {
                    matchedWins.push(w)
                }
            }
            if (matchedWins.length === 0)
                continue
            for (let i = 0; i < matchedWins.length; i++) {
                const w = matchedWins[i]
                if (!combined) {
                    combined = {
                        address: w.address,
                        workspaceId: w.workspaceId,
                        count: 1,
                        minCount: w.min ? 1 : 0,
                        min: w.min,
                        toplevel: w.toplevel,
                        wins: [w]
                    }
                } else {
                    combined.count += 1
                    if (w.min)
                        combined.minCount += 1
                    combined.wins.push(w)
                    if (w.active || (combined.min && !w.min)) {
                        combined.address = w.address
                        combined.workspaceId = w.workspaceId
                        combined.min = w.min
                        combined.toplevel = w.toplevel
                    }
                }
                if (w.active || (focusedCls === cls && matchedWins.length === info.wins.length)) {
                    isFocused = true
                    combined.address = w.address
                    combined.workspaceId = w.workspaceId
                    combined.min = w.min
                    combined.toplevel = w.toplevel
                }
            }
        }
        if (combined)
            combined.focused = isFocused
        return combined
    }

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
        Hyprland.dispatch(launcherWin.usingLua
            ? "hl.dsp.window.close({ window = \"address:" + address + "\" })"
            : "closewindow address:" + address)
    }

    function closeAll(info) {
        if (!info)
            return
        for (const w of info.wins)
            launcherWin.closeWin(w.address)
    }

    function cycleWindows(info, dir) {
        if (!info || !info.wins || info.wins.length < 2)
            return
        const n = info.wins.length
        let cur = info.wins.findIndex(w => w.active)
        if (cur < 0)
            cur = dir > 0 ? -1 : 0
        launcherWin.focusWin(info.wins[(cur + dir + n) % n])
    }

    function activateApp(app, info) {
        if (info && info.count > 0) {
            if (info.focused && !info.min && SettingsService.flag("dock.clickMinimizes")) {
                DockService.minimize(info.toplevel)
            } else {
                launcherWin.focusWin(info)
            }
        } else {
            LauncherBarService.launch(launcherWin.launcherId, app)
        }
    }

    function openAppMenu(idx, slotItem) {
        const app = launcherWin.apps[idx]
        if (!app || !slotItem)
            return
        const info = launcherWin.runningInfoForApp(app)
        const rows = []
        rows.push({ header: app.name || app.id })
        rows.push({ id: "open", label: info ? "New window" : "Open", icon: "open_in_new" })
        if (DefaultAppsService.supportsProfilePicker(app))
            rows.push({ id: "profilepicker", label: "Profile picker", icon: "account_circle" })
        if (info) {
            if (info.count - info.minCount > 0)
                rows.push({ id: "minimize", label: "Minimize", icon: "minimize" })
            if (info.minCount > 0)
                rows.push({ id: "restore", label: "Show windows", icon: "open_in_full" })
            rows.push({ id: "closeall", label: info.count > 1 ? "Close all windows" : "Close window", icon: "close", danger: true })
        }
        if (!launcherWin.locked) {
            rows.push({ sep: true })
            rows.push({ id: "remove", label: "Remove from Launcher", icon: "keep_off", danger: true })
        }
        launcherWin.closePopups()
        const pt = slotItem.mapToItem(overlay, slotItem.width / 2, slotItem.height / 2)
        launcherWin.appMenuAnchorX = pt.x
        launcherWin.appMenuAnchorY = pt.y
        launcherWin.appMenuIdx = idx
        launcherWin.appMenuRows = rows
        launcherWin.appMenuOpen = true
    }

    function appMenuPicked(actionId) {
        const idx = launcherWin.appMenuIdx
        const app = (idx >= 0 && idx < launcherWin.apps.length) ? launcherWin.apps[idx] : null
        launcherWin.appMenuOpen = false
        launcherWin.appMenuIdx = -1
        if (!app)
            return
        const info = launcherWin.runningInfoForApp(app)
        if (actionId === "open")
            LauncherBarService.launch(launcherWin.launcherId, app)
        else if (actionId === "profilepicker")
            DefaultAppsService.launchProfilePicker(app)
        else if (actionId === "minimize")
            launcherWin.minimizeAll(info)
        else if (actionId === "restore")
            launcherWin.restoreAll(info)
        else if (actionId === "closeall")
            launcherWin.closeAll(info)
        else if (actionId === "remove")
            LauncherBarService.removeAppAt(launcherWin.launcherId, idx)
    }

    // ===== Dock-parity hiding (Always shown / Auto-hide / Smart hide) =====
    readonly property bool editing: launcherWin.screen !== null && EditMode.editing(launcherWin.screen.name)
    readonly property bool autoHideOn: launcherWin.hideMode !== "off" && !launcherWin.reserveSpace
    readonly property bool smartOn: launcherWin.hideMode === "smart" && !launcherWin.reserveSpace

    property string holdKey: ""
    onSmartOnChanged: {
        if (launcherWin.holdKey !== "")
            DockService.hold(launcherWin.holdKey, launcherWin.smartOn)
    }

    property bool peeked: false
    Timer {
        id: peekTimer
        interval: 2200
        onTriggered: launcherWin.peeked = false
    }
    function peek() {
        launcherWin.peeked = true
        peekTimer.restart()
    }

    readonly property var smartRect: {
        const s = launcherWin.screen
        if (!s)
            return { x: 0, y: 0, w: 0, h: 0 }
        const sc = launcherWin.uiScale
        const bx = Math.round(launcherWin.baseX * sc)
        const by = Math.round(launcherWin.baseY * sc)
        const bw = Math.ceil(launcherWin.pillW * sc)
        const bh = Math.ceil(launcherWin.pillH * sc)
        const pad = Math.round(launcherWin.edgeMargin * sc) + 4
        if (launcherWin.position === "left")
            return { x: 0, y: by, w: bw + pad, h: bh }
        if (launcherWin.position === "right")
            return { x: Math.max(0, s.width - bw - pad), y: by, w: bw + pad, h: bh }
        if (launcherWin.position === "top")
            return { x: bx, y: 0, w: bw, h: bh + pad }
        return { x: bx, y: Math.max(0, s.height - bh - pad), w: bw, h: bh + pad }
    }
    readonly property bool smartCovered: launcherWin.smartOn && launcherWin.screen
        ? DockService.covers(launcherWin.screen.name, launcherWin.smartRect) : false
    readonly property bool wantsHidden: launcherWin.hideMode === "auto" || launcherWin.smartCovered

    property bool edgeRevealed: false
    Timer {
        id: edgeRevealTimer
        interval: Math.max(1, launcherWin.hideHoverDelayMs)
        onTriggered: {
            if (edgeHover.hovered)
                launcherWin.edgeRevealed = true
        }
    }

    Connections {
        target: edgeHover
        function onHoveredChanged() {
            if (edgeHover.hovered) {
                if (!launcherWin.tucked || launcherWin.hideHoverDelayMs <= 0) {
                    edgeRevealTimer.stop()
                    launcherWin.edgeRevealed = true
                } else {
                    edgeRevealTimer.restart()
                }
            } else {
                edgeRevealTimer.stop()
                launcherWin.edgeRevealed = false
            }
        }
    }

    Timer {
        id: hideGrace
        interval: launcherWin.hideDelayMs
    }
    readonly property bool anyHover: stripHover.hovered || launcherWin.edgeRevealed || anchorMenu.hovered || appMenu.hovered
    onAnyHoverChanged: {
        if (!launcherWin.anyHover && launcherWin.autoHideOn)
            hideGrace.restart()
    }

    readonly property bool attachedHoverActive: launcherWin.snappedToClip
        && (launcherWin.anyHover || launcherWin.barPointerInside
            || launcherWin.anchorMenuOpen || launcherWin.appMenuOpen
            || launcherWin.mediaCardVisible
            || launcherWin.dragging || launcherWin.externalDragOver
            || launcherWin.pickingHere || launcherWin.editing)

    function syncAttachedHover() {
        if (launcherWin.screenName !== "")
            ClipService.setAttachedHover(launcherWin.screenName, launcherWin.launcherId, launcherWin.attachedHoverActive)
    }

    onAttachedHoverActiveChanged: launcherWin.syncAttachedHover()

    readonly property bool revealed: !launcherWin.autoHideOn
        || !launcherWin.wantsHidden
        || launcherWin.editing
        || launcherWin.peeked
        || launcherWin.pickingHere
        || launcherWin.dragging
        || launcherWin.externalDragOver
        || AppDragService.active
        || dropArea.containsDrag
        || hotDrop.containsDrag
        || launcherWin.anyHover
        || (launcherWin.snappedToClip && launcherWin.liveClip.revealed)
        || hideGrace.running
        || launcherWin.anchorMenuOpen
        || launcherWin.appMenuOpen
        || launcherWin.mediaCardVisible

    property bool animReady: false
    Timer {
        interval: 450
        running: launcherWin.visible && !launcherWin.animReady
        onTriggered: launcherWin.animReady = true
    }

    property real hideSlide: launcherWin.revealed ? 0 : 1
    Behavior on hideSlide {
        enabled: launcherWin.animReady
        NumberAnimation {
            duration: 220
            easing.type: launcherWin.revealed ? Easing.OutCubic : Easing.InCubic
        }
    }
    readonly property bool tucked: launcherWin.autoHideOn && !launcherWin.revealed && launcherWin.hideSlide > 0.95

    // Coupled Never-hide hover fade when snapped to a Clip.
    readonly property bool idleFaded: launcherWin.snappedToClip
        && !launcherWin.editing
        && !launcherWin.attachedHoverActive
        && launcherWin.liveClip.idleFaded === true
    readonly property real idleTargetOpacity: launcherWin.idleFaded
        ? launcherWin.liveClip.idleTargetOpacity
        : 1.0

    // ===== geometry =====
    readonly property int appCount: launcherWin.apps.length
    readonly property bool hasInsertGap: (launcherWin.externalDragOver || dropArea.containsDrag)
        && launcherWin.externalInsertIdx >= 0 && !launcherWin.locked
    readonly property int visualAppSlots: launcherWin.appCount + (launcherWin.hasInsertGap ? 1 : 0)

    readonly property real appBlockLength: launcherWin.visualAppSlots > 0
        ? (launcherWin.visualAppSlots * launcherWin.keySize + (launcherWin.visualAppSlots - 1) * launcherWin.iconGap)
        : 0
    readonly property real actionBlockLength: launcherWin.actionSlotVisible
        ? (launcherWin.keySize + (launcherWin.visualAppSlots > 0 ? launcherWin.iconGap : 0))
        : 0
    readonly property bool hasAnySlots: !launcherWin.iconsHidden && (launcherWin.visualAppSlots > 0 || launcherWin.actionSlotVisible)

    readonly property real naturalLength: launcherWin.hasAnySlots
        ? (launcherWin.anchorLength + launcherWin.anchorGap + launcherWin.actionBlockLength + launcherWin.appBlockLength + launcherWin.padEnd)
        : (launcherWin.snappedToClip ? launcherWin.anchorLength : (launcherWin.anchorLength + 6))
    readonly property bool stretchEdge: !launcherWin.snappedToClip && launcherWin.fullBar && launcherWin.parallel
    readonly property real pillLength: launcherWin.stretchEdge
        ? (launcherWin.edgeVertical ? launcherWin.screenH : launcherWin.screenW)
        : launcherWin.naturalLength

    readonly property real pillW: launcherWin.vertical ? launcherWin.pillThickness : launcherWin.pillLength
    readonly property real pillH: launcherWin.vertical ? launcherWin.pillLength : launcherWin.pillThickness

    // Saved offset along the docked edge, converted to current uiScale.
    readonly property real scaledEdgeOffset: {
        if (!launcherWin.rec || launcherWin.rec.edgeOffset < 0)
            return -1
        if (launcherWin.rec.scale > 0 && launcherWin.uiScale > 0)
            return launcherWin.rec.edgeOffset * (launcherWin.rec.scale / launcherWin.uiScale)
        return launcherWin.rec.edgeOffset
    }
    readonly property real edgeLen: launcherWin.edgeVertical ? launcherWin.screenH : launcherWin.screenW
    readonly property real alongEdgeSpan: launcherWin.edgeVertical ? launcherWin.pillH : launcherWin.pillW
    readonly property real clampedEdgeOffset: {
        if (launcherWin.stretchEdge)
            return 0
        if (launcherWin.scaledEdgeOffset < 0)
            return LBM.clampEdgeOffset(-1, launcherWin.alongEdgeSpan, launcherWin.edgeLen)
        const startOff = launcherWin.pinFarEdge
            ? (launcherWin.scaledEdgeOffset - launcherWin.alongEdgeSpan)
            : launcherWin.scaledEdgeOffset
        return LBM.clampEdgeOffset(startOff, launcherWin.alongEdgeSpan, launcherWin.edgeLen)
    }

    readonly property real edgeFixedX: launcherWin.position === "left"
        ? launcherWin.edgeMargin
        : (launcherWin.position === "right" ? launcherWin.screenW - launcherWin.pillW - launcherWin.edgeMargin : 0)
    readonly property real edgeFixedY: launcherWin.position === "top"
        ? launcherWin.edgeMargin
        : (launcherWin.position === "bottom" ? launcherWin.screenH - launcherWin.pillH - launcherWin.edgeMargin : 0)

    readonly property var snappedOrigin: launcherWin.snapGeo
        ? LBM.clipSnappedOrigin(launcherWin.snapGeo, launcherWin.pillW, launcherWin.pillH)
        : null

    readonly property real baseX: launcherWin.snappedOrigin
        ? launcherWin.snappedOrigin.x
        : (launcherWin.edgeVertical ? launcherWin.edgeFixedX : launcherWin.clampedEdgeOffset)
    readonly property real baseY: launcherWin.snappedOrigin
        ? launcherWin.snappedOrigin.y
        : (launcherWin.edgeVertical ? launcherWin.clampedEdgeOffset : launcherWin.edgeFixedY)

    // Live animated dimensions & far-edge-anchored origin so shrinking/unshrinking
    // keeps the Anchor Strip glued to its docked edge and expands icons outward from it.
    readonly property real livePillLen: launcherWin.vertical ? pillBox.height : pillBox.width
    readonly property bool sizeAnimating: Math.abs(launcherWin.livePillLen - launcherWin.pillLength) > 0.5
    readonly property real liveAlongEdgeSpan: launcherWin.edgeVertical ? pillBox.height : pillBox.width
    readonly property real liveClampedEdgeOffset: {
        if (launcherWin.stretchEdge)
            return 0
        if (launcherWin.scaledEdgeOffset < 0)
            return LBM.clampEdgeOffset(-1, launcherWin.liveAlongEdgeSpan, launcherWin.edgeLen)
        const startOff = launcherWin.pinFarEdge
            ? (launcherWin.scaledEdgeOffset - launcherWin.liveAlongEdgeSpan)
            : launcherWin.scaledEdgeOffset
        return LBM.clampEdgeOffset(startOff, launcherWin.liveAlongEdgeSpan, launcherWin.edgeLen)
    }
    readonly property real liveEdgeFixedX: launcherWin.position === "left"
        ? launcherWin.edgeMargin
        : (launcherWin.position === "right" ? launcherWin.screenW - pillBox.width - launcherWin.edgeMargin : 0)
    readonly property real liveEdgeFixedY: launcherWin.position === "top"
        ? launcherWin.edgeMargin
        : (launcherWin.position === "bottom" ? launcherWin.screenH - pillBox.height - launcherWin.edgeMargin : 0)
    readonly property var liveSnappedOrigin: launcherWin.snapGeo
        ? LBM.clipSnappedOrigin(launcherWin.snapGeo, pillBox.width, pillBox.height)
        : null
    readonly property real liveBaseX: launcherWin.liveSnappedOrigin
        ? launcherWin.liveSnappedOrigin.x
        : (launcherWin.edgeVertical ? launcherWin.liveEdgeFixedX : launcherWin.liveClampedEdgeOffset)
    readonly property real liveBaseY: launcherWin.liveSnappedOrigin
        ? launcherWin.liveSnappedOrigin.y
        : (launcherWin.edgeVertical ? launcherWin.liveClampedEdgeOffset : launcherWin.liveEdgeFixedY)

    readonly property real slideDist: (launcherWin.edgeVertical ? launcherWin.pillW : launcherWin.pillH) + launcherWin.edgeMargin + 12
    readonly property real slideDx: launcherWin.position === "left" ? -launcherWin.slideDist * launcherWin.hideSlide
        : (launcherWin.position === "right" ? launcherWin.slideDist * launcherWin.hideSlide : 0)
    readonly property real slideDy: launcherWin.position === "top" ? -launcherWin.slideDist * launcherWin.hideSlide
        : (launcherWin.position === "bottom" ? launcherWin.slideDist * launcherWin.hideSlide : 0)

    // Where slots start inside `pillBox` measured inward from the Anchor Strip:
    // - Drag-to-remove "X" opens right beside the Anchor Strip (where the user holds the dragged icon).
    // - Hover-revealed "+" opens at the far end of the icon list so existing icons never shift.
    readonly property real appRowStartOffset: launcherWin.anchorLength + launcherWin.anchorGap
        + (launcherWin.actionSlotIsRemove ? launcherWin.actionBlockLength : 0)
    readonly property real actionStartOffset: launcherWin.actionSlotIsRemove
        ? (launcherWin.anchorLength + launcherWin.anchorGap)
        : (launcherWin.appRowStartOffset + (launcherWin.visualAppSlots > 0 ? (launcherWin.appBlockLength + launcherWin.iconGap) : 0))

    function axisCoord(distFromAnchor, itemLen) {
        return launcherWin.anchorAtEnd
            ? (launcherWin.pillLength - distFromAnchor - itemLen)
            : distFromAnchor
    }

    function liveAxisCoord(distFromAnchor, itemLen) {
        return launcherWin.anchorAtEnd
            ? (launcherWin.livePillLen - distFromAnchor - itemLen)
            : distFromAnchor
    }

    function distFromAnchor(along) {
        return launcherWin.anchorAtEnd ? (launcherWin.pillLength - along) : along
    }

    function slotOffset(visualSlot) {
        return launcherWin.appRowStartOffset + visualSlot * (launcherWin.keySize + launcherWin.iconGap)
    }

    function visualSlotForIndex(i) {
        let slot = i
        if (launcherWin.dragging && launcherWin.dragIdx >= 0 && !launcherWin.dragRemove) {
            const from = launcherWin.dragIdx
            const to = launcherWin.dragTarget
            if (i === from)
                slot = to
            else if (from < to && i > from && i <= to)
                slot = i - 1
            else if (to < from && i >= to && i < from)
                slot = i + 1
        } else if (launcherWin.hasInsertGap && i >= launcherWin.externalInsertIdx) {
            slot = i + 1
        }
        return slot
    }

    function indexFromAlong(along) {
        const n = launcherWin.appCount
        if (n <= 0)
            return 0
        const d = launcherWin.distFromAnchor(along)
        for (let i = 0; i < n; i++) {
            const center = launcherWin.appRowStartOffset + i * (launcherWin.keySize + launcherWin.iconGap) + launcherWin.keySize / 2
            if (d < center)
                return i
        }
        return n
    }

    // Called by AppDragService during a drag from Dock or Cyberdeck Apps.
    function testAppDrag(screenX, screenY) {
        if (!launcherWin.rec)
            return { hit: false, index: -1, launcherId: launcherWin.launcherId, locked: false }
        const dx = screenX / launcherWin.uiScale
        const dy = screenY / launcherWin.uiScale
        const margin = 44
        const hitX = dx >= (launcherWin.baseX - margin) && dx <= (launcherWin.baseX + launcherWin.pillW + margin)
        const hitY = dy >= (launcherWin.baseY - margin) && dy <= (launcherWin.baseY + launcherWin.pillH + margin)
        if (hitX && hitY) {
            if (launcherWin.locked) {
                launcherWin.externalDragOver = false
                launcherWin.externalInsertIdx = -1
                return { hit: true, index: -1, launcherId: launcherWin.launcherId, locked: true }
            }
            const along = launcherWin.vertical ? (dy - launcherWin.baseY) : (dx - launcherWin.baseX)
            const idx = launcherWin.indexFromAlong(along)
            launcherWin.externalDragOver = true
            launcherWin.externalInsertIdx = idx
            return { hit: true, index: idx, launcherId: launcherWin.launcherId, locked: false }
        }
        launcherWin.externalDragOver = false
        launcherWin.externalInsertIdx = -1
        return { hit: false, index: -1, launcherId: launcherWin.launcherId, locked: false }
    }

    function clearExternalDrag() {
        launcherWin.externalDragOver = false
        launcherWin.externalInsertIdx = -1
    }

    // ===== internal drag helpers (reorder & hold on Anchor Strip for hover delay -> X to remove) =====
    function startDrag(idx, along) {
        if (launcherWin.locked)
            return
        launcherWin.dragging = true
        launcherWin.dragIdx = idx
        launcherWin.dragTarget = idx
        launcherWin.dragAlong = along
        launcherWin.dragOverAnchor = false
        launcherWin.dragRemoveReady = false
    }

    function moveDrag(along) {
        if (!launcherWin.dragging)
            return
        launcherWin.dragAlong = along
        const dFromAnchor = launcherWin.distFromAnchor(along)
        // Holding over the Anchor Strip charges for `addHoverDelayMs` before opening the "X" delete target.
        const overThreshold = launcherWin.dragRemoveReady
            ? (launcherWin.actionStartOffset + launcherWin.keySize + 12)
            : (launcherWin.anchorLength + launcherWin.anchorGap + launcherWin.keySize * 0.35)
        launcherWin.dragOverAnchor = (dFromAnchor <= overThreshold)
        if (launcherWin.dragRemoveReady)
            return
        const n = launcherWin.appCount
        let best = launcherWin.dragIdx
        let bestDist = 1e9
        for (let i = 0; i < n; i++) {
            const center = launcherWin.appRowStartOffset + i * (launcherWin.keySize + launcherWin.iconGap) + launcherWin.keySize / 2
            const d = Math.abs(dFromAnchor - center)
            if (d < bestDist) {
                bestDist = d
                best = i
            }
        }
        launcherWin.dragTarget = best
    }

    function endDrag() {
        if (!launcherWin.dragging)
            return
        const from = launcherWin.dragIdx
        const to = launcherWin.dragTarget
        const remove = launcherWin.dragRemoveReady
        launcherWin.dragging = false
        launcherWin.dragIdx = -1
        launcherWin.dragTarget = -1
        launcherWin.dragOverAnchor = false
        launcherWin.dragRemoveReady = false
        if (remove)
            LauncherBarService.removeAppAt(launcherWin.launcherId, from)
        else if (from >= 0 && to >= 0 && from !== to)
            LauncherBarService.moveApp(launcherWin.launcherId, from, to)
    }

    function commitEdgeMove() {
        if (!launcherWin.rec || launcherWin.stretchEdge)
            return
        const base = launcherWin.edgeVertical ? pillBox.y : pillBox.x
        const span = launcherWin.edgeVertical ? pillBox.height : pillBox.width
        const off = Math.round(launcherWin.pinFarEdge ? (base + span) : base)
        LauncherBarService.updateLauncher(launcherWin.launcherId, {
            edgeOffset: off,
            scale: launcherWin.uiScale,
            screen: launcherWin.screen ? launcherWin.screen.name : launcherWin.rec.screen
        }, true)
    }

    function setGrowReverse(rev) {
        if (!launcherWin.rec)
            return
        const nextRev = rev === true
        const patch = { growReverse: nextRev }
        if (launcherWin.parallel && launcherWin.rec.edgeOffset >= 0) {
            const base = launcherWin.edgeVertical ? pillBox.y : pillBox.x
            const span = launcherWin.edgeVertical ? pillBox.height : pillBox.width
            patch.edgeOffset = Math.round(nextRev ? (base + span) : base)
            patch.scale = launcherWin.uiScale
        }
        LauncherBarService.updateLauncher(launcherWin.launcherId, patch, true)
    }

    // ===== Edit Desktop Break-Loose Free-Drag & Clip Snap State =====
    property bool editDragging: false
    property bool freeDragging: false
    property var pendingClipSnap: null
    property real dragOriginX: 0
    property real dragOriginY: 0

    function beginEditDrag() {
        launcherWin.editDragging = true
        launcherWin.freeDragging = false
        launcherWin.pendingClipSnap = null
        launcherWin.dragOriginX = pillBox.x
        launcherWin.dragOriginY = pillBox.y
        pillBox.resetCornerPull()
        pillBox.breakPullX = 0
        pillBox.breakPullY = 0
    }

    function updateClipSnapCandidate() {
        if (!ClipService.active || !launcherWin.liveClip) {
            launcherWin.pendingClipSnap = null
            return
        }
        const cx = pillBox.x + pillBox.width / 2
        const cy = pillBox.y + pillBox.height / 2
        const ax = pillBox.x + anchorStrip.x + anchorStrip.width / 2
        const ay = pillBox.y + anchorStrip.y + anchorStrip.height / 2
        let cand = LBM.detectClipSnap(ax, ay, launcherWin.liveClip, launcherWin.screenW, launcherWin.screenH)
        if (!cand)
            cand = LBM.detectClipSnap(cx, cy, launcherWin.liveClip, launcherWin.screenW, launcherWin.screenH)
        if (cand && LauncherBarService.hasAttachedLauncher(launcherWin.screenName, cand.edge, launcherWin.launcherId))
            cand = null
        launcherWin.pendingClipSnap = cand
    }

    function finishEditDrag() {
        if (!launcherWin.editDragging)
            return
        const wasFree = launcherWin.freeDragging
        const snapCand = launcherWin.pendingClipSnap
        launcherWin.editDragging = false
        launcherWin.freeDragging = false
        launcherWin.pendingClipSnap = null
        pillBox.resetCornerPull()
        pillBox.breakPullX = 0
        pillBox.breakPullY = 0

        if (snapCand && ClipService.active) {
            LauncherBarService.snapToClip(launcherWin.launcherId, launcherWin.screenName, snapCand.edge)
            Qt.callLater(() => launcherWin.syncPillPosition())
            return
        }

        if (wasFree) {
            const cx = pillBox.x + pillBox.width / 2
            const cy = pillBox.y + pillBox.height / 2
            const edge = LBM.nearestEdge(cx, cy, launcherWin.screenW, launcherWin.screenH)
            const edgePatch = {
                position: edge.position,
                orientation: edge.orientation,
                growReverse: false,
                edgeOffset: edge.edgeOffset,
                scale: launcherWin.uiScale,
                screen: launcherWin.screenName !== "" ? launcherWin.screenName : (launcherWin.rec ? launcherWin.rec.screen : "")
            }
            if (launcherWin.clipAttached)
                LauncherBarService.detachFromClip(launcherWin.launcherId, edgePatch)
            else
                LauncherBarService.updateLauncher(launcherWin.launcherId, edgePatch, true)
            Qt.callLater(() => launcherWin.syncPillPosition())
            return
        }

        if (launcherWin.snappedToClip) {
            launcherWin.syncPillPosition()
            return
        }

        launcherWin.commitEdgeMove()
    }

    // Sync pillBox position with liveBaseX/liveBaseY when not being dragged in Edit Desktop.
    function syncPillPosition() {
        if (chrome.gripped || deskDrag.drag.active || launcherWin.editDragging)
            return
        pillBox.x = launcherWin.liveBaseX + launcherWin.slideDx
        pillBox.y = launcherWin.liveBaseY + launcherWin.slideDy
    }

    onLiveBaseXChanged: launcherWin.syncPillPosition()
    onLiveBaseYChanged: launcherWin.syncPillPosition()
    onSlideDxChanged: launcherWin.syncPillPosition()
    onSlideDyChanged: launcherWin.syncPillPosition()

    Component.onCompleted: {
        launcherWin.holdKey = DockService.newHoldKey("launcher-" + launcherWin.launcherId)
        DockService.hold(launcherWin.holdKey, launcherWin.smartOn)
        AppDragService.registerTarget(launcherWin)
        launcherWin.syncPillPosition()
        launcherWin.updateAutoShrink()
        launcherWin.syncAttachedHover()
    }
    Component.onDestruction: {
        if (launcherWin.holdKey !== "")
            DockService.hold(launcherWin.holdKey, false)
        if (launcherWin.screenName !== "")
            ClipService.setAttachedHover(launcherWin.screenName, launcherWin.launcherId, false)
        AppDragService.unregisterTarget(launcherWin)
    }

    // ===== Layer-shell configuration (Dock-parity) =====
    visible: launcherWin.rec !== null && LauncherBarService.loaded
        && (LauncherBarService.shown || EditMode.active)

    // Anchor 3 edges matching the docked side so Wayland `exclusiveZone` works natively,
    // while keeping full-screen dimensions so EditStage & popup coordinates stay in screen space.
    anchors {
        left: launcherWin.position !== "right"
        right: launcherWin.position !== "left"
        top: launcherWin.edgeVertical || launcherWin.position === "top"
        bottom: launcherWin.edgeVertical || launcherWin.position === "bottom"
    }
    implicitWidth: launcherWin.edgeVertical ? launcherWin.fullW : 0
    implicitHeight: launcherWin.edgeVertical ? 0 : launcherWin.fullH

    WlrLayershell.namespace: "sekaipop-launcherbar"
    WlrLayershell.layer: (launcherWin.alwaysOnTop || launcherWin.autoHideOn || launcherWin.reserveSpace
        || launcherWin.editing || launcherWin.anchorMenuOpen || launcherWin.appMenuOpen || AppDragService.active)
        ? WlrLayer.Top : WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: (launcherWin.reserveSpace && !launcherWin.editing)
        ? ExclusionMode.Normal : ExclusionMode.Ignore
    Binding {
        target: launcherWin
        property: "exclusiveZone"
        value: Math.max(1, Math.round(((launcherWin.edgeVertical ? launcherWin.pillW : launcherWin.pillH) + (launcherWin.stretchEdge ? 0 : 8)) * launcherWin.uiScale))
        when: launcherWin.reserveSpace && !launcherWin.editing
        restoreMode: Binding.RestoreNone
    }
    color: "transparent"

    // Input mask: pill (+ EditChrome margin when editing), full screen during free-drag, hot edge while hidden, and open popups.
    Item {
        id: pillMask
        readonly property real m: stage.editing ? 48 : 8
        readonly property real k: launcherWin.uiScale * stage.scale
        x: launcherWin.editDragging ? 0 : (launcherWin.tucked ? 0 : Math.max(0, Math.round(stage.x + (pillBox.x - m) * k)))
        y: launcherWin.editDragging ? 0 : (launcherWin.tucked ? 0 : Math.max(0, Math.round(stage.y + (pillBox.y - m) * k)))
        width: launcherWin.editDragging ? launcherWin.fullW : (launcherWin.tucked ? 0 : Math.max(1, Math.ceil((pillBox.width + m * 2) * k)))
        height: launcherWin.editDragging ? launcherWin.fullH : (launcherWin.tucked ? 0 : Math.max(1, Math.ceil((pillBox.height + m * 2) * k)))
    }

    Item {
        id: hotMask
        readonly property real d: Math.round(8 * launcherWin.uiScale)
        x: !launcherWin.tucked ? 0 : (launcherWin.position === "right" ? launcherWin.fullW - d : (launcherWin.edgeVertical ? 0 : Math.max(0, Math.round(launcherWin.baseX * launcherWin.uiScale))))
        y: !launcherWin.tucked ? 0 : (launcherWin.position === "bottom" ? launcherWin.fullH - d : (!launcherWin.edgeVertical ? 0 : Math.max(0, Math.round(launcherWin.baseY * launcherWin.uiScale))))
        width: !launcherWin.tucked ? 0 : (launcherWin.edgeVertical ? d : Math.max(40, Math.round(launcherWin.pillW * launcherWin.uiScale)))
        height: !launcherWin.tucked ? 0 : (launcherWin.edgeVertical ? Math.max(40, Math.round(launcherWin.pillH * launcherWin.uiScale)) : d)
    }

    Item {
        id: anchorMenuMask
        x: anchorMenu.visible ? Math.max(0, Math.round(anchorMenu.maskX * launcherWin.uiScale)) : 0
        y: anchorMenu.visible ? Math.max(0, Math.round(anchorMenu.maskY * launcherWin.uiScale)) : 0
        width: anchorMenu.visible ? Math.max(0, Math.ceil(anchorMenu.maskW * launcherWin.uiScale)) : 0
        height: anchorMenu.visible ? Math.max(0, Math.ceil(anchorMenu.maskH * launcherWin.uiScale)) : 0
    }

    Item {
        id: appMenuMask
        x: appMenu.visible ? Math.max(0, Math.round(appMenu.maskX * launcherWin.uiScale)) : 0
        y: appMenu.visible ? Math.max(0, Math.round(appMenu.maskY * launcherWin.uiScale)) : 0
        width: appMenu.visible ? Math.max(0, Math.ceil(appMenu.maskW * launcherWin.uiScale)) : 0
        height: appMenu.visible ? Math.max(0, Math.ceil(appMenu.maskH * launcherWin.uiScale)) : 0
    }

    Item {
        id: mediaCardMask
        x: mediaCard.visible ? Math.max(0, Math.round(mediaCard.maskX * launcherWin.uiScale)) : 0
        y: mediaCard.visible ? Math.max(0, Math.round(mediaCard.maskY * launcherWin.uiScale)) : 0
        width: mediaCard.visible ? Math.max(0, Math.ceil(mediaCard.maskW * launcherWin.uiScale)) : 0
        height: mediaCard.visible ? Math.max(0, Math.ceil(mediaCard.maskH * launcherWin.uiScale)) : 0
    }

    Item {
        id: alignToolbarMask
        readonly property real k: launcherWin.uiScale * stage.scale
        x: alignToolbar.visible ? Math.max(0, Math.round(stage.x + alignToolbar.x * k)) : 0
        y: alignToolbar.visible ? Math.max(0, Math.round(stage.y + alignToolbar.y * k)) : 0
        width: alignToolbar.visible ? Math.max(0, Math.ceil(alignToolbar.width * k)) : 0
        height: alignToolbar.visible ? Math.max(0, Math.ceil(alignToolbar.height * k)) : 0
    }

    Item { id: fallbackHole; width: 1; height: 1 }

    mask: Region {
        item: fallbackHole
        regions: [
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
        screenObj: launcherWin.screen
        uiScale: launcherWin.uiScale

        ScaleHost {
            anchors.fill: parent
            factor: launcherWin.uiScale

            // Hot-edge hover & drop sensor for Auto-hide / Smart hide mode.
            Item {
                id: hotEdgeSensor
                x: launcherWin.position === "right" ? launcherWin.screenW - 8
                    : (launcherWin.edgeVertical ? 0 : launcherWin.baseX)
                y: launcherWin.position === "bottom" ? launcherWin.screenH - 8
                    : (!launcherWin.edgeVertical ? 0 : launcherWin.baseY)
                width: launcherWin.edgeVertical ? 8 : Math.max(40, launcherWin.pillW)
                height: launcherWin.edgeVertical ? Math.max(40, launcherWin.pillH) : 8

                HoverHandler { id: edgeHover }
                DropArea { id: hotDrop; anchors.fill: parent }
            }

            // Live cyan snap preview ghost shown on the Clip's free non-icon edge while dragging near a Clip.
            Item {
                id: clipSnapGhost
                z: 28
                readonly property var snap: launcherWin.pendingClipSnap
                visible: launcherWin.editing && snap !== null
                readonly property bool ghostVert: snap ? snap.orientation === "vertical" : false
                readonly property real ghostThick: snap ? snap.pillThickness : launcherWin.pillThickness
                readonly property real ghostLen: Math.max(ghostThick * 1.4, launcherWin.naturalLength)
                readonly property real ghostW: ghostVert ? ghostThick : ghostLen
                readonly property real ghostH: ghostVert ? ghostLen : ghostThick
                readonly property var ghostPos: snap ? LBM.clipSnappedOrigin(snap, ghostW, ghostH) : ({ x: 0, y: 0 })
                x: ghostPos.x
                y: ghostPos.y
                width: ghostW
                height: ghostH

                CyberBox {
                    anchors.fill: parent
                    cutTR: 10
                    cutBL: 8
                    fillColor: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24)
                    borderWidth: 2.5
                    borderColor: mt.accentCyan
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: snapGhostLabel.implicitWidth + 14
                    height: 22
                    radius: 4
                    color: mt.hudSurface
                    border.width: 1.5
                    border.color: mt.accentCyan

                    Text {
                        id: snapGhostLabel
                        anchors.centerIn: parent
                        text: "SNAP TO CLIP"
                        color: mt.accentCyan
                        font.family: mt.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Black
                        font.letterSpacing: 0.9
                    }
                }
            }

            // Main Launcher Bar container (docked to its edge; glides along edge, breaks loose to free-drag, and snaps to Clip or corners in Edit Desktop).
            Item {
                id: pillBox
                z: launcherWin.freeDragging ? 35 : 10
                width: launcherWin.pillW
                height: launcherWin.pillH
                opacity: launcherWin.idleTargetOpacity
                layer.enabled: pillBox.opacity < 0.999
                layer.smooth: true

                Behavior on opacity {
                    enabled: launcherWin.animReady
                    NumberAnimation {
                        duration: launcherWin.idleFaded ? 420 : 0
                        easing.type: Easing.OutCubic
                    }
                }

                // Keep pill snapped to its docked edge while dragged in Edit Desktop,
                // accumulating inward corner/break-loose pull so dragging around a corner
                // snaps smoothly to the adjacent edge, or pulling inward breaks loose to
                // drag directly onto a Workspace Clip.
                property bool clamping: false
                property real cornerPullX: 0
                property real cornerPullY: 0
                property real breakPullX: 0
                property real breakPullY: 0

                Timer {
                    id: cornerSnapCooldown
                    interval: 250
                }

                function resetCornerPull() {
                    pillBox.cornerPullX = 0
                    pillBox.cornerPullY = 0
                }

                function clampAndCheckCorner() {
                    if (pillBox.clamping)
                        return
                    if (!(chrome.gripped || deskDrag.drag.active))
                        return
                    if (!launcherWin.editDragging)
                        launcherWin.beginEditDrag()
                    pillBox.clamping = true
                    const rawX = pillBox.x
                    const rawY = pillBox.y

                    if (launcherWin.snappedToClip && !launcherWin.freeDragging) {
                        if (LBM.shouldDetachFromClip(rawX, rawY, launcherWin.dragOriginX, launcherWin.dragOriginY)) {
                            launcherWin.freeDragging = true
                            pillBox.x = LBM.clamp(rawX, 0, Math.max(0, launcherWin.screenW - pillBox.width))
                            pillBox.y = LBM.clamp(rawY, 0, Math.max(0, launcherWin.screenH - pillBox.height))
                        } else {
                            pillBox.x = launcherWin.dragOriginX
                            pillBox.y = launcherWin.dragOriginY
                        }
                    } else if (!launcherWin.freeDragging) {
                        if (launcherWin.edgeVertical) {
                            const clampedY = LBM.clamp(rawY, 0, Math.max(0, launcherWin.screenH - pillBox.height))
                            const dx = rawX - launcherWin.edgeFixedX
                            pillBox.breakPullX += dx
                            if (launcherWin.position === "left" && pillBox.breakPullX < 0)
                                pillBox.breakPullX = 0
                            if (launcherWin.position === "right" && pillBox.breakPullX > 0)
                                pillBox.breakPullX = 0

                            const nearCornerY = clampedY <= 48 || (clampedY + pillBox.height) >= (launcherWin.screenH - 48)
                            if (nearCornerY && !cornerSnapCooldown.running)
                                pillBox.cornerPullX += dx
                            else
                                pillBox.cornerPullX = 0

                            if (!nearCornerY && LBM.shouldBreakLoose(launcherWin.position, launcherWin.edgeFixedX + pillBox.breakPullX, rawY, launcherWin.edgeFixedX, launcherWin.edgeFixedY)) {
                                launcherWin.freeDragging = true
                                pillBox.x = LBM.clamp(launcherWin.edgeFixedX + pillBox.breakPullX, 0, Math.max(0, launcherWin.screenW - pillBox.width))
                                pillBox.y = clampedY
                            } else {
                                pillBox.x = launcherWin.edgeFixedX
                                pillBox.y = clampedY
                            }
                        } else {
                            const clampedX = LBM.clamp(rawX, 0, Math.max(0, launcherWin.screenW - pillBox.width))
                            const dy = rawY - launcherWin.edgeFixedY
                            pillBox.breakPullY += dy
                            if (launcherWin.position === "top" && pillBox.breakPullY < 0)
                                pillBox.breakPullY = 0
                            if (launcherWin.position === "bottom" && pillBox.breakPullY > 0)
                                pillBox.breakPullY = 0

                            const nearCornerX = clampedX <= 48 || (clampedX + pillBox.width) >= (launcherWin.screenW - 48)
                            if (nearCornerX && !cornerSnapCooldown.running)
                                pillBox.cornerPullY += dy
                            else
                                pillBox.cornerPullY = 0

                            if (!nearCornerX && LBM.shouldBreakLoose(launcherWin.position, rawX, launcherWin.edgeFixedY + pillBox.breakPullY, launcherWin.edgeFixedX, launcherWin.edgeFixedY)) {
                                launcherWin.freeDragging = true
                                pillBox.x = clampedX
                                pillBox.y = LBM.clamp(launcherWin.edgeFixedY + pillBox.breakPullY, 0, Math.max(0, launcherWin.screenH - pillBox.height))
                            } else {
                                pillBox.x = clampedX
                                pillBox.y = launcherWin.edgeFixedY
                            }
                        }

                        if (!launcherWin.freeDragging && !cornerSnapCooldown.running && !launcherWin.stretchEdge && launcherWin.rec) {
                            const turn = LBM.checkCornerTurn(
                                launcherWin.position,
                                launcherWin.orientation,
                                launcherWin.growReverse,
                                pillBox.x,
                                pillBox.y,
                                pillBox.width,
                                pillBox.height,
                                launcherWin.screenW,
                                launcherWin.screenH,
                                pillBox.cornerPullX,
                                pillBox.cornerPullY
                            )
                            if (turn) {
                                pillBox.resetCornerPull()
                                pillBox.breakPullX = 0
                                pillBox.breakPullY = 0
                                cornerSnapCooldown.restart()
                                LauncherBarService.updateLauncher(launcherWin.launcherId, {
                                    position: turn.position,
                                    orientation: turn.orientation,
                                    growReverse: turn.growReverse,
                                    edgeOffset: turn.edgeOffset,
                                    scale: launcherWin.uiScale,
                                    screen: launcherWin.screen ? launcherWin.screen.name : launcherWin.rec.screen
                                }, true)
                                pillBox.x = launcherWin.baseX + launcherWin.slideDx
                                pillBox.y = launcherWin.baseY + launcherWin.slideDy
                            }
                        }
                    } else {
                        pillBox.x = LBM.clamp(rawX, 0, Math.max(0, launcherWin.screenW - pillBox.width))
                        pillBox.y = LBM.clamp(rawY, 0, Math.max(0, launcherWin.screenH - pillBox.height))
                    }

                    launcherWin.updateClipSnapCandidate()
                    pillBox.clamping = false
                }

                onXChanged: pillBox.clampAndCheckCorner()
                onYChanged: pillBox.clampAndCheckCorner()

                Behavior on width {
                    enabled: !launcherWin.sizing
                    NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    enabled: !launcherWin.sizing
                    NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                }

                HoverHandler { id: stripHover }

                // External Wayland DropArea (.desktop files / executables from a file manager)
                DropArea {
                    id: dropArea
                    anchors.fill: parent
                    onEntered: drag => {
                        if (launcherWin.locked) {
                            drag.accepted = false
                            return
                        }
                        const along = launcherWin.vertical ? drag.y : drag.x
                        launcherWin.externalInsertIdx = launcherWin.indexFromAlong(along)
                    }
                    onPositionChanged: drag => {
                        if (launcherWin.locked)
                            return
                        const along = launcherWin.vertical ? drag.y : drag.x
                        launcherWin.externalInsertIdx = launcherWin.indexFromAlong(along)
                    }
                    onExited: {
                        if (!launcherWin.externalDragOver)
                            launcherWin.externalInsertIdx = -1
                    }
                    onDropped: drop => {
                        if (launcherWin.locked)
                            return
                        const along = launcherWin.vertical ? drop.y : drop.x
                        const idx = launcherWin.indexFromAlong(along)
                        LauncherBarService.addDrop(launcherWin.launcherId, drop, idx)
                        launcherWin.externalInsertIdx = -1
                        drop.accept(Qt.CopyAction)
                    }
                }

                // Background body (standard Pill for Float/Capsule/Classic; transparent dotted smoked glass for Bar mode).
                readonly property real appTraySpan: Math.max(0, launcherWin.livePillLen - launcherWin.anchorLength - launcherWin.anchorGap + 4)
                readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")
                readonly property bool barGlassOn: launcherWin.fullBar && mt.edgy
                readonly property color bodyBaseFill: launcherWin.snappedToClip ? launcherWin.clipBaseFill : mt.hudSurface

                Pill {
                    id: bodyPill
                    anchors.fill: parent
                    visible: !pillBox.barGlassOn && launcherWin.look !== "transparent"
                    capRim: launcherWin.capKeys
                    flat: launcherWin.capKeys
                    cornerRadius: launcherWin.fullBar ? 0 : (mt.edgy ? mt.radiusInner : mt.radiusOuter)
                    ringWidth: launcherWin.capKeys ? mt.capRing : (mt.edgy ? 2 : 5)
                    fillColor: launcherWin.capKeys ? mt.capBody
                        : (mt.edgy ? pillBox.bodyBaseFill : mt.barFill)
                    ringColorTop: launcherWin.dragRemove ? ScrapbookTheme.tapeCoral
                        : ((launcherWin.externalDragOver || dropArea.containsDrag) ? mt.accentCyan
                            : (launcherWin.capKeys ? mt.capRim : (mt.edgy ? mt.hudBorder : mt.ringWhite)))
                    ringColorBottom: ringColorTop
                    shadowDx: launcherWin.fullBar ? 0 : (mt.edgy ? 2 : 0)
                    shadowDy: launcherWin.fullBar ? 0 : mt.shadowOffset
                }

                CyberBox {
                    id: barGlassBody
                    x: launcherWin.vertical ? 0 : launcherWin.liveAxisCoord(launcherWin.anchorLength + launcherWin.anchorGap - 4, pillBox.appTraySpan)
                    y: launcherWin.vertical ? launcherWin.liveAxisCoord(launcherWin.anchorLength + launcherWin.anchorGap - 4, pillBox.appTraySpan) : 0
                    width: launcherWin.vertical ? pillBox.width : pillBox.appTraySpan
                    height: launcherWin.vertical ? pillBox.appTraySpan : pillBox.height
                    visible: pillBox.barGlassOn && launcherWin.look !== "transparent" && !launcherWin.iconsHidden && (launcherWin.hasAnySlots || launcherWin.stretchEdge) && pillBox.appTraySpan > 8
                    cutTR: 10
                    cutBL: 8
                    fillColor: Qt.alpha(pillBox.bodyBaseFill, launcherWin.snappedToClip ? 0.64 : 0.56)
                    borderWidth: 1.5
                    borderColor: launcherWin.dragRemove ? ScrapbookTheme.tapeCoral
                        : ((launcherWin.externalDragOver || dropArea.containsDrag || launcherWin.freeDragging) ? mt.accentCyan
                            : Qt.alpha(mt.hudBorder, 0.85))

                    Image {
                        anchors.fill: parent
                        anchors.margins: 6
                        source: pillBox.hudDotTile
                        fillMode: Image.Tile
                        mipmap: true
                        opacity: 0.34
                    }

                    Rectangle {
                        x: 0
                        y: 0
                        width: launcherWin.vertical ? 14 : 18
                        height: 2
                        color: mt.accentCyan
                        opacity: 0.85
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: launcherWin.vertical ? 14 : 18
                        height: 2
                        color: mt.accentYellow
                        opacity: 0.85
                    }
                }

                // ===== CYBERPUNK ANCHOR STRIP (1/3 of bar thickness at docked/start end) =====
                Item {
                    id: anchorStrip
                    z: 12
                    x: launcherWin.vertical ? 0 : launcherWin.liveAxisCoord(0, launcherWin.anchorLength)
                    y: launcherWin.vertical ? launcherWin.liveAxisCoord(0, launcherWin.anchorLength) : 0
                    width: launcherWin.vertical ? pillBox.width : launcherWin.anchorLength
                    height: launcherWin.vertical ? launcherWin.anchorLength : pillBox.height

                    readonly property color accentCol: (launcherWin.dragRemove || launcherWin.dragChargingRemove)
                        ? ScrapbookTheme.tapeCoral
                        : (launcherWin.locked ? mt.accentYellow
                            : ((launcherWin.anchorHovered || launcherWin.anchorMenuOpen || launcherWin.pickingHere) ? mt.accentCyan : mt.hudBorder))

                    // Cyberpunk metallic anchor cap
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: launcherWin.snappedToClip ? 0 : 2
                        radius: launcherWin.fullBar ? 2 : (mt.edgy ? 4 : 8)
                        color: (launcherWin.dragRemove || launcherWin.dragChargingRemove)
                            ? Qt.rgba(0.95, 0.25, 0.35, launcherWin.dragRemove ? 0.35 : 0.22)
                            : ((launcherWin.anchorHovered || launcherWin.anchorMenuOpen || launcherWin.pickingHere)
                                ? Qt.tint(pillBox.bodyBaseFill, Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24))
                                : Qt.darker(pillBox.bodyBaseFill, launcherWin.snappedToClip ? 1.16 : 1.3))
                        border.width: 2
                        border.color: anchorStrip.accentCol
                        antialiasing: true

                        Behavior on border.color { ColorAnimation { duration: 120 } }
                        Behavior on color { ColorAnimation { duration: 120 } }

                        // Diagonal cyberpunk telemetry stripes across the anchor strip.
                        // Rotated 90° in horizontal launcher mode so the stripes span the
                        // full vertical length of the narrow anchor cap without clipping.
                        CyberStripe {
                            anchors.centerIn: parent
                            width: launcherWin.vertical ? Math.max(8, parent.width - 14) : Math.max(8, parent.height - 14)
                            height: launcherWin.vertical ? Math.max(5, parent.height - 8) : Math.max(5, parent.width - 8)
                            rotation: launcherWin.vertical ? 0 : 90
                            barWidth: 2
                            gap: 2
                            color: Qt.rgba(anchorStrip.accentCol.r, anchorStrip.accentCol.g, anchorStrip.accentCol.b, 0.7)
                        }

                        // Status LED / Lock pip
                        Rectangle {
                            x: launcherWin.vertical
                                ? (parent.width - width) / 2
                                : (launcherWin.anchorAtEnd ? parent.width - width - 3 : 3)
                            y: launcherWin.vertical
                                ? (launcherWin.anchorAtEnd ? parent.height - height - 3 : 3)
                                : (parent.height - height) / 2
                            width: 5
                            height: 5
                            radius: launcherWin.locked ? 1 : 3
                            color: (launcherWin.dragRemove || launcherWin.dragChargingRemove) ? "#ff4060"
                                : (launcherWin.locked ? mt.accentYellow : mt.accentCyan)
                        }

                        // Hover-delay charge bar (cyan while charging "+" or locked hover-open, coral while charging "X")
                        Rectangle {
                            visible: launcherWin.anchorCharge > 0.01
                                && ((!launcherWin.addRevealed && !launcherWin.pickingHere && !launcherWin.dragging && !launcherWin.locked)
                                    || launcherWin.dragChargingRemove
                                    || launcherWin.shrinkHoverCharging)
                            x: launcherWin.vertical ? 2 : (launcherWin.anchorAtEnd ? 1 : parent.width - 4)
                            y: launcherWin.vertical ? (launcherWin.anchorAtEnd ? 1 : parent.height - 4) : 2
                            width: launcherWin.vertical ? (parent.width - 4) * launcherWin.anchorCharge : 3
                            height: launcherWin.vertical ? 3 : (parent.height - 4) * launcherWin.anchorCharge
                            radius: 1
                            color: launcherWin.dragChargingRemove ? "#ff4060" : mt.accentCyan
                        }
                    }

                    // PointerHandler-based hover so sibling BarTip's MouseArea can never swallow hover events.
                    HoverHandler {
                        id: anchorHover
                        enabled: !launcherWin.editing
                    }

                    BarTip {
                        z: -1
                        shown: anchorHover.hovered && !launcherWin.dragging && !launcherWin.anchorMenuOpen && !launcherWin.editing
                        pressed: anchorArea.pressed
                        text: launcherWin.locked
                            ? (launcherWin.collapsed
                                ? "Locked · Click: show icons · Right-click: settings"
                                : "Locked · Click: hide icons · Right-click: settings")
                            : "Anchor · Right-click: settings · Hold: show +"
                        barPosition: launcherWin.position
                    }

                    MouseArea {
                        id: anchorArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !launcherWin.editing
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor

                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                const wasOpen = launcherWin.anchorMenuOpen
                                launcherWin.closePopups()
                                launcherWin.anchorMenuOpen = !wasOpen
                            } else if (mouse.button === Qt.LeftButton && launcherWin.canShrink) {
                                launcherWin.closePopups()
                                launcherWin.setCollapsed(!launcherWin.collapsed)
                            }
                        }
                    }
                }

                // Clip emerging/retreating icons to the live tray bounds only while animating
                // shrink/unshrink so icons emerge cleanly from the Anchor Strip without ever
                // clipping BarTip tooltips or drop-shadows at rest.
                Item {
                    id: trayViewport
                    z: 5
                    anchors.fill: parent
                    clip: launcherWin.sizeAnimating

                // ===== DYNAMIC "+" ADD / "X" REMOVE FIELD (immediately beside Anchor Strip) =====
                Item {
                    id: actionSlot
                    z: 10
                    visible: launcherWin.actionSlotVisible
                    x: launcherWin.vertical ? launcherWin.padAcross : launcherWin.liveAxisCoord(launcherWin.actionStartOffset, launcherWin.keySize)
                    y: launcherWin.vertical ? launcherWin.liveAxisCoord(launcherWin.actionStartOffset, launcherWin.keySize) : launcherWin.padAcross
                    width: launcherWin.keySize
                    height: launcherWin.keySize
                    scale: launcherWin.actionSlotVisible ? (launcherWin.actionSlotIsRemove ? 1.08 : 1.0) : 0.4
                    opacity: launcherWin.actionSlotVisible ? 1.0 : 0.0
                    transformOrigin: Item.Center

                    Behavior on scale {
                        enabled: !launcherWin.iconsHidden
                        NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                    }
                    Behavior on opacity {
                        enabled: !launcherWin.iconsHidden
                        NumberAnimation { duration: 120 }
                    }

                    Pill {
                        anchors.fill: parent
                        flat: launcherWin.capKeys
                        cornerRadius: mt.edgy ? 5 : 12
                        ringWidth: launcherWin.capKeys ? mt.capDotRing : (mt.edgy ? 2 : 5)
                        pressed: actionArea.pressed && !launcherWin.actionSlotIsRemove
                        fillColor: launcherWin.actionSlotIsRemove
                            ? ScrapbookTheme.tapeCoral
                            : ((actionHover.hovered || launcherWin.pickingHere)
                                ? (mt.edgy ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.25) : mt.accentMint)
                                : mt.chipFill)
                        ringColorTop: launcherWin.actionSlotIsRemove
                            ? "#ff3b5c"
                            : ((actionHover.hovered || launcherWin.pickingHere) ? mt.accentCyan : (mt.edgy ? mt.hudBorder : mt.ringWhite))
                        ringColorBottom: ringColorTop
                        shadowDx: 0
                        shadowDy: mt.edgy ? 2 : 3

                        MaterialIcon {
                            anchors.centerIn: parent
                            name: launcherWin.actionSlotIsRemove ? "close" : "add"
                            size: Math.round(launcherWin.iconSize * 0.72)
                            weight: 800
                            color: launcherWin.actionSlotIsRemove ? "#ffffff"
                                : (mt.edgy ? mt.accentCyan : mt.chipInk)
                        }
                    }

                    HoverHandler {
                        id: actionHover
                        enabled: launcherWin.actionSlotVisible && !launcherWin.actionSlotIsRemove && !launcherWin.editing
                    }

                    BarTip {
                        z: -1
                        shown: actionHover.hovered && !launcherWin.dragging && !launcherWin.actionSlotIsRemove
                        pressed: actionArea.pressed
                        text: "Add app to launcher"
                        barPosition: launcherWin.position
                    }

                    MouseArea {
                        id: actionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: launcherWin.actionSlotVisible && !launcherWin.actionSlotIsRemove && !launcherWin.editing
                        cursorShape: Qt.PointingHandCursor

                        onClicked: {
                            launcherWin.appPickerOpen = !launcherWin.appPickerOpen
                        }
                    }

                    LauncherAppPicker {
                        id: appPicker
                        open: launcherWin.appPickerOpen
                        parentWindow: launcherWin
                        anchorItem: actionSlot
                        appSource: launcherWin.appSource
                        launcherId: launcherWin.launcherId
                        position: launcherWin.position
                        onAppPicked: appObj => LauncherBarService.addApp(launcherWin.launcherId, appObj)
                        onCloseRequested: launcherWin.appPickerOpen = false
                    }
                }

                // Drop-target insertion slot highlight when dragging an app over this Launcher
                Rectangle {
                    id: insertSlotIndicator
                    visible: launcherWin.hasInsertGap
                    readonly property real slotPos: launcherWin.liveAxisCoord(launcherWin.slotOffset(Math.max(0, launcherWin.externalInsertIdx)), launcherWin.keySize)
                    x: launcherWin.vertical ? launcherWin.padAcross : slotPos
                    y: launcherWin.vertical ? slotPos : launcherWin.padAcross
                    width: launcherWin.keySize
                    height: launcherWin.keySize
                    radius: mt.edgy ? 4 : 12
                    color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22)
                    border.width: 2
                    border.color: mt.accentCyan
                }

                // ===== APPLICATION ICON KEYS (with running-app state) =====
                Repeater {
                    model: launcherWin.apps

                    delegate: Item {
                        id: keySlot
                        required property var modelData
                        required property int index

                        readonly property var runInfo: launcherWin.runningInfoForApp(keySlot.modelData)
                        readonly property bool running: keySlot.runInfo !== null && keySlot.runInfo.count > 0
                        readonly property bool focused: keySlot.running && keySlot.runInfo.focused === true
                        readonly property bool allMin: keySlot.running && keySlot.runInfo.minCount === keySlot.runInfo.count
                        readonly property int winCount: keySlot.runInfo ? keySlot.runInfo.count : 0
                        readonly property var mediaPlayer: mediaAdapter.playerForSlot(keySlot.runInfo, keySlot.modelData, true)
                        readonly property bool mediaPlaying: keySlot.mediaPlayer !== null
                            && keySlot.mediaPlayer.playbackState === MprisPlaybackState.Playing
                        readonly property bool mediaHovering: keySlot.mediaPlayer !== null
                            && (keyHover.hovered || mediaBadge.hovered)
                            && !launcherWin.editing && !launcherWin.dragging

                        onMediaHoveringChanged: launcherWin.mediaSlotHover(keySlot, keySlot.mediaPlayer, keySlot.mediaHovering)
                        onMediaPlayerChanged: {
                            if (keySlot.mediaPlayer === null && launcherWin.mediaSlotItem === keySlot)
                                launcherWin.mediaSlotHover(keySlot, null, false)
                            else if (keySlot.mediaHovering)
                                launcherWin.mediaSlotHover(keySlot, keySlot.mediaPlayer, true)
                        }

                        readonly property bool isDragged: launcherWin.dragging && launcherWin.dragIdx === keySlot.index
                        readonly property int vSlot: launcherWin.visualSlotForIndex(keySlot.index)
                        readonly property real restOffset: launcherWin.liveAxisCoord(launcherWin.slotOffset(keySlot.vSlot), launcherWin.keySize)
                        readonly property real dragOffset: Math.max(0, Math.min(launcherWin.livePillLen - launcherWin.keySize,
                            launcherWin.dragAlong - launcherWin.keySize / 2))
                        readonly property real activeOffset: keySlot.isDragged ? keySlot.dragOffset : keySlot.restOffset

                        x: launcherWin.vertical ? launcherWin.padAcross : keySlot.activeOffset
                        y: launcherWin.vertical ? keySlot.activeOffset : launcherWin.padAcross
                        width: launcherWin.keySize
                        height: launcherWin.keySize
                        z: keySlot.isDragged ? 20 : 1
                        visible: !launcherWin.iconsHidden
                        opacity: launcherWin.iconsHidden ? 0 : 1

                        Behavior on opacity {
                            enabled: !launcherWin.iconsHidden
                            NumberAnimation { duration: 140 }
                        }

                        Behavior on x {
                            enabled: !keySlot.isDragged && !launcherWin.iconsHidden && !launcherWin.sizeAnimating && (launcherWin.dragging || launcherWin.hasInsertGap)
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }
                        Behavior on y {
                            enabled: !keySlot.isDragged && !launcherWin.iconsHidden && !launcherWin.sizeAnimating && (launcherWin.dragging || launcherWin.hasInsertGap)
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        readonly property string iconPath: keySlot.modelData && keySlot.modelData.icon
                            ? IconCursorService.path(keySlot.modelData.icon, true) : ""
                        readonly property bool noIcon: keySlot.iconPath === "" || keyIcon.status === Image.Error

                        // Multi-window peeking sheets (same visual cue as Dock.qml)
                        Rectangle {
                            z: -2
                            visible: keySlot.winCount > 2 && !keySlot.isDragged
                            x: -3; y: -2
                            width: keySlot.width; height: keySlot.height
                            radius: mt.edgy ? 5 : 12
                            color: launcherWin.capKeys ? mt.capBody : mt.surface
                            border.width: 2
                            border.color: mt.edgy ? mt.hudBorder : mt.line
                            rotation: -9
                            antialiasing: true
                        }
                        Rectangle {
                            z: -1
                            visible: keySlot.winCount > 1 && !keySlot.isDragged
                            x: 2; y: -3
                            width: keySlot.width; height: keySlot.height
                            radius: mt.edgy ? 5 : 12
                            color: launcherWin.capKeys ? mt.capBody : mt.surface
                            border.width: 2
                            border.color: mt.edgy ? mt.hudBorder : mt.line
                            rotation: 6
                            antialiasing: true
                        }

                        Pill {
                            id: keyCap
                            anchors.fill: parent
                            flat: launcherWin.capKeys
                            cornerRadius: mt.edgy ? 5 : 12
                            ringWidth: launcherWin.capKeys ? mt.capDotRing : (mt.edgy ? 2 : 5)
                            pressed: (keyArea.pressed && !keySlot.isDragged) || keySlot.focused
                            fillColor: (keySlot.isDragged && launcherWin.dragRemove)
                                ? ScrapbookTheme.tapeCoral
                                : (keySlot.focused
                                    ? (mt.edgy ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24) : mt.chipFill)
                                    : (keyHover.hovered
                                        ? (mt.edgy ? Qt.lighter(mt.chipFill, 1.18) : mt.chipFill)
                                        : (mt.edgy ? mt.chipFill : mt.surface)))
                            ringColorTop: (keySlot.isDragged && launcherWin.dragRemove)
                                ? ScrapbookTheme.tapeCoral
                                : (keySlot.focused ? mt.accentCyan
                                    : (keySlot.mediaPlaying ? mt.accentCyan
                                        : (keySlot.mediaPlayer !== null ? Qt.alpha(mt.accentCyan, 0.58)
                                            : (keySlot.running ? mt.accentMint
                                                : (keyHover.hovered ? mt.accentCyan : (mt.edgy ? mt.hudBorder : mt.ringWhite))))))
                            ringColorBottom: ringColorTop
                            shadowDx: 0
                            shadowDy: mt.edgy ? 2 : 3
                            opacity: (keySlot.isDragged && launcherWin.dragRemove) ? 0.55 : 1.0
                            scale: keySlot.isDragged ? (launcherWin.dragRemove ? 0.82 : 1.08)
                                : (keyHover.hovered ? 1.05 : 1.0)

                            Behavior on scale {
                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                            }

                            IconImage {
                                id: keyIcon
                                anchors.centerIn: parent
                                width: launcherWin.iconSize
                                height: launcherWin.iconSize
                                implicitSize: launcherWin.iconSize
                                asynchronous: true
                                visible: !keySlot.noIcon
                                source: keySlot.iconPath
                            }

                            Loader {
                                active: keySlot.noIcon
                                anchors.centerIn: parent
                                width: launcherWin.iconSize
                                height: launcherWin.iconSize
                                sourceComponent: AppPlaceholder {
                                    size: launcherWin.iconSize
                                    name: keySlot.modelData ? keySlot.modelData.name : "App"
                                }
                            }
                        }

                        // Running indicator diamond (on the outer free side of the keycap)
                        DockRunDot {
                            visible: keySlot.running && !keySlot.isDragged
                            z: 5
                            x: launcherWin.vertical
                                ? (launcherWin.position === "right" ? keySlot.width : -10)
                                : (keySlot.width - width) / 2
                            y: !launcherWin.vertical
                                ? (launcherWin.position === "top" ? -10 : keySlot.height)
                                : (keySlot.height - height) / 2
                            capsule: launcherWin.capKeys
                            mode: !keySlot.running ? "none"
                                : (keySlot.focused ? "focused" : (keySlot.allMin ? "hidden" : "running"))
                        }

                        HoverHandler {
                            id: keyHover
                            enabled: !launcherWin.editing
                        }

                        BarTip {
                            z: -1
                            shown: keyHover.hovered && (keySlot.mediaPlayer === null || keySlot.isDragged) && (!launcherWin.dragging || keySlot.isDragged) && !launcherWin.appMenuOpen
                            pressed: keyArea.pressed && !keySlot.isDragged
                            text: (keySlot.isDragged && launcherWin.dragRemove)
                                ? "Release on X to remove " + (keySlot.modelData ? keySlot.modelData.name : "")
                                : ((keySlot.isDragged && launcherWin.dragChargingRemove)
                                    ? "Hold on Anchor to remove " + (keySlot.modelData ? keySlot.modelData.name : "")
                                    : ((keySlot.modelData ? keySlot.modelData.name : "")
                                        + (keySlot.winCount > 1 ? " (" + keySlot.winCount + ")" : "")))
                            barPosition: launcherWin.position
                        }

                        MediaSlotBadge {
                            id: mediaBadge
                            player: keySlot.mediaPlayer
                            visible: keySlot.mediaPlayer !== null && !keySlot.isDragged
                            capsule: launcherWin.capKeys
                            keySize: launcherWin.keySize
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: -2
                            anchors.bottomMargin: -2
                        }

                        MouseArea {
                            id: keyArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !launcherWin.editing
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: keySlot.isDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                            property real pressX: 0
                            property real pressY: 0
                            property bool moved: false
                            property real wheelAcc: 0

                            onPressed: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    launcherWin.openAppMenu(keySlot.index, keySlot)
                                    mouse.accepted = true
                                    return
                                }
                                if (mouse.button === Qt.MiddleButton) {
                                    LauncherBarService.launch(launcherWin.launcherId, keySlot.modelData)
                                    mouse.accepted = true
                                    return
                                }
                                keyArea.pressX = mouse.x
                                keyArea.pressY = mouse.y
                                keyArea.moved = false
                            }

                            onPositionChanged: mouse => {
                                if (!(mouse.buttons & Qt.LeftButton) || launcherWin.locked)
                                    return
                                const dx = mouse.x - keyArea.pressX
                                const dy = mouse.y - keyArea.pressY
                                const inPill = keySlot.mapToItem(pillBox, mouse.x, mouse.y)
                                const along = launcherWin.vertical ? inPill.y : inPill.x

                                if (!keyArea.moved && Math.hypot(dx, dy) > 8) {
                                    keyArea.moved = true
                                    launcherWin.startDrag(keySlot.index, along)
                                }
                                if (keyArea.moved)
                                    launcherWin.moveDrag(along)
                            }

                            onReleased: mouse => {
                                if (mouse.button !== Qt.LeftButton)
                                    return
                                if (keyArea.moved) {
                                    launcherWin.endDrag()
                                    keyArea.moved = false
                                } else {
                                    launcherWin.activateApp(keySlot.modelData, keySlot.runInfo)
                                }
                            }

                            onCanceled: {
                                if (keyArea.moved) {
                                    launcherWin.endDrag()
                                    keyArea.moved = false
                                }
                            }

                            onWheel: wheel => {
                                if (!keySlot.running || keySlot.winCount < 2)
                                    return
                                wheel.accepted = true
                                keyArea.wheelAcc += wheel.angleDelta.y
                                if (Math.abs(keyArea.wheelAcc) >= 120) {
                                    launcherWin.cycleWindows(keySlot.runInfo, keyArea.wheelAcc < 0 ? 1 : -1)
                                    keyArea.wheelAcc = 0
                                }
                            }
                        }
                    }
                }
                } // end trayViewport

                // ===== Edit Desktop chrome (placeable along edge, selectable, right-click erasable) =====
                EditChrome {
                    id: chrome
                    widgetId: launcherWin.widgetId
                    target: pillBox
                    roomW: launcherWin.screenW
                    roomH: launcherWin.screenH
                    screenName: launcherWin.screen ? launcherWin.screen.name : ""
                    snapToGrid: !launcherWin.snappedToClip && !launcherWin.freeDragging
                    onGrippedChanged: {
                        if (chrome.gripped)
                            launcherWin.beginEditDrag()
                        else if (launcherWin.editDragging)
                            launcherWin.finishEditDrag()
                    }
                    onMoved: launcherWin.finishEditDrag()
                    onRemoveRequested: LauncherBarService.removeLauncher(launcherWin.launcherId)
                }

                // Selected-in-Edit-Desktop edge drag handle (XAndYAxis so corner-turn & Clip snapping work identically)
                MouseArea {
                    id: deskDrag
                    z: 0
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    enabled: chrome.selected && !launcherWin.stretchEdge
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    drag.target: pillBox
                    drag.axis: Drag.XAndYAxis
                    drag.minimumX: 0
                    drag.maximumX: Math.max(0, launcherWin.screenW - pillBox.width)
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, launcherWin.screenH - pillBox.height)
                    drag.onActiveChanged: {
                        chrome.ownDrag = drag.active
                        if (drag.active)
                            launcherWin.beginEditDrag()
                        else
                            launcherWin.finishEditDrag()
                    }
                }

                // ===== Inner-Edge Resize Handle (visible when selected in Edit Desktop, hidden when snapped to Clip) =====
                Item {
                    id: resizeHandle
                    z: 22
                    visible: chrome.selected && !launcherWin.snappedToClip
                    width: 34
                    height: 34
                    x: launcherWin.position === "left" ? pillBox.width + 6 - width / 2
                        : (launcherWin.position === "right" ? -6 - width / 2 : (pillBox.width - width) / 2)
                    y: launcherWin.position === "top" ? pillBox.height + 6 - height / 2
                        : (launcherWin.position === "bottom" ? -6 - height / 2 : (pillBox.height - height) / 2)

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
                        cursorShape: launcherWin.edgeVertical ? Qt.SizeHorCursor : Qt.SizeVerCursor

                        property point p0
                        property int startSize: LBM.DEFAULT_ICON_SIZE

                        onPressed: mouse => {
                            p0 = resizeArea.mapToItem(pillBox.parent, mouse.x, mouse.y)
                            startSize = launcherWin.iconSize
                            launcherWin.liveIconSize = startSize
                            launcherWin.sizing = true
                        }

                        onPositionChanged: mouse => {
                            if (!pressed || !launcherWin.sizing)
                                return
                            const p = resizeArea.mapToItem(pillBox.parent, mouse.x, mouse.y)
                            let delta = 0
                            if (launcherWin.position === "left")
                                delta = p.x - p0.x
                            else if (launcherWin.position === "right")
                                delta = p0.x - p.x
                            else if (launcherWin.position === "top")
                                delta = p.y - p0.y
                            else
                                delta = p0.y - p.y
                            launcherWin.liveIconSize = Math.round(LBM.clamp(startSize + delta, LBM.MIN_ICON_SIZE, LBM.MAX_ICON_SIZE))
                        }

                        function finish() {
                            if (!launcherWin.sizing)
                                return
                            const nextSz = launcherWin.liveIconSize
                            launcherWin.sizing = false
                            LauncherBarService.updateLauncher(launcherWin.launcherId, { iconSize: nextSz }, true)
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
                visible: chrome.selected && launcherWin.rec !== null
                cornerRadius: mt.edgy ? 6 : 12
                ringWidth: 3
                fillColor: mt.edgy ? mt.hudSurface : mt.surface
                ringColorTop: mt.accentMint
                ringColorBottom: mt.accentCyan
                width: alignRow.implicitWidth + 18
                height: 36

                x: {
                    if (launcherWin.position === "left")
                        return Math.min(launcherWin.screenW - width - 8, pillBox.x + pillBox.width + 26)
                    if (launcherWin.position === "right")
                        return Math.max(8, pillBox.x - width - 26)
                    return LBM.clamp(pillBox.x + (pillBox.width - width) / 2, 8, Math.max(8, launcherWin.screenW - width - 8))
                }
                y: {
                    if (launcherWin.position === "top")
                        return Math.min(launcherWin.screenH - height - 8, pillBox.y + pillBox.height + 26)
                    if (launcherWin.position === "bottom")
                        return Math.max(8, pillBox.y - height - 26)
                    return LBM.clamp(pillBox.y + (pillBox.height - height) / 2, 8, Math.max(8, launcherWin.screenH - height - 8))
                }

                Row {
                    id: alignRow
                    anchors.centerIn: parent
                    spacing: 4

                    // Snapped-to-Clip badge + Detach button when attached to a Clip
                    Text {
                        visible: launcherWin.snappedToClip
                        anchors.verticalCenter: parent.verticalCenter
                        text: "CLIP SNAPPED"
                        color: mt.accentCyan
                        font.family: mt.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Black
                        font.letterSpacing: 0.7
                    }

                    Rectangle {
                        visible: launcherWin.snappedToClip
                        anchors.verticalCenter: parent.verticalCenter
                        width: detachLbl.implicitWidth + 14
                        height: 24
                        radius: mt.edgy ? 4 : 8
                        color: detachBtn.containsMouse
                            ? Qt.rgba(mt.accentAmber.r, mt.accentAmber.g, mt.accentAmber.b, 0.28)
                            : Qt.rgba(mt.accentAmber.r, mt.accentAmber.g, mt.accentAmber.b, 0.14)
                        border.width: 1
                        border.color: mt.accentAmber

                        Text {
                            id: detachLbl
                            anchors.centerIn: parent
                            text: "DETACH"
                            color: mt.accentAmber
                            font.family: mt.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.ExtraBold
                        }

                        MouseArea {
                            id: detachBtn
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: LauncherBarService.detachFromClip(launcherWin.launcherId)
                        }
                    }

                    Repeater {
                        model: launcherWin.snappedToClip ? [] : [
                            { id: "top", label: "U" },
                            { id: "bottom", label: "D" },
                            { id: "left", label: "L" },
                            { id: "right", label: "R" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: launcherWin.position === modelData.id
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
                                onClicked: LauncherBarService.updateLauncher(launcherWin.launcherId, { position: modelData.id, edgeOffset: -1 }, true)
                            }
                        }
                    }

                    Rectangle {
                        visible: !launcherWin.snappedToClip
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: 18
                        radius: 1
                        color: mt.surfaceDivider
                    }

                    Repeater {
                        model: launcherWin.snappedToClip ? [] : [
                            { id: "horizontal", label: "H" },
                            { id: "vertical", label: "V" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: launcherWin.orientation === modelData.id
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
                                onClicked: LauncherBarService.updateLauncher(launcherWin.launcherId, { orientation: modelData.id }, true)
                            }
                        }
                    }
                }
            }

            // ===== Popups Overlay =====
            Item {
                id: overlay
                anchors.fill: parent

                LauncherAnchorMenu {
                    id: anchorMenu
                    launcherId: launcherWin.launcherId
                    rec: launcherWin.rec
                    snappedToClip: launcherWin.snappedToClip
                    position: launcherWin.position
                    dockPill: pillBox
                    anchorX: pillBox.x + anchorStrip.x + anchorStrip.width / 2
                    anchorY: pillBox.y + anchorStrip.y + anchorStrip.height / 2
                    open: launcherWin.anchorMenuOpen && !launcherWin.editing
                    onGrowReversePicked: rev => launcherWin.setGrowReverse(rev)
                    onDetachClipRequested: LauncherBarService.detachFromClip(launcherWin.launcherId)
                    onCloseRequested: launcherWin.anchorMenuOpen = false
                }

                DockMenu {
                    id: appMenu
                    position: launcherWin.position
                    dockPill: pillBox
                    anchorX: launcherWin.appMenuAnchorX
                    anchorY: launcherWin.appMenuAnchorY
                    open: launcherWin.appMenuOpen && !launcherWin.editing
                    rows: launcherWin.appMenuRows
                    onPicked: id => launcherWin.appMenuPicked(id)
                }

                DockMediaCard {
                    id: mediaCard
                    position: launcherWin.position
                    dockPill: pillBox
                    anchorX: launcherWin.mediaAnchorX
                    anchorY: launcherWin.mediaAnchorY
                    open: launcherWin.mediaCardVisible
                    source: mediaAdapter
                    onHoverStateChanged: on => {
                        launcherWin.mediaCardHovered = on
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
