pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../modules/common/functions/WindowLayoutMath.js" as WLM

// The two things the dock (Dock.qml) needs from Hyprland that Quickshell's own
// window list does not give it:
//
// 1. MINIMIZING. Hyprland has no "minimize". The usual answer, and the one used
//    here: send the window to a hidden special workspace ("special:dockmin"). It
//    vanishes from the screen but stays open, and the dock still lists it (its
//    key shows a hollow dot). Restoring sends it back to the workspace it came
//    from (remembered in `origins`, in memory — after a shell reload it comes
//    back to the workspace you are on instead) and focuses it.
//
// 2. WINDOW GEOMETRY, for "Smart hide": the dock hides only while a window is
//    in its way. `hyprctl clients -j` / `monitors -j` are read (and only while at
//    least one dock is in smart-hide mode) whenever Hyprland says a window
//    opened, moved, resized or went full screen.
//
//   import qs.services
//   DockService.minimize(toplevel) / restore(toplevel) / isMinimized(toplevel)
//   DockService.covers("DP-1", { x, y, w, h })   // a window overlaps this rect (screen pixels)
Singleton {
    id: root

    readonly property string specialName: "dockmin"
    readonly property bool usingLua: Hyprland.usingLua !== false

    // window address -> the workspace id it was minimized from
    property var origins: ({})

    // String(wsId) -> { windows: { hexAddr -> { address, at, size, floating, fullscreen, focusHistoryID } }, focusedAddr: "" }
    // Snapshotted on Hide All so Show All restores exact tiled BSP splits, split ratios,
    // floating geometry, fullscreen state, and prior focus.
    property var hiddenLayouts: ({})

    // Emitted when the Bar's Dock pill is clicked while the Dock is on a screen edge
    // (auto-hide / smart-hide): Dock.qml instances listen and toggle temporary reveal.
    signal barDockToggleRequested(string screenName)

    function triggerBarDock(screenName) {
        if (!SettingsService.flag("dock.visible")) {
            SettingsService.set("dock.visible", true)
            root.barDockToggleRequested(String(screenName || ""))
            return
        }
        const m = SettingsService.get("dock.hideMode")
        const autoOn = m === "auto" || m === "smart" || SettingsService.flag("dock.autoHide")
        if (autoOn && !PinnedAppsService.dockPinned) {
            root.barDockToggleRequested(String(screenName || ""))
        } else {
            SettingsService.set("dock.visible", false)
        }
    }

    function isMinimized(t) {
        const n = t && t.workspace ? (t.workspace.name ?? "") : ""
        return n === "special:" + root.specialName
    }

    function addrOf(t) {
        return t.address
    }

    // The address as `hyprctl` and the dispatchers want it: "0x...". Quickshell's own
    // toplevel address may come without the prefix, and a dispatch with a bare address
    // finds no window (nothing happens, no error). Used by every dock dispatch.
    function hexAddr(address) {
        return WLM.hexAddr(address)
    }

    function originOf(rawAddress) {
        if (rawAddress === undefined || rawAddress === null)
            return -1
        const s = String(rawAddress)
        const b = WLM.bareAddr(s)
        const h = WLM.hexAddr(s)
        const v = root.origins[s] ?? root.origins[b] ?? root.origins[h]
        const n = Number(v)
        return Number.isFinite(n) && n > 0 ? n : -1
    }

    function toplevelKeyForHex(hex) {
        const want = WLM.hexAddr(hex)
        if (want === "")
            return ""
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (t && WLM.hexAddr(t.address) === want)
                return String(t.address)
        }
        return WLM.bareAddr(want)
    }

    function moveTo(rawAddress, workspace) {
        const address = root.hexAddr(rawAddress)
        if (workspace === root.specialName) {
            Hyprland.dispatch(root.usingLua
                ? "hl.dsp.window.move({ workspace = \"special:" + root.specialName + "\", follow = false, window = \"address:" + address + "\" })"
                : "movetoworkspacesilent special:" + root.specialName + ",address:" + address)
        } else {
            Hyprland.dispatch(root.usingLua
                ? "hl.dsp.window.move({ workspace = " + workspace + ", follow = false, window = \"address:" + address + "\" })"
                : "movetoworkspacesilent " + workspace + ",address:" + address)
        }
    }

    function focusAddress(rawAddress, workspace) {
        const address = root.hexAddr(rawAddress)
        if (workspace !== null && workspace !== undefined && workspace > 0) {
            Hyprland.dispatch(root.usingLua
                ? "hl.dsp.focus({ workspace = " + workspace + " })"
                : "workspace " + workspace)
        }
        Hyprland.dispatch(root.usingLua
            ? "hl.dsp.focus({ window = \"address:" + address + "\" })"
            : "focuswindow address:" + address)
    }

    function minimize(t) {
        if (!t || root.isMinimized(t))
            return
        const ws = t.workspace ? t.workspace.id : null
        const next = Object.assign({}, root.origins)
        if (ws !== null && ws > 0)
            next[t.address] = ws
        root.origins = next
        root.moveTo(t.address, root.specialName)
    }

    // Back to the workspace it was on (else the one you are on) and focus it.
    function restore(t, focus) {
        if (!t || !root.isMinimized(t))
            return
        let ws = root.originOf(t.address)
        if (ws <= 0)
            ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
        root.moveTo(t.address, ws)
        if (focus !== false)
            root.focusAddress(t.address, ws)
        const next = Object.assign({}, root.origins)
        delete next[t.address]
        delete next[WLM.bareAddr(t.address)]
        delete next[WLM.hexAddr(t.address)]
        root.origins = next
        const wsKey = String(ws)
        const hex = WLM.hexAddr(t.address)
        if (root.hiddenLayouts[wsKey] && root.hiddenLayouts[wsKey].windows && root.hiddenLayouts[wsKey].windows[hex]) {
            const nextLayouts = Object.assign({}, root.hiddenLayouts)
            const nextWins = Object.assign({}, nextLayouts[wsKey].windows)
            delete nextWins[hex]
            if (Object.keys(nextWins).length > 0)
                nextLayouts[wsKey] = { windows: nextWins, focusedAddr: nextLayouts[wsKey].focusedAddr === hex ? "" : nextLayouts[wsKey].focusedAddr }
            else
                delete nextLayouts[wsKey]
            root.hiddenLayouts = nextLayouts
        }
    }

    // ===== Bulk Hide All / Show All (layout-preserving) =====
    property var _pendingHideWsIds: []

    Process {
        id: hideAllFetch
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: hideAllOut
            onStreamFinished: root._finishHideAll(hideAllOut.text)
        }
    }

    function hideAllOnWorkspaces(wsIds) {
        const clean = []
        const seen = {}
        const list = Array.isArray(wsIds) ? wsIds : [wsIds]
        for (let i = 0; i < list.length; i++) {
            const id = Math.round(Number(list[i]))
            if (Number.isFinite(id) && id > 0 && !seen[id]) {
                seen[id] = true
                clean.push(id)
            }
        }
        if (clean.length === 0)
            return
        root._pendingHideWsIds = clean
        if (hideAllFetch.running)
            return
        hideAllFetch.running = true
    }

    function _finishHideAll(rawJson) {
        const wsIds = root._pendingHideWsIds
        root._pendingHideWsIds = []
        if (!wsIds || wsIds.length === 0)
            return
        let list = []
        try {
            list = JSON.parse(rawJson)
        } catch (e) {
            console.warn("[dock] hideAll couldn't parse hyprctl clients:", e)
            return
        }
        if (!Array.isArray(list))
            return

        const wsSet = {}
        for (let i = 0; i < wsIds.length; i++)
            wsSet[wsIds[i]] = true

        const nextOrigins = Object.assign({}, root.origins)
        const nextLayouts = Object.assign({}, root.hiddenLayouts)
        const bestFocus = {}
        const lua = []
        const classic = []

        for (let i = 0; i < list.length; i++) {
            const c = list[i]
            if (!c || c.mapped === false || !c.workspace)
                continue
            const wsName = String(c.workspace.name || "")
            if (wsName.indexOf("special:") === 0)
                continue
            const ws = Math.round(Number(c.workspace.id))
            if (!Number.isFinite(ws) || ws <= 0 || !wsSet[ws])
                continue
            const hex = WLM.hexAddr(c.address)
            if (hex === "")
                continue

            const originKey = root.toplevelKeyForHex(hex)
            if (originKey !== "")
                nextOrigins[originKey] = ws

            const wsKey = String(ws)
            const prevEntry = nextLayouts[wsKey] || { windows: {}, focusedAddr: "" }
            const winsMap = Object.assign({}, prevEntry.windows)
            const fhist = Number.isFinite(Number(c.focusHistoryID)) ? Number(c.focusHistoryID) : 9999
            winsMap[hex] = {
                address: hex,
                at: Array.isArray(c.at) ? [Number(c.at[0]) || 0, Number(c.at[1]) || 0] : [0, 0],
                size: Array.isArray(c.size) ? [Number(c.size[0]) || 0, Number(c.size[1]) || 0] : [0, 0],
                floating: c.floating === true,
                fullscreen: Number(c.fullscreen || 0),
                focusHistoryID: fhist
            }
            if (bestFocus[wsKey] === undefined || fhist < bestFocus[wsKey].rank)
                bestFocus[wsKey] = { rank: fhist, addr: hex }
            nextLayouts[wsKey] = {
                windows: winsMap,
                focusedAddr: bestFocus[wsKey] ? bestFocus[wsKey].addr : prevEntry.focusedAddr
            }

            lua.push("hl.dsp.window.move({ workspace = \"special:" + root.specialName + "\", follow = false, window = \"address:" + hex + "\" })")
            classic.push("movetoworkspacesilent special:" + root.specialName + ",address:" + hex)
        }

        if (lua.length === 0)
            return
        root.origins = nextOrigins
        root.hiddenLayouts = nextLayouts
        WorkspaceSyncService.dispatchBatch(lua, classic, true)
    }

    function showAllOnWorkspaces(wsIds) {
        const wsSet = {}
        const orderedWs = []
        const list = Array.isArray(wsIds) ? wsIds : [wsIds]
        for (let i = 0; i < list.length; i++) {
            const id = Math.round(Number(list[i]))
            if (Number.isFinite(id) && id > 0 && !wsSet[id]) {
                wsSet[id] = true
                orderedWs.push(id)
            }
        }
        if (orderedWs.length === 0)
            return

        const byWs = {}
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (!t || !root.isMinimized(t))
                continue
            const ws = root.originOf(t.address)
            if (ws <= 0 || !wsSet[ws])
                continue
            const wsKey = String(ws)
            if (!byWs[wsKey])
                byWs[wsKey] = []
            byWs[wsKey].push(t)
        }

        const nextOrigins = Object.assign({}, root.origins)
        const nextLayouts = Object.assign({}, root.hiddenLayouts)
        const allLua = []
        const allClassic = []

        for (let wi = 0; wi < orderedWs.length; wi++) {
            const ws = orderedWs[wi]
            const wsKey = String(ws)
            const minList = byWs[wsKey]
            if (!minList || minList.length === 0)
                continue

            const savedLayout = root.hiddenLayouts[wsKey]
            const savedWins = (savedLayout && savedLayout.windows) ? savedLayout.windows : ({})
            const tiledWithLayout = []
            const extraTiled = []
            const floatingWins = []
            const liveHexSet = {}

            for (let j = 0; j < minList.length; j++) {
                const t = minList[j]
                const hex = WLM.hexAddr(t.address)
                liveHexSet[hex] = true
                delete nextOrigins[t.address]
                delete nextOrigins[WLM.bareAddr(t.address)]
                delete nextOrigins[hex]

                const snap = savedWins[hex]
                if (snap) {
                    if (snap.floating)
                        floatingWins.push(snap)
                    else
                        tiledWithLayout.push(snap)
                } else {
                    extraTiled.push({ address: hex })
                }
            }

            let focusAddr = ""
            if (savedLayout && savedLayout.focusedAddr && liveHexSet[savedLayout.focusedAddr])
                focusAddr = savedLayout.focusedAddr
            else if (minList.length > 0)
                focusAddr = WLM.hexAddr(minList[0].address)

            const plan = WLM.buildRestoreBatch(ws, tiledWithLayout, extraTiled, floatingWins, focusAddr)
            for (let k = 0; k < plan.lua.length; k++)
                allLua.push(plan.lua[k])
            for (let k = 0; k < plan.classic.length; k++)
                allClassic.push(plan.classic[k])

            delete nextLayouts[wsKey]
        }

        if (allLua.length === 0)
            return
        root.origins = nextOrigins
        root.hiddenLayouts = nextLayouts
        WorkspaceSyncService.dispatchBatch(allLua, allClassic, true, true)
    }

    // ===== geometry for smart hide =====
    property var holders: ({})
    readonly property bool wanted: Object.keys(root.holders).length > 0

    // Each dock that is in smart-hide mode holds a key while it is. The key is the
    // dock window's own (newHoldKey), never one it shares with another dock: keyed by
    // monitor, a dock rebuilt on the same monitor (the shell builds it twice at startup)
    // found the key already held and skipped its own claim, and the old dock let go of it
    // on its way out. With nobody holding, the window list was never asked for again and
    // window events were ignored, so Smart hide stayed on whatever it had last seen, or on
    // nothing at all: the dock stood over a maximized window (issue #116).
    property int keysGiven: 0

    // A key for a new holder, unique for the life of the shell. Call it once, when the
    // holder is built (not from a binding: it counts up).
    function newHoldKey(prefix) {
        root.keysGiven += 1
        return prefix + "#" + root.keysGiven
    }

    function hold(key, on) {
        if (!key)
            return
        const has = key in root.holders
        if (has === on)
            return
        const next = Object.assign({}, root.holders)
        if (on)
            next[key] = true
        else
            delete next[key]
        root.holders = next
    }

    property var clients: []
    property var monitors: []

    // The first windows list AND monitors list have come back. Until then `covers` has
    // nothing to go on (it says "nothing is in the way"), so Smart hide waits for this at
    // startup instead of showing the dock over the windows.
    property bool clientsSeen: false
    property bool monitorsSeen: false
    readonly property bool ready: root.clientsSeen && root.monitorsSeen

    onWantedChanged: {
        if (root.wanted)
            root.refresh()
    }

    // Until the first windows AND monitors lists have come back, ask again every 400 ms. A
    // read that fails (Hyprland still starting, or a half-written answer) used to be tried
    // again only when Hyprland next reported a window event, which can be minutes away, and
    // Smart hide cannot tell what is in the way until it has an answer.
    Timer {
        interval: 400
        repeat: true
        running: root.wanted && !root.ready
        onTriggered: root.refresh()
    }

    function refresh() {
        if (getClients.running || getMonitors.running) {
            root.again = true
            return
        }
        getClients.running = true
        getMonitors.running = true
    }

    property bool again: false

    function afterFetch() {
        if (root.again && !getClients.running && !getMonitors.running) {
            root.again = false
            root.refresh()
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (!root.wanted)
                return
            // Layer-shell and screencast events fire constantly (this shell's own
            // popups are layers) and never move a window.
            if (event.name === "openlayer" || event.name === "closelayer" || event.name === "screencast")
                return
            debounce.restart()
        }
    }

    Timer {
        id: debounce
        interval: 60
        onTriggered: root.refresh()
    }

    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsOut
            onStreamFinished: {
                try {
                    root.clients = JSON.parse(clientsOut.text)
                    root.clientsSeen = true
                } catch (e) {
                    console.warn("[dock] couldn't parse hyprctl clients:", e)
                }
            }
        }
        onExited: root.afterFetch()
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsOut
            onStreamFinished: {
                try {
                    root.monitors = JSON.parse(monitorsOut.text)
                    root.monitorsSeen = true
                } catch (e) {
                    console.warn("[dock] couldn't parse hyprctl monitors:", e)
                }
            }
        }
        onExited: root.afterFetch()
    }

    // Does any window on the monitor's visible workspace overlap `rect`
    // ({ x, y, w, h } in that monitor's own pixels, the top-left corner being 0,0)?
    // Minimized and hidden windows never count.
    function covers(screenName, rect) {
        let mon = null
        for (const m of root.monitors) {
            if (m.name === screenName) {
                mon = m
                break
            }
        }
        if (!mon || !mon.activeWorkspace)
            return false
        const ws = mon.activeWorkspace.id
        for (const c of root.clients) {
            if (c.mapped === false || c.hidden === true)
                continue
            if (!c.workspace || c.workspace.id !== ws)
                continue
            const cx = c.at[0] - mon.x
            const cy = c.at[1] - mon.y
            if (cx < rect.x + rect.w && cx + c.size[0] > rect.x
                    && cy < rect.y + rect.h && cy + c.size[1] > rect.y)
                return true
        }
        return false
    }
}
