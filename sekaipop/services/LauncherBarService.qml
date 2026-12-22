pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import "../modules/common/functions/LauncherBarMath.js" as LBM

// State for the multi-instance "Launcher" screen-edge widget (LauncherBar.qml).
// Holds any number of independently configured Launcher bars (alignment, size,
// hiding mode, always-on-top, lock, hover delay, and pinned apps), persists them
// to ~/.local/state/sekaipop/launcher-bar.json (scripts/state/launcherbar-state.sh),
// and tracks running-app ownership so apps belonging to a Launcher show their open
// state in the Launcher rather than in the Dock's unpinned open-app section.
Singleton {
    id: root

    property bool loaded: false
    property bool shown: false

    // Multi-instance records (same pattern as ImageService.qml):
    // `ids` is only reassigned on structural add/remove; `slots` ({ id, screen })
    // updates only on add/remove or monitor reassignment so shell.qml Variants
    // keeps live windows across edits and cleanly unmounts/remounts per monitor.
    property var items: []
    property var byId: ({})
    property var ids: []
    property var slots: []
    readonly property int count: root.items.length

    // Bumped whenever apps, shown state, or launch claims change so Dock.qml
    // refreshes its unpinned open-app slots immediately.
    property int ownershipRev: 0

    // Maps normalized window/app class key -> launcherId when an app is launched
    // from a specific Launcher (breaks ties when the same app lives in 2+ Launchers).
    property var launchClaims: ({})

    // Runtime window-launch correlation so ANY app launched from a Launcher icon
    // (including Flatpak / Wine / mismatched-WM_CLASS apps) stays bound to that
    // Launcher icon and is never sucked up by WorkspaceClip or Dock.
    property var windowClaims: ({})       // hexAddr -> { launcherId, appId, cls }
    property var learnedClassMap: ({})    // normClassKey(cls) -> { launcherId, appId }
    property var _pendingLaunches: []     // [{ launcherId, appId, item, startedAt, knownAddrs }]

    // Non-empty while the Cyberdeck Apps screen was opened from a Launcher's "+" button:
    // clicking an app in Cyberdeck adds it to this Launcher and closes Cyberdeck instead of launching.
    property string pickingLauncherId: ""

    // True a moment after startup load completes so newly added launchers pop in.
    property bool settled: false
    Timer {
        interval: 1500
        running: root.loaded
        onTriggered: root.settled = true
    }

    // Legacy convenience properties (kept for compatibility with settings/scripts).
    property string screenName: ""
    property real posX: -1
    property real posY: -1
    property real posScale: 0
    readonly property var apps: {
        const out = []
        for (const r of root.items) {
            if (r && Array.isArray(r.apps)) {
                for (const a of r.apps)
                    out.push(a)
            }
        }
        return out
    }

    readonly property string script: Directories.script("state/launcherbar-state.sh")

    function copy(v) {
        return JSON.parse(JSON.stringify(v))
    }

    function rec(id) {
        return root.byId[id] ?? null
    }

    function _slotsChanged(list) {
        if (list.length !== root.slots.length)
            return true
        for (let i = 0; i < list.length; i++) {
            const cur = root.slots[i]
            const nxt = list[i]
            if (!cur || !nxt || cur.id !== nxt.id || cur.screen !== String(nxt.screen || ""))
                return true
        }
        return false
    }

    function isScreenConnected(screenName) {
        const name = String(screenName || "")
        if (name === "")
            return Quickshell.screens.length > 0
        for (const s of Quickshell.screens) {
            if (s && s.name === name)
                return true
        }
        return false
    }

    function commit(list, structural) {
        const map = {}
        for (const r of list)
            map[r.id] = r
        root.items = list
        root.byId = map
        if (structural)
            root.ids = list.map(r => r.id)
        if (structural || root._slotsChanged(list))
            root.slots = list.map(r => ({ id: r.id, screen: String(r.screen || "") }))
        root.ownershipRev++
    }

    function countOn(screenName) {
        let n = 0
        for (const r of root.items) {
            if (EditMode.homeScreen(r.screen) === screenName)
                n++
        }
        return n
    }

    // ===== visibility & instance lifecycle =====
    function setShown(value) {
        const next = value === true
        if (next && root.loaded && root.items.length === 0) {
            root.addLauncher("")
            return
        }
        root.shown = next
        root.ownershipRev++
        root.persist()
    }

    // Ensure at least one launcher exists and is shown on `screenName` (e.g. on drag start).
    function ensureOne(screenName) {
        if (!root.loaded)
            return ""
        const home = EditMode.homeScreen(typeof screenName === "string" ? screenName : "")
        if (root.items.length === 0)
            return root.addLauncher(home)
        if (!root.shown) {
            root.shown = true
            root.ownershipRev++
            root.persist()
        }
        return root.items[0].id
    }

    function addLauncher(screenName, position, edgeOffset, scale, orientation) {
        if (!root.loaded)
            return ""
        const home = EditMode.homeScreen(typeof screenName === "string" ? screenName : "")
        const autoPlace = LBM.pickNewPlacement(root.items, home)
        const pos = (typeof position === "string" && LBM.POSITIONS.indexOf(position) >= 0)
            ? position : autoPlace.position
        const orient = (typeof orientation === "string" && LBM.ORIENTATIONS.indexOf(orientation) >= 0)
            ? orientation : LBM.defaultOrientation(pos)
        const off = (typeof edgeOffset === "number" && isFinite(edgeOffset))
            ? edgeOffset : autoPlace.edgeOffset
        const sc = (typeof scale === "number" && scale > 0) ? scale : 0
        const rec = LBM.normalize({
            id: LBM.newId(),
            screen: home,
            position: pos,
            orientation: orient,
            edgeOffset: off,
            scale: sc
        })
        if (!rec)
            return ""
        root.shown = true
        root.commit(root.items.concat([rec]), true)
        root.saveNow()
        if (EditMode.active)
            EditMode.select("launcherbar:" + rec.id)
        return rec.id
    }

    function removeLauncher(id) {
        const old = root.byId[id]
        if (!old)
            return false
        ClipService.setAttachedHover(EditMode.homeScreen(old.screen), id, false)
        if (root.pickingLauncherId === id)
            root.pickingLauncherId = ""
        if (EditMode.editTarget === "launcherbar:" + id)
            EditMode.select("")
        const next = root.items.filter(r => r.id !== id)
        // Drop launch claims belonging to the deleted launcher.
        const nextClaims = {}
        for (const k in root.launchClaims) {
            if (root.launchClaims[k] !== id)
                nextClaims[k] = root.launchClaims[k]
        }
        root.launchClaims = nextClaims
        root._dropOwnershipFor(id, "")
        if (next.length === 0)
            root.shown = false
        root.commit(next, true)
        root.saveNow()
        return true
    }

    function updateLauncher(id, patch, now) {
        const old = root.byId[id]
        if (!old || !patch || typeof patch !== "object")
            return false
        const merged = Object.assign({}, old, patch, { id: id })
        if (patch.position !== undefined && patch.position !== old.position) {
            if (patch.orientation === undefined)
                merged.orientation = LBM.defaultOrientation(patch.position)
            if (patch.growReverse === undefined)
                merged.growReverse = false
        } else if (patch.orientation !== undefined && patch.orientation !== old.orientation && patch.growReverse === undefined) {
            merged.growReverse = false
        }
        if (patch.clipAttached === false) {
            merged.clipEdge = ""
            if (!merged.locked)
                merged.collapsed = false
        }
        if (patch.locked === false && !merged.clipAttached)
            merged.collapsed = false
        const next = LBM.normalize(merged)
        if (!next)
            return false
        root.commit(root.items.map(r => r.id === id ? next : r), false)
        if (now === true)
            root.saveNow()
        else
            root.persist()
        return true
    }

    // ===== Workspace Clip attachment & live inheritance =====
    function hasAttachedLauncher(screenName, edge, excludeId) {
        const home = EditMode.homeScreen(String(screenName || ""))
        const wantEdge = String(edge || "")
        for (let i = 0; i < root.items.length; i++) {
            const r = root.items[i]
            if (!r || !r.clipAttached || r.id === excludeId)
                continue
            if (EditMode.homeScreen(r.screen) !== home)
                continue
            if (wantEdge === "" || r.clipEdge === "" || r.clipEdge === wantEdge)
                return true
        }
        return false
    }

    function clipInheritPatch(screenName, preferredEdge) {
        const home = EditMode.homeScreen(String(screenName || ""))
        const clipRec = ClipService.recFor(home)
        const live = ClipService.liveAnchorFor(home)
        const scr = Quickshell.screens.find(s => s.name === home) ?? null
        const ui = scr ? Math.max(0.25, ShellScale.forScreen(scr)) : 1
        const sw = scr ? (scr.width / ui) : 1920
        const sh = scr ? (scr.height / ui) : 1080
        const snapInput = live ?? {
            anchorX: 0,
            anchorY: 0,
            anchorSize: (clipRec ? clipRec.iconSize : LBM.DEFAULT_ICON_SIZE) + 24,
            position: clipRec ? clipRec.position : "right",
            orientation: clipRec ? clipRec.orientation : "vertical"
        }
        const geo = LBM.clipSnapPlacement(snapInput, sw, sh, null, null, preferredEdge || "")
        const out = {
            clipEdge: geo ? geo.edge : (preferredEdge || ""),
            position: geo ? geo.position : "top",
            orientation: geo ? geo.orientation : "horizontal",
            growReverse: geo ? geo.growReverse : false,
            reserveSpace: false
        }
        if (clipRec) {
            out.iconSize = clipRec.iconSize
            out.style = clipRec.style
            out.hideMode = clipRec.hideMode
            out.alwaysOnTop = clipRec.alwaysOnTop
            out.autoShrink = clipRec.autoShrink
            out.shrinkHoverOpen = clipRec.shrinkHoverOpen
            out.shrinkHoverDelayMs = clipRec.shrinkHoverDelayMs
            out.shrinkStayMs = clipRec.shrinkStayMs
        }
        return out
    }

    function snapToClip(id, screenName, preferredEdge) {
        const old = root.byId[id]
        if (!old || !ClipService.active)
            return false
        const home = EditMode.homeScreen(String(screenName || old.screen || ""))
        const inherited = root.clipInheritPatch(home, preferredEdge)
        const patch = Object.assign({
            screen: home,
            clipAttached: true
        }, inherited)
        const targetEdge = patch.clipEdge
        const nextList = root.items.map(r => {
            if (r.id === id)
                return LBM.normalize(Object.assign({}, r, patch, { id: id }))
            if (r.clipAttached && EditMode.homeScreen(r.screen) === home
                    && (targetEdge === "" || r.clipEdge === "" || r.clipEdge === targetEdge)) {
                ClipService.setAttachedHover(home, r.id, false)
                return LBM.normalize(Object.assign({}, r, {
                    clipAttached: false,
                    clipEdge: "",
                    collapsed: r.locked ? r.collapsed : false
                }))
            }
            return r
        }).filter(Boolean)
        root.commit(nextList, false)
        root.saveNow()
        return true
    }

    function detachFromClip(id, extraPatch) {
        const old = root.byId[id]
        if (!old)
            return false
        ClipService.setAttachedHover(EditMode.homeScreen(old.screen), id, false)
        const patch = Object.assign({}, (extraPatch && typeof extraPatch === "object") ? extraPatch : {}, {
            clipAttached: false,
            clipEdge: ""
        })
        if (!old.locked && patch.locked !== true)
            patch.collapsed = false
        return root.updateLauncher(id, patch, true)
    }

    function syncAttachedLaunchers() {
        if (!root.loaded || !ClipService.active || root.items.length === 0)
            return
        let changed = false
        const nextList = root.items.map(r => {
            if (!r || !r.clipAttached)
                return r
            // Never overwrite a monitor-assigned launcher's Clip attachment while
            // its monitor is temporarily disconnected (e.g. slow DPMS wake).
            if (r.screen && r.screen !== "" && !root.isScreenConnected(r.screen))
                return r
            const home = EditMode.homeScreen(r.screen)
            const inh = root.clipInheritPatch(home, r.clipEdge)
            const candidate = LBM.normalize(Object.assign({}, r, inh, { id: r.id, clipAttached: true }))
            if (!candidate)
                return r
            if (candidate.clipEdge !== r.clipEdge
                    || candidate.position !== r.position
                    || candidate.orientation !== r.orientation
                    || candidate.growReverse !== r.growReverse
                    || candidate.iconSize !== r.iconSize
                    || candidate.style !== r.style
                    || candidate.hideMode !== r.hideMode
                    || candidate.alwaysOnTop !== r.alwaysOnTop
                    || candidate.autoShrink !== r.autoShrink
                    || candidate.shrinkHoverOpen !== r.shrinkHoverOpen
                    || candidate.shrinkHoverDelayMs !== r.shrinkHoverDelayMs
                    || candidate.shrinkStayMs !== r.shrinkStayMs) {
                changed = true
                return candidate
            }
            return r
        })
        if (changed) {
            root.commit(nextList, false)
            root.persist()
        }
    }

    Connections {
        target: ClipService
        function onRevChanged() { root.syncAttachedLaunchers() }
    }

    function setPosition(x, y, screen, scale) {
        // Legacy compatibility wrapper
        if (!root.loaded)
            return
        root.posX = x
        root.posY = y
        if (typeof scale === "number" && scale > 0)
            root.posScale = scale
        if (typeof screen === "string" && screen !== "")
            root.screenName = screen
        root.saveNow()
    }

    // ===== per-launcher app management =====
    function resolveWmClass(raw) {
        if (!raw)
            return ""
        const explicit = String(raw.wmClass || raw.class || "").trim()
        if (explicit !== "")
            return explicit
        const id = String(raw.id || "").trim()
        const name = String(raw.name || "").trim()
        const entries = DesktopEntries.applications ? DesktopEntries.applications.values : []
        const key = LBM.normClassKey(id)
        const nameKey = LBM.normClassKey(name)
        for (let i = 0; i < entries.length; i++) {
            const e = entries[i]
            if (!e)
                continue
            if ((key !== "" && LBM.normClassKey(e.id) === key)
                    || (nameKey !== "" && LBM.normClassKey(e.name) === nameKey)) {
                if (e.startupClass && String(e.startupClass).trim() !== "")
                    return String(e.startupClass).trim()
                return String(e.id || id).replace(/\.desktop$/i, "")
            }
        }
        return id
    }

    function indexOfApp(launcherId, appId) {
        const r = root.byId[launcherId]
        if (!r || !appId)
            return -1
        const key = LBM.normClassKey(appId)
        return r.apps.findIndex(a => LBM.normClassKey(a.id) === key
            || (a.wmClass && LBM.normClassKey(a.wmClass) === key))
    }

    function hasApp(launcherId, appId) {
        return root.indexOfApp(launcherId, appId) >= 0
    }

    function addApp(launcherId, raw, at) {
        let targetId = launcherId
        if (!targetId || !root.byId[targetId]) {
            if (root.items.length === 0)
                targetId = root.addLauncher("")
            else
                targetId = root.items[0].id
        }
        const r = root.byId[targetId]
        if (!r || !raw || r.locked)
            return false
        let payload = raw
        if (typeof raw === "string") {
            const want = LBM.normClassKey(raw)
            const entries = DesktopEntries.applications ? DesktopEntries.applications.values : []
            let matched = null
            for (let i = 0; i < entries.length; i++) {
                const e = entries[i]
                if (e && (LBM.normClassKey(e.id) === want || String(e.id || "") === raw)) {
                    matched = e
                    break
                }
            }
            payload = matched ? {
                id: String(matched.id || raw),
                name: String(matched.name || raw),
                icon: String(matched.icon || ""),
                wmClass: matched.startupClass ? String(matched.startupClass) : ""
            } : { id: raw, name: raw, icon: "" }
        }
        const norm = LBM.normalizeApp(Object.assign({}, payload, {
            wmClass: root.resolveWmClass(payload)
        }))
        if (!norm)
            return false
        const existingIdx = root.indexOfApp(targetId, norm.id)
        const nextApps = root.copy(r.apps)
        if (existingIdx >= 0) {
            nextApps.splice(existingIdx, 1)
            let target = (at === undefined || at < 0 || at > nextApps.length) ? existingIdx : at
            if (at !== undefined && at > existingIdx)
                target = Math.max(0, Math.min(nextApps.length, at - 1))
            nextApps.splice(target, 0, norm)
        } else {
            const i = (at === undefined || at < 0 || at > nextApps.length) ? nextApps.length : at
            nextApps.splice(i, 0, norm)
        }
        return root.updateLauncher(targetId, { apps: nextApps }, true)
    }

    function removeAppAt(launcherId, index) {
        const r = root.byId[launcherId]
        if (!r || r.locked || index < 0 || index >= r.apps.length)
            return false
        const removed = r.apps[index]
        if (removed && removed.id)
            root._dropOwnershipFor(launcherId, removed.id)
        const nextApps = root.copy(r.apps)
        nextApps.splice(index, 1)
        return root.updateLauncher(launcherId, { apps: nextApps }, true)
    }

    function removeAt(index) {
        if (root.items.length === 0)
            return false
        return root.removeAppAt(root.items[0].id, index)
    }

    function removeApp(launcherId, appId) {
        const idx = root.indexOfApp(launcherId, appId)
        if (idx < 0)
            return false
        return root.removeAppAt(launcherId, idx)
    }

    function moveApp(launcherId, from, to) {
        const r = root.byId[launcherId]
        if (!r || r.locked)
            return false
        const n = r.apps.length
        if (from < 0 || from >= n || to < 0 || to >= n || from === to)
            return false
        const nextApps = root.copy(r.apps)
        const item = nextApps.splice(from, 1)[0]
        nextApps.splice(to, 0, item)
        return root.updateLauncher(launcherId, { apps: nextApps }, true)
    }

    function move(from, to) {
        if (root.items.length === 0)
            return false
        return root.moveApp(root.items[0].id, from, to)
    }

    function clearApps(launcherId) {
        if (!launcherId) {
            // Clear all launchers
            let changed = false
            const next = root.items.map(r => {
                if (r.apps.length > 0) {
                    changed = true
                    return LBM.normalize(Object.assign({}, r, { apps: [] }))
                }
                return r
            })
            root.windowClaims = ({})
            root.learnedClassMap = ({})
            root._pendingLaunches = []
            if (changed) {
                root.commit(next, false)
                root.saveNow()
            }
            return
        }
        const r = root.byId[launcherId]
        if (!r || r.apps.length === 0)
            return
        root._dropOwnershipFor(launcherId, "")
        root.updateLauncher(launcherId, { apps: [] }, true)
    }

    function clear() {
        root.clearApps("")
    }

    // ===== launching & running-app ownership =====
    function _hasLiveApp(launcherId, appId) {
        if (!root.shown || GameModeService.enabled || !launcherId || !appId)
            return false
        const rec = root.byId[launcherId]
        if (!rec || !Array.isArray(rec.apps))
            return false
        for (let i = 0; i < rec.apps.length; i++) {
            if (rec.apps[i] && rec.apps[i].id === appId)
                return true
        }
        return false
    }

    function _dropOwnershipFor(launcherId, appId) {
        const lid = String(launcherId || "")
        const aid = String(appId || "")
        let dirty = false
        const nextWin = {}
        for (const k in root.windowClaims) {
            const c = root.windowClaims[k]
            if (c && c.launcherId === lid && (aid === "" || c.appId === aid))
                dirty = true
            else
                nextWin[k] = c
        }
        const nextLearned = {}
        for (const k in root.learnedClassMap) {
            const c = root.learnedClassMap[k]
            if (c && c.launcherId === lid && (aid === "" || c.appId === aid))
                dirty = true
            else
                nextLearned[k] = c
        }
        root._pendingLaunches = root._pendingLaunches.filter(p => !(p.launcherId === lid && (aid === "" || p.appId === aid)))
        if (dirty) {
            root.windowClaims = nextWin
            root.learnedClassMap = nextLearned
            root.ownershipRev++
        }
    }

    function claimLaunch(launcherId, item) {
        if (!launcherId || !item)
            return
        const next = Object.assign({}, root.launchClaims)
        const toks = LBM.appTokens(item)
        for (let i = 0; i < toks.length; i++) {
            if (toks[i].length >= 2)
                next[toks[i]] = launcherId
        }
        root.launchClaims = next
        const now = Date.now()
        const knownAddrs = {}
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const hx = DockService.hexAddr(tls[i]?.address)
            if (hx !== "")
                knownAddrs[hx] = true
        }
        const pruned = root._pendingLaunches.filter(p => (now - p.startedAt) < 15000)
        pruned.push({
            launcherId: launcherId,
            appId: String(item.id || ""),
            item: item,
            startedAt: now,
            knownAddrs: knownAddrs
        })
        root._pendingLaunches = pruned
        root.ownershipRev++
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "closewindow") {
                const closed = DockService.hexAddr(String(event.data ?? "").trim())
                if (closed !== "" && root.windowClaims[closed]) {
                    const next = Object.assign({}, root.windowClaims)
                    delete next[closed]
                    root.windowClaims = next
                    root.ownershipRev++
                }
                return
            }
            if (event.name !== "openwindow" || root._pendingLaunches.length === 0)
                return
            const raw = String(event.data ?? "")
            const c1 = raw.indexOf(",")
            const c2 = c1 >= 0 ? raw.indexOf(",", c1 + 1) : -1
            const c3 = c2 >= 0 ? raw.indexOf(",", c2 + 1) : -1
            if (c3 < 0)
                return
            const addr = DockService.hexAddr(raw.slice(0, c1))
            if (addr === "")
                return
            const rawCls = raw.slice(c2 + 1, c3).trim()
            const title = raw.slice(c3 + 1).trim()
            const effCls = (title === "Echoes Of XMMS" || title === "EOX Playlist") ? "eox" : rawCls
            const now = Date.now()
            const active = root._pendingLaunches.filter(p => (now - p.startedAt) < 15000)
            root._pendingLaunches = active
            if (active.length === 0)
                return

            const desktopId = root.resolvedDesktopIdForClass(effCls)
            let matched = null
            // 1. Prefer an exact class/desktop match among recent launcher clicks.
            for (let i = active.length - 1; i >= 0; i--) {
                const p = active[i]
                if (!p.knownAddrs[addr] && LBM.matchesApp(effCls, p.item, desktopId)) {
                    matched = p
                    break
                }
            }
            // 2. Fallback: correlate newly opened mismatched-class app (e.g. Wine / Flatpak)
            //    to the most recent Launcher click, ignoring Quickshell's own shell surfaces.
            if (!matched && effCls !== "" && LBM.normClassKey(effCls) !== "org.quickshell") {
                const staticOwner = root._staticOwnerLauncherForClass(effCls, desktopId)
                for (let i = active.length - 1; i >= 0; i--) {
                    const p = active[i]
                    if (!p.knownAddrs[addr] && (staticOwner === "" || staticOwner === p.launcherId)) {
                        matched = p
                        break
                    }
                }
            }
            if (!matched || !root._hasLiveApp(matched.launcherId, matched.appId))
                return

            const nextWin = Object.assign({}, root.windowClaims)
            nextWin[addr] = { launcherId: matched.launcherId, appId: matched.appId, cls: effCls }
            root.windowClaims = nextWin

            const clsKey = LBM.normClassKey(effCls)
            if (clsKey !== "" && clsKey !== "org.quickshell") {
                const nextLearned = Object.assign({}, root.learnedClassMap)
                nextLearned[clsKey] = { launcherId: matched.launcherId, appId: matched.appId }
                root.learnedClassMap = nextLearned
            }
            root.ownershipRev++
        }
    }

    // Launch an app entry from a specific Launcher bar.
    function launch(launcherId, item) {
        // Support legacy 1-arg signature launch(item)
        if (typeof launcherId === "object" && item === undefined) {
            item = launcherId
            launcherId = root.items.length > 0 ? root.items[0].id : ""
        }
        if (!item)
            return
        root.claimLaunch(launcherId, item)
        const id = LBM.normClassKey(item.id)
        const name = LBM.normClassKey(item.name)
        const entries = DesktopEntries.applications ? DesktopEntries.applications.values : []
        for (let i = 0; i < entries.length; i++) {
            const e = entries[i]
            if (!e)
                continue
            if ((id !== "" && LBM.normClassKey(e.id) === id)
                    || (name !== "" && LBM.normClassKey(e.name) === name)) {
                DefaultAppsService.launchDesktopEntry(e)
                return
            }
        }
        if (item.exec && String(item.exec).trim() !== "") {
            DefaultAppsService.launchExecString(item.exec)
            return
        }
        if (item.id && String(item.id).trim() !== "")
            Quickshell.execDetached(["gtk-launch", String(item.id)])
    }

    function resolvedDesktopIdForClass(cls) {
        if (!cls)
            return ""
        try {
            const e = DesktopEntries.heuristicLookup(cls)
            if (e && e.id)
                return String(e.id).replace(/\.desktop$/i, "")
        } catch (err) {}
        return ""
    }

    function _staticOwnerLauncherForClass(cls, desktopId) {
        if (!cls || !root.shown || GameModeService.enabled || root.items.length === 0)
            return ""
        const did = desktopId !== undefined ? desktopId : root.resolvedDesktopIdForClass(cls)
        const winToks = LBM.classTokens(cls)
        if (did !== "") {
            for (const t of LBM.classTokens(did)) {
                if (winToks.indexOf(t) < 0)
                    winToks.push(t)
            }
        }
        // 1. Honor explicit launch claim first (important when same app is in 2+ launchers).
        for (let i = 0; i < winToks.length; i++) {
            const claimedId = root.launchClaims[winToks[i]]
            if (claimedId && root.byId[claimedId]) {
                const rec = root.byId[claimedId]
                for (let j = 0; j < rec.apps.length; j++) {
                    if (LBM.matchesApp(cls, rec.apps[j], did))
                        return claimedId
                }
            }
        }
        // 2. Otherwise match the first active Launcher containing this app.
        for (let i = 0; i < root.items.length; i++) {
            const rec = root.items[i]
            if (!rec || !Array.isArray(rec.apps))
                continue
            for (let j = 0; j < rec.apps.length; j++) {
                if (LBM.matchesApp(cls, rec.apps[j], did))
                    return rec.id
            }
        }
        return ""
    }

    // Returns the ID of the active Launcher that owns running window class `cls`,
    // or "" if no active Launcher contains a matching app (so Clip/Dock handle it normally).
    function ownerLauncherForClass(cls) {
        if (!cls || !root.shown || GameModeService.enabled || root.items.length === 0)
            return ""
        const clsKey = LBM.normClassKey(cls)
        const learned = clsKey !== "" ? root.learnedClassMap[clsKey] : null
        if (learned && root._hasLiveApp(learned.launcherId, learned.appId))
            return learned.launcherId
        return root._staticOwnerLauncherForClass(cls)
    }

    // Consumed by Dock.qml and WorkspaceClip.qml to suppress open-app icons owned by an active Launcher.
    function ownsRunningClass(cls) {
        const rev = root.ownershipRev
        return root.ownerLauncherForClass(cls) !== ""
    }

    function ownsWindowAddress(addr) {
        const rev = root.ownershipRev
        const hex = DockService.hexAddr(addr)
        if (hex === "")
            return false
        const c = root.windowClaims[hex]
        return !!(c && root._hasLiveApp(c.launcherId, c.appId))
    }

    function ownerForWindowAddress(addr) {
        const rev = root.ownershipRev
        const hex = DockService.hexAddr(addr)
        if (hex === "")
            return null
        const c = root.windowClaims[hex]
        return (c && root._hasLiveApp(c.launcherId, c.appId)) ? c : null
    }

    function isWindowBoundToApp(addr, cls, launcherId, appId) {
        const rev = root.ownershipRev
        const hex = DockService.hexAddr(addr)
        if (hex !== "") {
            const c = root.windowClaims[hex]
            if (c && c.launcherId === launcherId && c.appId === appId && root._hasLiveApp(launcherId, appId))
                return true
        }
        const clsKey = LBM.normClassKey(cls)
        if (clsKey !== "") {
            const learned = root.learnedClassMap[clsKey]
            if (learned && learned.launcherId === launcherId && learned.appId === appId && root._hasLiveApp(launcherId, appId))
                return true
        }
        return false
    }

    function matchesWindowClass(cls, app) {
        const desktopId = root.resolvedDesktopIdForClass(cls)
        return LBM.matchesApp(cls, app, desktopId)
    }

    // ===== external Wayland drops =====
    property var dropQueue: []

    function addDrop(launcherId, drop, atIndex) {
        // Legacy 2-arg fallback: addDrop(drop, atIndex)
        if (typeof launcherId !== "string") {
            atIndex = drop
            drop = launcherId
            launcherId = root.items.length > 0 ? root.items[0].id : ""
        }
        const rec = root.byId[launcherId]
        if (!rec || rec.locked || !drop)
            return
        const urls = []
        if (drop.urls && drop.urls.length > 0) {
            for (let i = 0; i < drop.urls.length; i++)
                urls.push(String(drop.urls[i]))
        } else if (drop.text && String(drop.text).trim() !== "") {
            for (const line of String(drop.text).split(/\r?\n/)) {
                const t = line.trim()
                if (t !== "" && !t.startsWith("#"))
                    urls.push(t)
            }
        }
        if (urls.length === 0)
            return

        const filePaths = []
        const entries = DesktopEntries.applications ? DesktopEntries.applications.values : []
        let insertAt = (atIndex === undefined || atIndex < 0) ? rec.apps.length : atIndex

        for (const rawUrl of urls) {
            const clean = decodeURIComponent(String(rawUrl).replace(/^file:\/\//, "")).trim()
            const base = clean.slice(clean.lastIndexOf("/") + 1).replace(/\.desktop$/i, "")
            let matched = null
            for (let i = 0; i < entries.length; i++) {
                const e = entries[i]
                if (!e)
                    continue
                const eid = String(e.id || "").replace(/\.desktop$/i, "")
                if (eid.toLowerCase() === base.toLowerCase()
                        || String(e.name || "").toLowerCase() === base.toLowerCase()) {
                    matched = e
                    break
                }
            }
            if (matched) {
                root.addApp(launcherId, {
                    id: String(matched.id || base).replace(/\.desktop$/i, ""),
                    name: matched.name || base,
                    icon: matched.icon || "",
                    exec: "",
                    wmClass: (matched.startupClass && String(matched.startupClass).trim() !== "")
                        ? String(matched.startupClass).trim()
                        : String(matched.id || base).replace(/\.desktop$/i, "")
                }, insertAt)
                insertAt++
            } else {
                filePaths.push(clean)
            }
        }

        if (filePaths.length > 0) {
            root.dropQueue = root.dropQueue.concat([{
                launcherId: launcherId,
                at: insertAt,
                files: filePaths
            }])
            root.pumpDropQueue()
        }
    }

    function pumpDropQueue() {
        if (desktopParser.running || root.dropQueue.length === 0)
            return
        const job = root.dropQueue[0]
        root.dropQueue = root.dropQueue.slice(1)
        desktopParser.job = job
        desktopParser.command = ["sh", root.script, "parse-desktop"].concat(job.files)
        desktopParser.running = true
    }

    Process {
        id: desktopParser
        property var job: null
        stdout: StdioCollector {
            onStreamFinished: {
                const j = desktopParser.job
                if (!j)
                    return
                const rec = root.byId[j.launcherId]
                let at = j.at < 0 ? (rec ? rec.apps.length : 0) : j.at
                for (const line of text.split("\n")) {
                    if (!line)
                        continue
                    const parts = line.split("\t")
                    if (parts.length >= 2) {
                        root.addApp(j.launcherId, {
                            id: parts[0],
                            name: parts[1],
                            icon: parts[2] || "",
                            exec: parts[3] || "",
                            wmClass: parts[0]
                        }, at)
                        at++
                    }
                }
            }
        }
        onExited: root.pumpDropQueue()
    }

    // ===== persistence =====
    function snapshot() {
        return JSON.stringify({
            version: 2,
            shown: root.shown,
            items: root.items
        })
    }

    function restore(text) {
        try {
            const parsed = JSON.parse(text)
            const fb = {
                screen: SettingsService.get("launcherbar.screen") || "",
                position: SettingsService.get("launcherbar.position") || "left",
                style: SettingsService.get("launcherbar.style") || "float",
                hideMode: SettingsService.get("launcherbar.hideMode") || "off",
                iconSize: SettingsService.get("launcherbar.iconSize") || LBM.DEFAULT_ICON_SIZE
            }
            const state = LBM.migrateState(parsed, fb)
            root.shown = state.shown && state.items.length > 0
            root.commit(state.items, true)
        } catch (e) {
            // No file yet or unreadable: start empty.
        }
        root.loaded = true
    }

    Process {
        running: true
        command: ["sh", root.script, "load"]
        stdout: StdioCollector {
            onStreamFinished: root.restore(text)
        }
    }

    function persist() {
        if (root.loaded)
            saveTimer.restart()
    }

    function saveNow() {
        if (!root.loaded)
            return
        saveTimer.stop()
        saver.save(root.snapshot())
    }

    Timer {
        id: saveTimer
        interval: 250
        onTriggered: saver.save(root.snapshot())
    }

    Process {
        id: saver
        property var pending: null

        function save(json) {
            if (saver.running) {
                saver.pending = json
                return
            }
            saver.pending = null
            saver.exec(["sh", root.script, "save", json])
        }

        onExited: {
            if (saver.pending !== null) {
                const json = saver.pending
                saver.pending = null
                saver.exec(["sh", root.script, "save", json])
            }
        }
    }
}
