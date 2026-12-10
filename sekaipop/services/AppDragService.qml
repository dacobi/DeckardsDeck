pragma Singleton
import QtQuick
import Quickshell

// Coordinates dragging an application icon from the Cyberdeck Apps screen
// (LauncherFace.qml / AppResultRow.qml) or from the Dock (Dock.qml) onto any
// unlocked Launcher widget (LauncherBar.qml), with a floating overlay icon
// (AppDragGhost.qml).
Singleton {
    id: root

    property bool active: false
    // { id, name, icon, exec, wmClass }
    property var app: null
    property string screenName: ""
    property string sourceKind: "apps" // "apps" | "dock"
    // Cursor position in screen pixels of `screenName`.
    property real cursorX: 0
    property real cursorY: 0
    // True when the cursor is currently over an unlocked LauncherBar drop zone.
    property bool overLauncher: false
    property bool overLocked: false
    property string targetLauncherId: ""
    property int targetIndex: -1

    property var targets: []

    function registerTarget(win) {
        if (!win || root.targets.indexOf(win) >= 0)
            return
        const next = root.targets.slice()
        next.push(win)
        root.targets = next
    }

    function unregisterTarget(win) {
        const next = root.targets.filter(t => t !== win)
        if (next.length !== root.targets.length)
            root.targets = next
    }

    // Converts a local point (x, y) inside `item` to full screen coordinates on its monitor.
    function toScreenPoint(item, x, y) {
        if (!item)
            return { x: x, y: y }
        const p = item.mapToItem(null, x, y)
        const w = item.QsWindow ? item.QsWindow.window : null
        if (!w || !w.screen)
            return { x: p.x, y: p.y }
        const sw = w.screen.width
        const sh = w.screen.height
        const ww = w.width || sw
        const wh = w.height || sh
        const bleed = typeof w.bleed === "number" ? Math.ceil(w.bleed) : 0
        const ml = (w.margins && typeof w.margins.left === "number") ? w.margins.left : 0
        const mr = (w.margins && typeof w.margins.right === "number") ? w.margins.right : 0
        const mt = (w.margins && typeof w.margins.top === "number") ? w.margins.top : 0
        const mb = (w.margins && typeof w.margins.bottom === "number") ? w.margins.bottom : 0
        let ox = 0
        if (w.anchors) {
            if (w.anchors.left && !w.anchors.right)
                ox = ml
            else if (w.anchors.right && !w.anchors.left)
                ox = Math.round(sw - ww - mr)
            else if (!w.anchors.left && !w.anchors.right)
                ox = Math.round((sw - ww) / 2)
            else
                ox = ml
        }
        let oy = 0
        if (w.anchors) {
            if (w.anchors.top && !w.anchors.bottom)
                oy = mt
            else if (w.anchors.bottom && !w.anchors.top)
                oy = Math.round(sh - wh - mb + bleed)
            else if (!w.anchors.top && !w.anchors.bottom)
                oy = Math.round((sh - wh) / 2)
            else
                oy = mt
        }
        return { x: ox + p.x, y: oy + p.y }
    }

    function normalizeApp(raw) {
        if (!raw)
            return null
        const entry = raw.app ? raw.app : raw
        const id = String(raw.id || entry.id || raw.wmClass || raw.class || raw.name || "").trim()
        const name = String(raw.name || entry.name || id || "App").trim()
        const icon = String(raw.icon || entry.icon || raw.iconName || "").trim()
        const exec = String(raw.exec || (entry.command ? entry.command.join(" ") : "") || "").trim()
        const wmClass = String(raw.wmClass || raw.class || entry.startupClass || "").trim()
        if (id === "" && name === "")
            return null
        return {
            id: id !== "" ? id : name.toLowerCase().replace(/\s+/g, "-"),
            name: name,
            icon: icon,
            exec: exec,
            wmClass: wmClass
        }
    }

    function startDrag(rawApp, screenName, screenX, screenY, sourceKind) {
        const norm = root.normalizeApp(rawApp)
        if (!norm)
            return false
        const src = typeof sourceKind === "string" && sourceKind !== "" ? sourceKind : "apps"
        // If dragging from the Apps screen, ensure at least one Launcher exists and is visible.
        if (src === "apps")
            LauncherBarService.ensureOne(screenName || "")
        root.app = norm
        root.screenName = screenName || ""
        root.sourceKind = src
        root.cursorX = screenX
        root.cursorY = screenY
        root.overLauncher = false
        root.overLocked = false
        root.targetLauncherId = ""
        root.targetIndex = -1
        root.active = true
        root.updateDrag(screenX, screenY)
        return true
    }

    function updateDrag(screenX, screenY) {
        if (!root.active)
            return
        root.cursorX = screenX
        root.cursorY = screenY
        let hit = false
        let hitLocked = false
        let lid = ""
        let idx = -1
        for (const t of root.targets) {
            if (!t || !t.screen || (root.screenName !== "" && t.screen.name !== root.screenName))
                continue
            const res = t.testAppDrag(screenX, screenY)
            if (res && res.hit) {
                if (res.locked) {
                    hitLocked = true
                } else if (!hit) {
                    hit = true
                    lid = res.launcherId || ""
                    idx = res.index
                } else if (t.clearExternalDrag) {
                    t.clearExternalDrag()
                }
            }
        }
        root.overLauncher = hit
        root.overLocked = !hit && hitLocked
        root.targetLauncherId = lid
        root.targetIndex = idx
    }

    function endDrag() {
        if (!root.active)
            return false
        const dropped = root.overLauncher && root.app !== null && root.targetLauncherId !== ""
        const appToAdd = root.app
        const lid = root.targetLauncherId
        const atIdx = root.targetIndex
        root.active = false
        root.app = null
        root.overLauncher = false
        root.overLocked = false
        root.targetLauncherId = ""
        root.targetIndex = -1
        for (const t of root.targets) {
            if (t && t.clearExternalDrag)
                t.clearExternalDrag()
        }
        if (dropped) {
            const added = LauncherBarService.addApp(lid, appToAdd, atIdx)
            if (added && root.sourceKind === "dock")
                LauncherBarService.claimLaunch(lid, appToAdd)
            return added
        }
        return false
    }

    function cancelDrag() {
        if (!root.active)
            return
        root.active = false
        root.app = null
        root.overLauncher = false
        root.overLocked = false
        root.targetLauncherId = ""
        root.targetIndex = -1
        for (const t of root.targets) {
            if (t && t.clearExternalDrag)
                t.clearExternalDrag()
        }
    }
}
