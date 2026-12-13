pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// Detailed PipeWire/PulseAudio input & output device manager for
// Settings -> Hyprland -> Sound (SoundDevicesPanel.qml).
// Enumerates sinks, hardware input sources, ports, card profiles, per-device
// volume/mute, per-channel output tests, live microphone VU meter, and 3s mic
// record-and-playback loopback testing via scripts/audio/audio-control.sh.
Singleton {
    id: root

    readonly property string script: Directories.script("audio/audio-control.sh")

    // Driven by SoundDevicesPanel.visible so pactl subscribe and mic tests stop
    // cleanly whenever the Sound settings card is not on screen.
    property bool active: false

    property string defaultSink: ""
    property string defaultSource: ""
    property var sinks: []
    property var sources: []
    property bool loading: false

    // Active output test indicator ("", or sinkId + "left"|"right"|"tone")
    property string testingSinkId: ""
    property string testingChannel: ""

    // Live microphone VU meter (0..100) for one source at a time
    property string micMeterSourceId: ""
    property int micLevel: 0

    // 3-second mic record-and-playback loopback test
    property string micTestSourceId: ""
    property string micTestPhase: ""      // "" | "recording" | "playing"

    // Drag guard so live pactl refreshes do not snap a slider mid-drag
    property string draggingKind: ""      // "" | "sink" | "source"
    property string draggingId: ""

    property string _pendingVolKind: ""
    property string _pendingVolId: ""
    property int _pendingVolPct: 100

    onActiveChanged: {
        if (active) {
            root.refresh()
        } else {
            root.stopMicMeter()
            root.stopMicTest()
            root.stopOutputTest()
        }
    }

    function refresh() {
        if (snapshotProc.running)
            return
        root.loading = true
        snapshotProc.running = true
    }

    function beginDrag(kind, id) {
        root.draggingKind = kind
        root.draggingId = id
    }

    function endDrag(kind, id) {
        if (root.draggingKind === kind && root.draggingId === id) {
            root.draggingKind = ""
            root.draggingId = ""
            refreshSoon.restart()
        }
    }

    function _patchList(kind, id, patch) {
        const list = kind === "source" ? root.sources : root.sinks
        const next = list.map(d => d.id === id ? Object.assign({}, d, patch) : d)
        if (kind === "source")
            root.sources = next
        else
            root.sinks = next
    }

    function setDefaultSink(id) {
        if (!id)
            return
        root.defaultSink = id
        root.sinks = root.sinks.map(d => Object.assign({}, d, { active: d.id === id }))
        Quickshell.execDetached(["bash", root.script, "set_default_sink", id])
        refreshSoon.restart()
    }

    function setDefaultSource(id) {
        if (!id)
            return
        root.defaultSource = id
        root.sources = root.sources.map(d => Object.assign({}, d, { active: d.id === id }))
        Quickshell.execDetached(["bash", root.script, "set_default_source", id])
        refreshSoon.restart()
    }

    function setVolume(kind, id, pct) {
        const v = Math.max(0, Math.min(150, Math.round(pct)))
        root._pendingVolKind = kind
        root._pendingVolId = id
        root._pendingVolPct = v
        if (root.draggingKind !== kind || root.draggingId !== id)
            root._patchList(kind, id, { volume: v })
        volDebounce.restart()
    }

    function toggleMute(kind, id, currentlyMuted) {
        const next = !currentlyMuted
        root._patchList(kind, id, { muted: next })
        Quickshell.execDetached(["bash", root.script,
            kind === "source" ? "set_source_mute" : "set_sink_mute",
            id, next ? "1" : "0"])
        refreshSoon.restart()
    }

    function setPort(kind, id, portName) {
        if (!id || !portName)
            return
        root._patchList(kind, id, { activePort: portName })
        Quickshell.execDetached(["bash", root.script,
            kind === "source" ? "set_source_port" : "set_sink_port",
            id, portName])
        refreshSoon.restart()
    }

    function setCardProfile(cardId, profileName) {
        if (!cardId || !profileName)
            return
        Quickshell.execDetached(["bash", root.script, "set_card_profile", cardId, profileName])
        refreshSoon.restart()
    }

    function testOutput(sinkId, channel) {
        if (!sinkId)
            return
        root.stopOutputTest()
        root.testingSinkId = sinkId
        root.testingChannel = channel || "tone"
        outputTestProc.exec(["bash", root.script, "test_output", sinkId, root.testingChannel])
    }

    function stopOutputTest() {
        if (outputTestProc.running)
            outputTestProc.running = false
        root.testingSinkId = ""
        root.testingChannel = ""
    }

    function toggleMicMeter(sourceId) {
        if (!sourceId)
            return
        if (root.micMeterSourceId === sourceId && micMeterProc.running) {
            root.stopMicMeter()
            return
        }
        root.stopMicTest()
        root.stopMicMeter()
        root.micMeterSourceId = sourceId
        root.micLevel = 0
        micMeterProc.exec(["bash", root.script, "mic_meter", sourceId])
    }

    function stopMicMeter() {
        if (micMeterProc.running)
            micMeterProc.running = false
        root.micMeterSourceId = ""
        root.micLevel = 0
    }

    function startMicTest(sourceId) {
        if (!sourceId)
            return
        if (root.micTestSourceId === sourceId && micTestProc.running) {
            root.stopMicTest()
            return
        }
        root.stopMicMeter()
        root.stopMicTest()
        root.micTestSourceId = sourceId
        root.micTestPhase = "recording"
        const args = ["bash", root.script, "mic_loopback_test", sourceId]
        if (root.defaultSink !== "")
            args.push(root.defaultSink)
        micTestProc.exec(args)
    }

    function stopMicTest() {
        if (micTestProc.running)
            micTestProc.running = false
        root.micTestSourceId = ""
        root.micTestPhase = ""
    }

    Timer {
        id: volDebounce
        interval: 60
        onTriggered: {
            if (!root._pendingVolId)
                return
            Quickshell.execDetached(["bash", root.script,
                root._pendingVolKind === "source" ? "set_source_volume" : "set_sink_volume",
                root._pendingVolId, String(root._pendingVolPct)])
        }
    }

    Timer {
        id: refreshSoon
        interval: 220
        onTriggered: if (root.active) root.refresh()
    }

    // Event-driven updates while the Sound card is open.
    Process {
        id: subscribeProc
        running: root.active
        command: ["setpriv", "--pdeathsig", "TERM", "pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if (line.indexOf("sink") >= 0 || line.indexOf("source") >= 0 || line.indexOf("card") >= 0 || line.indexOf("server") >= 0) {
                    if (root.draggingId === "")
                        refreshSoon.restart()
                }
            }
        }
    }

    Process {
        id: snapshotProc
        command: ["bash", root.script, "snapshot"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim() || "{}")
                    root.defaultSink = data.defaultSink || ""
                    root.defaultSource = data.defaultSource || ""
                    if (root.draggingKind !== "sink")
                        root.sinks = Array.isArray(data.sinks) ? data.sinks : []
                    if (root.draggingKind !== "source")
                        root.sources = Array.isArray(data.sources) ? data.sources : []
                } catch (e) {
                }
            }
        }
        onExited: root.loading = false
    }

    Process {
        id: outputTestProc
        onExited: {
            root.testingSinkId = ""
            root.testingChannel = ""
        }
    }

    Process {
        id: micMeterProc
        stdout: SplitParser {
            onRead: line => {
                const v = parseInt(line.trim(), 10)
                if (!isNaN(v))
                    root.micLevel = Math.max(0, Math.min(100, v))
            }
        }
        onExited: {
            root.micLevel = 0
            root.micMeterSourceId = ""
        }
    }

    Process {
        id: micTestProc
        stdout: SplitParser {
            onRead: line => {
                const ev = line.trim()
                if (ev === "RECORDING")
                    root.micTestPhase = "recording"
                else if (ev === "PLAYING")
                    root.micTestPhase = "playing"
                else if (ev === "DONE")
                    root.micTestPhase = ""
            }
        }
        onExited: {
            root.micTestPhase = ""
            root.micTestSourceId = ""
        }
    }
}
