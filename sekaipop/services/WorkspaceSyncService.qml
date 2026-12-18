pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import qs.modules.common

// Manages multi-monitor workspace behavior across four modes:
//   - "default"  : Hyprland's standard shared workspace pool (1..N).
//   - "combined" : All monitors switch logical workspaces 1..N together.
//   - "separate" : Every monitor owns its own independent 1..N workspaces.
//   - "partial"  : Non-excluded monitors switch 1..N together as a Combined
//                  Workspace group; monitors listed in `workspaces.excludedMonitors`
//                  keep their own independent 1..N workspaces.
//
// In Hyprland, each monitor must display a distinct workspace ID, so all three
// sliced modes ("combined", "separate", "partial") assign monitor `i` (sorted
// by monitor id) its own 10-workspace slice `i * 10 + k` (monitor 0 -> 1..10,
// monitor 1 -> 11..20, monitor 2 -> 21..30, ...). Sharing this slice layout
// across those three modes means switching between them — or toggling excluded
// monitors in Partial Combine — requires zero window migration.
Singleton {
    id: root

    // Effective mode with backward-compatible fallback to legacy `workspaces.combineScreens`.
    readonly property string mode: {
        const raw = String(SettingsService.get("workspaces.mode") || "").trim()
        if (raw === "default" || raw === "combined" || raw === "separate" || raw === "partial")
            return raw
        return SettingsService.flag("workspaces.combineScreens") ? "combined" : "default"
    }

    // Legacy alias kept true when all screens are combined.
    readonly property bool combineScreens: root.mode === "combined"
    // True in every mode that partitions Hyprland workspaces into per-monitor 10-slot slices.
    readonly property bool usesSlices: root.mode === "combined" || root.mode === "separate" || root.mode === "partial"

    readonly property var excludedMonitors: {
        const raw = String(SettingsService.get("workspaces.excludedMonitors") || "")
        if (raw.trim() === "")
            return []
        const seen = {}
        const out = []
        for (const part of raw.split(",")) {
            const name = part.trim()
            if (name !== "" && !seen[name]) {
                seen[name] = true
                out.push(name)
            }
        }
        return out
    }

    readonly property bool usingLua: Hyprland.usingLua !== false
    readonly property string sessionScript: Directories.script("hyprland/workspace-session.sh")

    property bool _syncing: false
    property bool _rebindPending: false
    property string _lastMode: "default"
    property bool _startupSyncDone: false
    property int _startupAttempts: 0
    property int currentLogicalWorkspace: 1
    property string lastFocusedMonitorName: ""
    property var seenWorkspaces: ({})
    property bool seenLoaded: false
    property bool _startupAutoRecreateDone: false
    property string _pendingRecreateMon: ""
    // Session-scoped cache keeping each monitor's 10-workspace slice index stable
    // across DisplayPort sleep/wake hotplugs (where Hyprland may assign new monitor IDs)
    // and remembering each independent monitor's last logical workspace.
    // Mutated ONLY from imperative handlers — never inside QML bindings.
    readonly property var _sliceCache: ({ order: [], logicalByMon: ({}) })

    Timer {
        id: unlockSyncTimer
        interval: 280
        repeat: false
        onTriggered: {
            root._syncing = false
            if (root.usesSlices && !root._startupSyncDone)
                root.scheduleStartupVerify()
            else if (root._rebindPending && root.usesSlices && !LockState.systemSleeping && !LockState.locked && !LockState.wakeSettling)
                monitorRebindTimer.restart()
        }
    }

    Timer {
        id: monitorRebindTimer
        interval: 450
        repeat: false
        onTriggered: root.rebindMonitorSlices()
    }

    Timer {
        id: postWakeVerifyTimer
        interval: 1800
        repeat: false
        onTriggered: root.rebindMonitorSlices()
    }

    Timer {
        id: startupSyncTimer
        interval: 250
        repeat: false
        onTriggered: root.ensureStartupWorkspaceOne()
    }

    Timer {
        id: startupAutoRecreateTimer
        interval: 650
        repeat: false
        onTriggered: root.checkStartupAutoRecreate()
    }

    Timer {
        id: autoRecreateTimer
        interval: 220
        repeat: false
        onTriggered: {
            const monName = root._pendingRecreateMon
            root._pendingRecreateMon = ""
            const mons = root.sortedMonitors()
            const mon = (monName !== "" ? mons.find(m => m && m.name === monName) : null)
                || Hyprland.focusedMonitor
                || mons[0]
                || null
            root.checkAutoRecreateFor(mon)
        }
    }

    Process {
        id: seenLoader
        running: !NiriWorkspaces.running
        command: ["bash", root.sessionScript, "list-seen"]
        stdout: StdioCollector {
            onStreamFinished: {
                const map = Object.assign({}, root.seenWorkspaces)
                const lines = String(text || "").split(/\r?\n/)
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim()
                    if (line.indexOf(":") > 0)
                        map[line] = true
                }
                root.seenWorkspaces = map
                root.seenLoaded = true
                if (root._startupSyncDone && !root._startupAutoRecreateDone)
                    startupAutoRecreateTimer.restart()
            }
        }
    }

    Timer {
        interval: 1500
        running: !root.seenLoaded
        onTriggered: {
            root.seenLoaded = true
            if (root._startupSyncDone && !root._startupAutoRecreateDone)
                startupAutoRecreateTimer.restart()
        }
    }

    function dispatch(lua, classic) {
        Hyprland.dispatch(root.usingLua ? lua : classic)
    }

    // Dispatches a sequence of Hyprland commands; when `noWarp` is true (e.g.
    // workspace switching via Workspace Clip), temporarily sets `cursor:no_warps = true`
    // atomically around the dispatches so the mouse cursor stays put. When
    // `suppressRearrange` is true, briefly suppresses the custom 3rd-window Lua
    // rearrange hook during scripted layout restores (e.g. Clip Show All).
    function dispatchBatch(luaStmts, classicCmds, noWarp, suppressRearrange) {
        if (!luaStmts || luaStmts.length === 0)
            return
        if (noWarp === true) {
            if (root.usingLua) {
                const calls = []
                for (let i = 0; i < luaStmts.length; i++)
                    calls.push("pcall(hl.dispatch, " + luaStmts[i] + ")")
                const suppressPre = suppressRearrange === true
                    ? "_G.__deckards_suppress_rearrange = true; "
                    : ""
                const suppressPost = suppressRearrange === true
                    ? "; hl.timer(function() _G.__deckards_suppress_rearrange = false end, { timeout = 250, type = \"oneshot\" })"
                    : ""
                const script = suppressPre
                    + "local _nw = hl.get_config(\"cursor:no_warps\"); "
                    + "hl.config({ cursor = { no_warps = true } }); "
                    + calls.join("; ") + "; "
                    + "hl.config({ cursor = { no_warps = _nw } })"
                    + suppressPost
                Quickshell.execDetached(["hyprctl", "eval", script])
            } else {
                const parts = ["keyword cursor:no_warps true"]
                for (let i = 0; i < classicCmds.length; i++)
                    parts.push("dispatch " + classicCmds[i])
                parts.push("keyword cursor:no_warps false")
                Quickshell.execDetached(["hyprctl", "--batch", parts.join(" ; ")])
            }
            return
        }
        for (let i = 0; i < luaStmts.length; i++)
            root.dispatch(luaStmts[i], classicCmds[i])
    }

    function addrKey(t) {
        const a = t ? String(t.address ?? "") : ""
        if (a === "")
            return ""
        return a.startsWith("0x") ? a : "0x" + a
    }

    function _rememberMonitors() {
        const list = Hyprland.monitors?.values ? Array.from(Hyprland.monitors.values) : []
        const byId = list.slice().sort((a, b) => (a?.id ?? 0) - (b?.id ?? 0))
        const order = root._sliceCache.order
        for (let i = 0; i < byId.length; i++) {
            const name = String(byId[i]?.name || "").trim()
            if (name !== "" && order.indexOf(name) < 0)
                order.push(name)
        }
    }

    function _recordMonitorLogical(monName, rawWsId) {
        const name = String(monName || "").trim()
        const id = Number(rawWsId)
        if (name === "" || !Number.isFinite(id) || id <= 0)
            return
        const idx = root.monitorIndex(name)
        if (Math.floor((id - 1) / 10) !== idx)
            return
        root._sliceCache.logicalByMon[name] = ((id - 1) % 10) + 1
    }

    function sortedMonitors() {
        const list = Hyprland.monitors?.values ? Array.from(Hyprland.monitors.values) : []
        const order = root._sliceCache.order
        return list.slice().sort((a, b) => {
            const ia = a && a.name ? order.indexOf(a.name) : -1
            const ib = b && b.name ? order.indexOf(b.name) : -1
            if (ia >= 0 && ib >= 0)
                return ia - ib
            if (ia >= 0)
                return -1
            if (ib >= 0)
                return 1
            return (a?.id ?? 0) - (b?.id ?? 0)
        })
    }

    function monitorNameForSlice(sliceIdx) {
        if (sliceIdx < 0)
            return ""
        const order = root._sliceCache.order
        if (sliceIdx < order.length && order[sliceIdx])
            return order[sliceIdx]
        const mons = root.sortedMonitors()
        const found = mons.find(m => m && root.monitorIndex(m) === sliceIdx)
        return found ? String(found.name || "") : ""
    }

    function monitorNameOf(monOrNameOrId) {
        if (monOrNameOrId === null || monOrNameOrId === undefined)
            return ""
        if (typeof monOrNameOrId === "string")
            return monOrNameOrId
        if (typeof monOrNameOrId === "object" && monOrNameOrId.name)
            return String(monOrNameOrId.name)
        const mons = root.sortedMonitors()
        if (typeof monOrNameOrId === "number") {
            const found = mons.find(m => m.id === monOrNameOrId)
            return found ? String(found.name || "") : ""
        }
        if (typeof monOrNameOrId === "object" && monOrNameOrId.id !== undefined) {
            const found = mons.find(m => m.id === monOrNameOrId.id)
            return found ? String(found.name || "") : ""
        }
        return ""
    }

    function monitorIndex(monOrNameOrId) {
        if (monOrNameOrId === null || monOrNameOrId === undefined)
            return 0
        const order = root._sliceCache.order
        const name = root.monitorNameOf(monOrNameOrId)
        if (name !== "") {
            const cached = order.indexOf(name)
            if (cached >= 0)
                return cached
        }
        const mons = root.sortedMonitors()
        if (mons.length <= 1 && order.length <= 1)
            return 0
        let unseenRank = 0
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            const inCache = Boolean(m && m.name && order.indexOf(m.name) >= 0)
            const match = (m === monOrNameOrId)
                || (typeof monOrNameOrId === "string" && m.name === monOrNameOrId)
                || (typeof monOrNameOrId === "number" && m.id === monOrNameOrId)
                || (typeof monOrNameOrId === "object"
                    && ((monOrNameOrId.name && m.name === monOrNameOrId.name)
                        || (monOrNameOrId.id !== undefined && m.id === monOrNameOrId.id)))
            if (match)
                return inCache ? order.indexOf(m.name) : (order.length + unseenRank)
            if (!inCache)
                unseenRank++
        }
        return 0
    }

    function isMonitorExcluded(monOrNameOrId) {
        const name = root.monitorNameOf(monOrNameOrId)
        if (name === "")
            return false
        return root.excludedMonitors.indexOf(name) >= 0
    }

    function isMonitorCombined(monOrNameOrId) {
        if (root.mode === "combined")
            return true
        if (root.mode === "partial")
            return !root.isMonitorExcluded(monOrNameOrId)
        return false
    }

    function setMode(nextMode) {
        const valid = (nextMode === "default" || nextMode === "combined" || nextMode === "separate" || nextMode === "partial")
            ? nextMode
            : "default"
        if (valid === "default") {
            SettingsService.set("workspaces.mode", "")
            SettingsService.set("workspaces.combineScreens", false)
        } else {
            SettingsService.set("workspaces.mode", valid)
            SettingsService.set("workspaces.combineScreens", valid === "combined")
        }
    }

    function setExcludedMonitors(list) {
        const seen = {}
        const clean = []
        for (const item of (list || [])) {
            const name = String(item || "").trim()
            if (name !== "" && !seen[name]) {
                seen[name] = true
                clean.push(name)
            }
        }
        SettingsService.set("workspaces.excludedMonitors", clean.join(","))
    }

    function toggleExcludedMonitor(name) {
        const key = String(name || "").trim()
        if (key === "")
            return
        const list = root.excludedMonitors.slice()
        const idx = list.indexOf(key)
        const joiningCombined = idx >= 0
        if (joiningCombined)
            list.splice(idx, 1)
        else
            list.push(key)
        root.setExcludedMonitors(list)

        if (root.mode === "partial" && joiningCombined) {
            const focusName = Hyprland.focusedMonitor?.name || root.lastFocusedMonitorName || ""
            root.syncGroupToLogical(root.currentLogicalWorkspace, focusName, false)
        }
    }

    function clearExcludedMonitors() {
        if (root.excludedMonitors.length === 0)
            return
        root.setExcludedMonitors([])
        if (root.mode === "partial") {
            const focusName = Hyprland.focusedMonitor?.name || root.lastFocusedMonitorName || ""
            root.syncGroupToLogical(root.currentLogicalWorkspace, focusName, false)
        }
    }

    function logicalId(rawId) {
        const id = Number(rawId)
        if (!Number.isFinite(id) || id <= 0)
            return rawId
        if (!root.usesSlices)
            return id
        return ((id - 1) % 10) + 1
    }

    function physicalIdFor(monOrNameOrId, logicalWs) {
        const ws = Math.max(1, Math.round(Number(logicalWs) || 1))
        if (!root.usesSlices)
            return ws
        const idx = root.monitorIndex(monOrNameOrId)
        const k = ((ws - 1) % 10) + 1
        return idx * 10 + k
    }

    function activeWorkspaceFor(monitor) {
        const raw = monitor?.activeWorkspace?.id ?? Hyprland.focusedWorkspace?.id ?? 1
        if (root.mode === "combined")
            return root.currentLogicalWorkspace
        if (root.mode === "partial" && root.isMonitorCombined(monitor))
            return root.currentLogicalWorkspace
        return root.logicalId(raw)
    }

    function belongsToScope(rawWorkspaceId, monitor) {
        const id = Number(rawWorkspaceId)
        if (!Number.isFinite(id) || id <= 0)
            return false
        if (root.mode === "default" || root.mode === "combined")
            return true
        if (monitor === null || monitor === undefined)
            return true
        const sliceIdx = Math.floor((id - 1) / 10)
        if (root.mode === "separate")
            return sliceIdx === root.monitorIndex(monitor)
        if (root.mode === "partial") {
            if (!root.isMonitorCombined(monitor))
                return sliceIdx === root.monitorIndex(monitor)
            const ownerName = root.monitorNameForSlice(sliceIdx)
            if (ownerName === "")
                return false
            return root.isMonitorCombined(ownerName)
        }
        return true
    }

    function occupiedWorkspacesFor(monitor) {
        const values = Hyprland.workspaces?.values ? Array.from(Hyprland.workspaces.values) : []
        const ids = values
            .filter(w => w.id > 0
                && w.toplevels && w.toplevels.values && w.toplevels.values.length > 0
                && root.belongsToScope(w.id, monitor))
            .map(w => root.logicalId(w.id))
        return Array.from(new Set(ids))
    }

    function occupiedWorkspaces() {
        return root.occupiedWorkspacesFor(null)
    }

    // Moves windows from `fromWs` to `toWs` silently (used when migrating
    // secondary monitors between Hyprland's default pool and sliced workspaces).
    function _migrateWorkspaceWindows(fromWs, toWs) {
        if (fromWs <= 0 || toWs <= 0 || fromWs === toWs)
            return
        const tls = Hyprland.toplevels?.values ?? []
        for (let j = 0; j < tls.length; j++) {
            const t = tls[j]
            if (!t || !t.workspace || t.workspace.id !== fromWs)
                continue
            const addr = root.addrKey(t)
            if (addr !== "") {
                root.dispatch(
                    "hl.dsp.window.move({ workspace = " + toWs + ", follow = false, window = \"address:" + addr + "\" })",
                    "movetoworkspacesilent " + toWs + ",address:" + addr
                )
            }
        }
    }

    // Synchronizes all monitors belonging to the combined group to logical workspace `k`.
    // In "combined" mode this is every monitor; in "partial" mode it is every
    // non-excluded monitor (excluded monitors are left completely untouched).
    function syncGroupToLogical(logicalWs, keepFocusedMonitorName, migrateSecondaryWindows, noWarp) {
        const k = ((Math.max(1, Math.round(Number(logicalWs) || 1)) - 1) % 10) + 1
        root.currentLogicalWorkspace = k

        if (NiriWorkspaces.running) {
            for (const s of Quickshell.screens) {
                if (s && s.name && root.isMonitorCombined(s.name))
                    NiriWorkspaces.focus(s.name, k)
            }
            if (keepFocusedMonitorName && root.isMonitorCombined(keepFocusedMonitorName))
                NiriWorkspaces.focus(keepFocusedMonitorName, k)
            return
        }

        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0)
            return

        const group = []
        for (let i = 0; i < mons.length; i++) {
            if (root.isMonitorCombined(mons[i]))
                group.push({ mon: mons[i], idx: root.monitorIndex(mons[i]) })
        }
        if (group.length === 0)
            return
        group.sort((a, b) => a.idx - b.idx)

        if (mons.length === 1) {
            const singlePhys = group[0].idx * 10 + k
            if ((mons[0].activeWorkspace?.id ?? -1) !== singlePhys) {
                root._syncing = true
                unlockSyncTimer.restart()
                root.dispatchBatch(
                    ["hl.dsp.focus({ workspace = " + singlePhys + " })"],
                    ["workspace " + singlePhys],
                    noWarp === true
                )
            }
            return
        }

        if (migrateSecondaryWindows === true) {
            for (let g = 0; g < group.length; g++) {
                const entry = group[g]
                if (entry.idx === 0)
                    continue
                const curWs = entry.mon.activeWorkspace?.id ?? -1
                const targetPhys = entry.idx * 10 + k
                root._migrateWorkspaceWindows(curWs, targetPhys)
            }
        }

        let needsSync = migrateSecondaryWindows === true
        if (!needsSync) {
            for (let g = 0; g < group.length; g++) {
                const entry = group[g]
                const targetPhys = entry.idx * 10 + k
                if ((entry.mon.activeWorkspace?.id ?? -1) !== targetPhys) {
                    needsSync = true
                    break
                }
            }
        }
        if (!needsSync)
            return

        const focusTarget = keepFocusedMonitorName
            || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            || root.lastFocusedMonitorName
            || group[0].mon.name

        root._syncing = true
        unlockSyncTimer.restart()

        const luaStmts = []
        const classicCmds = []
        // Switch higher-index monitors first so if a secondary monitor
        // temporarily held workspace `k` (1..10) after a raw keybind press,
        // it vacates `k` before monitor 0 claims it.
        for (let g = group.length - 1; g >= 0; g--) {
            const entry = group[g]
            const m = entry.mon
            if (!m || !m.name)
                continue
            const phys = entry.idx * 10 + k
            luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
            classicCmds.push("focusmonitor " + m.name)
            luaStmts.push("hl.dsp.workspace.move({ workspace = " + phys + ", monitor = \"" + m.name + "\" })")
            classicCmds.push("moveworkspacetomonitor " + phys + " " + m.name)
            luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
            classicCmds.push("focusmonitor " + m.name)
            luaStmts.push("hl.dsp.focus({ workspace = " + phys + " })")
            classicCmds.push("workspace " + phys)
        }
        if (focusTarget) {
            luaStmts.push("hl.dsp.focus({ monitor = \"" + focusTarget + "\" })")
            classicCmds.push("focusmonitor " + focusTarget)
        }
        root.dispatchBatch(luaStmts, classicCmds, noWarp === true)
    }

    // Backwards-compatible alias that puts EVERY monitor onto logical workspace `k`
    // (used on startup normalization across all sliced modes and in "combined" mode).
    function syncAllToLogical(logicalWs, keepFocusedMonitorName, migrateSecondaryWindows) {
        const k = ((Math.max(1, Math.round(Number(logicalWs) || 1)) - 1) % 10) + 1
        root.currentLogicalWorkspace = k

        if (NiriWorkspaces.running) {
            for (const s of Quickshell.screens) {
                if (s && s.name)
                    NiriWorkspaces.focus(s.name, k)
            }
            if (keepFocusedMonitorName)
                NiriWorkspaces.focus(keepFocusedMonitorName, k)
            return
        }

        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0)
            return

        if (mons.length === 1) {
            const singlePhys = root.monitorIndex(mons[0]) * 10 + k
            if ((mons[0].activeWorkspace?.id ?? -1) !== singlePhys) {
                root._syncing = true
                unlockSyncTimer.restart()
                root.dispatch(
                    "hl.dsp.focus({ workspace = " + singlePhys + " })",
                    "workspace " + singlePhys
                )
            }
            return
        }

        if (migrateSecondaryWindows === true) {
            for (let i = 0; i < mons.length; i++) {
                const idx = root.monitorIndex(mons[i])
                if (idx === 0)
                    continue
                const curWs = mons[i].activeWorkspace?.id ?? -1
                const targetPhys = idx * 10 + k
                root._migrateWorkspaceWindows(curWs, targetPhys)
            }
        }

        let needsSync = migrateSecondaryWindows === true
        if (!needsSync) {
            for (let i = 0; i < mons.length; i++) {
                const targetPhys = root.monitorIndex(mons[i]) * 10 + k
                if ((mons[i].activeWorkspace?.id ?? -1) !== targetPhys) {
                    needsSync = true
                    break
                }
            }
        }
        if (!needsSync)
            return

        const focusTarget = keepFocusedMonitorName
            || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            || root.lastFocusedMonitorName
            || mons[0].name

        root._syncing = true
        unlockSyncTimer.restart()

        for (let i = mons.length - 1; i >= 0; i--) {
            const m = mons[i]
            if (!m || !m.name)
                continue
            const phys = root.monitorIndex(m) * 10 + k
            root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
            root.dispatch("hl.dsp.workspace.move({ workspace = " + phys + ", monitor = \"" + m.name + "\" })", "moveworkspacetomonitor " + phys + " " + m.name)
            root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
            root.dispatch("hl.dsp.focus({ workspace = " + phys + " })", "workspace " + phys)
        }
        if (focusTarget)
            root.dispatch("hl.dsp.focus({ monitor = \"" + focusTarget + "\" })", "focusmonitor " + focusTarget)
    }

    // Switches a single independent monitor (in "separate" mode or an excluded
    // monitor in "partial" mode) to its own slice workspace `idx * 10 + k`.
    function focusSingleMonitorLogical(monOrName, logicalWs, noWarp) {
        const k = ((Math.max(1, Math.round(Number(logicalWs) || 1)) - 1) % 10) + 1
        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0) {
            root.dispatchBatch(
                ["hl.dsp.focus({ workspace = " + k + " })"],
                ["workspace " + k],
                noWarp === true
            )
            return
        }
        const targetName = root.monitorNameOf(monOrName)
        const m = (targetName !== "" ? mons.find(x => x && x.name === targetName) : null)
            || mons.find(x => x === monOrName)
            || mons[0]
        const idx = root.monitorIndex(m || monOrName)
        const phys = idx * 10 + k
        root._recordMonitorLogical(m ? m.name : targetName, phys)

        root._syncing = true
        unlockSyncTimer.restart()

        const luaStmts = []
        const classicCmds = []
        if (m && m.name) {
            luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
            classicCmds.push("focusmonitor " + m.name)
            luaStmts.push("hl.dsp.workspace.move({ workspace = " + phys + ", monitor = \"" + m.name + "\" })")
            classicCmds.push("moveworkspacetomonitor " + phys + " " + m.name)
            luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
            classicCmds.push("focusmonitor " + m.name)
        }
        luaStmts.push("hl.dsp.focus({ workspace = " + phys + " })")
        classicCmds.push("workspace " + phys)
        root.dispatchBatch(luaStmts, classicCmds, noWarp === true)
    }

    // Places every monitor into its own `i * 10 + ...` slice when transitioning
    // live from "default" into "separate" or "partial".
    function enterSlicedMode(targetMode) {
        if (NiriWorkspaces.running) {
            if (targetMode === "combined" || targetMode === "partial") {
                const activeRaw = Hyprland.focusedWorkspace?.id ?? 1
                const k = ((Math.max(1, activeRaw) - 1) % 10) + 1
                root.syncGroupToLogical(k, Hyprland.focusedMonitor?.name ?? "", true)
            }
            return
        }

        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0)
            return

        const focusTarget = (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            || root.lastFocusedMonitorName
            || mons[0].name
        const activeRaw = Hyprland.focusedWorkspace?.id ?? 1
        const focusedLogical = ((Math.max(1, activeRaw) - 1) % 10) + 1

        if (targetMode === "combined") {
            root.syncAllToLogical(focusedLogical, focusTarget, true)
            return
        }

        root.currentLogicalWorkspace = focusedLogical
        if (mons.length <= 1)
            return

        root._syncing = true
        unlockSyncTimer.restart()

        // Initialize higher-index monitors first so monitor 0's slice (1..10) is clear.
        for (let i = mons.length - 1; i >= 0; i--) {
            const m = mons[i]
            if (!m || !m.name)
                continue
            const idx = root.monitorIndex(m)
            const combined = (targetMode === "partial" && root.isMonitorCombined(m))
            const targetK = combined ? focusedLogical : (idx === 0 ? ((Math.max(1, m.activeWorkspace?.id ?? 1) - 1) % 10) + 1 : 1)
            const targetPhys = idx * 10 + targetK
            const curWs = m.activeWorkspace?.id ?? -1
            if (idx > 0 && curWs > 0 && curWs !== targetPhys)
                root._migrateWorkspaceWindows(curWs, targetPhys)
            if (curWs !== targetPhys) {
                root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
                root.dispatch("hl.dsp.workspace.move({ workspace = " + targetPhys + ", monitor = \"" + m.name + "\" })", "moveworkspacetomonitor " + targetPhys + " " + m.name)
                root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
                root.dispatch("hl.dsp.focus({ workspace = " + targetPhys + " })", "workspace " + targetPhys)
            }
        }

        if (focusTarget)
            root.dispatch("hl.dsp.focus({ monitor = \"" + focusTarget + "\" })", "focusmonitor " + focusTarget)
    }

    // Collapses sliced workspaces (> 10) back into Hyprland's default shared pool (1..10).
    function separateScreens() {
        if (NiriWorkspaces.running)
            return
        const mons = root.sortedMonitors()
        if (mons.length <= 1)
            return

        const focusTarget = (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            || root.lastFocusedMonitorName
            || mons[0].name

        const used = new Set([mons[0].activeWorkspace?.id ?? 1])
        const tls = Hyprland.toplevels?.values ?? []

        root._syncing = true
        unlockSyncTimer.restart()

        for (let i = 1; i < mons.length; i++) {
            const m = mons[i]
            if (!m || !m.name)
                continue
            const idx = root.monitorIndex(m)
            let targetWs = i + 1
            while (used.has(targetWs) && targetWs <= 10)
                targetWs++
            used.add(targetWs)

            const curWs = m.activeWorkspace?.id ?? -1
            for (let j = 0; j < tls.length; j++) {
                const t = tls[j]
                if (!t || !t.workspace)
                    continue
                const wId = t.workspace.id
                if (wId <= 10)
                    continue
                const sliceIdx = Math.floor((wId - 1) / 10)
                if (sliceIdx !== idx)
                    continue
                const destWs = (wId === curWs) ? targetWs : (((wId - 1) % 10) + 1)
                const addr = root.addrKey(t)
                if (addr !== "") {
                    root.dispatch(
                        "hl.dsp.window.move({ workspace = " + destWs + ", follow = false, window = \"address:" + addr + "\" })",
                        "movetoworkspacesilent " + destWs + ",address:" + addr
                    )
                }
            }

            if (curWs > 10) {
                root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
                root.dispatch("hl.dsp.workspace.move({ workspace = " + targetWs + ", monitor = \"" + m.name + "\" })", "moveworkspacetomonitor " + targetWs + " " + m.name)
                root.dispatch("hl.dsp.focus({ monitor = \"" + m.name + "\" })", "focusmonitor " + m.name)
                root.dispatch("hl.dsp.focus({ workspace = " + targetWs + " })", "workspace " + targetWs)
            }
        }

        if (focusTarget)
            root.dispatch("hl.dsp.focus({ monitor = \"" + focusTarget + "\" })", "focusmonitor " + focusTarget)
    }

    function allMonitorsAtLogical(logicalWs) {
        const k = ((Math.max(1, Math.round(Number(logicalWs) || 1)) - 1) % 10) + 1
        const mons = root.sortedMonitors()
        if (mons.length === 0)
            return false
        if (mons.length === 1)
            return (mons[0].activeWorkspace?.id ?? -1) === root.monitorIndex(mons[0]) * 10 + k
        for (let i = 0; i < mons.length; i++) {
            if ((mons[i].activeWorkspace?.id ?? -1) !== root.monitorIndex(mons[i]) * 10 + k)
                return false
        }
        return true
    }

    function scheduleMonitorRebind(alsoVerifyLater) {
        if (NiriWorkspaces.running || !root.usesSlices)
            return
        root._rebindPending = true
        if (LockState.systemSleeping || LockState.locked || LockState.wakeSettling)
            return
        monitorRebindTimer.restart()
        if (alsoVerifyLater === true)
            postWakeVerifyTimer.restart()
    }

    // Rebinds ALL existing sliced workspaces back onto their owning connected
    // monitors and restores each monitor's active slice workspace (e.g. after
    // sleep/wake or slow DisplayPort reconnect where Hyprland temporarily
    // evacuated workspaces from a slow-waking monitor like an OLED onto another).
    function rebindMonitorSlices() {
        if (NiriWorkspaces.running || !root.usesSlices) {
            root._rebindPending = false
            return
        }
        if (!root._startupSyncDone) {
            root.ensureStartupWorkspaceOne()
            return
        }
        if (LockState.systemSleeping || LockState.locked || LockState.wakeSettling) {
            root._rebindPending = true
            return
        }
        if (root._syncing) {
            root._rebindPending = true
            monitorRebindTimer.restart()
            return
        }

        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0)
            return

        const ownerBySlice = {}
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            if (!m || !m.name)
                continue
            ownerBySlice[root.monitorIndex(m)] = m
        }

        const luaStmts = []
        const classicCmds = []

        const workspaces = Hyprland.workspaces?.values ? Array.from(Hyprland.workspaces.values) : []
        workspaces.sort((a, b) => (a?.id ?? 0) - (b?.id ?? 0))
        for (let i = 0; i < workspaces.length; i++) {
            const w = workspaces[i]
            if (!w || !Number.isFinite(w.id) || w.id <= 0)
                continue
            const sliceIdx = Math.floor((w.id - 1) / 10)
            const owner = ownerBySlice[sliceIdx]
            if (!owner || !owner.name)
                continue
            const curMonName = w.monitor?.name ?? ""
            if (curMonName !== owner.name) {
                luaStmts.push("hl.dsp.workspace.move({ workspace = " + w.id + ", monitor = \"" + owner.name + "\" })")
                classicCmds.push("moveworkspacetomonitor " + w.id + " " + owner.name)
            }
        }

        const targetMonitors = mons.slice().sort((a, b) => root.monitorIndex(b) - root.monitorIndex(a))
        let activeMismatch = false
        for (let i = 0; i < targetMonitors.length; i++) {
            const m = targetMonitors[i]
            if (!m || !m.name)
                continue
            const idx = root.monitorIndex(m)
            const curWs = m.activeWorkspace?.id ?? -1
            const inOwnSlice = curWs > 0 && Math.floor((curWs - 1) / 10) === idx
            let targetK = 1
            if (root.isMonitorCombined(m)) {
                targetK = root.currentLogicalWorkspace
            } else if (inOwnSlice) {
                targetK = ((curWs - 1) % 10) + 1
                root._sliceCache.logicalByMon[m.name] = targetK
            } else {
                targetK = root._sliceCache.logicalByMon[m.name] || 1
            }
            const targetPhys = idx * 10 + targetK
            if (curWs !== targetPhys) {
                activeMismatch = true
                luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
                classicCmds.push("focusmonitor " + m.name)
                luaStmts.push("hl.dsp.workspace.move({ workspace = " + targetPhys + ", monitor = \"" + m.name + "\" })")
                classicCmds.push("moveworkspacetomonitor " + targetPhys + " " + m.name)
                luaStmts.push("hl.dsp.focus({ monitor = \"" + m.name + "\" })")
                classicCmds.push("focusmonitor " + m.name)
                luaStmts.push("hl.dsp.focus({ workspace = " + targetPhys + " })")
                classicCmds.push("workspace " + targetPhys)
            }
        }

        root._rebindPending = false
        if (luaStmts.length === 0)
            return

        if (activeMismatch) {
            const preferredMain = String(SettingsService.get("displays.main") || "").trim()
            const focusTarget = (root.lastFocusedMonitorName !== "" && mons.some(m => m && m.name === root.lastFocusedMonitorName))
                ? root.lastFocusedMonitorName
                : ((preferredMain !== "" && mons.some(m => m && m.name === preferredMain))
                    ? preferredMain
                    : (Hyprland.focusedMonitor?.name || mons[0].name))
            if (focusTarget) {
                luaStmts.push("hl.dsp.focus({ monitor = \"" + focusTarget + "\" })")
                classicCmds.push("focusmonitor " + focusTarget)
            }
        }

        root._syncing = true
        unlockSyncTimer.restart()
        root.dispatchBatch(luaStmts, classicCmds, true)
    }

    function scheduleStartupVerify() {
        if (!root.usesSlices || root._startupSyncDone)
            return
        if (root._startupAttempts >= 8) {
            root._startupSyncDone = true
            return
        }
        startupSyncTimer.restart()
    }

    function ensureStartupWorkspaceOne() {
        if (!SettingsService.loaded || !root.usesSlices || root._startupSyncDone)
            return
        if (NiriWorkspaces.running) {
            root._startupSyncDone = true
            root.syncAllToLogical(1, Hyprland.focusedMonitor?.name ?? "", true)
            return
        }
        root._rememberMonitors()
        const mons = root.sortedMonitors()
        if (mons.length === 0) {
            root._startupAttempts++
            root.scheduleStartupVerify()
            return
        }
        if (root.allMonitorsAtLogical(1)) {
            root.currentLogicalWorkspace = 1
            root.markStartupSyncDone()
            startupSyncTimer.stop()
            return
        }
        if (root._syncing) {
            root.scheduleStartupVerify()
            return
        }
        root._startupAttempts++
        const preferredMain = String(SettingsService.get("displays.main") || "").trim()
        const focusName = (preferredMain !== "" && mons.some(m => m && m.name === preferredMain))
            ? preferredMain
            : (Hyprland.focusedMonitor?.name || root.lastFocusedMonitorName || "")
        root.syncAllToLogical(1, focusName, true)
        root.scheduleStartupVerify()
    }

    function requestWorkspace(screen, monitor, workspace, noWarp) {
        root._startupSyncDone = true
        startupSyncTimer.stop()
        const ws = Math.max(1, Math.round(Number(workspace) || 1))
        const monName = monitor?.name || screen?.name || ""
        const targetMon = monitor || (monName !== "" ? monName : null)

        if (NiriWorkspaces.running) {
            if (root.mode === "combined" || (root.mode === "partial" && root.isMonitorCombined(targetMon))) {
                root.syncGroupToLogical(ws, monName, false, noWarp === true)
            } else if (monName !== "") {
                NiriWorkspaces.focus(monName, ws)
            }
            return
        }

        if (root.mode === "combined") {
            root.syncGroupToLogical(ws, monName, false, noWarp === true)
            root.scheduleAutoRecreate(monName)
            return
        }

        if (root.mode === "separate") {
            root.focusSingleMonitorLogical(targetMon, ws, noWarp === true)
            root.scheduleAutoRecreate(monName)
            return
        }

        if (root.mode === "partial") {
            if (root.isMonitorCombined(targetMon))
                root.syncGroupToLogical(ws, monName, false, noWarp === true)
            else
                root.focusSingleMonitorLogical(targetMon, ws, noWarp === true)
            root.scheduleAutoRecreate(monName)
            return
        }

        if (monitor && !monitor.focused && monitor.name) {
            root.dispatchBatch(
                [
                    "hl.dsp.focus({ monitor = \"" + monitor.name + "\" })",
                    "hl.dsp.focus({ workspace = " + ws + " })"
                ],
                [
                    "focusmonitor " + monitor.name,
                    "workspace " + ws
                ],
                noWarp === true
            )
            root.scheduleAutoRecreate(monName)
            return
        }

        root.dispatchBatch(
            ["hl.dsp.focus({ workspace = " + ws + " })"],
            ["workspace " + ws],
            noWarp === true
        )
        root.scheduleAutoRecreate(monName)
    }

    function moveActiveWindowToLogical(logicalWs) {
        if (NiriWorkspaces.running)
            return
        const ws = Math.max(1, Math.round(Number(logicalWs) || 1))
        const mon = Hyprland.focusedMonitor
        const monName = mon?.name || root.lastFocusedMonitorName || ""
        const targetPhys = root.usesSlices ? root.physicalIdFor(mon || monName, ws) : ws
        root.dispatch(
            "hl.dsp.window.move({ workspace = " + targetPhys + ", follow = false })",
            "movetoworkspacesilent " + targetPhys
        )
    }

    function stepWorkspaceFor(screen, monitor, delta, noWarp) {
        const d = parseInt(delta, 10)
        if (!Number.isFinite(d) || d === 0)
            return
        const mon = monitor || Hyprland.focusedMonitor
        const cur = root.activeWorkspaceFor(mon)
        const maxWs = root.usesSlices ? 10 : Math.max(10, Number(SettingsService.get("bar.workspaceCount")) || 5)
        let next = cur + d
        if (next < 1)
            next = 1
        if (next > maxWs)
            next = maxWs
        root.requestWorkspace(screen || null, mon, next, noWarp === true)
    }

    function stepWorkspace(delta) {
        root.stepWorkspaceFor(null, Hyprland.focusedMonitor, delta, false)
    }

    // Resolves monitor-qualified workspace entries (`MONITOR:PHYS:LOGICAL`) and
    // friendly label for hyprflow save/restore according to the active mode:
    //   - combined / partial (on combined monitor): every combined monitor's
    //     `m.name + ":" + (i*10+k) + ":" + k`
    //   - separate / partial (excluded monitor) / default: target monitor's
    //     `m.name + ":" + phys + ":" + logical`
    function workspaceSessionTarget(explicitMonitor) {
        const mons = root.sortedMonitors()
        const mon = explicitMonitor || Hyprland.focusedMonitor
            || (root.lastFocusedMonitorName !== "" ? mons.find(m => m && m.name === root.lastFocusedMonitorName) : null)
            || mons[0]
            || null
        const monName = mon?.name || root.lastFocusedMonitorName || ""

        if ((root.mode === "combined" || (root.mode === "partial" && root.isMonitorCombined(mon || monName)))
                && mons.length > 1) {
            const k = root.activeWorkspaceFor(mon)
            const entries = []
            for (let i = 0; i < mons.length; i++) {
                const m = mons[i]
                if (!m || !m.name || !root.isMonitorCombined(m))
                    continue
                const phys = root.monitorIndex(m) * 10 + k
                entries.push({
                    monitor: m.name,
                    phys: phys,
                    logical: k,
                    spec: m.name + ":" + phys + ":" + k,
                    seenKey: m.name + ":" + k
                })
            }
            if (entries.length > 0)
                return { label: "Workspace " + k + " (combined)", entries: entries }
        }

        if (monName !== "") {
            const logical = root.activeWorkspaceFor(mon)
            let phys = Number(mon?.activeWorkspace?.id ?? 0)
            if (!Number.isFinite(phys) || phys <= 0)
                phys = root.usesSlices ? root.physicalIdFor(mon || monName, logical) : logical
            if (Number.isFinite(phys) && phys > 0) {
                return {
                    label: "Workspace " + logical + " (" + monName + ")",
                    entries: [{
                        monitor: monName,
                        phys: phys,
                        logical: logical,
                        spec: monName + ":" + phys + ":" + logical,
                        seenKey: monName + ":" + logical
                    }]
                }
            }
        }

        return { label: "", entries: [] }
    }

    function runWorkspaceSession(subcmd, explicitMonitor) {
        if (NiriWorkspaces.running)
            return
        const target = root.workspaceSessionTarget(explicitMonitor || null)
        const argv = ["bash", root.sessionScript, subcmd]
        if (target.label !== "") {
            argv.push("--label")
            argv.push(target.label)
        }
        for (let i = 0; i < target.entries.length; i++)
            argv.push(target.entries[i].spec)
        Quickshell.execDetached(argv)
    }

    function saveWorkspace() {
        root.runWorkspaceSession("save-workspace", null)
    }

    function restoreWorkspace() {
        root.runWorkspaceSession("restore-workspace", null)
    }

    function saveWorkspaceFor(screen, monitor) {
        const mon = monitor || (screen ? Hyprland.monitorFor(screen) : null)
        root.runWorkspaceSession("save-workspace", mon)
    }

    function restoreWorkspaceFor(screen, monitor) {
        const mon = monitor || (screen ? Hyprland.monitorFor(screen) : null)
        root.runWorkspaceSession("restore-workspace", mon)
    }

    function saveSession(name) {
        if (NiriWorkspaces.running)
            return
        const s = String(name || "latest").trim() || "latest"
        Quickshell.execDetached(["bash", root.sessionScript, "save-session", s])
    }

    function restoreSession(name) {
        if (NiriWorkspaces.running)
            return
        const s = String(name || "latest").trim() || "latest"
        Quickshell.execDetached(["bash", root.sessionScript, "restore-session", s])
    }

    // ===== Auto recreate workspace on first create (session-scoped) =====
    function workspaceHasWindows(rawWsId) {
        const id = Number(rawWsId)
        if (!Number.isFinite(id) || id <= 0)
            return false
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (!t)
                continue
            if (DockService.isMinimized(t)) {
                if (Number(DockService.origins[t.address] ?? -1) === id)
                    return true
            } else if (Number(t.workspace?.id ?? -1) === id) {
                return true
            }
        }
        return false
    }

    function scheduleAutoRecreate(monName) {
        if (NiriWorkspaces.running || !SettingsService.loaded || !SettingsService.flag("workspaces.autoRecreate"))
            return
        if (monName)
            root._pendingRecreateMon = String(monName)
        autoRecreateTimer.restart()
    }

    function checkAutoRecreateFor(explicitMonitor) {
        if (NiriWorkspaces.running || !SettingsService.loaded || !root.seenLoaded)
            return
        if (LockState.systemSleeping || LockState.locked || LockState.wakeSettling)
            return
        if (!SettingsService.flag("workspaces.autoRecreate"))
            return
        const mon = explicitMonitor || Hyprland.focusedMonitor
        if (!mon)
            return
        const target = root.workspaceSessionTarget(mon)
        const entries = target.entries || []
        if (entries.length === 0)
            return

        const unseen = []
        const seenCopy = Object.assign({}, root.seenWorkspaces)
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i]
            if (seenCopy[entry.seenKey])
                continue
            seenCopy[entry.seenKey] = true
            unseen.push(entry)
        }
        if (unseen.length === 0)
            return
        root.seenWorkspaces = seenCopy

        const emptySpecs = []
        const occupiedKeys = []
        for (let i = 0; i < unseen.length; i++) {
            if (root.workspaceHasWindows(unseen[i].phys))
                occupiedKeys.push(unseen[i].seenKey)
            else
                emptySpecs.push(unseen[i].spec)
        }
        if (occupiedKeys.length > 0)
            Quickshell.execDetached(["bash", root.sessionScript, "mark-seen"].concat(occupiedKeys))
        if (emptySpecs.length > 0) {
            const argv = ["bash", root.sessionScript, "auto-restore-workspace"]
            if (target.label !== "") {
                argv.push("--label")
                argv.push(target.label)
            }
            for (let i = 0; i < emptySpecs.length; i++)
                argv.push(emptySpecs[i])
            Quickshell.execDetached(argv)
        }
    }

    function checkStartupAutoRecreate() {
        if (root._startupAutoRecreateDone || NiriWorkspaces.running || !SettingsService.loaded || !root.seenLoaded)
            return
        root._startupAutoRecreateDone = true
        if (!SettingsService.flag("workspaces.autoRecreate"))
            return
        const mons = root.sortedMonitors()
        for (let i = 0; i < mons.length; i++)
            root.checkAutoRecreateFor(mons[i])
    }

    function markStartupSyncDone() {
        root._startupSyncDone = true
        if (root.seenLoaded && !root._startupAutoRecreateDone)
            startupAutoRecreateTimer.restart()
    }

    Component.onCompleted: {
        root._rememberMonitors()
        if (SettingsService.loaded) {
            root._lastMode = root.mode
            if (root.usesSlices) {
                root.ensureStartupWorkspaceOne()
            } else {
                root.markStartupSyncDone()
            }
        }
    }

    Connections {
        target: SettingsService
        function onLoadedChanged() {
            if (!SettingsService.loaded)
                return
            root._rememberMonitors()
            root._lastMode = root.mode
            if (root.usesSlices) {
                root.ensureStartupWorkspaceOne()
            } else {
                root.markStartupSyncDone()
            }
        }
    }

    onModeChanged: {
        const prev = root._lastMode
        const next = root.mode
        root._lastMode = next

        const prevSliced = (prev === "combined" || prev === "separate" || prev === "partial")
        const nextSliced = root.usesSlices

        if (nextSliced) {
            if (!SettingsService.touched && !root._startupSyncDone) {
                root.ensureStartupWorkspaceOne()
                return
            }
            root._startupSyncDone = true
            startupSyncTimer.stop()

            if (!prevSliced) {
                root.enterSlicedMode(next)
            } else if (next === "combined" || next === "partial") {
                const focusName = Hyprland.focusedMonitor?.name || root.lastFocusedMonitorName || ""
                const mons = root.sortedMonitors()
                const refMon = (focusName !== "" && root.isMonitorCombined(focusName))
                    ? mons.find(m => m.name === focusName)
                    : mons.find(m => root.isMonitorCombined(m))
                const refRaw = refMon?.activeWorkspace?.id ?? root.currentLogicalWorkspace
                const k = root.logicalId(refRaw)
                root.syncGroupToLogical(k, focusName, false)
            }
            // combined/partial -> separate: every monitor is already in its own slice; nothing to move.
        } else if (prevSliced) {
            root._startupSyncDone = true
            startupSyncTimer.stop()
            root.separateScreens()
        }
    }

    Connections {
        target: Hyprland.monitors
        function onValuesChanged() {
            root._rememberMonitors()
            if (!root.usesSlices)
                return
            if (!root._startupSyncDone) {
                root.ensureStartupWorkspaceOne()
                return
            }
            root.scheduleMonitorRebind(true)
        }
    }

    Connections {
        target: LockState
        function onSystemSleepingChanged() {
            if (!root.usesSlices)
                return
            if (LockState.systemSleeping) {
                root._rebindPending = true
                monitorRebindTimer.stop()
                postWakeVerifyTimer.stop()
            } else {
                root.scheduleMonitorRebind(true)
            }
        }
        function onWakeSettlingChanged() {
            if (!root.usesSlices)
                return
            if (!LockState.wakeSettling && root._rebindPending)
                root.scheduleMonitorRebind(true)
        }
        function onLockedChanged() {
            if (!root.usesSlices)
                return
            if (!LockState.locked && root._rebindPending)
                root.scheduleMonitorRebind(true)
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "monitoradded" || event.name === "monitoraddedv2") {
                root._rememberMonitors()
                if (root.usesSlices && root._startupSyncDone)
                    root.scheduleMonitorRebind(true)
                return
            }
            if (event.name === "focusedmon" || event.name === "focusedmonv2") {
                const monName = String(event.data ?? "").split(",")[0].trim()
                if (monName !== "" && !LockState.systemSleeping && !LockState.locked && !LockState.wakeSettling)
                    root.lastFocusedMonitorName = monName
                return
            }
            if (event.name !== "workspace" && event.name !== "workspacev2")
                return
            const firstPart = String(event.data ?? "").split(",")[0].trim()
            const rawId = parseInt(firstPart, 10)
            if (!Number.isFinite(rawId) || rawId <= 0)
                return

            if (LockState.systemSleeping || LockState.locked || LockState.wakeSettling) {
                if (root.usesSlices)
                    root._rebindPending = true
                return
            }

            const activeMonName = Hyprland.focusedMonitor?.name || root.lastFocusedMonitorName || ""
            if (!root.usesSlices) {
                root.scheduleAutoRecreate(activeMonName)
                return
            }
            if (root._syncing)
                return
            if (!root._startupSyncDone) {
                root.ensureStartupWorkspaceOne()
                return
            }

            const k = root.logicalId(rawId)

            if (root.mode === "combined") {
                root.syncGroupToLogical(k, activeMonName, false)
                root.scheduleAutoRecreate(activeMonName)
                return
            }

            if (root.mode === "partial") {
                if (root.isMonitorCombined(activeMonName)) {
                    root.syncGroupToLogical(k, activeMonName, false)
                } else {
                    const idx = root.monitorIndex(activeMonName)
                    if (Math.floor((rawId - 1) / 10) !== idx)
                        root.focusSingleMonitorLogical(activeMonName, k)
                    else
                        root._recordMonitorLogical(activeMonName, rawId)
                }
                root.scheduleAutoRecreate(activeMonName)
                return
            }

            if (root.mode === "separate") {
                const idx = root.monitorIndex(activeMonName)
                if (Math.floor((rawId - 1) / 10) !== idx)
                    root.focusSingleMonitorLogical(activeMonName, k)
                else
                    root._recordMonitorLogical(activeMonName, rawId)
                root.scheduleAutoRecreate(activeMonName)
            }
        }
    }

    IpcHandler {
        target: "workspaces"

        function focus(ws: string): void {
            const n = parseInt(ws, 10)
            if (!Number.isFinite(n) || n <= 0)
                return
            const mon = Hyprland.focusedMonitor
            const monName = mon?.name || root.lastFocusedMonitorName || ""
            root.requestWorkspace(null, mon || (monName !== "" ? { name: monName, focused: true } : null), n)
        }

        function moveWindow(ws: string): void {
            const n = parseInt(ws, 10)
            if (!Number.isFinite(n) || n <= 0)
                return
            root.moveActiveWindowToLogical(n)
        }

        function step(delta: string): void {
            root.stepWorkspace(delta)
        }

        function cycleMode(): void {
            const order = ["default", "combined", "separate", "partial"]
            const idx = order.indexOf(root.mode)
            root.setMode(order[(idx + 1) % order.length])
        }

        function saveWorkspace(): void {
            root.saveWorkspace()
        }

        function restoreWorkspace(): void {
            root.restoreWorkspace()
        }

        function saveSession(): void {
            root.saveSession("latest")
        }

        function restoreSession(): void {
            root.restoreSession("latest")
        }
    }
}
