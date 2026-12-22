import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Native GPU-accelerated Blade Noir Cyberpunk Launcher & Picker for Deckard's Deck.
// True 45-degree TR/BL cut corners via CyberBox, instant ~5-10ms resident opening,
// transparent click-outside-to-dismiss, and full keyboard/mouse navigation across:
//   - APPS   (DesktopEntries via AppSource, 2-col compact list + 4-col Grid toggle)
//   - RUN    (cached PATH binaries + direct shell command execution)
//   - TERM   (cached PATH binaries + command execution in configured terminal)
//   - WINS   (live Hyprland open windows via HyprlandData)
//   - CLIP   (cliphist history -> wl-copy)
//   - EMOJI  (cached emojis.txt dataset -> wl-copy)
Scope {
    id: host

    property bool open: false
    property string mode: "apps"        // "apps" | "run" | "term" | "window" | "clip" | "emoji"
    property string appsView: "list"    // "list" (2-col compact) | "grid" (4-col icons)
    property var targetScreen: null
    property var appSource: null
    property string query: ""
    property int selectedIndex: 0

    // Cached datasets for non-app modes
    property var _pathBins: []
    property double _pathFetchedAt: 0
    property var _clipRows: []
    property bool _clipLoading: false
    property bool _clipAvailable: true
    property var _emojiRows: []
    property bool _emojiLoaded: false
    property var _winRows: []

    readonly property var mt: Theme.of(win)
    readonly property real uiScale: ShellScale.forScreen(host.targetScreen)
    readonly property int cardWidth: 720
    readonly property int cardHeight: 484

    readonly property var mainTabs: [
        { id: "apps",   label: "APPS" },
        { id: "run",    label: "RUN" },
        { id: "term",   label: "TERM" },
        { id: "window", label: "WINS" }
    ]

    readonly property var pickerTabs: [
        { id: "clip",  label: "CLIP",  icon: "content_paste" },
        { id: "emoji", label: "EMOJI", icon: "mood" }
    ]

    readonly property string modeLabel: {
        switch (host.mode) {
            case "run":    return "RUN"
            case "term":   return "TERM"
            case "window": return "WINS"
            case "clip":   return "CLIP"
            case "emoji":  return "EMOJI"
            default:       return "APPS"
        }
    }

    readonly property string placeholderText: {
        switch (host.mode) {
            case "run":    return "RUN COMMAND OR BINARY..."
            case "term":   return "RUN IN TERMINAL..."
            case "window": return "SWITCH WINDOW..."
            case "clip":   return "SEARCH CLIPBOARD..."
            case "emoji":  return "SEARCH EMOJI..."
            default:       return "SEARCH SUBSYSTEM..."
        }
    }

    readonly property int columns: {
        if (host.mode === "apps")
            return host.appsView === "grid" ? 4 : 2
        if (host.mode === "run" || host.mode === "term" || host.mode === "emoji")
            return 2
        return 1
    }

    readonly property int rowHeight: {
        if (host.mode === "apps" && host.appsView === "grid")
            return 94
        if (host.mode === "window")
            return 46
        return 42
    }

    function normalizeMode(m) {
        const s = String(m || "apps").trim().toLowerCase()
        if (s === "drun" || s === "app" || s === "apps" || s === "")
            return "apps"
        if (s === "run" || s === "cmd" || s === "exec")
            return "run"
        if (s === "term" || s === "terminal")
            return "term"
        if (s === "win" || s === "wins" || s === "window" || s === "windows")
            return "window"
        if (s === "clip" || s === "clipboard")
            return "clip"
        if (s === "emoji" || s === "emojis")
            return "emoji"
        return "apps"
    }

    function focusedScreen() {
        const screens = Quickshell.screens
        if (!screens || screens.length === 0)
            return null
        const mon = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : ""
        if (mon !== "") {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i] && screens[i].name === mon)
                    return screens[i]
            }
        }
        return screens[0]
    }

    function iconUrl(raw) {
        const s = String(raw || "")
        if (s === "")
            return ""
        if (s.startsWith("file://") || s.startsWith("image://") || s.startsWith("qrc:/"))
            return s
        return s.startsWith("/") ? ("file://" + s) : s
    }

    function resolveTerminalBin() {
        let t = String(DefaultAppsService.effectiveTerminal || "kitty").trim()
        if (t.endsWith(".desktop"))
            t = t.slice(0, -8)
        const dot = t.lastIndexOf(".")
        if (dot >= 0 && dot < t.length - 1)
            t = t.slice(dot + 1)
        return t || "kitty"
    }

    function ensureModeData(m) {
        if (m === "apps") {
            if (host.appSource && host.appSource.sync)
                host.appSource.sync()
        } else if (m === "run" || m === "term") {
            const now = Date.now()
            if (host._pathBins.length === 0 || (now - host._pathFetchedAt) > 60000) {
                if (!pathScanProc.running)
                    pathScanProc.running = true
            }
        } else if (m === "window") {
            HyprlandData.updateAll()
            host.rebuildWindowRows()
        } else if (m === "clip") {
            host._clipLoading = true
            if (clipListProc.running)
                clipListProc.running = false
            clipListProc.running = true
        } else if (m === "emoji") {
            if (!host._emojiLoaded && !emojiLoadProc.running)
                emojiLoadProc.running = true
        }
    }

    function openMode(m, scr) {
        if (WelcomeService.active || LockState.phase !== "idle")
            return
        const nm = host.normalizeMode(m)
        host.targetScreen = scr || host.focusedScreen()
        host.mode = nm
        host.query = ""
        host.selectedIndex = 0
        host.open = true
        host.ensureModeData(nm)
        focusTimer.restart()
    }

    function toggleMode(m, scr) {
        const nm = host.normalizeMode(m)
        if (host.open && host.mode === nm) {
            host.close()
            return
        }
        host.openMode(nm, scr)
    }

    function close() {
        host.open = false
        host.query = ""
        host.selectedIndex = 0
        focusTimer.stop()
    }

    function switchMode(m) {
        const nm = host.normalizeMode(m)
        if (host.mode === nm)
            return
        host.mode = nm
        host.query = ""
        host.selectedIndex = 0
        host.ensureModeData(nm)
        focusTimer.restart()
    }

    function cycleMode(step) {
        const order = ["apps", "run", "term", "window"]
        const idx = order.indexOf(host.mode)
        if (idx < 0) {
            host.switchMode("apps")
            return
        }
        const next = (idx + step + order.length) % order.length
        host.switchMode(order[next])
    }

    function rebuildWindowRows() {
        const list = HyprlandData.windowList || []
        const activeWs = Hyprland.focusedWorkspace ? Number(Hyprland.focusedWorkspace.id) : -999
        const rows = []
        for (let i = 0; i < list.length; i++) {
            const w = list[i]
            if (!w || !w.mapped || !w.address)
                continue
            const wsId = (w.workspace && w.workspace.id !== undefined) ? Number(w.workspace.id) : 0
            const wsName = (w.workspace && w.workspace.name) ? String(w.workspace.name) : String(wsId)
            const cls = String(w["class"] || w.initialClass || "")
            const title = String(w.title || cls || w.address)
            let iconName = ""
            try {
                const de = DesktopEntries.heuristicLookup(cls) || DesktopEntries.heuristicLookup(String(w.initialClass || ""))
                if (de && de.icon)
                    iconName = String(de.icon)
            } catch (e) {}
            rows.push({
                kind: "window",
                key: String(w.address),
                address: String(w.address),
                wsId: wsId,
                wsName: wsName,
                activeWs: wsId === activeWs,
                wmClass: cls,
                title: title,
                icon: iconName,
                searchL: (title + " " + cls + " " + wsName).toLowerCase()
            })
        }
        rows.sort((a, b) => {
            if (a.activeWs !== b.activeWs)
                return a.activeWs ? -1 : 1
            if (a.wsId !== b.wsId)
                return a.wsId - b.wsId
            return a.title.localeCompare(b.title)
        })
        host._winRows = rows
    }

    readonly property int totalCount: {
        if (!host.open)
            return 0
        switch (host.mode) {
            case "apps":
                return (host.appSource && host.appSource.entries) ? host.appSource.entries.length : 0
            case "run":
            case "term":
                return host._pathBins.length
            case "window":
                return host._winRows.length
            case "clip":
                return host._clipRows.length
            case "emoji":
                return host._emojiRows.length
            default:
                return 0
        }
    }

    readonly property var items: {
        if (!host.open)
            return []
        const rawQ = host.query.trim()
        const q = rawQ.toLowerCase()

        if (host.mode === "apps") {
            if (!host.appSource)
                return []
            const src = q.length > 0 ? host.appSource.rankEntries(q) : host.appSource.ordered
            const list = src || []
            const out = new Array(list.length)
            for (let i = 0; i < list.length; i++) {
                const e = list[i]
                out[i] = {
                    kind: "app",
                    key: e.key,
                    label: e.name,
                    sub: e.generic || "",
                    icon: e.icon || "",
                    entry: e
                }
            }
            return out
        }

        if (host.mode === "run" || host.mode === "term") {
            const bins = host._pathBins || []
            const prefix = []
            const substr = []
            let exactFound = false
            const limit = 160
            for (let i = 0; i < bins.length; i++) {
                const b = bins[i]
                if (q === "") {
                    prefix.push(b)
                    if (prefix.length >= limit)
                        break
                } else {
                    const bl = b.toLowerCase()
                    if (bl === q) {
                        exactFound = true
                        prefix.unshift(b)
                    } else if (bl.startsWith(q)) {
                        prefix.push(b)
                    } else if (bl.includes(q)) {
                        substr.push(b)
                    }
                }
            }
            const out = []
            if (rawQ !== "" && (!exactFound || rawQ.includes(" "))) {
                out.push({
                    kind: host.mode,
                    key: "__direct__:" + rawQ,
                    label: rawQ,
                    sub: host.mode === "term" ? "RUN IN TERMINAL" : "EXECUTE COMMAND",
                    cmd: rawQ,
                    direct: true
                })
            }
            const combined = prefix.concat(substr)
            const cap = Math.min(combined.length, limit)
            for (let i = 0; i < cap; i++) {
                out.push({
                    kind: host.mode,
                    key: combined[i],
                    label: combined[i],
                    sub: "",
                    cmd: combined[i],
                    direct: false
                })
            }
            return out
        }

        if (host.mode === "window") {
            const wins = host._winRows || []
            if (q === "")
                return wins
            const out = []
            for (let i = 0; i < wins.length; i++) {
                if (wins[i].searchL.includes(q))
                    out.push(wins[i])
            }
            return out
        }

        if (host.mode === "clip") {
            const rows = host._clipRows || []
            if (q === "")
                return rows
            const out = []
            for (let i = 0; i < rows.length; i++) {
                if (rows[i].searchL.includes(q))
                    out.push(rows[i])
            }
            return out
        }

        if (host.mode === "emoji") {
            const rows = host._emojiRows || []
            const out = []
            const limit = 200
            for (let i = 0; i < rows.length; i++) {
                if (q === "" || rows[i].searchL.includes(q)) {
                    out.push(rows[i])
                    if (out.length >= limit)
                        break
                }
            }
            return out
        }

        return []
    }

    onItemsChanged: {
        const len = host.items.length
        if (len === 0) {
            host.selectedIndex = 0
        } else if (host.selectedIndex >= len) {
            host.selectedIndex = len - 1
        }
    }

    onQueryChanged: {
        host.selectedIndex = 0
        if (resultsGrid.count > 0)
            resultsGrid.positionViewAtBeginning()
    }

    onModeChanged: {
        host.selectedIndex = 0
        if (resultsGrid.count > 0)
            resultsGrid.positionViewAtBeginning()
    }

    function moveSelection(delta) {
        const len = host.items.length
        if (len <= 0)
            return
        let next = host.selectedIndex + delta
        if (next < 0)
            next = Math.max(0, len - 1)
        else if (next >= len)
            next = 0
        host.selectedIndex = next
        resultsGrid.positionViewAtIndex(next, GridView.Contain)
    }

    function activateItem(item) {
        if (!item) {
            // In run/term mode, allow Enter even if list is empty and query is non-empty
            const q = host.query.trim()
            if (q !== "" && (host.mode === "run" || host.mode === "term")) {
                item = { kind: host.mode, cmd: q }
            } else {
                return
            }
        }
        const kind = item.kind
        host.close()

        if (kind === "app") {
            if (item.entry && item.entry.app) {
                if (host.appSource && host.appSource.launch)
                    host.appSource.launch(item.entry.app)
                else
                    DefaultAppsService.launchDesktopEntry(item.entry.app)
            }
        } else if (kind === "run") {
            const cmd = String(item.cmd || "").trim()
            if (cmd !== "")
                Quickshell.execDetached(["sh", "-lc", cmd])
        } else if (kind === "term") {
            const cmd = String(item.cmd || "").trim()
            if (cmd !== "") {
                const termBin = host.resolveTerminalBin()
                const wrapped = cmd + "; printf '\\n[exit %s] Press any key to close...' \"$?\"; read -r -n 1 _ 2>/dev/null || read -r _"
                Quickshell.execDetached([termBin, "-e", "sh", "-lc", wrapped])
            }
        } else if (kind === "window") {
            if (item.address)
                DockService.focusAddress(item.address, item.wsId)
        } else if (kind === "clip") {
            if (item.raw)
                Quickshell.execDetached(["sh", "-c", "printf '%s\\n' \"$1\" | cliphist decode | wl-copy", "sh", item.raw])
        } else if (kind === "emoji") {
            if (item.glyph)
                Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", item.glyph])
        }
    }

    function activateSelected() {
        const list = host.items
        if (list.length > 0 && host.selectedIndex >= 0 && host.selectedIndex < list.length)
            host.activateItem(list[host.selectedIndex])
        else
            host.activateItem(null)
    }

    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            if (host.open && host.mode === "window")
                host.rebuildWindowRows()
        }
    }

    Connections {
        target: LockState
        function onPhaseChanged() {
            if (LockState.phase !== "idle" && host.open)
                host.close()
        }
    }

    Connections {
        target: WelcomeService
        function onActiveChanged() {
            if (WelcomeService.active && host.open)
                host.close()
        }
    }

    Timer {
        id: focusTimer
        interval: 25
        repeat: false
        onTriggered: {
            if (host.open && win.visible)
                searchInput.forceActiveFocus()
        }
    }

    // Background PATH binary scan (cached 60s)
    Process {
        id: pathScanProc
        command: ["sh", "-c", "IFS=:; for d in $PATH; do [ -d \"$d\" ] && find \"$d\" -maxdepth 1 -executable \\( -type f -o -type l \\) -printf '%f\\n' 2>/dev/null; done | sort -u"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim()
                host._pathBins = raw === "" ? [] : raw.split("\n")
                host._pathFetchedAt = Date.now()
            }
        }
    }

    // Clipboard history loader
    Process {
        id: clipListProc
        command: ["sh", "-c", "command -v cliphist >/dev/null 2>&1 && cliphist list || exit 127"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim()
                if (raw === "") {
                    host._clipRows = []
                    return
                }
                const lines = raw.split("\n")
                const out = []
                const cap = Math.min(lines.length, 250)
                for (let i = 0; i < cap; i++) {
                    const line = lines[i]
                    const tab = line.indexOf("\t")
                    const idPart = tab >= 0 ? line.slice(0, tab) : String(i)
                    const body = tab >= 0 ? line.slice(tab + 1) : line
                    const isImg = /^\[\[ binary data /.test(body)
                    const clean = body.replace(/\s+/g, " ").trim()
                    out.push({
                        kind: "clip",
                        key: idPart + "#" + i,
                        raw: line,
                        label: clean || body,
                        isImage: isImg,
                        searchL: clean.toLowerCase()
                    })
                }
                host._clipRows = out
            }
        }
        onExited: (code, status) => {
            host._clipAvailable = (code !== 127)
            host._clipLoading = false
        }
    }

    // Emoji dataset loader (loaded once into RAM)
    Process {
        id: emojiLoadProc
        command: ["cat", Directories.script("launcher/emojis.txt")]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim()
                if (raw === "") {
                    host._emojiRows = []
                    host._emojiLoaded = true
                    return
                }
                const lines = raw.split("\n")
                const out = new Array(lines.length)
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i]
                    const tab = line.indexOf("\t")
                    const glyph = tab >= 0 ? line.slice(0, tab) : line
                    const desc = tab >= 0 ? line.slice(tab + 1) : ""
                    out[i] = {
                        kind: "emoji",
                        key: "em#" + i,
                        glyph: glyph,
                        label: desc || glyph,
                        searchL: (glyph + " " + desc).toLowerCase()
                    }
                }
                host._emojiRows = out
                host._emojiLoaded = true
            }
        }
    }

    PanelWindow {
        id: win

        screen: host.targetScreen
        visible: host.open && host.targetScreen !== null && !WelcomeService.active
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.namespace: "sekaipop-launcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: host.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // Transparent click-outside-to-dismiss catcher (no screen dim)
        MouseArea {
            anchors.fill: parent
            onClicked: host.close()
        }

        ScaleHost {
            anchors.fill: parent
            factor: host.uiScale

            Item {
                id: cardHost
                anchors.centerIn: parent
                width: host.cardWidth
                height: host.cardHeight
                focus: host.open
                Keys.onEscapePressed: host.close()

                // Swallow clicks inside the HUD card
                MouseArea { anchors.fill: parent }

                // Chamfered drop shadow
                CyberBox {
                    anchors.fill: parent
                    anchors.margins: -6
                    anchors.topMargin: -1
                    anchors.bottomMargin: -11
                    cutTR: 26
                    cutBL: 22
                    fillColor: Qt.rgba(0, 0, 0, 0.56)
                    borderWidth: 0
                }

                // Main GPU-rendered 45-deg TR/BL cyberpunk cut-corner HUD frame
                CyberBox {
                    anchors.fill: parent
                    cutTR: 24
                    cutBL: 20
                    fillColor: host.mt.hudSurface
                    borderColor: host.mt.accentCyan
                    borderWidth: 2
                }

                // Subtle HUD grid texture inside frame
                CyberStripe {
                    anchors.fill: parent
                    anchors.margins: 10
                    mode: "grid"
                    color: Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.06)
                    gap: 20
                }

                // Inner Blade Noir corner accent ticks (TR yellow chamfer + BL magenta chamfer + edge bars)
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    antialiasing: true
                    z: 2

                    // Top-right yellow chamfer inner tick
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Qt.rgba(host.mt.accentYellow.r, host.mt.accentYellow.g, host.mt.accentYellow.b, 0.88)
                        strokeWidth: 1.5
                        startX: cardHost.width - 34; startY: 5
                        PathLine { x: cardHost.width - 26; y: 5 }
                        PathLine { x: cardHost.width - 5;  y: 26 }
                        PathLine { x: cardHost.width - 5;  y: 34 }
                    }

                    // Bottom-left frame-accent chamfer inner tick
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Qt.rgba(host.mt.accentFrame.r, host.mt.accentFrame.g, host.mt.accentFrame.b, 0.90)
                        strokeWidth: 1.5
                        startX: 5;  startY: cardHost.height - 32
                        PathLine { x: 5;  y: cardHost.height - 22 }
                        PathLine { x: 22; y: cardHost.height - 5 }
                        PathLine { x: 32; y: cardHost.height - 5 }
                    }
                }

                // Top-left & bottom-right heavy cyan HUD edge tabs
                Rectangle {
                    x: 0; y: 0; width: 24; height: 3
                    color: host.mt.accentCyan
                    z: 2
                }
                Rectangle {
                    x: cardHost.width - 66; y: cardHost.height - 4; width: 66; height: 4
                    color: host.mt.accentCyan
                    z: 2
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 14
                    anchors.bottomMargin: 12
                    spacing: 8

                    // ===== HEADER / INPUT BAR =====
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.rightMargin: 16 // clears 24px TR chamfer
                        spacing: 10

                        // DECK // badge
                        CyberBox {
                            Layout.preferredWidth: deckBadgeText.implicitWidth + 16
                            Layout.preferredHeight: 28
                            cutTR: 6
                            cutBL: 5
                            fillColor: Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.12)
                            borderColor: host.mt.accentCyan
                            borderWidth: 1.5

                            Text {
                                id: deckBadgeText
                                anchors.centerIn: parent
                                text: "DECK //"
                                color: host.mt.accentCyan
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 11
                                font.weight: Font.Black
                                font.letterSpacing: 1.0
                            }
                        }

                        // Active mode label
                        Text {
                            text: host.modeLabel
                            color: host.mt.accentYellow
                            font.family: host.mt.monoFontFamily
                            font.pixelSize: 13
                            font.weight: Font.Black
                            font.letterSpacing: 1.0
                        }

                        // Search TextInput
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: searchInput.text.length === 0
                                text: host.placeholderText
                                color: host.mt.pInkSub
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 13
                                font.letterSpacing: 0.6
                            }

                            TextInput {
                                id: searchInput
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                color: host.mt.pInk
                                selectionColor: host.mt.accentCyan
                                selectedTextColor: "#050a10"
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                clip: true
                                text: host.query
                                onTextEdited: host.query = text

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        host.close()
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        host.activateSelected()
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Tab) {
                                        host.cycleMode(1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Backtab) {
                                        host.cycleMode(-1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Down) {
                                        host.moveSelection(host.columns)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Up) {
                                        host.moveSelection(-host.columns)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Right && searchInput.cursorPosition === searchInput.text.length && host.columns > 1) {
                                        host.moveSelection(1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Left && searchInput.cursorPosition === 0 && host.columns > 1) {
                                        host.moveSelection(-1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_PageDown) {
                                        host.moveSelection(host.columns * 6)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_PageUp) {
                                        host.moveSelection(-host.columns * 6)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier)) {
                                        host.moveSelection(1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) {
                                        host.moveSelection(-1)
                                        event.accepted = true
                                    }
                                }
                            }
                        }

                        // Match count: filtered / total
                        Row {
                            spacing: 3
                            Text {
                                text: String(host.items.length)
                                color: host.mt.accentCyan
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Black
                            }
                            Text {
                                text: "/"
                                color: host.mt.pInkSub
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 10
                            }
                            Text {
                                text: String(host.totalCount)
                                color: host.mt.pInkSub
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 10
                            }
                        }

                        // Grid / List toggle button (APPS mode only)
                        CyberBox {
                            visible: host.mode === "apps"
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 26
                            cutTR: 6
                            cutBL: 5
                            fillColor: viewToggleMa.containsMouse
                                ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.22)
                                : Qt.rgba(1, 1, 1, 0.05)
                            borderColor: viewToggleMa.containsMouse ? host.mt.accentYellow : host.mt.hudBorder
                            borderWidth: 1.5

                            MaterialIcon {
                                anchors.centerIn: parent
                                name: host.appsView === "list" ? "grid_view" : "view_list"
                                size: 15
                                color: host.mt.accentCyan
                            }

                            MouseArea {
                                id: viewToggleMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    host.appsView = (host.appsView === "list" ? "grid" : "list")
                                    searchInput.forceActiveFocus()
                                }
                            }
                        }
                    }

                    // Magenta header divider
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 2
                        color: host.mt.accentFrame
                    }

                    // ===== RESULTS VIEWPORT =====
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        GridView {
                            id: resultsGrid
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            cellWidth: Math.floor(width / Math.max(1, host.columns))
                            cellHeight: host.rowHeight
                            model: host.items

                            delegate: Item {
                                id: cell
                                required property var modelData
                                required property int index
                                width: resultsGrid.cellWidth
                                height: resultsGrid.cellHeight

                                readonly property bool isSelected: index === host.selectedIndex
                                readonly property bool isGridApp: host.mode === "apps" && host.appsView === "grid"
                                readonly property string resolvedIcon: {
                                    if (!modelData || !modelData.icon || !host.appSource)
                                        return ""
                                    return host.iconUrl(host.appSource.iconFor(modelData.icon))
                                }

                                CyberBox {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    cutTR: cell.isGridApp ? 10 : 7
                                    cutBL: cell.isGridApp ? 8 : 6
                                    fillColor: cell.isSelected
                                        ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.16)
                                        : (cellMa.containsMouse
                                            ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.08)
                                            : (index % 2 === 1 && !cell.isGridApp
                                                ? Qt.rgba(1, 1, 1, 0.03)
                                                : "transparent"))
                                    borderColor: cell.isSelected
                                        ? host.mt.accentCyan
                                        : (cellMa.containsMouse ? host.mt.hudBorder : "transparent")
                                    borderWidth: cell.isSelected ? 1.5 : (cellMa.containsMouse ? 1 : 0)

                                    // Left accent bar on selected list rows
                                    Rectangle {
                                        visible: cell.isSelected && !cell.isGridApp
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 6
                                        width: 3
                                        color: host.mt.accentCyan
                                    }

                                    // --- APPS GRID CELL ---
                                    ColumnLayout {
                                        visible: cell.isGridApp
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 6

                                        Item {
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.preferredWidth: 38
                                            Layout.preferredHeight: 38

                                            Image {
                                                id: gridImg
                                                anchors.fill: parent
                                                source: cell.isGridApp ? cell.resolvedIcon : ""
                                                sourceSize.width: 76
                                                sourceSize.height: 76
                                                fillMode: Image.PreserveAspectFit
                                                // Keep image://icon/ loads on the GUI thread: KDE's KIconLoader is not thread-safe.
                                                asynchronous: false
                                                smooth: true
                                                visible: status === Image.Ready
                                            }

                                            MaterialIcon {
                                                anchors.centerIn: parent
                                                visible: !gridImg.visible
                                                name: "apps"
                                                size: 24
                                                color: cell.isSelected ? host.mt.accentCyan : host.mt.pInkSub
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: cell.modelData ? String(cell.modelData.label || "") : ""
                                            color: cell.isSelected ? host.mt.accentCyan : host.mt.pInk
                                            font.family: host.mt.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: cell.isSelected ? Font.Bold : Font.Medium
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    // --- LIST ROW (APPS list, RUN, TERM, WINS, CLIP, EMOJI) ---
                                    RowLayout {
                                        visible: !cell.isGridApp
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 9

                                        // Workspace badge for WINS mode
                                        CyberBox {
                                            visible: host.mode === "window"
                                            Layout.preferredWidth: 36
                                            Layout.preferredHeight: 22
                                            cutTR: 5
                                            cutBL: 4
                                            fillColor: (cell.modelData && cell.modelData.activeWs)
                                                ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.22)
                                                : Qt.rgba(1, 1, 1, 0.06)
                                            borderColor: (cell.modelData && cell.modelData.activeWs) ? host.mt.accentCyan : host.mt.hudBorder
                                            borderWidth: 1

                                            Text {
                                                anchors.centerIn: parent
                                                text: cell.modelData ? ("W" + String(cell.modelData.wsName || "")) : ""
                                                color: (cell.modelData && cell.modelData.activeWs) ? host.mt.accentCyan : host.mt.pInkSub
                                                font.family: host.mt.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Black
                                            }
                                        }

                                        // Icon / Glyph slot
                                        Item {
                                            Layout.preferredWidth: 26
                                            Layout.preferredHeight: 26
                                            Layout.alignment: Qt.AlignVCenter

                                            // App / Window real icon
                                            Image {
                                                id: rowImg
                                                anchors.fill: parent
                                                visible: (host.mode === "apps" || host.mode === "window") && status === Image.Ready
                                                source: (!cell.isGridApp && (host.mode === "apps" || host.mode === "window")) ? cell.resolvedIcon : ""
                                                sourceSize.width: 52
                                                sourceSize.height: 52
                                                fillMode: Image.PreserveAspectFit
                                                // Keep image://icon/ loads on the GUI thread: KDE's KIconLoader is not thread-safe.
                                                asynchronous: false
                                                smooth: true
                                            }

                                            // Emoji glyph
                                            Text {
                                                anchors.centerIn: parent
                                                visible: host.mode === "emoji"
                                                text: cell.modelData ? String(cell.modelData.glyph || "") : ""
                                                font.pixelSize: 20
                                            }

                                            // Material icon fallback / RUN / TERM / CLIP icon
                                            MaterialIcon {
                                                anchors.centerIn: parent
                                                visible: host.mode !== "emoji" && !rowImg.visible
                                                size: 18
                                                name: {
                                                    if (host.mode === "term") return "terminal"
                                                    if (host.mode === "run") return (cell.modelData && cell.modelData.direct) ? "bolt" : "play_arrow"
                                                    if (host.mode === "window") return "web_asset"
                                                    if (host.mode === "clip") return (cell.modelData && cell.modelData.isImage) ? "image" : "content_paste"
                                                    return "apps"
                                                }
                                                color: cell.isSelected ? host.mt.accentCyan
                                                    : ((cell.modelData && cell.modelData.direct) ? host.mt.accentYellow : host.mt.pInkSub)
                                            }
                                        }

                                        // Primary label (+ optional subtitle for WINS / direct RUN/TERM)
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            Text {
                                                Layout.fillWidth: true
                                                text: cell.modelData ? String(cell.modelData.label || cell.modelData.title || "") : ""
                                                color: cell.isSelected ? host.mt.accentCyan : host.mt.pInk
                                                font.family: host.mt.monoFontFamily
                                                font.pixelSize: 12
                                                font.weight: cell.isSelected ? Font.Bold : Font.Medium
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                visible: text !== ""
                                                Layout.fillWidth: true
                                                text: {
                                                    if (!cell.modelData) return ""
                                                    if (host.mode === "window") return String(cell.modelData.wmClass || "")
                                                    if (cell.modelData.direct) return String(cell.modelData.sub || "")
                                                    return ""
                                                }
                                                color: (cell.modelData && cell.modelData.direct) ? host.mt.accentYellow : host.mt.pInkSub
                                                font.family: host.mt.monoFontFamily
                                                font.pixelSize: 9
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: cellMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPositionChanged: {
                                            if (host.selectedIndex !== cell.index)
                                                host.selectedIndex = cell.index
                                        }
                                        onClicked: host.activateItem(cell.modelData)
                                    }
                                }
                            }
                        }

                        // Empty state message
                        Text {
                            anchors.centerIn: parent
                            visible: host.items.length === 0
                            text: {
                                if (host.mode === "clip" && !host._clipAvailable)
                                    return "CLIPHIST NOT INSTALLED"
                                if (host.mode === "clip" && host._clipLoading)
                                    return "LOADING CLIPBOARD..."
                                if (host.mode === "window")
                                    return "NO MATCHING WINDOWS"
                                if (host.mode === "run" || host.mode === "term")
                                    return host.query.trim() === "" ? "INDEXING PATH..." : "PRESS ENTER TO EXECUTE"
                                return "NO MATCHES"
                            }
                            color: host.mt.pInkSub
                            font.family: host.mt.monoFontFamily
                            font.pixelSize: 11
                            font.letterSpacing: 1.0
                        }
                    }

                    // Footer divider
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: host.mt.accentFrame
                    }

                    // ===== FOOTER / MODE SWITCHER =====
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16 // clears 20px BL chamfer
                        spacing: 8

                        Repeater {
                            model: host.mainTabs
                            delegate: Item {
                                id: tabBtn
                                required property var modelData
                                readonly property bool active: host.mode === modelData.id
                                Layout.preferredWidth: tabTxt.implicitWidth + 22
                                Layout.preferredHeight: 26

                                CyberBox {
                                    anchors.fill: parent
                                    cutTR: 6
                                    cutBL: 5
                                    fillColor: tabBtn.active
                                        ? host.mt.accentCyan
                                        : (tabMa.containsMouse
                                            ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.16)
                                            : Qt.rgba(1, 1, 1, 0.04))
                                    borderColor: tabBtn.active ? host.mt.accentCyan : host.mt.hudBorder
                                    borderWidth: 1
                                }

                                Text {
                                    id: tabTxt
                                    anchors.centerIn: parent
                                    text: tabBtn.modelData.label
                                    color: tabBtn.active ? "#050a10" : host.mt.pInkSub
                                    font.family: host.mt.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Black
                                    font.letterSpacing: 0.8
                                }

                                MouseArea {
                                    id: tabMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: host.switchMode(tabBtn.modelData.id)
                                }
                            }
                        }

                        // Subtle divider between main tabs and utility pickers
                        Rectangle {
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 16
                            color: host.mt.hudBorder
                        }

                        Repeater {
                            model: host.pickerTabs
                            delegate: Item {
                                id: pickBtn
                                required property var modelData
                                readonly property bool active: host.mode === modelData.id
                                Layout.preferredWidth: pickRow.implicitWidth + 16
                                Layout.preferredHeight: 26

                                CyberBox {
                                    anchors.fill: parent
                                    cutTR: 6
                                    cutBL: 5
                                    fillColor: pickBtn.active
                                        ? host.mt.accentYellow
                                        : (pickMa.containsMouse
                                            ? Qt.rgba(host.mt.accentYellow.r, host.mt.accentYellow.g, host.mt.accentYellow.b, 0.16)
                                            : Qt.rgba(1, 1, 1, 0.03))
                                    borderColor: pickBtn.active ? host.mt.accentYellow : host.mt.hudBorder
                                    borderWidth: 1
                                }

                                Row {
                                    id: pickRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: pickBtn.modelData.icon
                                        size: 13
                                        color: pickBtn.active ? "#050a10" : host.mt.pInkSub
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: pickBtn.modelData.label
                                        color: pickBtn.active ? "#050a10" : host.mt.pInkSub
                                        font.family: host.mt.monoFontFamily
                                        font.pixelSize: 9
                                        font.weight: Font.Black
                                        font.letterSpacing: 0.6
                                    }
                                }

                                MouseArea {
                                    id: pickMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: host.switchMode(pickBtn.modelData.id)
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: "TAB MODE · ENTER RUN · ESC CLOSE"
                            color: host.mt.pInkSub
                            font.family: host.mt.monoFontFamily
                            font.pixelSize: 9
                            font.letterSpacing: 0.5
                        }
                    }
                }
            }
        }
    }
}
