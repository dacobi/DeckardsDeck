pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import "../modules/common/functions/EoxMath.js" as EM

// Echoes Of XMMS (EOX) audio player service.
//
// Owns the native FFmpeg + PipeWire audio engine (`eox-engine`), playlist &
// playback state, persistence (~/.local/state/sekaipop/eox.json), file/folder
// & M3U pickers, and IPC (`qs -c sekaipop ipc call eox open|toggle|playPause|...`).
// Implements the shell widget service contract (`loaded`, `shown`, `setShown`,
// `snapshot`, `restore`, `persist`) for Edit Desktop & PresetWidgets.
Singleton {
    id: root

    property bool loaded: false
    property bool shown: true
    property bool playlistOpen: false
    property bool shadeMode: false
    property bool doubleSize: false
    property bool alwaysOnTop: false
    property string vizMode: "bars"          // "bars" | "wave" | "off"
    property bool timeRemaining: false
    property bool shuffle: false
    property string repeatMode: "off"        // "off" | "all" | "one"
    property real volume: 0.85               // 0.0 .. 1.0 (EOX playback volume)
    property real balance: 0.0               // -1.0 (left) .. +1.0 (right)

    // Playlist & active track state
    property var playlist: []
    property int currentIndex: -1
    readonly property var currentTrack: (root.currentIndex >= 0 && root.currentIndex < root.playlist.length)
        ? root.playlist[root.currentIndex]
        : null

    // Live playback telemetry (updated at ~28 Hz while playing)
    property string playbackState: "stopped" // "stopped" | "playing" | "paused"
    property real position: 0
    property real duration: 0
    property int bitrate: 0
    property int sampleRate: 0
    property int channels: 2
    property var bars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var wave: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property string lastError: ""

    property bool engineReady: false
    property string engineBin: ""
    property var _pendingCmds: []
    property var _probeQueue: []

    readonly property string stateScript: Directories.script("state/eox-state.sh")
    readonly property string buildScript: Directories.script("audio/build-eox-engine.sh")
    readonly property string pickScript: Directories.script("audio/eox-pick.sh")
    readonly property bool usingLua: Hyprland.usingLua !== false

    readonly property string marqueeTitle: EM.displayTitle(root.currentTrack, root.currentIndex)
    readonly property string formattedClock: EM.formatTime(root.position, root.timeRemaining, root.duration)
    readonly property real totalPlaylistDuration: {
        let sum = 0
        for (let i = 0; i < root.playlist.length; i++)
            sum += Number(root.playlist[i]?.duration || 0)
        return sum
    }

    // ===== Engine lifecycle & JSON stdin/stdout bridge =====
    function ensureEngine() {
        if (engineProc.running)
            return
        if (root.engineBin !== "") {
            engineProc.command = [root.engineBin]
            engineProc.running = true
            return
        }
        if (!engineBuilder.running)
            engineBuilder.running = true
    }

    function sendCmd(obj) {
        const line = JSON.stringify(obj) + "\n"
        if (!engineProc.running || !root.engineReady) {
            root._pendingCmds = root._pendingCmds.concat([line])
            root.ensureEngine()
            return
        }
        engineProc.write(line)
    }

    function flushPendingCmds() {
        if (!engineProc.running || !root.engineReady)
            return
        engineProc.write(JSON.stringify({ cmd: "volume", value: root.volume }) + "\n")
        engineProc.write(JSON.stringify({ cmd: "balance", value: root.balance }) + "\n")
        const queue = root._pendingCmds
        root._pendingCmds = []
        for (let i = 0; i < queue.length; i++)
            engineProc.write(queue[i])
        root.pumpProbeQueue()
    }

    function pumpProbeQueue() {
        if (!engineProc.running || !root.engineReady || root._probeQueue.length === 0)
            return
        const batch = root._probeQueue.splice(0, 8)
        for (let i = 0; i < batch.length; i++)
            engineProc.write(JSON.stringify({ cmd: "probe", path: batch[i] }) + "\n")
        if (root._probeQueue.length > 0)
            probeTimer.restart()
    }

    Timer {
        id: probeTimer
        interval: 60
        repeat: false
        onTriggered: root.pumpProbeQueue()
    }

    Process {
        id: engineBuilder
        command: ["bash", root.buildScript]
        stdout: StdioCollector {
            onStreamFinished: {
                const bin = String(text || "").trim()
                if (bin !== "") {
                    root.engineBin = bin
                    engineProc.command = [bin]
                    engineProc.running = true
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const err = String(text || "").trim()
                if (err !== "") {
                    root.lastError = "Engine build error: " + err.split("\n")[0]
                    console.warn("[eox] build failed:", err)
                }
            }
        }
    }

    Process {
        id: engineProc
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.handleEngineLine(line)
        }
        onExited: {
            root.engineReady = false
            root.playbackState = "stopped"
        }
    }

    function handleEngineLine(raw) {
        const s = String(raw || "").trim()
        if (s === "")
            return
        let msg = null
        try {
            msg = JSON.parse(s)
        } catch (e) {
            return
        }
        if (!msg || !msg.type)
            return

        if (msg.type === "ready") {
            root.engineReady = true
            root.flushPendingCmds()
        } else if (msg.type === "state") {
            root.playbackState = String(msg.state || "stopped")
            if (root.playbackState === "stopped") {
                root.bars = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                root.wave = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            }
        } else if (msg.type === "tick") {
            root.position = Math.max(0, Number(msg.pos) || 0)
            if (Number(msg.duration) > 0)
                root.duration = Number(msg.duration)
            if (Array.isArray(msg.bars) && msg.bars.length === 16)
                root.bars = msg.bars
            if (Array.isArray(msg.wave) && msg.wave.length === 32)
                root.wave = msg.wave
        } else if (msg.type === "track") {
            root.lastError = ""
            root.duration = Math.max(0, Number(msg.duration) || 0)
            root.bitrate = Math.max(0, Math.round(Number(msg.bitrate) || 0))
            root.sampleRate = Math.max(0, Math.round(Number(msg.sampleRate) || 0))
            root.channels = Math.max(0, Math.round(Number(msg.channels) || 0))
            root.patchTrackMeta(msg)
        } else if (msg.type === "probe_result") {
            root.patchTrackMeta(msg)
        } else if (msg.type === "eof") {
            const nextIdx = EM.nextTrackIndex(root.currentIndex, root.playlist.length, root.shuffle, root.repeatMode, false)
            if (nextIdx >= 0)
                root.playIndex(nextIdx)
            else
                root.position = 0
        } else if (msg.type === "error") {
            root.lastError = String(msg.message || "Playback error")
        }
    }

    function patchTrackMeta(msg) {
        const p = String(msg.path || "")
        if (p === "")
            return
        let changed = false
        const next = root.playlist.map(t => {
            if (!t || t.path !== p)
                return t
            changed = true
            return {
                path: t.path,
                title: msg.title ? String(msg.title) : t.title,
                artist: msg.artist ? String(msg.artist) : t.artist,
                album: msg.album ? String(msg.album) : t.album,
                duration: Number(msg.duration) > 0 ? Number(msg.duration) : t.duration,
                bitrate: Number(msg.bitrate) > 0 ? Math.round(Number(msg.bitrate)) : t.bitrate,
                sampleRate: Number(msg.sampleRate) > 0 ? Math.round(Number(msg.sampleRate)) : t.sampleRate,
                channels: Number(msg.channels) > 0 ? Math.round(Number(msg.channels)) : t.channels
            }
        })
        if (changed) {
            root.playlist = next
            root.persist()
        }
    }

    // ===== Playback controls =====
    function playIndex(index) {
        const idx = Math.round(Number(index))
        if (idx < 0 || idx >= root.playlist.length)
            return
        const tr = root.playlist[idx]
        if (!tr || !tr.path)
            return
        root.currentIndex = idx
        root.position = 0
        root.duration = Number(tr.duration) || 0
        root.bitrate = Number(tr.bitrate) || 0
        root.sampleRate = Number(tr.sampleRate) || 0
        root.channels = Number(tr.channels) || 2
        root.lastError = ""
        root.sendCmd({ cmd: "load", path: tr.path, autoplay: true })
        root.persist()
    }

    function play() {
        if (root.playlist.length === 0) {
            root.pickFiles(true)
            return
        }
        if (root.playbackState === "paused") {
            root.sendCmd({ cmd: "play" })
            return
        }
        if (root.playbackState === "playing") {
            root.seek(0)
            return
        }
        const idx = (root.currentIndex >= 0 && root.currentIndex < root.playlist.length) ? root.currentIndex : 0
        root.playIndex(idx)
    }

    function pause() {
        if (root.playbackState === "playing" || root.playbackState === "paused")
            root.sendCmd({ cmd: "pause" })
    }

    function playPause() {
        if (root.playbackState === "playing" || root.playbackState === "paused")
            root.sendCmd({ cmd: "pause" })
        else
            root.play()
    }

    function stop() {
        root.sendCmd({ cmd: "stop" })
        root.position = 0
    }

    function next() {
        if (root.playlist.length === 0)
            return
        const idx = EM.nextTrackIndex(root.currentIndex, root.playlist.length, root.shuffle, root.repeatMode, true)
        if (idx >= 0)
            root.playIndex(idx)
    }

    function prev() {
        if (root.playlist.length === 0)
            return
        if (root.playbackState === "playing" && root.position > 3.0) {
            root.seek(0)
            return
        }
        const idx = EM.prevTrackIndex(root.currentIndex, root.playlist.length, root.repeatMode)
        if (idx >= 0)
            root.playIndex(idx)
    }

    function seek(sec) {
        const clamped = EM.clamp(sec, 0, Math.max(0, root.duration))
        root.position = clamped
        root.sendCmd({ cmd: "seek", pos: clamped })
    }

    function setVolume(v) {
        const next = EM.clamp(v, 0.0, 1.0)
        if (Math.abs(next - root.volume) < 0.001)
            return
        root.volume = next
        if (engineProc.running && root.engineReady)
            engineProc.write(JSON.stringify({ cmd: "volume", value: next }) + "\n")
        root.persist()
    }

    function setBalance(b) {
        const next = Math.abs(b) < 0.04 ? 0.0 : EM.clamp(b, -1.0, 1.0)
        if (Math.abs(next - root.balance) < 0.001)
            return
        root.balance = next
        if (engineProc.running && root.engineReady)
            engineProc.write(JSON.stringify({ cmd: "balance", value: next }) + "\n")
        root.persist()
    }

    function toggleShuffle() {
        root.shuffle = !root.shuffle
        root.persist()
    }

    function cycleRepeat() {
        const idx = EM.REPEAT_MODES.indexOf(root.repeatMode)
        root.repeatMode = EM.REPEAT_MODES[(idx + 1) % EM.REPEAT_MODES.length]
        root.persist()
    }

    function cycleVizMode() {
        const idx = EM.VIZ_MODES.indexOf(root.vizMode)
        root.vizMode = EM.VIZ_MODES[(idx + 1) % EM.VIZ_MODES.length]
        root.persist()
    }

    function toggleTimeRemaining() {
        root.timeRemaining = !root.timeRemaining
        root.persist()
    }

    function toggleShade() {
        root.shadeMode = !root.shadeMode
        root.persist()
    }

    function toggleDoubleSize() {
        root.doubleSize = !root.doubleSize
        root.persist()
    }

    function togglePlaylist() {
        root.playlistOpen = !root.playlistOpen
        root.persist()
    }

    function toggleAlwaysOnTop() {
        root.alwaysOnTop = !root.alwaysOnTop
        root.applyPinState()
        root.persist()
    }

    function applyPinState() {
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (!t)
                continue
            const title = String(t.title || "")
            if (title !== "Echoes Of XMMS" && title !== "EOX Playlist")
                continue
            const isPinned = t.lastIpcObject?.pinned === true
            if (isPinned !== root.alwaysOnTop) {
                const addr = DockService.hexAddr(t.address)
                if (addr !== "") {
                    Hyprland.dispatch(root.usingLua
                        ? "hl.dsp.window.pin({ window = \"address:" + addr + "\" })"
                        : "pin address:" + addr)
                }
            }
        }
    }

    function openEqualizer() {
        EqualizerService.openRequested()
    }

    // ===== Playlist manipulation =====
    function addTracks(rawTracks, autoplayIfEmpty) {
        if (!Array.isArray(rawTracks) || rawTracks.length === 0)
            return
        const wasEmpty = root.playlist.length === 0
        const startIdx = root.playlist.length
        const added = []
        const toProbe = []
        for (let i = 0; i < rawTracks.length; i++) {
            const t = EM.normalizeTrack(rawTracks[i])
            if (!t)
                continue
            added.push(t)
            if (t.duration <= 0 || t.title === "")
                toProbe.push(t.path)
        }
        if (added.length === 0)
            return
        root.playlist = root.playlist.concat(added)
        if (root.currentIndex < 0)
            root.currentIndex = startIdx
        if (toProbe.length > 0) {
            root._probeQueue = root._probeQueue.concat(toProbe)
            root.ensureEngine()
            root.pumpProbeQueue()
        }
        if (autoplayIfEmpty && (wasEmpty || root.playbackState === "stopped"))
            root.playIndex(startIdx)
        root.persist()
    }

    function addPaths(paths, autoplayIfEmpty) {
        if (!Array.isArray(paths) || paths.length === 0)
            return
        const audio = []
        const m3us = []
        for (let i = 0; i < paths.length; i++) {
            let p = String(paths[i] || "").trim()
            if (p === "")
                continue
            if (p.indexOf("file://") === 0) {
                try { p = decodeURIComponent(p.slice(7)) } catch (e) { p = p.slice(7) }
            }
            if (EM.isPlaylistFile(p))
                m3us.push(p)
            else if (EM.isAudioFile(p))
                audio.push(p)
        }
        if (audio.length > 0)
            root.addTracks(audio, autoplayIfEmpty)
        for (let m = 0; m < m3us.length; m++)
            root.loadM3uFile(m3us[m], autoplayIfEmpty && audio.length === 0 && m === 0)
    }

    function removeTrackAt(index) {
        const idx = Math.round(Number(index))
        if (idx < 0 || idx >= root.playlist.length)
            return
        const next = root.playlist.slice()
        next.splice(idx, 1)
        root.playlist = next
        if (next.length === 0) {
            root.stop()
            root.currentIndex = -1
        } else if (idx === root.currentIndex) {
            const nextIdx = Math.min(idx, next.length - 1)
            if (root.playbackState === "playing")
                root.playIndex(nextIdx)
            else
                root.currentIndex = nextIdx
        } else if (idx < root.currentIndex) {
            root.currentIndex -= 1
        }
        root.persist()
    }

    function clearPlaylist() {
        root.stop()
        root.playlist = []
        root.currentIndex = -1
        root.position = 0
        root.duration = 0
        root.bitrate = 0
        root.sampleRate = 0
        root.persist()
    }

    function sortPlaylist() {
        if (root.playlist.length < 2)
            return
        const curPath = root.currentTrack ? root.currentTrack.path : ""
        const sorted = root.playlist.slice().sort((a, b) => EM.trackLabel(a).localeCompare(EM.trackLabel(b)))
        root.playlist = sorted
        if (curPath !== "") {
            const idx = sorted.findIndex(t => t.path === curPath)
            if (idx >= 0)
                root.currentIndex = idx
        }
        root.persist()
    }

    // ===== File / folder / M3U dialogs =====
    property bool _pickAutoplay: false
    property string _pickMode: ""

    function pickFiles(autoplay) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickMode = "files"
        pickerProc.command = ["bash", root.pickScript, "files"]
        pickerProc.running = true
    }

    function pickFolder(autoplay) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickMode = "dir"
        pickerProc.command = ["bash", root.pickScript, "dir"]
        pickerProc.running = true
    }

    function pickLoadM3u() {
        if (pickerProc.running)
            return
        root._pickAutoplay = false
        root._pickMode = "load-m3u"
        pickerProc.command = ["bash", root.pickScript, "load-m3u"]
        pickerProc.running = true
    }

    function loadM3uFile(path, autoplay) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickMode = "load-m3u"
        pickerProc.command = ["bash", root.pickScript, "read-m3u", String(path || "")]
        pickerProc.running = true
    }

    function pickSaveM3u() {
        if (pickerProc.running || root.playlist.length === 0)
            return
        root._pickMode = "save-m3u"
        pickerProc.command = ["bash", root.pickScript, "save-m3u", EM.serializeM3u(root.playlist)]
        pickerProc.running = true
    }

    function handleDroppedUrls(urls) {
        if (!urls || urls.length === 0)
            return
        const paths = []
        for (let i = 0; i < urls.length; i++) {
            let p = String(urls[i] || "").trim()
            if (p.indexOf("file://") === 0) {
                try { p = decodeURIComponent(p.slice(7)) } catch (e) { p = p.slice(7) }
            }
            if (p !== "")
                paths.push(p)
        }
        if (paths.length === 0 || pickerProc.running)
            return
        root._pickAutoplay = root.playlist.length === 0
        root._pickMode = "scan"
        pickerProc.command = ["bash", root.pickScript, "scan"].concat(paths)
        pickerProc.running = true
    }

    Process {
        id: pickerProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(text || "")
                if (raw.trim() === "")
                    return
                if (root._pickMode === "load-m3u") {
                    const nl = raw.indexOf("\n")
                    if (nl < 0)
                        return
                    const filePath = raw.slice(0, nl).trim()
                    const body = raw.slice(nl + 1)
                    const tracks = EM.parseM3u(body, EM.dirName(filePath))
                    if (tracks.length > 0)
                        root.addTracks(tracks, root._pickAutoplay)
                } else if (root._pickMode === "files" || root._pickMode === "dir" || root._pickMode === "scan") {
                    const lines = raw.split(/\r?\n/).map(s => s.trim()).filter(s => s !== "")
                    root.addPaths(lines, root._pickAutoplay)
                }
            }
        }
    }

    // ===== Visibility & Widget Service Contract (EditMode + PresetWidgets) =====
    function setShown(value) {
        const next = value === true
        if (root.shown === next)
            return
        root.shown = next
        if (!next && root.playbackState === "stopped" && engineProc.running) {
            engineProc.write(JSON.stringify({ cmd: "quit" }) + "\n")
        }
        root.persist()
    }

    function open() {
        root.setShown(true)
    }

    function close() {
        root.stop()
        root.setShown(false)
    }

    function toggle() {
        if (root.shown)
            root.close()
        else
            root.open()
    }

    function snapshot() {
        return JSON.stringify({
            version: 1,
            shown: root.shown,
            playlistOpen: root.playlistOpen,
            shadeMode: root.shadeMode,
            doubleSize: root.doubleSize,
            alwaysOnTop: root.alwaysOnTop,
            vizMode: root.vizMode,
            timeRemaining: root.timeRemaining,
            shuffle: root.shuffle,
            repeatMode: root.repeatMode,
            volume: root.volume,
            balance: root.balance,
            currentIndex: root.currentIndex,
            playlist: root.playlist
        })
    }

    function restore(rawText) {
        const s = String(rawText || "").trim()
        let parsed = null
        if (s !== "") {
            try { parsed = JSON.parse(s) } catch (e) {}
        }
        const st = EM.normalizeState(parsed)
        root.shown = st.shown
        root.playlistOpen = st.playlistOpen
        root.shadeMode = st.shadeMode
        root.doubleSize = st.doubleSize
        root.alwaysOnTop = st.alwaysOnTop
        root.vizMode = st.vizMode
        root.timeRemaining = st.timeRemaining
        root.shuffle = st.shuffle
        root.repeatMode = st.repeatMode
        root.volume = st.volume
        root.balance = st.balance
        root.playlist = st.playlist
        root.currentIndex = st.currentIndex
        if (root.currentTrack) {
            root.duration = root.currentTrack.duration
            root.bitrate = root.currentTrack.bitrate
            root.sampleRate = root.currentTrack.sampleRate
            root.channels = root.currentTrack.channels || 2
        }
        root.loaded = true
    }

    Process {
        running: true
        command: ["sh", root.stateScript, "load"]
        stdout: StdioCollector {
            onStreamFinished: root.restore(text)
        }
    }

    Timer {
        interval: 1500
        running: !root.loaded
        onTriggered: {
            if (!root.loaded)
                root.restore("")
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
        saver.save(root.snapshot())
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
            saver.exec(["sh", root.stateScript, "save", payload])
        }
        onExited: {
            if (saver.pending !== "") {
                const next = saver.pending
                saver.pending = ""
                saver.exec(["sh", root.stateScript, "save", next])
            }
        }
    }

    // ===== IPC =====
    IpcHandler {
        target: "eox"

        function open(): void { root.open() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
        function play(): void { root.open(); root.play() }
        function pause(): void { root.pause() }
        function playPause(): void { root.playPause() }
        function stop(): void { root.stop() }
        function next(): void { root.next() }
        function prev(): void { root.prev() }
        function enqueue(path: string): void {
            root.open()
            if (path && path.trim() !== "")
                root.addPaths([path.trim()], root.playlist.length === 0)
        }
    }
}
