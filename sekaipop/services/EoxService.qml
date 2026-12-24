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
// & M3U pickers, XDG desktop/MIME registration (`scripts/audio/eox-mime.sh`),
// and IPC (`qs -c sekaipop ipc call eox open|openUrls|toggle|playPause|...`).
Singleton {
    id: root

    readonly property bool enabled: SettingsService.flag("eox.enabled")
    readonly property bool inhibitSleep: SettingsService.flag("eox.inhibitSleep")
    readonly property bool sleepInhibited: sleepInhibitor.running
    property bool _sleepInhibitReady: false
    readonly property bool ytdlpEnabled: SettingsService.flag("eox.ytdlpEnabled")
    readonly property int ytdlpRetries: {
        const raw = SettingsService.get("eox.ytdlpRetries")
        const v = Number(raw)
        return Math.round(EM.clamp(isFinite(v) ? v : 5, 0, 15))
    }
    readonly property real ytdlpRetryDelay: {
        const raw = SettingsService.get("eox.ytdlpRetryDelay")
        const v = Number(raw)
        return Math.round(EM.clamp(isFinite(v) ? v : 2.0, 0.5, 30.0) * 10) / 10
    }
    readonly property real ytdlpRetryJitter: {
        const raw = SettingsService.get("eox.ytdlpRetryJitter")
        const v = Number(raw)
        return Math.round(EM.clamp(isFinite(v) ? v : 2.0, 0.0, 15.0) * 10) / 10
    }
    readonly property string openMode: String(SettingsService.get("eox.openMode") || "append_play")
    readonly property int snapDistance: Math.round(EM.clamp(Number(SettingsService.get("eox.snapDistance")) || 20, 6, 60))
    readonly property int snapAlignment: Math.round(EM.clamp(Number(SettingsService.get("eox.snapAlignment")) || 50, 10, 90))

    property bool loaded: false
    property bool shown: false
    property bool playlistOpen: false
    property string dockSide: "bottom"       // "bottom" | "right" | "left" | "free"
    property int playlistW: 460
    property int playlistH: 300
    property real lastUiFactor: 1.0
    property bool shadeMode: false
    property bool playlistShadeMode: false
    readonly property int effectivePlaylistH: root.playlistShadeMode ? 36 : root.playlistH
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
    property string artUrl: ""
    property string liveStreamTitle: ""
    property string liveStreamArtist: ""
    property string liveStationName: ""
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
    readonly property string mimeScript: Directories.script("audio/eox-mime.sh")
    readonly property string ytdlpScript: Directories.script("audio/eox-ytdlp.sh")
    readonly property string ytdlpInstallScript: Directories.script("system/install-ytdlp.sh")
    readonly property bool usingLua: Hyprland.usingLua !== false

    // Opt-in yt-dlp streaming state
    property bool ytdlpAvailable: false
    property string ytdlpVersion: ""
    property bool ytdlpInstalling: false
    property bool ytdlpBusy: false
    property bool ytdlpRetrying: false
    property string ytdlpStatus: ""
    property int urlBarFocusSeq: 0
    property var _streamCache: ({})
    property int streamCacheVersion: 0
    property var _prefetchFailed: ({})
    property var _activeStreamLoad: null
    property int _autoSkipStreak: 0
    property int _resolveSerial: 0
    property int _resolveActiveSerial: 0
    property string _resolveActiveUrl: ""
    property var _resolveActiveTrack: null
    property bool _resolveGotOutput: false
    property var _resolveQueuedJob: null
    property string _prefetchActiveUrl: ""
    property var _prefetchActiveTrack: null
    property bool _inspectAutoplay: false
    property var _inspectQueue: []

    // XDG desktop entry & audio/playlist MIME registration state (Edit Desktop -> EOX)
    property bool mimeDesktopInstalled: false
    property bool mimeRegistered: false
    property bool mimePartial: false
    property bool mimeHasBackup: false
    property int mimeCount: 0
    property int mimeTotal: 32
    property bool mimeBusy: false
    property var _mimeQueue: []
    property bool _mimeStartupSynced: false

    function _applyMimeStatus(rawText) {
        const s = String(rawText || "").trim()
        if (s === "")
            return
        try {
            const st = JSON.parse(s)
            if (st && typeof st === "object") {
                root.mimeDesktopInstalled = st.desktopInstalled === true
                root.mimeRegistered = st.registered === true
                root.mimePartial = st.partial === true
                root.mimeHasBackup = st.hasBackup === true
                if (typeof st.registeredCount === "number")
                    root.mimeCount = Math.max(0, Math.round(st.registeredCount))
                if (typeof st.totalCount === "number" && st.totalCount > 0)
                    root.mimeTotal = Math.round(st.totalCount)
            }
        } catch (e) {}
    }

    function _runMimeCmd(cmd) {
        const c = String(cmd || "").trim()
        if (c === "")
            return
        if (mimeProc.running) {
            root._mimeQueue = root._mimeQueue.concat([c])
            return
        }
        root.mimeBusy = true
        mimeProc.command = ["bash", root.mimeScript, c]
        mimeProc.running = true
    }

    function refreshMimeStatus() {
        root._runMimeCmd("status")
    }

    function registerMimeTypes() {
        if (!root.enabled)
            return
        root._runMimeCmd("register")
    }

    function restoreMimeTypes() {
        root._runMimeCmd("restore")
    }

    function setOpenMode(mode) {
        const next = (mode === "replace_play" || mode === "enqueue") ? mode : "append_play"
        SettingsService.set("eox.openMode", next)
    }

    function setSnapDistance(px) {
        SettingsService.set("eox.snapDistance", Math.round(EM.clamp(px, 6, 60)))
    }

    function setSnapAlignment(pct) {
        SettingsService.set("eox.snapAlignment", Math.round(EM.clamp(pct, 10, 90)))
    }

    function setYtdlpRetries(count) {
        SettingsService.set("eox.ytdlpRetries", Math.round(EM.clamp(count, 0, 15)))
    }

    function setYtdlpRetryDelay(sec) {
        const v = Number(sec)
        const clamped = EM.clamp(isFinite(v) ? v : 2.0, 0.5, 30.0)
        SettingsService.set("eox.ytdlpRetryDelay", Math.round(clamped * 10) / 10)
    }

    function setYtdlpRetryJitter(sec) {
        const v = Number(sec)
        const clamped = EM.clamp(isFinite(v) ? v : 2.0, 0.0, 15.0)
        SettingsService.set("eox.ytdlpRetryJitter", Math.round(clamped * 10) / 10)
    }

    function setInhibitSleep(value) {
        SettingsService.set("eox.inhibitSleep", value === true)
    }

    function isStreamCached(url, _ver) {
        const u = String(url || "").trim()
        if (u === "")
            return false
        const c = root._streamCache[u]
        return !!(c && c.streamUrl && c.expiresAt > Date.now())
    }

    function _cacheStreamEntry(srcUrl, entry) {
        const nextCache = Object.assign({}, root._streamCache)
        nextCache[srcUrl] = entry
        root._streamCache = nextCache
        if (root._prefetchFailed[srcUrl]) {
            const nextFail = Object.assign({}, root._prefetchFailed)
            delete nextFail[srcUrl]
            root._prefetchFailed = nextFail
        }
        root.streamCacheVersion += 1
    }

    function _evictStreamEntry(srcUrl) {
        if (!srcUrl || !root._streamCache[srcUrl])
            return
        const nextCache = Object.assign({}, root._streamCache)
        delete nextCache[srcUrl]
        root._streamCache = nextCache
        root.streamCacheVersion += 1
    }

    function _findNextPrefetchCandidate() {
        const list = root.playlist
        const n = list.length
        if (n === 0)
            return null
        const base = root.currentIndex >= 0 ? root.currentIndex : -1
        for (let offset = 1; offset <= n; offset++) {
            const idx = (base + offset) % n
            const t = list[idx]
            if (!t || !EM.isStreamUrl(t.path) || t.directStream === true)
                continue
            if (root.isStreamCached(t.path, root.streamCacheVersion))
                continue
            if (root._prefetchFailed[t.path])
                continue
            return { index: idx, url: t.path, track: t }
        }
        return null
    }

    function _scheduleNextPrefetch(delayMs) {
        if (!root.enabled || !root.ytdlpEnabled || !root.shown || root.playlist.length === 0)
            return
        if (ytdlpPrefetchProc.running || ytdlpResolveProc.running || ytdlpInspectProc.running || streamRetryTimer.running)
            return
        if (!root._findNextPrefetchCandidate())
            return
        const ms = (delayMs !== undefined && delayMs !== null && Number(delayMs) > 0)
            ? Math.max(250, Math.round(Number(delayMs)))
            : EM.ytdlpPrefetchDelayMs(4.0, 8.0)
        prefetchTimer.interval = ms
        prefetchTimer.restart()
    }

    function _stopPrefetch() {
        prefetchTimer.stop()
        root._prefetchActiveUrl = ""
        root._prefetchActiveTrack = null
        if (ytdlpPrefetchProc.running)
            ytdlpPrefetchProc.running = false
    }

    function checkYtdlp() {
        if (ytdlpCheckProc.running)
            return
        ytdlpCheckProc.running = true
    }

    function setYtdlpEnabled(value) {
        const next = value === true
        SettingsService.set("eox.ytdlpEnabled", next)
        if (next) {
            root.lastError = ""
            if (!ytdlpInstallProc.running) {
                root.ytdlpInstalling = true
                root.ytdlpStatus = "INSTALLING YT-DLP..."
                ytdlpInstallProc.running = true
            }
        } else {
            streamRetryTimer.stop()
            root._stopPrefetch()
            root._activeStreamLoad = null
            root.ytdlpInstalling = false
            root.ytdlpBusy = false
            root.ytdlpRetrying = false
            root.ytdlpStatus = ""
            UpdateService.checkYtdlp(false)
        }
    }

    function requestUrlBar() {
        if (!root.enabled)
            return
        if (!root.shown)
            root.open()
        if (!root.playlistOpen)
            root.setPlaylistOpen(true)
        if (root.playlistShadeMode)
            root.togglePlaylistShade()
        root.urlBarFocusSeq += 1
    }

    function addStreamUrl(rawUrl, autoplay) {
        if (!root.enabled)
            return false
        const url = String(rawUrl || "").trim()
        if (!EM.isStreamUrl(url)) {
            root.lastError = "Enter a valid http(s):// URL"
            return false
        }
        root.lastError = ""
        if (ytdlpInspectProc.running) {
            root._inspectQueue = root._inspectQueue.concat([{ url: url, autoplay: autoplay === true }])
            return true
        }
        root._inspectAutoplay = autoplay === true
        root.ytdlpBusy = true
        root.ytdlpStatus = "FETCHING URL METADATA..."
        ytdlpInspectProc.command = ["bash", root.ytdlpScript, "inspect", url, root.ytdlpEnabled ? "1" : "0"]
        ytdlpInspectProc.running = true
        return true
    }

    function _startStreamResolve(serial, url, tr, statusLabel) {
        root._stopPrefetch()
        if (ytdlpResolveProc.running) {
            root._resolveQueuedJob = { serial: serial, url: url, track: tr, statusLabel: statusLabel || "" }
            ytdlpResolveProc.running = false
            return
        }
        root._resolveQueuedJob = null
        root._resolveActiveSerial = serial
        root._resolveActiveUrl = url
        root._resolveActiveTrack = tr
        root._resolveGotOutput = false
        root.ytdlpBusy = true
        root.ytdlpStatus = (statusLabel && statusLabel !== "") ? statusLabel : "RESOLVING STREAM..."
        ytdlpResolveProc.command = ["bash", root.ytdlpScript, "resolve", url, root.ytdlpEnabled ? "1" : "0"]
        ytdlpResolveProc.running = true
    }

    function _openResolvedStream(job, entry, statusLabel) {
        if (!job || !entry || !entry.streamUrl)
            return
        job.resolvedEntry = entry
        job.resolvedAt = Number(entry.resolvedAt) || Date.now()
        if (entry.artUrl)
            root.artUrl = entry.artUrl
        const waitMs = Math.max(0, (Number(entry.readyAt) || 0) - Date.now())
        if (waitMs > 100) {
            job.retryMode = "ready"
            root.ytdlpBusy = true
            root.ytdlpRetrying = false
            root.ytdlpStatus = EM.formatAdGateStatus(waitMs)
            streamRetryTimer.interval = Math.round(waitMs)
            streamRetryTimer.restart()
            return
        }
        job.retryMode = ""
        root.ytdlpBusy = true
        root.ytdlpStatus = (statusLabel && statusLabel !== "") ? statusLabel : "OPENING STREAM..."
        const tr = job.track || ({})
        root.sendCmd({
            cmd: "load",
            path: entry.streamUrl,
            sourcePath: job.url,
            headers: entry.headers || "",
            title: entry.title || tr.title || "",
            artist: entry.artist || tr.artist || "",
            album: entry.album || tr.album || "",
            artUrl: entry.artUrl || tr.artUrl || "",
            autoplay: true
        })
    }

    function _handleStreamLoadFailure(serial, errMsg, isResolveError) {
        const job = root._activeStreamLoad
        if (!job || job.serial !== serial)
            return false
        const cleanErr = String(errMsg || "Could not play audio stream").trim()
        job.lastError = cleanErr

        const canRetrySameUrl = (isResolveError !== true)
            && (job.direct !== true)
            && job.resolvedEntry
            && job.resolvedEntry.streamUrl
            && EM.shouldRetrySameStreamUrl(job.resolvedAt, job.sameUrlAttempts, Date.now())

        if (!canRetrySameUrl) {
            root._evictStreamEntry(job.url)
            job.resolvedEntry = null
            job.resolvedAt = 0
            job.sameUrlAttempts = 0
        }

        if (job.attempt < job.maxRetries) {
            job.attempt += 1
            if (canRetrySameUrl) {
                job.sameUrlAttempts = (job.sameUrlAttempts || 0) + 1
                job.retryMode = "same_url"
            } else {
                job.retryMode = job.direct === true ? "direct" : "resolve"
            }
            const delayMs = EM.ytdlpRetryDelayMs(root.ytdlpRetryDelay, root.ytdlpRetryJitter)
            root.lastError = ""
            root.ytdlpBusy = true
            root.ytdlpRetrying = true
            root.ytdlpStatus = EM.formatRetryStatus(job.attempt, job.maxRetries, delayMs, cleanErr)
            streamRetryTimer.interval = delayMs
            streamRetryTimer.restart()
            return true
        }
        root._evictStreamEntry(job.url)
        root._activeStreamLoad = null
        root.ytdlpRetrying = false
        if (!ytdlpInspectProc.running) {
            root.ytdlpBusy = false
            root.ytdlpStatus = ""
        }
        const suffix = job.maxRetries > 0 ? (" (after " + job.maxRetries + " retries)") : ""
        root.lastError = cleanErr + suffix
        if (job.autoAdvance && root.playlist.length > 1 && root._autoSkipStreak + 1 < root.playlist.length) {
            root._autoSkipStreak += 1
            const nextIdx = EM.nextTrackIndex(job.index, root.playlist.length, root.shuffle, root.repeatMode, false)
            if (nextIdx >= 0 && nextIdx !== job.index)
                root.playIndex(nextIdx, true, true)
        }
        return true
    }

    function setEnabled(value) {
        const next = value === true
        SettingsService.set("eox.enabled", next)
        if (!next) {
            root.close()
            if (root.mimeRegistered || root.mimePartial || root.mimeHasBackup)
                root._runMimeCmd("restore")
            root._runMimeCmd("remove-desktop")
        } else {
            root._runMimeCmd("install-desktop")
        }
    }

    function _syncMimeOnStartup() {
        if (!SettingsService.loaded || root._mimeStartupSynced)
            return
        root._mimeStartupSynced = true
        root.checkYtdlp()
        if (root.enabled) {
            root._runMimeCmd("install-desktop")
        } else {
            if (root.shown)
                root.close()
            root._runMimeCmd("status")
        }
    }

    Component.onCompleted: root._syncMimeOnStartup()

    Connections {
        target: SettingsService
        function onLoadedChanged() {
            root._syncMimeOnStartup()
        }
    }

    onEnabledChanged: {
        if (!SettingsService.loaded || !root._mimeStartupSynced)
            return
        if (!root.enabled) {
            if (root.shown)
                root.close()
        }
    }

    // Sleep inhibitor: holds a `sleep`-only systemd-inhibit lock while EOX is
    // actively playing so auto-suspend doesn't cut off music, while leaving
    // screensaver, lockscreen, and DPMS screen blanking untouched.
    // On Quickshell hot-reload the shell PID survives, so clear any stale lock
    // from a prior load before allowing a fresh inhibitor to start.
    Process {
        id: sleepInhibitCleanupProc
        running: true
        command: ["sh", "-c", "pkill -f 'sekaipop-eox-sleep-inhibi[t]' 2>/dev/null; true"]
        onExited: root._sleepInhibitReady = true
    }

    Process {
        id: sleepInhibitor
        running: root._sleepInhibitReady && root.enabled && root.inhibitSleep && root.playbackState === "playing"
        command: [
            "systemd-inhibit",
            "--what=sleep",
            "--who=Echoes Of XMMS",
            "--why=Audio playback active",
            "--mode=block",
            "sh", "-c", "while kill -0 $PPID 2>/dev/null; do sleep 5; done # sekaipop-eox-sleep-inhibit"
        ]
    }

    Process {
        id: mimeProc
        stdout: StdioCollector {
            onStreamFinished: root._applyMimeStatus(text)
        }
        onExited: {
            if (root._mimeQueue.length > 0) {
                const next = root._mimeQueue[0]
                root._mimeQueue = root._mimeQueue.slice(1)
                mimeProc.command = ["bash", root.mimeScript, next]
                mimeProc.running = true
            } else {
                root.mimeBusy = false
            }
        }
    }

    Process {
        id: ytdlpCheckProc
        command: ["bash", root.ytdlpScript, "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = String(text || "").trim()
                if (s === "")
                    return
                try {
                    const st = JSON.parse(s)
                    if (st && typeof st === "object") {
                        root.ytdlpAvailable = st.available === true
                        root.ytdlpVersion = String(st.version || "")
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: ytdlpInstallProc
        command: ["env", "NO_COLOR=1", "bash", root.ytdlpInstallScript]
        property string lastErr: ""
        stderr: StdioCollector {
            onStreamFinished: {
                const lines = String(text || "").trim().split("\n").map(s => s.trim()).filter(s => s !== "")
                ytdlpInstallProc.lastErr = lines.length > 0 ? lines[lines.length - 1].replace(/^[•✔!✘]\s*/, "") : ""
            }
        }
        onExited: code => {
            root.ytdlpInstalling = false
            if (!ytdlpInspectProc.running && !ytdlpResolveProc.running)
                root.ytdlpStatus = ""
            if (code !== 0)
                root.lastError = ytdlpInstallProc.lastErr || "Could not install yt-dlp from GitHub"
            root.checkYtdlp()
            if (root.ytdlpEnabled)
                UpdateService.checkYtdlp(true)
        }
    }

    Process {
        id: ytdlpInspectProc
        stdout: StdioCollector {
            onStreamFinished: {
                let res = null
                try { res = JSON.parse(String(text || "").trim()) } catch (e) {}
                if (!res || res.ok !== true || !root._isList(res.tracks) || res.tracks.length === 0) {
                    root.lastError = (res && res.error) ? String(res.error) : "Could not load URL via yt-dlp"
                } else {
                    root.lastError = ""
                    root.addTracks(res.tracks, root._inspectAutoplay || root.playlist.length === 0, false)
                }
            }
        }
        onExited: {
            if (root._inspectQueue.length > 0) {
                const next = root._inspectQueue[0]
                root._inspectQueue = root._inspectQueue.slice(1)
                root._inspectAutoplay = next.autoplay === true
                ytdlpInspectProc.command = ["bash", root.ytdlpScript, "inspect", next.url, root.ytdlpEnabled ? "1" : "0"]
                ytdlpInspectProc.running = true
            } else if (!ytdlpResolveProc.running && !streamRetryTimer.running) {
                root.ytdlpBusy = false
                root.ytdlpStatus = ""
                if (root.playbackState === "playing")
                    root._scheduleNextPrefetch()
            }
        }
    }

    Timer {
        id: streamRetryTimer
        interval: 2000
        repeat: false
        onTriggered: {
            const job = root._activeStreamLoad
            if (!job || job.serial !== root._resolveSerial)
                return
            if (job.retryMode === "ready" && job.resolvedEntry) {
                root._openResolvedStream(job, job.resolvedEntry, "OPENING STREAM...")
                return
            }
            const retryLabel = EM.formatRetryStatus(job.attempt, job.maxRetries, 0, job.lastError)
            if (job.retryMode === "same_url" && job.resolvedEntry) {
                root.ytdlpRetrying = true
                root._openResolvedStream(job, job.resolvedEntry, retryLabel)
                return
            }
            if (job.direct === true) {
                root.ytdlpBusy = true
                root.ytdlpRetrying = true
                root.ytdlpStatus = retryLabel
                const tr = job.track || ({})
                root.sendCmd({
                    cmd: "load",
                    path: job.url,
                    sourcePath: job.url,
                    headers: "",
                    title: tr.title || "",
                    artist: tr.artist || "",
                    album: tr.album || "",
                    artUrl: tr.artUrl || "",
                    autoplay: true
                })
                return
            }
            root.ytdlpRetrying = true
            root._startStreamResolve(job.serial, job.url, job.track, retryLabel)
        }
    }

    Timer {
        id: prefetchTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!root.enabled || !root.ytdlpEnabled || !root.shown)
                return
            if (ytdlpPrefetchProc.running || ytdlpResolveProc.running || ytdlpInspectProc.running || streamRetryTimer.running)
                return
            const cand = root._findNextPrefetchCandidate()
            if (!cand)
                return
            root._prefetchActiveUrl = cand.url
            root._prefetchActiveTrack = cand.track
            ytdlpPrefetchProc.command = ["bash", root.ytdlpScript, "resolve", cand.url, "1"]
            ytdlpPrefetchProc.running = true
        }
    }

    Process {
        id: ytdlpPrefetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                const srcUrl = root._prefetchActiveUrl
                if (srcUrl === "")
                    return
                let res = null
                try { res = JSON.parse(String(text || "").trim()) } catch (e) {}
                if (!res || res.ok !== true || !res.streamUrl) {
                    const nextFail = Object.assign({}, root._prefetchFailed)
                    nextFail[srcUrl] = true
                    root._prefetchFailed = nextFail
                    return
                }
                const tr = root._prefetchActiveTrack || ({})
                const nowMs = Date.now()
                const adWaitMs = Math.max(0, Math.round((Number(res.adWaitSec) || 0) * 1000))
                const entry = {
                    streamUrl: String(res.streamUrl || ""),
                    headers: String(res.headers || ""),
                    title: String(res.title || tr.title || ""),
                    artist: String(res.artist || tr.artist || ""),
                    album: String(res.album || tr.album || ""),
                    duration: Number(res.duration) > 0 ? Number(res.duration) : Number(tr.duration || 0),
                    artUrl: String(res.artUrl || ""),
                    resolvedAt: nowMs,
                    readyAt: adWaitMs > 0 ? (nowMs + adWaitMs) : 0,
                    expiresAt: nowMs + 7200 * 1000
                }
                root._cacheStreamEntry(srcUrl, entry)
                root.patchTrackMeta({
                    path: srcUrl,
                    title: entry.title,
                    artist: entry.artist,
                    album: entry.album,
                    duration: entry.duration,
                    artUrl: entry.artUrl
                })
            }
        }
        onExited: {
            root._prefetchActiveUrl = ""
            root._prefetchActiveTrack = null
            root._scheduleNextPrefetch()
        }
    }

    Process {
        id: ytdlpResolveProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._resolveGotOutput = true
                if (root._resolveActiveSerial !== root._resolveSerial)
                    return
                let res = null
                try { res = JSON.parse(String(text || "").trim()) } catch (e) {}
                if (!res || res.ok !== true || !res.streamUrl) {
                    const err = (res && res.error) ? String(res.error) : "Could not resolve audio stream"
                    if (!root._handleStreamLoadFailure(root._resolveActiveSerial, err, true))
                        root.lastError = err
                    return
                }
                const srcUrl = root._resolveActiveUrl
                const tr = root._resolveActiveTrack || ({})
                const isDirect = res.directStream === true
                const isLive = res.isLive === true
                const nowMs = Date.now()
                const adWaitMs = Math.max(0, Math.round((Number(res.adWaitSec) || 0) * 1000))
                const entry = {
                    streamUrl: String(res.streamUrl || ""),
                    headers: String(res.headers || ""),
                    title: String(res.title || tr.title || ""),
                    artist: String(res.artist || tr.artist || ""),
                    album: String(res.album || tr.album || ""),
                    duration: Number(res.duration) > 0 ? Number(res.duration) : Number(tr.duration || 0),
                    artUrl: String(res.artUrl || ""),
                    directStream: isDirect,
                    isLive: isLive,
                    resolvedAt: nowMs,
                    readyAt: adWaitMs > 0 ? (nowMs + adWaitMs) : 0,
                    expiresAt: nowMs + 7200 * 1000
                }
                if (!isDirect)
                    root._cacheStreamEntry(srcUrl, entry)

                root.patchTrackMeta({
                    path: srcUrl,
                    title: entry.title,
                    artist: entry.artist,
                    album: entry.album,
                    duration: entry.duration,
                    artUrl: entry.artUrl,
                    directStream: isDirect,
                    isLive: isLive
                })
                if (!root._activeStreamLoad || root._activeStreamLoad.preserveError !== true)
                    root.lastError = ""
                root.ytdlpRetrying = false
                if (root._activeStreamLoad && root._activeStreamLoad.serial === root._resolveActiveSerial) {
                    root._activeStreamLoad.sameUrlAttempts = 0
                    root._openResolvedStream(root._activeStreamLoad, entry, "OPENING STREAM...")
                } else {
                    if (entry.artUrl !== "")
                        root.artUrl = entry.artUrl
                    root.ytdlpStatus = "OPENING STREAM..."
                    root.sendCmd({
                        cmd: "load",
                        path: entry.streamUrl,
                        sourcePath: srcUrl,
                        headers: entry.headers,
                        title: entry.title,
                        artist: entry.artist,
                        album: entry.album,
                        artUrl: entry.artUrl,
                        autoplay: true
                    })
                }
            }
        }
        onExited: {
            if (root._resolveQueuedJob) {
                const q = root._resolveQueuedJob
                root._resolveQueuedJob = null
                if (q.serial === root._resolveSerial) {
                    root._startStreamResolve(q.serial, q.url, q.track, q.statusLabel)
                    return
                }
            }
            if (!root._resolveGotOutput && root._resolveActiveSerial === root._resolveSerial && root._activeStreamLoad) {
                root._handleStreamLoadFailure(root._resolveActiveSerial, "yt-dlp failed to resolve stream", true)
                return
            }
            if (!ytdlpInspectProc.running && !streamRetryTimer.running && !root._activeStreamLoad) {
                root.ytdlpBusy = false
                root.ytdlpRetrying = false
                root.ytdlpStatus = ""
            }
        }
    }

    readonly property string marqueeTitle: EM.displayTitle(
        root.currentTrack,
        root.currentIndex,
        root.liveStreamTitle,
        root.liveStreamArtist,
        root.liveStationName || (root.currentTrack && root.currentTrack.isLive ? EM.trackLabel(root.currentTrack) : "")
    )
    readonly property string formattedClock: EM.formatTime(root.position, root.timeRemaining, root.duration)
    readonly property real totalPlaylistDuration: {
        let sum = 0
        for (let i = 0; i < root.playlist.length; i++)
            sum += Number(root.playlist[i]?.duration || 0)
        return sum
    }

    // ===== Engine lifecycle & JSON stdin/stdout bridge =====
    function ensureEngine() {
        if (SettingsService.loaded && !root.enabled)
            return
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
        root.pushMprisState()
        const queue = root._pendingCmds
        root._pendingCmds = []
        for (let i = 0; i < queue.length; i++)
            engineProc.write(queue[i])
        root.pumpProbeQueue()
    }

    function pushMprisState() {
        if (!engineProc.running || !root.engineReady)
            return
        engineProc.write(JSON.stringify({
            cmd: "mpris_state",
            shuffle: root.shuffle,
            repeat: root.repeatMode,
            canNext: root.playlist.length > 0,
            canPrev: root.playlist.length > 0
        }) + "\n")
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
            root._autoSkipStreak = 0
            root.duration = Math.max(0, Number(msg.duration) || 0)
            root.bitrate = Math.max(0, Math.round(Number(msg.bitrate) || 0))
            root.sampleRate = Math.max(0, Math.round(Number(msg.sampleRate) || 0))
            root.channels = Math.max(0, Math.round(Number(msg.channels) || 0))
            root.artUrl = typeof msg.artUrl === "string" ? msg.artUrl : ""
            const trackPath = String(msg.path || "")
            if (root._activeStreamLoad && trackPath === root._activeStreamLoad.url) {
                root._activeStreamLoad = null
                root.ytdlpRetrying = false
                if (!ytdlpInspectProc.running && !ytdlpResolveProc.running && !streamRetryTimer.running) {
                    root.ytdlpBusy = false
                    root.ytdlpStatus = ""
                }
            }
            root.patchTrackMeta(msg)
            if (EM.isStreamUrl(trackPath))
                root._scheduleNextPrefetch()
        } else if (msg.type === "icy_meta") {
            const p = String(msg.path || "")
            if (root.currentTrack && p === root.currentTrack.path) {
                const st = String(msg.title || msg.streamTitle || "").trim()
                const sa = String(msg.artist || "").trim()
                const station = String(msg.station || "").trim()
                if (st !== "") {
                    root.liveStreamTitle = st
                    root.liveStreamArtist = sa
                }
                if (station !== "")
                    root.liveStationName = station
                const curTitle = String(root.currentTrack.title || "").trim()
                const looksBare = curTitle === "" || curTitle.indexOf("://") >= 0
                    || curTitle === EM.baseNameNoExt(root.currentTrack.path)
                if (station !== "" && looksBare) {
                    root.patchTrackMeta({
                        path: p,
                        title: station,
                        directStream: true,
                        isLive: true
                    })
                } else if (root.currentTrack.isLive !== true) {
                    root.patchTrackMeta({
                        path: p,
                        directStream: true,
                        isLive: true
                    })
                }
            }
        } else if (msg.type === "probe_result") {
            root.patchTrackMeta(msg)
        } else if (msg.type === "eof") {
            const nextIdx = EM.nextTrackIndex(root.currentIndex, root.playlist.length, root.shuffle, root.repeatMode, false)
            if (nextIdx >= 0)
                root.playIndex(nextIdx, true)
            else
                root.position = 0
        } else if (msg.type === "mpris_cmd") {
            root.handleMprisCmd(msg)
        } else if (msg.type === "error") {
            const errText = String(msg.message || "Playback error")
            if (!root._activeStreamLoad || !root._handleStreamLoadFailure(root._activeStreamLoad.serial, errText, false))
                root.lastError = errText
        }
    }

    function handleMprisCmd(msg) {
        const action = String(msg.action || "")
        if (action === "play") {
            if (root.playbackState === "paused")
                root.sendCmd({ cmd: "play" })
            else if (root.playbackState === "stopped" && root.playlist.length > 0)
                root.playIndex((root.currentIndex >= 0 && root.currentIndex < root.playlist.length) ? root.currentIndex : 0)
        } else if (action === "pause") {
            if (root.playbackState === "playing")
                root.sendCmd({ cmd: "pause" })
        } else if (action === "playPause") {
            if (root.playbackState === "playing" || root.playbackState === "paused")
                root.sendCmd({ cmd: "pause" })
            else if (root.playlist.length > 0)
                root.playIndex((root.currentIndex >= 0 && root.currentIndex < root.playlist.length) ? root.currentIndex : 0)
        } else if (action === "stop") {
            root.stop()
        } else if (action === "next") {
            root.next()
        } else if (action === "prev") {
            root.prev()
        } else if (action === "volume" && typeof msg.value === "number") {
            root.setVolume(msg.value)
        } else if (action === "shuffle") {
            root.setShuffle(msg.value === true)
        } else if (action === "repeat") {
            root.setRepeatMode(String(msg.value || "off"))
        } else if (action === "raise") {
            root.raiseWindow()
        } else if (action === "close") {
            root.close()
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
            const nTitle = msg.title ? String(msg.title) : t.title
            const nArtist = msg.artist ? String(msg.artist) : t.artist
            const nAlbum = msg.album ? String(msg.album) : t.album
            const nArtUrl = msg.artUrl ? String(msg.artUrl) : (t.artUrl || "")
            const nIsStream = t.isStream === true || EM.isStreamUrl(t.path)
            const nDirectStream = msg.directStream === true || t.directStream === true
            const nIsLive = msg.isLive === true || t.isLive === true
            const nDuration = Number(msg.duration) > 0 ? Number(msg.duration) : t.duration
            const nBitrate = Number(msg.bitrate) > 0 ? Math.round(Number(msg.bitrate)) : t.bitrate
            const nSampleRate = Number(msg.sampleRate) > 0 ? Math.round(Number(msg.sampleRate)) : t.sampleRate
            const nChannels = Number(msg.channels) > 0 ? Math.round(Number(msg.channels)) : t.channels
            if (nTitle === t.title && nArtist === t.artist && nAlbum === t.album
                && nArtUrl === (t.artUrl || "") && nIsStream === (t.isStream === true)
                && nDirectStream === (t.directStream === true) && nIsLive === (t.isLive === true)
                && nDuration === t.duration && nBitrate === t.bitrate
                && nSampleRate === t.sampleRate && nChannels === t.channels) {
                return t
            }
            changed = true
            return {
                path: t.path,
                title: nTitle,
                artist: nArtist,
                album: nAlbum,
                artUrl: nArtUrl,
                isStream: nIsStream,
                directStream: nDirectStream,
                isLive: nIsLive,
                duration: nDuration,
                bitrate: nBitrate,
                sampleRate: nSampleRate,
                channels: nChannels
            }
        })
        if (changed) {
            root.playlist = next
            root.persist()
        }
    }

    // ===== Playback controls =====
    function playIndex(index, isAutoAdvance, preserveError) {
        const idx = Math.round(Number(index))
        if (idx < 0 || idx >= root.playlist.length)
            return
        const tr = root.playlist[idx]
        if (!tr || !tr.path)
            return
        if (isAutoAdvance !== true)
            root._autoSkipStreak = 0
        streamRetryTimer.stop()
        root.ytdlpRetrying = false
        root._resolveSerial += 1
        const serial = root._resolveSerial
        root.currentIndex = idx
        root.position = 0
        root.duration = Number(tr.duration) || 0
        root.bitrate = Number(tr.bitrate) || 0
        root.sampleRate = Number(tr.sampleRate) || 0
        root.channels = Number(tr.channels) || 2
        root.liveStreamTitle = ""
        root.liveStreamArtist = ""
        root.liveStationName = tr.isLive === true ? String(tr.title || "") : ""
        if (preserveError !== true)
            root.lastError = ""

        if (EM.isStreamUrl(tr.path)) {
            if (root._prefetchFailed[tr.path]) {
                const nextFail = Object.assign({}, root._prefetchFailed)
                delete nextFail[tr.path]
                root._prefetchFailed = nextFail
            }
            if (tr.directStream === true) {
                if (ytdlpResolveProc.running) {
                    root._resolveQueuedJob = null
                    ytdlpResolveProc.running = false
                }
                root._activeStreamLoad = {
                    serial: serial,
                    index: idx,
                    url: tr.path,
                    track: tr,
                    attempt: 0,
                    maxRetries: root.ytdlpRetries,
                    autoAdvance: isAutoAdvance === true,
                    preserveError: preserveError === true,
                    direct: true,
                    lastError: ""
                }
                root.artUrl = tr.artUrl || ""
                root.ytdlpBusy = true
                root.ytdlpStatus = "CONNECTING TO STREAM..."
                root.sendCmd({
                    cmd: "load",
                    path: tr.path,
                    sourcePath: tr.path,
                    headers: "",
                    title: tr.title || "",
                    artist: tr.artist || "",
                    album: tr.album || "",
                    artUrl: tr.artUrl || "",
                    autoplay: true
                })
                root.persist()
                return
            }
            root._activeStreamLoad = {
                serial: serial,
                index: idx,
                url: tr.path,
                track: tr,
                attempt: 0,
                maxRetries: root.ytdlpRetries,
                autoAdvance: isAutoAdvance === true,
                preserveError: preserveError === true,
                direct: false,
                lastError: "",
                resolvedEntry: null,
                resolvedAt: 0,
                sameUrlAttempts: 0,
                retryMode: ""
            }
            const cached = root._streamCache[tr.path]
            if (cached && cached.streamUrl && cached.expiresAt > Date.now()) {
                root._openResolvedStream(root._activeStreamLoad, cached, "OPENING STREAM...")
                root.persist()
                return
            }
            if (root.playbackState !== "stopped")
                root.sendCmd({ cmd: "stop" })
            root.artUrl = ""
            root._startStreamResolve(serial, tr.path, tr, "RESOLVING STREAM...")
            root.persist()
            return
        }

        root._activeStreamLoad = null
        if (ytdlpResolveProc.running) {
            root._resolveQueuedJob = null
            ytdlpResolveProc.running = false
        }
        if (!ytdlpInspectProc.running) {
            root.ytdlpBusy = false
            root.ytdlpStatus = ""
        }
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
        streamRetryTimer.stop()
        root._activeStreamLoad = null
        root._autoSkipStreak = 0
        root.ytdlpRetrying = false
        root._resolveSerial += 1
        root._resolveQueuedJob = null
        if (ytdlpResolveProc.running)
            ytdlpResolveProc.running = false
        if (!ytdlpInspectProc.running) {
            root.ytdlpBusy = false
            root.ytdlpStatus = ""
        }
        root.sendCmd({ cmd: "stop" })
        root.position = 0
        root.liveStreamTitle = ""
        root.liveStreamArtist = ""
        root.liveStationName = ""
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

    function setShuffle(value) {
        const next = value === true
        if (root.shuffle === next)
            return
        root.shuffle = next
        root.pushMprisState()
        root.persist()
    }

    function toggleShuffle() {
        root.setShuffle(!root.shuffle)
    }

    function setRepeatMode(mode) {
        const next = EM.REPEAT_MODES.indexOf(mode) >= 0 ? mode : "off"
        if (root.repeatMode === next)
            return
        root.repeatMode = next
        root.pushMprisState()
        root.persist()
    }

    function cycleRepeat() {
        const idx = EM.REPEAT_MODES.indexOf(root.repeatMode)
        root.setRepeatMode(EM.REPEAT_MODES[(idx + 1) % EM.REPEAT_MODES.length])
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
        const anchor = root._captureMainAnchor()
        root._beginDoubleBufferSwap(anchor, root.dockSide, root.playlistOpen, !root.shadeMode, root.doubleSize, null)
        root.persist()
    }

    function togglePlaylistShade() {
        const nextShade = !root.playlistShadeMode
        root.playlistShadeMode = nextShade
        root._syncActiveSlotDirect()
        if (root.playlistOpen && root.dockSide === "free") {
            const pl = root._findEoxWindow("EOX Playlist")
            if (pl && pl.addr) {
                const f = Math.max(0.25, root.lastUiFactor || 1.0)
                const rw = Math.round(root.playlistW * f)
                const rh = Math.round((nextShade ? 36 : root.playlistH) * f)
                Quickshell.execDetached(["hyprctl", "--batch", root._batchResizeMoveCmd(pl.addr, rw, rh, pl.x, pl.y)])
                root._pinPlAt(pl.addr, pl.x, pl.y, -1)
            }
        }
        root.persist()
    }

    function toggleDoubleSize() {
        const anchor = root._captureMainAnchor()
        root._beginDoubleBufferSwap(anchor, root.dockSide, root.playlistOpen, root.shadeMode, !root.doubleSize, null)
        root.persist()
    }

    function setPlaylistSize(w, h, shouldPersist) {
        const nw = EM.snapPlaylistWidth(w, 460, 8)
        const nh = Math.round(EM.clamp(h, 210, 1200))
        if (root.playlistW === nw && root.playlistH === nh)
            return
        root.playlistW = nw
        root.playlistH = nh
        if (!root.swappingWindow)
            root._syncActiveSlotDirect()
        if (shouldPersist !== false)
            root.persist()
    }

    function setPlaylistOpen(value) {
        const next = value === true
        if (root.playlistOpen === next)
            return
        if (!next) {
            hideFreePlTimer.stop()
            revealFreePlTimer.stop()
            revealFreePlFallback.stop()
            root._pendingFreePos = null
            root.freePlaylistMapped = false
            root.freePlaylistReady = true
            root.tearGhostActive = false
            root.tearGhostSlot = -1
            // Restore pixel-perfect Main width (460) while keeping resized height
            root.playlistW = 460
            root._resetSnapTracking()
            root.playlistOpen = false
            root._syncActiveSlotDirect()
        } else if (root.dockSide === "free") {
            hideFreePlTimer.stop()
            root.playlistOpen = true
            root._syncActiveSlotDirect()
            root.freePlaylistReady = true
            root.freePlaylistMapped = true
            root.notifyWindowActivity()
        } else {
            root.freePlaylistMapped = false
            root._resetSnapTracking()
            root.playlistOpen = true
            root._syncActiveSlotDirect()
        }
        root.persist()
    }

    function togglePlaylist() {
        root.setPlaylistOpen(!root.playlistOpen)
    }

    function raiseWindow() {
        if (!root.shown)
            root.open()
        Hyprland.refreshToplevels()
        const main = root._findEoxWindow("Echoes Of XMMS")
        if (!main || !main.addr)
            return
        if (main.ws > 0) {
            Hyprland.dispatch(root.usingLua
                ? "hl.dsp.focus({ workspace = " + main.ws + " })"
                : "workspace " + main.ws)
        }
        Hyprland.dispatch(root.usingLua
            ? "hl.dsp.focus({ window = \"address:" + main.addr + "\" })"
            : "focuswindow address:" + main.addr)
    }

    // ===== Composite single-window snapping + tear-off / merge-back =====
    // When dockSide is "bottom" | "right" | "left", Playlist renders inside EoxWindow
    // (0ms lag, 0px gap, ZERO polling!). This lightweight tracker ONLY runs while
    // Playlist is detached ("free") to detect magnetic re-snapping back to Main.
    property var _lastMain: null
    property var _lastPl: null
    property bool _plInitialized: false
    property bool _plMoving: false
    property int _plStillTicks: 0
    property bool _mainMoving: false
    property int _mainStillTicks: 0
    property double _suppressSnapUntil: 0
    property double _fastPollUntil: 0
    property var _pendingFreePos: null
    property var _pendingMainPos: null
    property var _pendingDetachMain: null
    property var savedMainPos: null          // { x, y, ws } visual top-left anchor of Main
    property var savedFreePlPos: null        // { x, y, ws } top-left of detached free Playlist
    property bool freePlaylistMapped: false
    property bool freePlaylistReady: true
    property var _pinMainJob: null
    property var _pinPlJob: null
    property var _pendingBatchAction: null

    // Live Hyprland client snapshot directly from `hyprctl clients -j` so snapping,
    // anchor capture, and Clip/Dock filtering are 100% immune to Hyprland.toplevels zombies.
    property var liveMainClient: null
    property var livePlClient: null
    property var liveClientAddrs: ({})
    property bool liveClientsSynced: false
    property bool _clientsPollQueued: false

    function isLiveWindow(t) {
        if (!t || !root.shown)
            return false
        const addr = DockService.hexAddr(t.address)
        if (addr === "")
            return false
        if (root.liveClientsSynced)
            return root.liveClientAddrs[addr] === true
        return t.lastIpcObject?.mapped !== false
    }

    function refreshLiveClients() {
        if (clientsPollProc.running) {
            root._clientsPollQueued = true
            return
        }
        clientsPollProc.running = true
    }

    Process {
        id: clientsPollProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = []
                try {
                    const parsed = JSON.parse(String(text || "[]"))
                    if (Array.isArray(parsed))
                        list = parsed
                } catch (e) {}

                const addrs = {}
                let foundMain = null
                let foundPl = null
                const skipOld = root._swapJob ? root._swapJob.oldAddr : ""

                for (let i = 0; i < list.length; i++) {
                    const c = list[i]
                    if (!c)
                        continue
                    const title = String(c.title || "")
                    if (title !== "Echoes Of XMMS" && title !== "EOX Playlist")
                        continue
                    const addr = DockService.hexAddr(c.address)
                    if (addr === "")
                        continue
                    const mapped = c.mapped !== false
                    const hidden = c.hidden === true
                    if (mapped)
                        addrs[addr] = true
                    if (!mapped || hidden)
                        continue
                    if (!c.at || !c.size || c.at.length < 2 || c.size.length < 2)
                        continue
                    const w = Math.round(Number(c.size[0]) || 0)
                    const h = Math.round(Number(c.size[1]) || 0)
                    if (w < 10 || h < 10)
                        continue
                    const rec = {
                        x: Math.round(Number(c.at[0]) || 0),
                        y: Math.round(Number(c.at[1]) || 0),
                        w: w,
                        h: h,
                        ws: c.workspace ? Number(c.workspace.id || -1) : -1,
                        addr: addr
                    }
                    if (title === "Echoes Of XMMS") {
                        if (!foundMain || (skipOld !== "" && foundMain.addr === skipOld && addr !== skipOld))
                            foundMain = rec
                    } else if (title === "EOX Playlist") {
                        if (!foundPl)
                            foundPl = rec
                    }
                }

                root.liveClientAddrs = addrs
                root.liveMainClient = foundMain
                root.livePlClient = foundPl
                root.liveClientsSynced = true

                if (root.loaded && root.shown) {
                    if (foundMain && !root.swappingWindow && !root._pendingMainPos)
                        root._recordMainClientPos(foundMain)
                    if (foundPl && root.dockSide === "free" && root.freePlaylistReady && !root._pendingFreePos)
                        root._recordFreePlClientPos(foundPl)
                }

                if (root._snapPollNeeded)
                    root._checkFreeWindowSnap()
            }
        }
        onExited: {
            if (root._clientsPollQueued) {
                root._clientsPollQueued = false
                clientsPollProc.running = true
            }
        }
    }

    Timer {
        id: refreshToplevelsTimer
        interval: 120
        repeat: false
        onTriggered: {
            Hyprland.refreshToplevels()
            root.refreshLiveClients()
        }
    }

    // Double-buffered EoxWindow slots (0 / 1) so size transitions map the spare slot
    // already at its exact final (winW × winH) from Frame 0 (zero colored-square flash!).
    property int activeWindowSlot: 0
    property bool swappingWindow: false
    property var _swapJob: null
    property var _cleanupJob: null
    property int tearGhostSlot: -1
    property var slot0: ({
        mapped: false,
        ready: false,
        dockSide: "bottom",
        playlistOpen: false,
        playlistW: 460,
        playlistH: 300,
        shadeMode: false,
        playlistShadeMode: false,
        doubleSize: false
    })
    property var slot1: ({
        mapped: false,
        ready: false,
        dockSide: "bottom",
        playlistOpen: false,
        playlistW: 460,
        playlistH: 300,
        shadeMode: false,
        playlistShadeMode: false,
        doubleSize: false
    })

    // 144 Hz click-through EoxTearGhost overlay state
    property bool tearGhostActive: false
    property real tearGhostX: 0
    property real tearGhostY: 0
    property real tearGhostFactor: 1.0
    property string tearGhostScreenName: ""
    property var _tearAnchor: null
    property var _tearLastSnap: null

    function _makeSlotCfg(mapped, ready) {
        return {
            mapped: mapped === true,
            ready: ready === true,
            dockSide: root.dockSide,
            playlistOpen: root.playlistOpen,
            playlistW: root.playlistW,
            playlistH: root.playlistH,
            shadeMode: root.shadeMode,
            playlistShadeMode: root.playlistShadeMode,
            doubleSize: root.doubleSize
        }
    }

    function _setSlot(idx, cfg) {
        if (idx === 0)
            root.slot0 = cfg
        else
            root.slot1 = cfg
    }

    function _syncActiveSlotDirect(readyOverride) {
        const cur = root.activeWindowSlot
        const other = 1 - cur
        const isReady = readyOverride !== undefined ? (readyOverride === true) : true
        root._setSlot(cur, root._makeSlotCfg(root.shown, root.shown ? isReady : false))
        root._setSlot(other, root._makeSlotCfg(false, false))
    }

    function _monitorRect(m) {
        if (!m)
            return null
        const sc = Math.max(0.25, Number(m.scale || 1))
        return {
            name: String(m.name || ""),
            x: Math.round(Number(m.x || 0)),
            y: Math.round(Number(m.y || 0)),
            w: Math.round(Number(m.width || 0) / sc),
            h: Math.round(Number(m.height || 0) / sc),
            ws: Number(m.activeWorkspace?.id || -1)
        }
    }

    function _focusedMonitorRect() {
        const fm = Hyprland.focusedMonitor
        if (fm)
            return root._monitorRect(fm)
        const mons = Hyprland.monitors?.values ?? []
        for (let i = 0; i < mons.length; i++) {
            if (mons[i] && mons[i].focused)
                return root._monitorRect(mons[i])
        }
        return mons.length > 0 ? root._monitorRect(mons[0]) : null
    }

    function _monitorByName(name) {
        const want = String(name || "").trim()
        if (want === "")
            return null
        const mons = Hyprland.monitors?.values ?? []
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            if (m && String(m.name || "") === want)
                return root._monitorRect(m)
        }
        return null
    }

    function _monitorForPos(x, y) {
        const mons = Hyprland.monitors?.values ?? []
        const px = Number(x) + 40
        const py = Number(y) + 20
        for (let i = 0; i < mons.length; i++) {
            const r = root._monitorRect(mons[i])
            if (r && px >= r.x && px < r.x + r.w && py >= r.y && py < r.y + r.h)
                return r
        }
        return null
    }

    function _isPosOnMonitor(x, y, mon) {
        if (!mon)
            return false
        const px = Number(x) + 40
        const py = Number(y) + 20
        return px >= mon.x && px < mon.x + mon.w && py >= mon.y && py < mon.y + mon.h
    }

    function _placeMainOnMonitor(srcPos, mon) {
        if (!mon)
            return srcPos ? { x: Math.round(srcPos.x), y: Math.round(srcPos.y), ws: -1 } : null
        const factor = root.lastUiFactor > 0 ? root.lastUiFactor : 1.0
        const winW = Math.round(460 * factor)
        const winH = Math.round((root.shadeMode ? 36 : 196) * factor)
        const maxX = Math.max(mon.x, mon.x + mon.w - winW)
        const maxY = Math.max(mon.y, mon.y + mon.h - winH)
        let tx = Math.round(mon.x + (mon.w - winW) / 2)
        let ty = Math.round(mon.y + (root.shadeMode ? 0 : Math.min(96, Math.max(24, (mon.h - winH) * 0.12))))
        if (srcPos) {
            const srcMon = root._monitorForPos(srcPos.x, srcPos.y)
            if (srcMon && srcMon.w > 0 && srcMon.h > 0) {
                const relX = Number(srcPos.x) - srcMon.x
                const relY = Number(srcPos.y) - srcMon.y
                tx = Math.round(EM.clamp(mon.x + relX, mon.x, maxX))
                ty = (root.shadeMode && relY <= 8)
                    ? mon.y
                    : Math.round(EM.clamp(mon.y + relY, mon.y, maxY))
            }
        }
        return { x: tx, y: ty, ws: mon.ws }
    }

    function _placeFreePlOnMonitor(srcPlPos, srcMainPos, dstMainPos, mon) {
        if (!mon)
            return srcPlPos ? { x: Math.round(srcPlPos.x), y: Math.round(srcPlPos.y), ws: -1 } : null
        const factor = root.lastUiFactor > 0 ? root.lastUiFactor : 1.0
        const plW = Math.round(root.playlistW * factor)
        const plH = Math.round(root.effectivePlaylistH * factor)
        const maxX = Math.max(mon.x, mon.x + mon.w - plW)
        const maxY = Math.max(mon.y, mon.y + mon.h - plH)
        let tx = dstMainPos ? dstMainPos.x : Math.round(mon.x + (mon.w - plW) / 2)
        let ty = dstMainPos ? (dstMainPos.y + Math.round((root.shadeMode ? 36 : 196) * factor) + 28) : (mon.y + 240)
        if (srcPlPos && srcMainPos && dstMainPos) {
            tx = dstMainPos.x + Math.round(Number(srcPlPos.x) - Number(srcMainPos.x))
            ty = dstMainPos.y + Math.round(Number(srcPlPos.y) - Number(srcMainPos.y))
        } else if (srcPlPos) {
            const srcMon = root._monitorForPos(srcPlPos.x, srcPlPos.y)
            if (srcMon) {
                tx = mon.x + Math.round(Number(srcPlPos.x) - srcMon.x)
                ty = mon.y + Math.round(Number(srcPlPos.y) - srcMon.y)
            }
        }
        return {
            x: Math.round(EM.clamp(tx, mon.x, maxX)),
            y: Math.round(EM.clamp(ty, mon.y, maxY)),
            ws: mon.ws
        }
    }

    function _moveWinCrossMonitor(win, x, y, targetWs, isPinned) {
        if (!win || !win.addr)
            return
        const pinCmd = root.usingLua
            ? "hl.dsp.window.pin({ window = \"address:" + win.addr + "\" })"
            : "pin address:" + win.addr
        if (isPinned)
            Hyprland.dispatch(pinCmd)
        root._moveWinExact(win, x, y, targetWs)
        if (isPinned)
            Hyprland.dispatch(pinCmd)
    }

    function bringToFocusedMonitor() {
        if (!root.shown) {
            root.setShown(true)
            return
        }
        Hyprland.refreshMonitors()
        Hyprland.refreshToplevels()
        const main = root.liveMainClient || root._findEoxWindow("Echoes Of XMMS")
        if (!main || !main.addr) {
            root.refreshLiveClients()
            bringRetryTimer.restart()
            return
        }
        const mon = root._focusedMonitorRect()
        if (mon) {
            const onMon = root._isPosOnMonitor(main.x, main.y, mon)
            const dst = onMon
                ? { x: Math.round(main.x), y: Math.round(main.y), ws: mon.ws }
                : root._placeMainOnMonitor(main, mon)
            const needMove = !onMon || (mon.ws > 0 && main.ws !== mon.ws)
            if (needMove && dst) {
                root._suppressSnapUntil = Date.now() + 600
                root._moveWinCrossMonitor(main, dst.x, dst.y, mon.ws, root.alwaysOnTop)
                root._pinMainAt(main.addr, dst.x, dst.y)
                root.savedMainPos = { x: dst.x, y: dst.y, ws: mon.ws, mon: mon.name }
                if (root.playlistOpen && root.dockSide === "free") {
                    const pl = root.livePlClient || root._findEoxWindow("EOX Playlist")
                    if (pl && pl.addr) {
                        const plDst = root._placeFreePlOnMonitor(pl, main, dst, mon)
                        root._moveWinCrossMonitor(pl, plDst.x, plDst.y, mon.ws, root.alwaysOnTop)
                        root.savedFreePlPos = { x: plDst.x, y: plDst.y, ws: mon.ws, mon: mon.name }
                    }
                }
                root.persist()
                root.refreshLiveClients()
            }
        }
        Hyprland.dispatch(root.usingLua
            ? "hl.dsp.focus({ window = \"address:" + main.addr + "\" })"
            : "focuswindow address:" + main.addr)
    }

    Timer {
        id: bringRetryTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.shown)
                return
            const main = root.liveMainClient || root._findEoxWindow("Echoes Of XMMS")
            if (main && main.addr)
                root.bringToFocusedMonitor()
        }
    }

    function _isPosOnAnyMonitor(x, y) {
        const mons = Hyprland.monitors?.values ?? []
        if (mons.length === 0)
            return true
        const px = Number(x) + 40
        const py = Number(y) + 40
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            if (!m)
                continue
            const sc = Math.max(0.25, Number(m.scale || 1))
            const mx = Number(m.x || 0)
            const my = Number(m.y || 0)
            const mw = Math.round(Number(m.width || 0) / sc)
            const mh = Math.round(Number(m.height || 0) / sc)
            if (px >= mx && px < mx + mw && py >= my && py < my + mh)
                return true
        }
        return false
    }

    property double _monitorTransitionUntil: 0

    function restoreToHomeMonitor() {
        if (!root.shown || root.swappingWindow)
            return
        Hyprland.refreshMonitors()
        const saved = root.savedMainPos
        if (!saved || !saved.mon)
            return
        const homeMon = root._monitorByName(saved.mon)
        if (!homeMon)
            return
        const main = root.liveMainClient || root._findEoxWindow("Echoes Of XMMS")
        if (!main || !main.addr) {
            root.refreshLiveClients()
            return
        }
        if (!root._isPosOnMonitor(main.x, main.y, homeMon)) {
            const dst = root._isPosOnMonitor(saved.x, saved.y, homeMon)
                ? { x: Math.round(saved.x), y: Math.round(saved.y), ws: homeMon.ws }
                : root._placeMainOnMonitor(saved, homeMon)
            if (dst) {
                root._suppressSnapUntil = Date.now() + 800
                root._moveWinCrossMonitor(main, dst.x, dst.y, homeMon.ws, root.alwaysOnTop)
                root._pinMainAt(main.addr, dst.x, dst.y)
            }
        }
        if (root.playlistOpen && root.dockSide === "free") {
            const pl = root.livePlClient || root._findEoxWindow("EOX Playlist")
            const savedPl = root.savedFreePlPos
            if (pl && pl.addr) {
                const plMon = (savedPl && savedPl.mon && root._monitorByName(savedPl.mon)) || homeMon
                if (plMon && !root._isPosOnMonitor(pl.x, pl.y, plMon)) {
                    const plDst = (savedPl && root._isPosOnMonitor(savedPl.x, savedPl.y, plMon))
                        ? { x: Math.round(savedPl.x), y: Math.round(savedPl.y), ws: plMon.ws }
                        : root._placeFreePlOnMonitor(savedPl || pl, saved, saved, plMon)
                    if (plDst)
                        root._moveWinCrossMonitor(pl, plDst.x, plDst.y, plMon.ws, root.alwaysOnTop)
                }
            }
        }
        root.refreshLiveClients()
    }

    Timer {
        id: monitorReturnTimer
        interval: 450
        repeat: false
        onTriggered: {
            root.refreshLiveClients()
            monitorReturnApplyTimer.restart()
        }
    }

    Timer {
        id: monitorReturnApplyTimer
        interval: 150
        repeat: false
        onTriggered: root.restoreToHomeMonitor()
    }

    function _recordMainClientPos(mainWin) {
        if (!mainWin)
            return
        if (Date.now() < root._monitorTransitionUntil)
            return
        const prev = root.savedMainPos
        // If our remembered home monitor is currently offline (e.g. slow DPMS wake),
        // do NOT overwrite savedMainPos with the fallback monitor Hyprland evacuated us to.
        if (prev && prev.mon && prev.mon !== "" && !root._monitorByName(prev.mon))
            return
        const ax = Math.round(mainWin.x)
        const ay = Math.round(mainWin.y)
        const ws = Number(mainWin.ws || -1)
        const curMon = root._monitorForPos(ax, ay)
        const monName = curMon ? curMon.name : (prev ? String(prev.mon || "") : "")
        if (prev && Math.abs(prev.x - ax) <= 1 && Math.abs(prev.y - ay) <= 1 && prev.ws === ws && String(prev.mon || "") === monName)
            return
        root.savedMainPos = { x: ax, y: ay, ws: ws, mon: monName }
        root.persist()
    }

    function _recordFreePlClientPos(plWin) {
        if (!plWin)
            return
        if (Date.now() < root._monitorTransitionUntil)
            return
        const prev = root.savedFreePlPos
        if (prev && prev.mon && prev.mon !== "" && !root._monitorByName(prev.mon))
            return
        const px = Math.round(plWin.x)
        const py = Math.round(plWin.y)
        const ws = Number(plWin.ws || -1)
        const curMon = root._monitorForPos(px, py)
        const monName = curMon ? curMon.name : (prev ? String(prev.mon || "") : "")
        if (prev && Math.abs(prev.x - px) <= 1 && Math.abs(prev.y - py) <= 1 && prev.ws === ws && String(prev.mon || "") === monName)
            return
        root.savedFreePlPos = { x: px, y: py, ws: ws, mon: monName }
        root.persist()
    }

    function _revealRestoredMain() {
        revealMainTimer.stop()
        revealMainFallback.stop()
        if (root._pendingMainPos && root.liveMainClient && root.liveMainClient.addr) {
            const p = root._pendingMainPos
            root._pendingMainPos = null
            root._moveWinExact({ addr: root.liveMainClient.addr, ws: -1 }, p.x, p.y, p.ws)
            root._pinMainAt(root.liveMainClient.addr, p.x, p.y)
        } else {
            root._pendingMainPos = null
        }
        if (root.shown && !root.swappingWindow)
            root._syncActiveSlotDirect(true)
    }

    Timer {
        id: revealMainTimer
        interval: 16
        repeat: false
        onTriggered: root._revealRestoredMain()
    }

    Timer {
        id: revealMainFallback
        interval: 220
        repeat: false
        onTriggered: root._revealRestoredMain()
    }

    function _beginMappedRestore(restoreWorkspace) {
        revealMainTimer.stop()
        revealMainFallback.stop()
        revealFreePlTimer.stop()
        revealFreePlFallback.stop()

        const focusedMon = restoreWorkspace === true ? null : root._focusedMonitorRect()

        let wantMainPos = null
        if (root.savedMainPos && root._isPosOnAnyMonitor(root.savedMainPos.x, root.savedMainPos.y)) {
            if (focusedMon && !root._isPosOnMonitor(root.savedMainPos.x, root.savedMainPos.y, focusedMon)) {
                const mapped = root._placeMainOnMonitor(root.savedMainPos, focusedMon)
                if (mapped)
                    wantMainPos = { x: mapped.x, y: mapped.y, ws: -1 }
            } else {
                wantMainPos = {
                    x: Math.round(root.savedMainPos.x),
                    y: Math.round(root.savedMainPos.y),
                    ws: restoreWorkspace === true ? Number(root.savedMainPos.ws || -1) : -1
                }
            }
        } else if (focusedMon) {
            const mapped = root._placeMainOnMonitor(null, focusedMon)
            if (mapped)
                wantMainPos = { x: mapped.x, y: mapped.y, ws: -1 }
        }

        if (wantMainPos) {
            root._pendingMainPos = wantMainPos
            root._syncActiveSlotDirect(false)
            revealMainFallback.restart()
        } else {
            root._pendingMainPos = null
            root._syncActiveSlotDirect(true)
        }

        if (root.playlistOpen && root.dockSide === "free") {
            let wantPlPos = null
            if (root.savedFreePlPos && root._isPosOnAnyMonitor(root.savedFreePlPos.x, root.savedFreePlPos.y)) {
                if (focusedMon && !root._isPosOnMonitor(root.savedFreePlPos.x, root.savedFreePlPos.y, focusedMon)) {
                    const mappedPl = root._placeFreePlOnMonitor(root.savedFreePlPos, root.savedMainPos, wantMainPos, focusedMon)
                    if (mappedPl)
                        wantPlPos = { x: mappedPl.x, y: mappedPl.y, ws: -1 }
                } else {
                    wantPlPos = {
                        x: Math.round(root.savedFreePlPos.x),
                        y: Math.round(root.savedFreePlPos.y),
                        ws: restoreWorkspace === true ? Number(root.savedFreePlPos.ws || -1) : -1
                    }
                }
            }
            if (wantPlPos) {
                root._pendingFreePos = wantPlPos
                root.freePlaylistReady = false
                root.freePlaylistMapped = true
                revealFreePlFallback.restart()
            } else {
                root._pendingFreePos = null
                root.freePlaylistReady = true
                root.freePlaylistMapped = true
            }
            root.notifyWindowActivity()
        } else {
            root._pendingFreePos = null
            root.freePlaylistReady = true
            root.freePlaylistMapped = false
        }
    }

    function _finishSwapCleanup() {
        swapCleanupTimer.stop()
        const c = root._cleanupJob
        if (!c)
            return
        root._cleanupJob = null
        if (c.oldSlot >= 0)
            root._setSlot(c.oldSlot, root._makeSlotCfg(false, false))
        if (c.hideFreePlAfter)
            root.freePlaylistMapped = false
        if (c.hideGhostAfter) {
            root.tearGhostActive = false
            root.tearGhostSlot = -1
        }
        root.swappingWindow = false
        if (root.dockSide === "free" && root.playlistOpen)
            root.notifyWindowActivity()
        root.refreshLiveClients()
        refreshToplevelsTimer.restart()
        if (c.oldSlot >= 0)
            pointerResyncTimer.restart()
    }

    // Re-trigger Hyprland wl_pointer.enter on the newly revealed EoxWindow slot when the user
    // hasn't moved the cursor 1px (atomic +1/-1 batch nudge at the exact same pixel).
    Timer {
        id: pointerResyncTimer
        interval: 18
        repeat: false
        onTriggered: {
            if (!root.shown || root.swappingWindow || cursorPosProc.running)
                return
            cursorPosProc.running = true
        }
    }

    Process {
        id: cursorPosProc
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                let p = null
                try { p = JSON.parse(String(text || "")) } catch (e) {}
                if (!p || typeof p.x !== "number" || typeof p.y !== "number")
                    return
                const x = Math.round(p.x)
                const y = Math.round(p.y)
                const nx = x + 1
                const batch = root.usingLua
                    ? ("dispatch hl.dsp.cursor.move({ x = " + nx + ", y = " + y + " }) ; dispatch hl.dsp.cursor.move({ x = " + x + ", y = " + y + " })")
                    : ("dispatch movecursor " + nx + " " + y + " ; dispatch movecursor " + x + " " + y)
                Quickshell.execDetached(["hyprctl", "--batch", batch])
            }
        }
    }

    function _beginDoubleBufferSwap(anchor, newDockSide, newPlaylistOpen, newShade, newDouble, opts) {
        if (root._cleanupJob)
            root._finishSwapCleanup()
        swapCommitTimer.stop()
        swapFallbackTimer.stop()
        swapCleanupTimer.stop()
        hideFreePlTimer.stop()

        root.dockSide = newDockSide
        root.playlistOpen = newPlaylistOpen
        root.shadeMode = newShade
        if (opts && opts.playlistShadeMode !== undefined)
            root.playlistShadeMode = opts.playlistShadeMode === true
        root.doubleSize = newDouble

        if (!anchor || !anchor.addr) {
            root.swappingWindow = false
            root._swapJob = null
            if (opts && opts.showFreePlAt) {
                root.freePlaylistReady = true
                root.freePlaylistMapped = true
            } else if (opts && opts.hideFreePlAfter) {
                root.freePlaylistMapped = false
            }
            if (opts && opts.hideGhostAfter) {
                root.tearGhostActive = false
                root.tearGhostSlot = -1
            }
            root._syncActiveSlotDirect()
            return
        }

        const targetWinX = Math.round(anchor.anchorX)
        const targetWinY = Math.round(anchor.anchorY)

        const oldSlot = root.activeWindowSlot
        const newSlot = 1 - oldSlot
        const wantFreePl = !!(opts && opts.showFreePlAt)

        root.swappingWindow = true
        root._swapJob = {
            oldSlot: oldSlot,
            newSlot: newSlot,
            oldAddr: anchor.addr,
            newMainAddr: "",
            mainPlaced: false,
            wantFreePl: wantFreePl,
            plPlaced: !wantFreePl,
            targetWinX: targetWinX,
            targetWinY: targetWinY,
            ws: anchor.ws,
            hideFreePlAfter: !!(opts && opts.hideFreePlAfter),
            hideGhostAfter: !!(opts && opts.hideGhostAfter)
        }

        // Map spare slot invisibly ALREADY at exact final (winW × winH) while oldSlot stays visible!
        root._setSlot(newSlot, root._makeSlotCfg(true, false))

        if (wantFreePl) {
            root._pendingFreePos = opts.showFreePlAt
            root.freePlaylistReady = false
            root.freePlaylistMapped = true
        }

        swapFallbackTimer.restart()
    }

    // 2-phase overlap handoff:
    // Phase 1: Reveal new slot (+ free Playlist if detaching) FIRST while outgoing surfaces stay visible.
    // Phase 2 (24 ms later via swapCleanupTimer): Unmap old slot / old free Playlist / tear ghost once
    // Qt's render thread has committed the new opaque Wayland buffer — zero blank frames!
    function _commitWindowSwap() {
        swapCommitTimer.stop()
        swapFallbackTimer.stop()
        const job = root._swapJob
        if (!job)
            return
        root._swapJob = null

        root._setSlot(job.newSlot, root._makeSlotCfg(true, true))
        if (job.wantFreePl)
            root.freePlaylistReady = true
        root.activeWindowSlot = job.newSlot

        root._cleanupJob = {
            oldSlot: job.oldSlot,
            hideFreePlAfter: job.hideFreePlAfter,
            hideGhostAfter: job.hideGhostAfter
        }
        swapCleanupTimer.restart()
    }

    Timer {
        id: swapCommitTimer
        interval: 16
        repeat: false
        onTriggered: root._commitWindowSwap()
    }

    Timer {
        id: swapCleanupTimer
        interval: 24
        repeat: false
        onTriggered: root._finishSwapCleanup()
    }

    Timer {
        id: swapFallbackTimer
        interval: 220
        repeat: false
        onTriggered: root._commitWindowSwap()
    }

    function _screenNameAt(gx, gy, fallback) {
        const mons = Hyprland.monitors?.values ?? []
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            if (!m)
                continue
            const mx = Number(m.x || 0)
            const my = Number(m.y || 0)
            const mw = Number(m.width || 0)
            const mh = Number(m.height || 0)
            if (gx >= mx && gx < mx + mw && gy >= my && gy < my + mh)
                return String(m.name || fallback || "")
        }
        return fallback || ""
    }

    function beginTearGhost(dxPx, dyPx, factor, screenName) {
        if (root._cleanupJob)
            root._finishSwapCleanup()
        const anchor = root._captureMainAnchor()
        if (!anchor)
            return
        root._tearAnchor = anchor
        root._tearLastSnap = null
        root.tearGhostFactor = Math.max(0.25, Number(factor) || anchor.factor || root.lastUiFactor || 1.0)
        root.tearGhostScreenName = screenName || ""
        root.tearGhostSlot = root.activeWindowSlot
        root.updateTearGhost(dxPx, dyPx)
        root.tearGhostActive = true
    }

    function updateTearGhost(dxPx, dyPx) {
        const a = root._tearAnchor
        if (!a)
            return
        const f = root.tearGhostFactor
        const plW = Math.round(root.playlistW * f)
        const plH = Math.round(root.effectivePlaylistH * f)
        const rawX = Math.round(a.plX + dxPx)
        const rawY = Math.round(a.plY + dyPx)
        const mainRect = {
            x: a.anchorX,
            y: a.anchorY,
            w: Math.round(460 * f),
            h: Math.round((root.shadeMode ? 36 : 196) * f)
        }
        const snap = EM.detectPlaylistSnap(mainRect, { x: rawX, y: rawY, w: plW, h: plH }, root.snapDistance, Math.max(root.snapDistance + 4, 24), root.snapAlignment)
        if (snap) {
            root.tearGhostX = snap.x
            root.tearGhostY = snap.y
            root._tearLastSnap = snap
        } else {
            root.tearGhostX = rawX
            root.tearGhostY = rawY
            root._tearLastSnap = null
        }
        root.tearGhostScreenName = root._screenNameAt(root.tearGhostX + plW * 0.5, root.tearGhostY + plH * 0.5, root.tearGhostScreenName)
    }

    function finishTearGhost(dxPx, dyPx) {
        const a = root._tearAnchor
        if (!a) {
            root.tearGhostActive = false
            root.tearGhostSlot = -1
            return
        }
        if (dxPx !== 0 || dyPx !== 0)
            root.updateTearGhost(dxPx, dyPx)
        const snap = root._tearLastSnap
        const dropX = Math.round(root.tearGhostX)
        const dropY = Math.round(root.tearGhostY)
        root._tearAnchor = null
        root._tearLastSnap = null

        // Dropped back onto the same docked edge: reveal dockedPl first, then hide ghost 24ms later (0 blank frames)
        if (snap && snap.side === a.prevSide) {
            root.tearGhostSlot = -1
            root._cleanupJob = { oldSlot: -1, hideFreePlAfter: false, hideGhostAfter: true }
            swapCleanupTimer.restart()
            return
        }

        // Dropped onto a DIFFERENT edge of Main (e.g., bottom -> right or left):
        // PopupWindow repositions directly to the new edge — zero EoxWindow swap!
        if (snap && snap.side !== a.prevSide) {
            root._resetSnapTracking()
            root.dockSide = snap.side
            root.tearGhostSlot = -1
            root._syncActiveSlotDirect()
            root._cleanupJob = { oldSlot: -1, hideFreePlAfter: false, hideGhostAfter: true }
            swapCleanupTimer.restart()
            root.persist()
            return
        }

        // Dropped FREE: spawn detached EoxPlaylistWindow at exact ghost coordinates —
        // Main EoxWindow stays rock-solid with zero swap or resize!
        let finalDropX = dropX
        let finalDropY = dropY
        if (root.playlistShadeMode) {
            const f = root.tearGhostFactor
            const plW = Math.round(root.playlistW * f)
            const plH = Math.round(root.effectivePlaylistH * f)
            const edges = root._monitorSnapEdgesAt(dropX + plW * 0.5, dropY + plH * 0.5)
            const edgeSnap = EM.detectTopEdgeSnap({ x: dropX, y: dropY, w: plW, h: plH }, edges.monTopY, edges.barBottomY, root.snapDistance)
            if (edgeSnap) {
                finalDropX = edgeSnap.x
                finalDropY = edgeSnap.y
            }
        }
        root._resetSnapTracking()
        root._suppressSnapUntil = Date.now() + 500
        root._pendingFreePos = { x: finalDropX, y: finalDropY, ws: a.ws }
        root.freePlaylistReady = false
        root.freePlaylistMapped = true
        root._cleanupJob = { oldSlot: -1, hideFreePlAfter: false, hideGhostAfter: true }
        revealFreePlFallback.restart()
        root.persist()
    }

    function prepareWindowAnchor() {
        root.refreshLiveClients()
    }

    function _currentLayout() {
        const mainDesignW = 460
        const mainDesignH = root.shadeMode ? 36 : 196
        return EM.compositeLayout(mainDesignW, mainDesignH, root.playlistW, root.effectivePlaylistH, root.dockSide, root.playlistOpen)
    }

    function _visualMainRect(mainWin) {
        if (!mainWin)
            return null
        const f = Math.max(0.25, root.lastUiFactor || 1.0)
        return {
            x: mainWin.x,
            y: mainWin.y,
            w: Math.round(460 * f),
            h: Math.round((root.shadeMode ? 36 : 196) * f),
            ws: mainWin.ws,
            addr: mainWin.addr
        }
    }

    function _captureMainAnchor() {
        const mainWin = root._findEoxWindow("Echoes Of XMMS")
        if (!mainWin)
            return null
        const f = Math.max(0.25, root.lastUiFactor || 1.0)
        const mainW = Math.round(460 * f)
        const mainH = Math.round((root.shadeMode ? 36 : 196) * f)
        const plPos = EM.dockedPlaylistPos(
            { x: mainWin.x, y: mainWin.y, w: mainW, h: mainH },
            { w: Math.round(root.playlistW * f), h: Math.round(root.effectivePlaylistH * f) },
            root.dockSide
        )
        return {
            addr: mainWin.addr,
            ws: mainWin.ws,
            winX: mainWin.x,
            winY: mainWin.y,
            anchorX: Math.round(mainWin.x),
            anchorY: Math.round(mainWin.y),
            plX: plPos ? plPos.x : Math.round(mainWin.x),
            plY: plPos ? plPos.y : Math.round(mainWin.y + mainH),
            factor: f,
            prevSide: root.dockSide,
            prevDouble: root.doubleSize
        }
    }

    function _batchResizeMoveCmd(addr, w, h, x, y) {
        const rw = Math.max(10, Math.round(w))
        const rh = Math.max(10, Math.round(h))
        const rx = Math.round(x)
        const ry = Math.round(y)
        if (root.usingLua) {
            return "dispatch hl.dsp.window.resize({ x = " + rw + ", y = " + rh + ", relative = false, window = \"address:" + addr + "\" }) ; "
                + "dispatch hl.dsp.window.move({ x = " + rx + ", y = " + ry + ", relative = false, window = \"address:" + addr + "\" })"
        }
        return "dispatch resizewindowpixel exact " + rw + " " + rh + ",address:" + addr + " ; "
            + "dispatch movewindowpixel exact " + rx + " " + ry + ",address:" + addr
    }

    function _runAtomicMainResizeMove(addr, w, h, x, y, afterFn) {
        if (!addr) {
            if (afterFn) afterFn()
            return
        }
        const batchStr = root._batchResizeMoveCmd(addr, w, h, x, y)
        root._pendingBatchAction = afterFn || null
        if (batchResizeProc.running) {
            Quickshell.execDetached(["hyprctl", "--batch", batchStr])
            if (afterFn) {
                root._pendingBatchAction = null
                afterFn()
            }
            return
        }
        batchResizeProc.command = ["hyprctl", "--batch", batchStr]
        batchResizeProc.running = true
    }

    Process {
        id: batchResizeProc
        onExited: {
            const fn = root._pendingBatchAction
            root._pendingBatchAction = null
            if (fn)
                fn()
            Hyprland.refreshToplevels()
        }
    }

    function _completeDetachSwap() {
        revealFreePlTimer.stop()
        revealFreePlFallback.stop()
        root.freePlaylistReady = true
        root._pendingDetachMain = null
        if (root.dockSide !== "free") {
            root.dockSide = "free"
            root._syncActiveSlotDirect()
            root.notifyWindowActivity()
            root.persist()
        }
        if (root._cleanupJob && root._cleanupJob.hideGhostAfter)
            swapCleanupTimer.restart()
        Hyprland.refreshToplevels()
    }

    Timer {
        id: revealFreePlTimer
        interval: 12
        repeat: false
        onTriggered: root._completeDetachSwap()
    }

    Timer {
        id: revealFreePlFallback
        interval: 140
        repeat: false
        onTriggered: root._completeDetachSwap()
    }

    Timer {
        id: hideFreePlTimer
        interval: 28
        repeat: false
        onTriggered: {
            if (root.dockSide !== "free")
                root.freePlaylistMapped = false
            Hyprland.refreshToplevels()
        }
    }

    function _pinMainAt(addr, targetX, targetY) {
        if (!addr)
            return
        const rx = Math.round(targetX)
        const ry = Math.round(targetY)
        root._pinMainJob = { addr: addr, x: rx, y: ry, tries: 2 }
        root._moveWinExact({ addr: addr, ws: -1 }, rx, ry, -1)
        pinMainTimer.restart()
    }

    function _pinPlAt(addr, targetX, targetY, ws) {
        if (!addr)
            return
        const f = Math.max(0.25, root.lastUiFactor || 1.0)
        const rw = Math.round(root.playlistW * f)
        const rh = Math.round(root.effectivePlaylistH * f)
        const rx = Math.round(targetX)
        const ry = Math.round(targetY)
        root._pinPlJob = { addr: addr, x: rx, y: ry, ws: ws, tries: 2 }
        if (ws > 0)
            root._moveWinExact({ addr: addr, ws: -1 }, rx, ry, ws)
        Quickshell.execDetached(["hyprctl", "--batch", root._batchResizeMoveCmd(addr, rw, rh, rx, ry)])
        pinPlTimer.restart()
    }

    function _pinMainForCurrentLayout(anchor) {
        if (!anchor || !anchor.addr)
            return
        const f = Math.max(0.25, anchor.factor || root.lastUiFactor || 1.0)
        const newLay = root._currentLayout()
        const targetW = Math.round(newLay.winW * f)
        const targetH = Math.round(newLay.winH * f)
        const targetX = Math.round(anchor.anchorX - newLay.mainX * f)
        const targetY = Math.round(anchor.anchorY - newLay.mainY * f)
        Quickshell.execDetached(["hyprctl", "--batch", root._batchResizeMoveCmd(anchor.addr, targetW, targetH, targetX, targetY)])
        root._pinMainAt(anchor.addr, targetX, targetY)
    }

    function pinMainAfterResize() {
        Hyprland.refreshToplevels()
    }

    Timer {
        id: pinMainTimer
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            const j = root._pinMainJob
            if (!j || j.tries <= 0) {
                pinMainTimer.stop()
                root._pinMainJob = null
                Hyprland.refreshToplevels()
                return
            }
            root._moveWinExact({ addr: j.addr, ws: -1 }, j.x, j.y, -1)
            j.tries -= 1
        }
    }

    Timer {
        id: pinPlTimer
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            const j = root._pinPlJob
            if (!j || j.tries <= 0) {
                pinPlTimer.stop()
                root._pinPlJob = null
                Hyprland.refreshToplevels()
                return
            }
            root._moveWinExact({ addr: j.addr, ws: -1 }, j.x, j.y, j.ws)
            j.tries -= 1
        }
    }

    // Instant placement of double-buffered spare EoxWindow slot and newly detached EOX Playlist,
    // plus immediate liveClientAddrs tracking on openwindow/closewindow for Clip & Dock.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitorremoved") {
                root._monitorTransitionUntil = Date.now() + 2500
                Hyprland.refreshMonitors()
                return
            }
            if (event.name === "monitoradded" || event.name === "monitoraddedv2") {
                root._monitorTransitionUntil = Date.now() + 2500
                Hyprland.refreshMonitors()
                if (root.shown && root.savedMainPos && root.savedMainPos.mon)
                    monitorReturnTimer.restart()
                return
            }
            if (event.name === "closewindow") {
                const closedAddr = DockService.hexAddr(String(event.data ?? "").trim())
                if (closedAddr !== "" && root.liveClientAddrs[closedAddr]) {
                    const next = Object.assign({}, root.liveClientAddrs)
                    delete next[closedAddr]
                    root.liveClientAddrs = next
                    if (root.liveMainClient && root.liveMainClient.addr === closedAddr)
                        root.liveMainClient = null
                    if (root.livePlClient && root.livePlClient.addr === closedAddr)
                        root.livePlClient = null
                    refreshToplevelsTimer.restart()
                }
                return
            }
            if (event.name !== "openwindow")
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
            const title = raw.slice(c3 + 1)

            if (title === "Echoes Of XMMS" || title === "EOX Playlist") {
                const next = Object.assign({}, root.liveClientAddrs)
                next[addr] = true
                root.liveClientAddrs = next
                root.refreshLiveClients()
            }

            if (title === "Echoes Of XMMS" && root._swapJob && addr !== root._swapJob.oldAddr && !root._swapJob.mainPlaced) {
                root._swapJob.newMainAddr = addr
                root._swapJob.mainPlaced = true
                root._moveWinExact({ addr: addr, ws: -1 }, root._swapJob.targetWinX, root._swapJob.targetWinY, root._swapJob.ws)
                if (root._swapJob.plPlaced)
                    swapCommitTimer.restart()
                return
            }

            if (title === "Echoes Of XMMS" && root._pendingMainPos) {
                const mp = root._pendingMainPos
                root._pendingMainPos = null
                root._moveWinExact({ addr: addr, ws: -1 }, mp.x, mp.y, mp.ws)
                root._pinMainAt(addr, mp.x, mp.y)
                revealMainTimer.restart()
                return
            }

            if (title === "EOX Playlist" && root._pendingFreePos) {
                const p = root._pendingFreePos
                root._pendingFreePos = null
                root._suppressSnapUntil = Date.now() + 450
                root._pinPlAt(addr, p.x, p.y, p.ws)
                if (root._swapJob && root._swapJob.wantFreePl) {
                    root._swapJob.plPlaced = true
                    if (root._swapJob.mainPlaced)
                        swapCommitTimer.restart()
                } else {
                    revealFreePlTimer.restart()
                }
            }
        }
    }

    function _resetSnapTracking() {
        root._lastMain = null
        root._lastPl = null
        root._plInitialized = false
        root._plMoving = false
        root._plStillTicks = 0
        root._mainMoving = false
        root._mainStillTicks = 0
    }

    readonly property bool _shadeEdgeSnapActive: root.loaded && root.shown
        && (root.shadeMode || (root.playlistOpen && root.dockSide === "free" && root.playlistShadeMode))
    readonly property bool _snapPollNeeded: root.loaded && root.shown
        && ((root.playlistOpen && root.dockSide === "free") || root._shadeEdgeSnapActive)

    function _monitorSnapEdgesAt(cx, cy) {
        const mons = Hyprland.monitors?.values ?? []
        let horizFallback = null
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i]
            if (!m)
                continue
            const sc = Math.max(0.25, Number(m.scale || 1))
            const mx = Number(m.x || 0)
            const my = Number(m.y || 0)
            const mw = Math.round(Number(m.width || 0) / sc)
            const mh = Math.round(Number(m.height || 0) / sc)
            if (cx >= mx && cx < mx + mw) {
                const barH = BarPositionService.topBarBottomFor(String(m.name || ""))
                const rec = {
                    monTopY: Math.round(my),
                    barBottomY: barH > 0 ? Math.round(my + barH) : Math.round(my)
                }
                if (cy >= my - 80 && cy < my + mh)
                    return rec
                if (!horizFallback)
                    horizFallback = rec
            }
        }
        return horizFallback || { monTopY: 0, barBottomY: 0 }
    }

    function notifyWindowActivity() {
        root._fastPollUntil = Date.now() + 2000
        if (root._snapPollNeeded)
            snapPollTimer.interval = 75
        postDragRefreshTimer.restart()
    }

    Timer {
        id: postDragRefreshTimer
        interval: 350
        repeat: false
        onTriggered: root.refreshLiveClients()
    }

    // Periodically snapshots Main's live position while open so long drags or
    // Super+Drag moves are persisted to eox.json before any shell reload.
    Timer {
        id: positionSyncTimer
        interval: 2500
        repeat: true
        running: root.loaded && root.shown && !root.swappingWindow && !root._snapPollNeeded
        onTriggered: root.refreshLiveClients()
    }

    function _findEoxWindow(winTitle) {
        if (root.liveClientsSynced) {
            if (winTitle === "Echoes Of XMMS")
                return root.liveMainClient
            if (winTitle === "EOX Playlist")
                return root.livePlClient
        }
        const tls = Hyprland.toplevels?.values ?? []
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i]
            if (!t || String(t.title || "") !== winTitle)
                continue
            const o = t.lastIpcObject || {}
            if (o.mapped === false || o.hidden === true)
                continue
            if (!o.at || !o.size || o.at.length < 2 || o.size.length < 2)
                continue
            const w = Math.round(Number(o.size[0]) || 0)
            const h = Math.round(Number(o.size[1]) || 0)
            if (w < 10 || h < 10)
                continue
            return {
                x: Math.round(Number(o.at[0]) || 0),
                y: Math.round(Number(o.at[1]) || 0),
                w: w,
                h: h,
                ws: t.workspace ? t.workspace.id : (o.workspace ? o.workspace.id : -1),
                addr: DockService.hexAddr(t.address)
            }
        }
        return null
    }

    function _moveWinExact(win, x, y, targetWs) {
        if (!win || !win.addr)
            return
        const rx = Math.round(x)
        const ry = Math.round(y)
        if (targetWs > 0 && (win.ws <= 0 || win.ws !== targetWs)) {
            Hyprland.dispatch(root.usingLua
                ? "hl.dsp.window.move({ workspace = " + targetWs + ", follow = false, window = \"address:" + win.addr + "\" })"
                : "movetoworkspacesilent " + targetWs + ",address:" + win.addr)
        }
        Hyprland.dispatch(root.usingLua
            ? "hl.dsp.window.move({ x = " + rx + ", y = " + ry + ", relative = false, window = \"address:" + win.addr + "\" })"
            : "movewindowpixel exact " + rx + " " + ry + ",address:" + win.addr)
    }

    function resizeDockedPlaylist(newW, newH, factor) {
        root.setPlaylistSize(newW, newH, false)
    }

    // Immediate detach fallback: keeps docked PopupWindow mapped while the pre-warmed
    // EoxPlaylistWindow maps invisibly (opacity 0) and positions on openwindow, then swaps
    // in a single tick (_completeDetachSwap) with zero Main window resize or flicker.
    function detachDockedPlaylist(dxPx, dyPx, factor) {
        hideFreePlTimer.stop()
        const anchor = root._captureMainAnchor()
        if (!anchor) {
            root._pendingFreePos = null
            root._pendingDetachMain = null
            root.freePlaylistReady = true
            root.freePlaylistMapped = true
            root._resetSnapTracking()
            root.dockSide = "free"
            root._syncActiveSlotDirect()
            root.notifyWindowActivity()
            root.persist()
            return
        }

        const dropPos = EM.detachedPlaylistPos(anchor.plX, anchor.plY, anchor.prevSide, dxPx, dyPx, Math.max(34, root.snapDistance + 14))

        root._pendingFreePos = { x: dropPos.x, y: dropPos.y, ws: anchor.ws }
        root._pendingDetachMain = null
        root.freePlaylistReady = false
        root._resetSnapTracking()
        root._suppressSnapUntil = Date.now() + 500
        // Keep dockSide unchanged while pre-warmed free window maps invisibly
        root.freePlaylistMapped = true
        revealFreePlFallback.restart()
    }

    // Merge a free Playlist into Main's bottom / right / left edge.
    // Rule: Main EoxWindow NEVER moves, resizes, or swaps slots; dockedPlPopup maps directly
    // at the snapped edge, and the outgoing free EoxPlaylistWindow unmaps 24ms later (0 blank frames!).
    function _mergeFreePlaylistIntoSide(side, main, pl) {
        revealFreePlTimer.stop()
        revealFreePlFallback.stop()
        root._pendingDetachMain = null
        const f = Math.max(0.25, root.lastUiFactor || 1.0)
        root.setPlaylistSize(Math.round(pl.w / f), root.playlistShadeMode ? root.playlistH : Math.round(pl.h / f), false)

        root._resetSnapTracking()
        root._pendingFreePos = null
        root.freePlaylistReady = true
        root.dockSide = side
        root._syncActiveSlotDirect()
        root._cleanupJob = { oldSlot: -1, hideFreePlAfter: true, hideGhostAfter: false }
        swapCleanupTimer.restart()
        root.persist()
    }

    function _checkFreeWindowSnap() {
        if (!root._snapPollNeeded || root.swappingWindow) {
            root._resetSnapTracking()
            return
        }
        const now = Date.now()
        snapPollTimer.interval = (now < root._fastPollUntil || root._plMoving || root._mainMoving) ? 75 : 220

        const rawMain = root._findEoxWindow("Echoes Of XMMS")
        const hasFreePl = root.playlistOpen && root.dockSide === "free"
        const pl = hasFreePl ? root._findEoxWindow("EOX Playlist") : null
        if (!rawMain)
            return
        const main = root._visualMainRect(rawMain)

        // Fallback placement if openwindow event fired before _pendingFreePos was handled
        if (hasFreePl && pl && !root._plInitialized) {
            root._plInitialized = true
            root._lastMain = main
            root._lastPl = pl
            if (root._pendingFreePos) {
                const p = root._pendingFreePos
                root._pendingFreePos = null
                root._suppressSnapUntil = now + 400
                root._pinPlAt(pl.addr, p.x, p.y, p.ws)
                revealFreePlTimer.restart()
                root._lastPl = { x: p.x, y: p.y, w: pl.w, h: pl.h, ws: p.ws > 0 ? p.ws : pl.ws, addr: pl.addr }
            }
            return
        }

        if (now < root._suppressSnapUntil) {
            root._lastMain = main
            root._lastPl = pl
            return
        }

        const prevM = root._lastMain || main
        const prevP = root._lastPl || pl
        const mainChanged = Math.abs(main.x - prevM.x) > 1 || Math.abs(main.y - prevM.y) > 1 || main.ws !== prevM.ws
        const plChanged = !!(pl && prevP && (Math.abs(pl.x - prevP.x) > 1 || Math.abs(pl.y - prevP.y) > 1 || pl.ws !== prevP.ws))

        if (plChanged) {
            root._plMoving = true
            root._plStillTicks = 0
            root.notifyWindowActivity()
            root._lastMain = main
            root._lastPl = pl
            return
        }

        if (pl && root._plMoving) {
            root._plStillTicks += 1
            if (root._plStillTicks >= 2) {
                root._plMoving = false
                root._plStillTicks = 0
                const snap = (pl.ws === main.ws)
                    ? EM.detectPlaylistSnap(main, pl, root.snapDistance, Math.max(root.snapDistance + 4, 24), root.snapAlignment)
                    : null
                if (snap) {
                    root._mergeFreePlaylistIntoSide(snap.side, main, pl)
                    return
                }
                if (root.playlistShadeMode) {
                    const edges = root._monitorSnapEdgesAt(pl.x + pl.w * 0.5, pl.y + pl.h * 0.5)
                    const edgeSnap = EM.detectTopEdgeSnap(pl, edges.monTopY, edges.barBottomY, root.snapDistance)
                    if (edgeSnap && Math.abs(pl.y - edgeSnap.y) > 1) {
                        root._suppressSnapUntil = now + 350
                        root._pinPlAt(pl.addr, edgeSnap.x, edgeSnap.y, -1)
                        root._lastMain = main
                        root._lastPl = { x: edgeSnap.x, y: edgeSnap.y, w: pl.w, h: pl.h, ws: pl.ws, addr: pl.addr }
                        return
                    }
                }
            }
            root._lastMain = main
            root._lastPl = pl
            return
        }

        if (mainChanged) {
            root._mainMoving = true
            root._mainStillTicks = 0
            root.notifyWindowActivity()
            root._lastMain = main
            root._lastPl = pl
            return
        }

        if (root._mainMoving) {
            root._mainStillTicks += 1
            if (root._mainStillTicks >= 2) {
                root._mainMoving = false
                root._mainStillTicks = 0
                let settledMain = main
                if (root.shadeMode) {
                    const edges = root._monitorSnapEdgesAt(main.x + main.w * 0.5, main.y + main.h * 0.5)
                    const edgeSnap = EM.detectTopEdgeSnap(main, edges.monTopY, edges.barBottomY, root.snapDistance)
                    if (edgeSnap && Math.abs(main.y - edgeSnap.y) > 1) {
                        root._suppressSnapUntil = now + 350
                        root._pinMainAt(main.addr, edgeSnap.x, edgeSnap.y)
                        settledMain = { x: edgeSnap.x, y: edgeSnap.y, w: main.w, h: main.h, ws: main.ws, addr: main.addr }
                    }
                }
                if (pl && pl.ws === settledMain.ws) {
                    const snap = EM.detectPlaylistSnap(settledMain, pl, root.snapDistance, Math.max(root.snapDistance + 4, 24), root.snapAlignment)
                    if (snap) {
                        root._mergeFreePlaylistIntoSide(snap.side, settledMain, pl)
                        return
                    }
                }
                root._lastMain = settledMain
                root._lastPl = pl
                return
            }
            root._lastMain = main
            root._lastPl = pl
            return
        }

        root._lastMain = main
        root._lastPl = pl
    }

    Timer {
        id: snapPollTimer
        interval: 90
        repeat: true
        running: root._snapPollNeeded
        onTriggered: root.refreshLiveClients()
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
    // Accepts both native JS Arrays and Qt 6 QVariantList marshalled across QObject calls (e.g. IpcHandler).
    function _isList(v) {
        return !!v && typeof v === "object" && typeof v.length === "number"
    }

    function addTracks(rawTracks, autoplayIfEmpty, forcePlayFirst) {
        if (!root._isList(rawTracks) || rawTracks.length === 0)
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
            if (!EM.isStreamUrl(t.path) && (t.duration <= 0 || t.title === ""))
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
        if (forcePlayFirst === true || (autoplayIfEmpty && (wasEmpty || root.playbackState === "stopped")))
            root.playIndex(startIdx)
        else if (root.playbackState === "playing")
            root._scheduleNextPrefetch(1500)
        root.pushMprisState()
        root.persist()
    }

    function addPaths(paths, autoplayIfEmpty, forcePlayFirst) {
        if (!root._isList(paths) || paths.length === 0)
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
            root.addTracks(audio, autoplayIfEmpty, forcePlayFirst)
        for (let m = 0; m < m3us.length; m++)
            root.loadM3uFile(m3us[m], autoplayIfEmpty && audio.length === 0 && m === 0, forcePlayFirst === true && audio.length === 0 && m === 0)
    }

    // Open one or more files/URIs launched from a file manager or xdg-open using `eox.openMode`.
    function openExternalPaths(rawPaths) {
        if (!root.enabled)
            return
        root.open()
        if (!root._isList(rawPaths) || rawPaths.length === 0)
            return
        const cleaned = []
        let hasUnknown = false
        for (let i = 0; i < rawPaths.length; i++) {
            let p = String(rawPaths[i] || "").trim()
            if (p === "")
                continue
            if (p.indexOf("file://") === 0) {
                try { p = decodeURIComponent(p.slice(7)) } catch (e) { p = p.slice(7) }
            }
            cleaned.push(p)
            if (!EM.isAudioFile(p) && !EM.isPlaylistFile(p))
                hasUnknown = true
        }
        if (cleaned.length === 0)
            return

        const mode = root.openMode
        if (mode === "replace_play")
            root.clearPlaylist()
        const forcePlay = (mode === "append_play" || mode === "replace_play")
        if (hasUnknown && !pickerProc.running) {
            root._pickAutoplay = true
            root._pickForcePlay = forcePlay
            root._pickMode = "scan"
            pickerProc.command = ["bash", root.pickScript, "scan"].concat(cleaned)
            pickerProc.running = true
            return
        }
        root.addPaths(cleaned, true, forcePlay)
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
        root.pushMprisState()
        root.persist()
    }

    function clearPlaylist() {
        streamRetryTimer.stop()
        root._stopPrefetch()
        root._activeStreamLoad = null
        root._prefetchFailed = ({})
        root.sendCmd({ cmd: "clear" })
        root.playlist = []
        root.currentIndex = -1
        root.position = 0
        root.duration = 0
        root.bitrate = 0
        root.sampleRate = 0
        root.artUrl = ""
        root.pushMprisState()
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
    property bool _pickForcePlay: false
    property string _pickMode: ""

    function pickFiles(autoplay) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickForcePlay = false
        root._pickMode = "files"
        pickerProc.command = ["bash", root.pickScript, "files"]
        pickerProc.running = true
    }

    function pickFolder(autoplay) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickForcePlay = false
        root._pickMode = "dir"
        pickerProc.command = ["bash", root.pickScript, "dir"]
        pickerProc.running = true
    }

    function pickLoadM3u() {
        if (pickerProc.running)
            return
        root._pickAutoplay = false
        root._pickForcePlay = false
        root._pickMode = "load-m3u"
        pickerProc.command = ["bash", root.pickScript, "load-m3u"]
        pickerProc.running = true
    }

    function loadM3uFile(path, autoplay, forcePlayFirst) {
        if (pickerProc.running)
            return
        root._pickAutoplay = autoplay === true
        root._pickForcePlay = forcePlayFirst === true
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
        const streamUrls = []
        for (let i = 0; i < urls.length; i++) {
            let p = String(urls[i] || "").trim()
            if (p.indexOf("file://") === 0) {
                try { p = decodeURIComponent(p.slice(7)) } catch (e) { p = p.slice(7) }
            }
            if (p === "")
                continue
            if (EM.isStreamUrl(p))
                streamUrls.push(p)
            else
                paths.push(p)
        }
        if (streamUrls.length > 0) {
            for (let s = 0; s < streamUrls.length; s++)
                root.addStreamUrl(streamUrls[s], root.playlist.length === 0 && paths.length === 0 && s === 0)
        }
        if (paths.length === 0 || pickerProc.running)
            return
        root._pickAutoplay = root.playlist.length === 0
        root._pickForcePlay = false
        root._pickMode = "scan"
        pickerProc.command = ["bash", root.pickScript, "scan"].concat(paths)
        pickerProc.running = true
    }

    Process {
        id: pickerProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(text || "")
                const forcePlay = root._pickForcePlay
                root._pickForcePlay = false
                if (raw.trim() === "")
                    return
                if (root._pickMode === "load-m3u") {
                    const nl = raw.indexOf("\n")
                    if (nl < 0)
                        return
                    const filePath = raw.slice(0, nl).trim()
                    const body = raw.slice(nl + 1)
                    const tracks = EM.parsePlaylist(body, filePath)
                    if (tracks.length > 0)
                        root.addTracks(tracks, root._pickAutoplay, forcePlay)
                } else if (root._pickMode === "files" || root._pickMode === "dir" || root._pickMode === "scan") {
                    const lines = raw.split(/\r?\n/).map(s => s.trim()).filter(s => s !== "")
                    root.addPaths(lines, root._pickAutoplay, forcePlay)
                }
            }
        }
    }

    // ===== Visibility =====
    function setShown(value) {
        const next = value === true && (!SettingsService.loaded || root.enabled)
        if (root.shown === next)
            return
        if (!next) {
            if (root.liveMainClient)
                root._recordMainClientPos(root.liveMainClient)
            if (root.livePlClient && root.dockSide === "free")
                root._recordFreePlClientPos(root.livePlClient)
        }
        root.shown = next
        if (next) {
            root.ensureEngine()
            swapCleanupTimer.stop()
            root._cleanupJob = null
            root.swappingWindow = false
            root._swapJob = null
            root.tearGhostActive = false
            root.tearGhostSlot = -1
            root._beginMappedRestore(false)
            refreshToplevelsTimer.restart()
        } else {
            streamRetryTimer.stop()
            root._stopPrefetch()
            root._activeStreamLoad = null
            hideFreePlTimer.stop()
            revealMainTimer.stop()
            revealMainFallback.stop()
            revealFreePlTimer.stop()
            revealFreePlFallback.stop()
            swapCommitTimer.stop()
            swapCleanupTimer.stop()
            swapFallbackTimer.stop()
            pointerResyncTimer.stop()
            root._pendingDetachMain = null
            root._pendingMainPos = null
            root._pendingFreePos = null
            root._swapJob = null
            root._cleanupJob = null
            root.swappingWindow = false
            root.tearGhostActive = false
            root.tearGhostSlot = -1
            root.freePlaylistMapped = false
            root.freePlaylistReady = true
            root.liveMainClient = null
            root.livePlClient = null
            root.liveClientAddrs = ({})
            root.liveClientsSynced = true
            root._syncActiveSlotDirect()
            root._resetSnapTracking()
            refreshToplevelsTimer.restart()
            if (root.playbackState === "stopped" && engineProc.running)
                engineProc.write(JSON.stringify({ cmd: "quit" }) + "\n")
        }
        root.persist()
    }

    function open() {
        if (root.shown) {
            root.bringToFocusedMonitor()
            return
        }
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
            dockSide: root.dockSide,
            playlistW: root.playlistW,
            playlistH: root.playlistH,
            mainX: root.savedMainPos ? root.savedMainPos.x : null,
            mainY: root.savedMainPos ? root.savedMainPos.y : null,
            mainWs: root.savedMainPos ? root.savedMainPos.ws : -1,
            mainMonitor: root.savedMainPos ? String(root.savedMainPos.mon || "") : "",
            freePlX: root.savedFreePlPos ? root.savedFreePlPos.x : null,
            freePlY: root.savedFreePlPos ? root.savedFreePlPos.y : null,
            freePlWs: root.savedFreePlPos ? root.savedFreePlPos.ws : -1,
            freePlMonitor: root.savedFreePlPos ? String(root.savedFreePlPos.mon || "") : "",
            shadeMode: root.shadeMode,
            playlistShadeMode: root.playlistShadeMode,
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
        root.shown = st.shown && (!SettingsService.loaded || root.enabled)
        root.playlistOpen = st.playlistOpen
        root.dockSide = st.dockSide
        root.playlistW = st.playlistW
        root.playlistH = st.playlistH
        root.savedMainPos = (st.mainX !== null && st.mainY !== null)
            ? { x: st.mainX, y: st.mainY, ws: st.mainWs, mon: st.mainMonitor }
            : null
        root.savedFreePlPos = (st.freePlX !== null && st.freePlY !== null)
            ? { x: st.freePlX, y: st.freePlY, ws: st.freePlWs, mon: st.freePlMonitor }
            : null
        root.shadeMode = st.shadeMode
        root.playlistShadeMode = st.playlistShadeMode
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
        swapCleanupTimer.stop()
        root._cleanupJob = null
        root.swappingWindow = false
        root._swapJob = null
        root.tearGhostActive = false
        root.tearGhostSlot = -1
        root.loaded = true
        if (root.shown) {
            root._beginMappedRestore(true)
            root.ensureEngine()
            refreshToplevelsTimer.restart()
        } else {
            root.freePlaylistReady = true
            root.freePlaylistMapped = false
            root._syncActiveSlotDirect()
            root.liveMainClient = null
            root.livePlClient = null
            root.liveClientAddrs = ({})
            root.liveClientsSynced = true
        }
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

        function open(): void {
            if (root.enabled)
                root.open()
        }
        function close(): void { root.close() }
        function toggle(): void {
            if (root.enabled)
                root.toggle()
            else
                root.close()
        }
        function play(): void {
            if (!root.enabled)
                return
            root.open()
            root.play()
        }
        function pause(): void { root.pause() }
        function playPause(): void {
            if (root.enabled)
                root.playPause()
        }
        function stop(): void { root.stop() }
        function next(): void { root.next() }
        function prev(): void { root.prev() }
        function enqueue(path: string): void {
            if (!root.enabled)
                return
            root.open()
            if (path && path.trim() !== "")
                root.addPaths([path.trim()], root.playlist.length === 0)
        }
        function openUrl(url: string): void {
            if (!root.enabled || !root.ytdlpEnabled)
                return
            const u = String(url || "").trim()
            if (u === "")
                return
            root.open()
            root.addStreamUrl(u, true)
        }
        function openUrls(rawPaths: string): void {
            if (!root.enabled)
                return
            const s = String(rawPaths || "").trim()
            if (s === "") {
                root.open()
                return
            }
            let list = []
            if (s.charAt(0) === "[") {
                try {
                    const parsed = JSON.parse(s)
                    if (root._isList(parsed)) {
                        for (let i = 0; i < parsed.length; i++) {
                            const item = String(parsed[i] || "").trim()
                            if (item !== "")
                                list.push(item)
                        }
                    }
                } catch (e) {}
            }
            if (list.length === 0) {
                const lines = s.split(/\r?\n/)
                for (let i = 0; i < lines.length; i++) {
                    const item = lines[i].trim()
                    if (item !== "")
                        list.push(item)
                }
            }
            root.openExternalPaths(list)
        }
    }
}
