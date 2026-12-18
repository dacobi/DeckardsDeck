pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "../modules/common/functions/ClipMath.js" as CM

// State for the built-in per-monitor Workspace Clip widget
// (modules/sekai/clip/WorkspaceClip.qml).
//
// Unlike the multi-instance Launcher widget, Clip is a built-in desktop control
// alongside Bar and Dock: when enabled (`clip.visible`), there is always one
// and only one Clip on every connected monitor. Per-monitor overrides (corner,
// custom placement, icon size, shrink timers, etc.) persist in
// ~/.local/state/sekaipop/clip.json via scripts/state/clip-state.sh.
Singleton {
    id: root

    property bool loaded: false

    // Map of screenName -> normalized Clip record.
    property var byScreen: ({})

    // Bumped whenever active state, hideFromDock, or per-screen records change
    // so Dock.qml and WorkspaceClip instances update reactively.
    property int rev: 0

    // Non-persisted live monitor-relative design-pixel Anchor geometry & runtime
    // reveal/fade state published by each active WorkspaceClip instance so
    // snapped Launchers stay aligned to the exact pixel and share hide/fade state.
    property var liveAnchors: ({})
    property int liveRev: 0

    // Non-persisted map of screenName -> { launcherId: bool } reporting active
    // hover / popup state from any Launcher snapped to that monitor's Clip.
    property var attachedHoverByScreen: ({})
    property int attachedHoverRev: 0

    function publishLiveAnchor(screenName, info) {
        const key = String(screenName || "")
        if (key === "" || !info || typeof info !== "object")
            return
        const next = Object.assign({}, root.liveAnchors)
        next[key] = info
        root.liveAnchors = next
        root.liveRev++
    }

    function clearLiveAnchor(screenName) {
        const key = String(screenName || "")
        if (key === "" || !root.liveAnchors[key])
            return
        const next = Object.assign({}, root.liveAnchors)
        delete next[key]
        root.liveAnchors = next
        root.liveRev++
    }

    function liveAnchorFor(screenName) {
        const key = String(screenName || "")
        return (key !== "" && root.liveAnchors[key]) ? root.liveAnchors[key] : null
    }

    function setAttachedHover(screenName, launcherId, active) {
        const key = String(screenName || "")
        const lid = String(launcherId || "")
        if (key === "" || lid === "")
            return
        const prevMap = root.attachedHoverByScreen[key] || ({})
        const nextVal = active === true
        if ((prevMap[lid] === true) === nextVal)
            return
        const nextScreenMap = Object.assign({}, prevMap)
        if (nextVal)
            nextScreenMap[lid] = true
        else
            delete nextScreenMap[lid]
        const nextAll = Object.assign({}, root.attachedHoverByScreen)
        if (Object.keys(nextScreenMap).length > 0)
            nextAll[key] = nextScreenMap
        else
            delete nextAll[key]
        root.attachedHoverByScreen = nextAll
        root.attachedHoverRev++
    }

    function attachedHoverFor(screenName) {
        const _rev = root.attachedHoverRev
        const key = String(screenName || "")
        const m = (key !== "") ? root.attachedHoverByScreen[key] : null
        if (!m)
            return false
        for (const k in m) {
            if (m[k] === true)
                return true
        }
        return false
    }

    readonly property bool active: SettingsService.loaded && SettingsService.flag("clip.visible")
    readonly property bool hidesDockAutoSlots: root.active && SettingsService.flag("clip.hideFromDock")
    readonly property bool splitCombined: SettingsService.flag("clip.splitCombined")
    readonly property string defaultCorner: CM.pick(CM.CORNERS, SettingsService.get("clip.defaultCorner"), "top-right")

    readonly property string script: Directories.script("state/clip-state.sh")

    function globalOpts() {
        return {
            style: SettingsService.get("clip.style"),
            hideMode: SettingsService.get("clip.hideMode"),
            hideHoverDelayMs: SettingsService.get("clip.hideHoverDelayMs"),
            hideDelayMs: SettingsService.get("clip.hideDelayMs"),
            idleFade: SettingsService.flag("clip.idleFade"),
            idleFadeDelayMs: SettingsService.get("clip.idleFadeDelayMs"),
            idleFadeTransparency: SettingsService.get("clip.idleFadeTransparency"),
            alwaysOnTop: SettingsService.flag("clip.alwaysOnTop"),
            autoShrink: SettingsService.flag("clip.autoShrink"),
            shrinkHoverOpen: SettingsService.flag("clip.shrinkHoverOpen")
        }
    }

    function recFor(screenName) {
        const key = String(screenName || "")
        if (key === "")
            return CM.defaults("", root.defaultCorner, BarPositionService.position, root.globalOpts())
        if (root.byScreen[key])
            return root.byScreen[key]
        return CM.defaults(key, root.defaultCorner, BarPositionService.position, root.globalOpts())
    }

    function ensureScreens() {
        if (!root.loaded)
            return
        let changed = false
        const next = Object.assign({}, root.byScreen)
        const barPos = BarPositionService.position
        const g = root.globalOpts()
        for (const s of Quickshell.screens) {
            if (!s || !s.name)
                continue
            if (!next[s.name]) {
                next[s.name] = CM.defaults(s.name, root.defaultCorner, barPos, g)
                changed = true
            }
        }
        if (changed) {
            root.byScreen = next
            root.rev++
            root.persist()
        }
    }

    function updateScreen(screenName, patch, now) {
        const key = String(screenName || "")
        if (key === "" || !patch || typeof patch !== "object")
            return false
        const barPos = BarPositionService.position
        const old = root.recFor(key)
        const merged = Object.assign({}, old, patch, { screen: key })
        if (patch.customPlaced === undefined) {
            if (patch.position !== undefined && patch.position !== old.position) {
                merged.customPlaced = true
                if (patch.orientation === undefined)
                    merged.orientation = CM.defaultOrientation(patch.position)
                if (patch.growReverse === undefined)
                    merged.growReverse = false
            } else if (patch.orientation !== undefined && patch.orientation !== old.orientation) {
                merged.customPlaced = true
                if (patch.growReverse === undefined)
                    merged.growReverse = false
            } else if (patch.growReverse !== undefined && patch.growReverse !== old.growReverse) {
                merged.customPlaced = true
            }
        }
        const norm = CM.normalize(merged, key, root.defaultCorner, barPos, root.globalOpts())
        const next = Object.assign({}, root.byScreen)
        next[key] = norm
        root.byScreen = next
        root.rev++
        if (now === true)
            root.saveNow()
        else
            root.persist()
        return true
    }

    function snapToCorner(screenName, corner, now) {
        const key = String(screenName || "")
        if (key === "")
            return false
        const c = CM.pick(CM.CORNERS, corner, root.defaultCorner)
        const placed = CM.autoPlacementForCorner(c, BarPositionService.position, 1920, 1080, 0)
        return root.updateScreen(key, {
            corner: placed.corner,
            position: placed.position,
            orientation: placed.orientation,
            growReverse: placed.growReverse,
            edgeOffset: -1,
            customPlaced: false
        }, now !== false)
    }

    // Apply a global setting patch to all existing monitor Clip records (used by
    // Edit Desktop -> CLIP tab and Settings -> Desktop -> Workspace Clip).
    function applyAll(patch) {
        if (!patch || typeof patch !== "object")
            return
        root.ensureScreens()
        const barPos = BarPositionService.position
        const g = root.globalOpts()
        const next = Object.assign({}, root.byScreen)
        for (const key in next) {
            const merged = Object.assign({}, next[key], patch, { screen: key })
            next[key] = CM.normalize(merged, key, root.defaultCorner, barPos, g)
        }
        root.byScreen = next
        root.rev++
        root.saveNow()
    }

    // Updates `clip.defaultCorner` and snaps all monitor Clips to that corner with
    // fresh auto-placement relative to the Bar edge.
    function setDefaultCorner(corner, applyToAll) {
        const c = CM.pick(CM.CORNERS, corner, "top-right")
        SettingsService.set("clip.defaultCorner", c)
        if (applyToAll === false)
            return
        root.ensureScreens()
        const barPos = BarPositionService.position
        const g = root.globalOpts()
        const placed = CM.autoPlacementForCorner(c, barPos, 1920, 1080, 0)
        const next = Object.assign({}, root.byScreen)
        for (const key in next) {
            const merged = Object.assign({}, next[key], {
                corner: placed.corner,
                position: placed.position,
                orientation: placed.orientation,
                growReverse: placed.growReverse,
                edgeOffset: -1,
                customPlaced: false
            })
            next[key] = CM.normalize(merged, key, c, barPos, g)
        }
        root.byScreen = next
        root.rev++
        root.saveNow()
    }

    function resetAllToDefault() {
        root.setDefaultCorner(root.defaultCorner, true)
    }

    // Re-run auto-orientation on every non-custom-placed Clip whenever the Bar moves edges.
    function syncBarPosition() {
        if (!root.loaded)
            return
        const barPos = BarPositionService.position
        const g = root.globalOpts()
        let changed = false
        const next = Object.assign({}, root.byScreen)
        for (const key in next) {
            const rec = next[key]
            if (!rec || rec.customPlaced)
                continue
            const placed = CM.autoPlacementForCorner(rec.corner, barPos, 1920, 1080, 0)
            if (rec.position !== placed.position || rec.orientation !== placed.orientation || rec.growReverse !== placed.growReverse) {
                next[key] = CM.normalize(Object.assign({}, rec, {
                    position: placed.position,
                    orientation: placed.orientation,
                    growReverse: placed.growReverse,
                    edgeOffset: -1,
                    customPlaced: false
                }), key, root.defaultCorner, barPos, g)
                changed = true
            }
        }
        if (changed) {
            root.byScreen = next
            root.rev++
            root.persist()
        }
    }

    onActiveChanged: {
        if (root.active)
            root.ensureScreens()
        root.rev++
    }
    onHidesDockAutoSlotsChanged: root.rev++

    Connections {
        target: BarPositionService
        function onPositionChanged() { root.syncBarPosition() }
    }

    Connections {
        target: Quickshell.screens
        function onObjectInsertedPost() { root.ensureScreens() }
    }

    // ===== persistence =====
    function serialize() {
        return JSON.stringify({
            version: 1,
            byScreen: root.byScreen
        })
    }

    function applyRaw(raw) {
        const s = String(raw || "").trim()
        const barPos = BarPositionService.position
        const g = root.globalOpts()
        const map = {}
        if (s !== "") {
            try {
                const parsed = JSON.parse(s)
                const src = (parsed && typeof parsed.byScreen === "object" && parsed.byScreen !== null)
                    ? parsed.byScreen
                    : {}
                for (const key in src) {
                    if (key && src[key] && typeof src[key] === "object")
                        map[key] = CM.normalize(src[key], key, root.defaultCorner, barPos, g)
                }
            } catch (e) {}
        }
        root.byScreen = map
        root.loaded = true
        root.ensureScreens()
        root.rev++
    }

    Process {
        running: true
        command: ["sh", root.script, "load"]
        stdout: StdioCollector {
            onStreamFinished: root.applyRaw(text)
        }
    }

    Timer {
        interval: 1500
        running: !root.loaded
        onTriggered: {
            if (!root.loaded)
                root.applyRaw("")
        }
    }

    Timer {
        id: saveDebounce
        interval: 250
        onTriggered: root.saveNow()
    }

    function persist() {
        if (!root.loaded)
            return
        saveDebounce.restart()
    }

    function saveNow() {
        if (!root.loaded)
            return
        saveDebounce.stop()
        saver.save(root.serialize())
    }

    Process {
        id: saver
        property string pending: ""
        function save(payload) {
            if (saver.running) {
                saver.pending = payload
                return
            }
            saver.pending = ""
            saver.exec(["sh", root.script, "save", payload])
        }
        onExited: {
            if (saver.pending !== "") {
                const next = saver.pending
                saver.pending = ""
                saver.exec(["sh", root.script, "save", next])
            }
        }
    }
}
