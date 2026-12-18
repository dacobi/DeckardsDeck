pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.modules.common

// Detailed PipeWire/PulseAudio input & output device manager for
// Settings -> Hyprland -> Sound (SoundDevicesPanel.qml).
//
// - Enumerates GNOME-parity hardware card ports + standalone/virtual sinks &
//   sources via scripts/audio/audio-control.sh into keyed ListModels updated
//   in-place (so cards & sliders are never rebuilt mid-interaction).
// - Binds the active default sink & source directly to native
//   Quickshell.Services.Pipewire (same reactive PwNodeAudio as OSDSource.qml),
//   keeping the Sound panel sliders and the Volume OSD popup in 60 FPS lockstep.
Singleton {
    id: root

    readonly property string script: Directories.script("audio/audio-control.sh")

    // Driven by SoundDevicesPanel.visible (active), SettingsPageQuick.visible
    // (quickPageActive), and SettingsPageDefaults Advanced Sound (defaultsPageActive)
    // so pactl subscribe and mic tests stop cleanly whenever no sound UI is on screen.
    property bool active: false
    property bool quickPageActive: false
    property bool defaultsPageActive: false
    readonly property bool anyActive: root.active || root.quickPageActive || root.defaultsPageActive
    property bool showUnplugged: false

    property string defaultSink: ""
    property string defaultSource: ""
    property bool loading: false
    property bool activating: false

    // Keyed ListModels so updates patch rows in-place without tearing down Repeater delegates.
    readonly property alias sinksModel: sinksListModel
    readonly property alias sourcesModel: sourcesListModel
    // Nested card profiles & output channel maps keyed by device `key` (keeps ListModel scalar).
    property var profilesByKey: ({})
    property var channelsByKey: ({})

    // Native PipeWire live binding for the active default sink & source (shared with OSDSource).
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource].filter(n => n)
    }

    readonly property var sinkAudio: Pipewire.defaultAudioSink?.audio ?? null
    readonly property var sourceAudio: Pipewire.defaultAudioSource?.audio ?? null
    readonly property string liveSinkName: Pipewire.defaultAudioSink?.name ?? ""
    readonly property string liveSourceName: Pipewire.defaultAudioSource?.name ?? ""
    readonly property bool liveSinkReady: root.sinkAudio !== null && root.liveSinkName !== ""
    readonly property bool liveSourceReady: root.sourceAudio !== null && root.liveSourceName !== ""
    readonly property int liveSinkVolume: root.sinkAudio
        ? Math.max(0, Math.min(150, Math.round(root.sinkAudio.volume * 100)))
        : 0
    readonly property bool liveSinkMuted: root.sinkAudio ? !!root.sinkAudio.muted : false
    readonly property int liveSourceVolume: root.sourceAudio
        ? Math.max(0, Math.min(150, Math.round(root.sourceAudio.volume * 100)))
        : 0
    readonly property bool liveSourceMuted: root.sourceAudio ? !!root.sourceAudio.muted : false

    // Active output test indicator ("", or sinkId + active channel + sweep flag)
    property string testingSinkId: ""
    property string testingChannel: ""
    property bool testingSweep: false

    // Live microphone VU meter (0..100) for one source at a time
    property string micMeterSourceId: ""
    property int micLevel: 0

    // 3-second mic record-and-playback loopback test
    property string micTestSourceId: ""
    property string micTestPhase: ""      // "" | "recording" | "playing"

    // Drag guard so live refreshes never fight or snap a slider mid-drag
    property string draggingKind: ""      // "" | "sink" | "source"
    property string draggingKey: ""

    property string _pendingVolKind: ""
    property string _pendingVolId: ""
    property int _pendingVolPct: 100

    ListModel { id: sinksListModel }
    ListModel { id: sourcesListModel }

    function profilesFor(key) {
        return root.profilesByKey[key] || []
    }

    function channelsFor(key) {
        return root.channelsByKey[key] || []
    }

    onAnyActiveChanged: {
        if (anyActive) {
            root.refresh()
        } else {
            OSDSource.continuousDrag = false
            root.draggingKind = ""
            root.draggingKey = ""
            root.stopMicMeter()
            root.stopMicTest()
            root.stopOutputTest()
        }
    }

    onActiveChanged: {
        if (!active) {
            OSDSource.continuousDrag = false
            root.draggingKind = ""
            root.draggingKey = ""
            root.stopMicMeter()
            root.stopMicTest()
            root.stopOutputTest()
        }
    }

    function toggleShowUnplugged() {
        root.showUnplugged = !root.showUnplugged
        root.refresh()
    }

    function refresh() {
        if (snapshotProc.running)
            return
        root.loading = true
        snapshotProc.command = root.showUnplugged
            ? ["bash", root.script, "snapshot", "--all"]
            : ["bash", root.script, "snapshot"]
        snapshotProc.running = true
    }

    function _modelFor(kind) {
        return kind === "source" ? sourcesListModel : sinksListModel
    }

    function _setModelProp(kind, key, prop, val) {
        const m = root._modelFor(kind)
        for (let i = 0; i < m.count; i++) {
            if (m.get(i).key === key) {
                if (m.get(i)[prop] !== val)
                    m.setProperty(i, prop, val)
                return
            }
        }
    }

    function _toRow(d) {
        return {
            key: String(d.key || ""),
            deviceId: String(d.id || ""),
            label: String(d.label || d.name || d.id || ""),
            icon: String(d.icon || "speaker"),
            online: !!d.online,
            active: !!d.active,
            unplugged: !!d.unplugged,
            volume: Number(d.volume) || 0,
            muted: !!d.muted,
            nodeState: String(d.state || "INACTIVE"),
            spec: String(d.spec || ""),
            cardId: String(d.cardId || ""),
            portName: String(d.portName || ""),
            activePort: String(d.activePort || ""),
            activeProfile: String(d.activeProfile || ""),
            switchProfile: String(d.switchProfile || ""),
            isEasyEffects: !!d.isEasyEffects
        }
    }

    function _reconcileModel(model, items, kind) {
        const list = Array.isArray(items) ? items : []
        let sameOrder = (model.count === list.length)
        if (sameOrder) {
            for (let i = 0; i < list.length; i++) {
                if (model.get(i).key !== String(list[i].key || "")) {
                    sameOrder = false
                    break
                }
            }
        }
        if (sameOrder) {
            const fields = [
                "deviceId", "label", "icon", "online", "active", "unplugged",
                "volume", "muted", "nodeState", "spec", "cardId", "portName",
                "activePort", "activeProfile", "switchProfile", "isEasyEffects"
            ]
            for (let i = 0; i < list.length; i++) {
                const row = root._toRow(list[i])
                const cur = model.get(i)
                const isDraggingThis = (root.draggingKind === kind && root.draggingKey === row.key)
                for (let f = 0; f < fields.length; f++) {
                    const k = fields[f]
                    if (k === "volume" && isDraggingThis)
                        continue
                    if (cur[k] !== row[k])
                        model.setProperty(i, k, row[k])
                }
            }
        } else {
            model.clear()
            for (let i = 0; i < list.length; i++)
                model.append(root._toRow(list[i]))
        }
    }

    function beginDrag(kind, key, deviceId) {
        root.draggingKind = kind
        root.draggingKey = key
        if ((kind === "sink" && deviceId !== "" && deviceId === root.liveSinkName)
                || (kind === "source" && deviceId !== "" && deviceId === root.liveSourceName)) {
            OSDSource.continuousDrag = true
        }
    }

    function endDrag(kind, key) {
        if (root.draggingKind === kind && root.draggingKey === key) {
            root.draggingKind = ""
            root.draggingKey = ""
            OSDSource.continuousDrag = false
        }
    }

    function activateDevice(kind, cardId, switchProfile, portName, deviceId) {
        if (activateProc.running)
            activateProc.running = false
        root.activating = true
        const sub = kind === "source" ? "activate_input" : "activate_output"
        activateProc.exec([
            "bash", root.script, sub,
            String(cardId || ""),
            String(switchProfile || ""),
            String(portName || ""),
            String(deviceId || "")
        ])
    }

    function setVolume(kind, key, deviceId, pct) {
        const v = Math.max(0, Math.min(150, Math.round(pct)))
        root._setModelProp(kind, key, "volume", v)

        // Default sink / source: write directly to native PipeWire (same object
        // OSDSource reads) for instant 60 FPS lockstep with OSDPopup and zero lag.
        if (kind === "sink" && root.sinkAudio && deviceId !== "" && deviceId === root.liveSinkName) {
            root.sinkAudio.volume = v / 100.0
            return
        }
        if (kind === "source" && root.sourceAudio && deviceId !== "" && deviceId === root.liveSourceName) {
            root.sourceAudio.volume = v / 100.0
            return
        }

        if (!deviceId)
            return
        root._pendingVolKind = kind
        root._pendingVolId = deviceId
        root._pendingVolPct = v
        volDebounce.restart()
    }

    function toggleMute(kind, key, deviceId, currentlyMuted) {
        const next = !currentlyMuted
        root._setModelProp(kind, key, "muted", next)

        if (kind === "sink" && root.sinkAudio && deviceId !== "" && deviceId === root.liveSinkName) {
            root.sinkAudio.muted = next
            return
        }
        if (kind === "source" && root.sourceAudio && deviceId !== "" && deviceId === root.liveSourceName) {
            root.sourceAudio.muted = next
            return
        }
        if (!deviceId)
            return
        Quickshell.execDetached(["bash", root.script,
            kind === "source" ? "set_source_mute" : "set_sink_mute",
            deviceId, next ? "1" : "0"])
    }

    function setCardProfile(cardId, profileName, portName, keepDefault) {
        if (!cardId || !profileName)
            return
        if (keepDefault) {
            root.activateDevice("sink", cardId, profileName, portName || "", "")
            return
        }
        Quickshell.execDetached(["bash", root.script, "set_card_profile", cardId, profileName])
        refreshSoon.restart()
    }

    function testOutput(sinkId, channel) {
        if (!sinkId)
            return
        const ch = channel || "sweep"
        const isSweep = (ch === "sweep" || ch === "all")
        // Clicking the already-running sweep/channel stops it cleanly.
        if (outputTestProc.running && root.testingSinkId === sinkId
                && ((isSweep && root.testingSweep) || (!isSweep && !root.testingSweep && root.testingChannel === ch))) {
            root.stopOutputTest()
            return
        }
        root.stopOutputTest()
        root.testingSinkId = sinkId
        root.testingSweep = isSweep
        root.testingChannel = isSweep ? "" : ch
        outputTestProc.exec(["bash", root.script, "test_output", sinkId, ch])
    }

    function stopOutputTest() {
        if (outputTestProc.running)
            outputTestProc.running = false
        root.testingSinkId = ""
        root.testingChannel = ""
        root.testingSweep = false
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
        const targetSink = root.liveSinkName || root.defaultSink
        if (targetSink !== "")
            args.push(targetSink)
        micTestProc.exec(args)
    }

    function stopMicTest() {
        if (micTestProc.running)
            micTestProc.running = false
        root.micTestSourceId = ""
        root.micTestPhase = ""
    }

    // Keep default sink/source model highlight fresh if changed externally.
    onLiveSinkNameChanged: {
        if (root.anyActive && !root.activating)
            refreshSoon.restart()
    }
    onLiveSourceNameChanged: {
        if (root.anyActive && !root.activating)
            refreshSoon.restart()
    }

    Timer {
        id: volDebounce
        interval: 45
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
        interval: 260
        onTriggered: if (root.anyActive && root.draggingKey === "") root.refresh()
    }

    // Event-driven updates for device/profile hotplug while a sound UI is open.
    Process {
        id: subscribeProc
        running: root.anyActive
        command: ["setpriv", "--pdeathsig", "TERM", "pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if (root.draggingKey !== "" || root.activating)
                    return
                if (line.indexOf("card") >= 0 || line.indexOf("server") >= 0
                        || line.indexOf("'new' on sink") >= 0 || line.indexOf("'remove' on sink") >= 0
                        || line.indexOf("'new' on source") >= 0 || line.indexOf("'remove' on source") >= 0
                        || line.indexOf("'change' on sink #") >= 0 || line.indexOf("'change' on source #") >= 0) {
                    refreshSoon.restart()
                }
            }
        }
    }

    Process {
        id: activateProc
        onExited: {
            root.activating = false
            if (root.anyActive) {
                root.refresh()
                refreshSoon.restart()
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
                    const sinksArr = Array.isArray(data.sinks) ? data.sinks : []
                    const sourcesArr = Array.isArray(data.sources) ? data.sources : []

                    const profMap = {}
                    const chMap = {}
                    for (let i = 0; i < sinksArr.length; i++) {
                        const k = String(sinksArr[i].key || "")
                        profMap[k] = Array.isArray(sinksArr[i].profiles) ? sinksArr[i].profiles : []
                        chMap[k] = Array.isArray(sinksArr[i].channels) ? sinksArr[i].channels : []
                    }
                    for (let i = 0; i < sourcesArr.length; i++)
                        profMap[String(sourcesArr[i].key || "")] = Array.isArray(sourcesArr[i].profiles) ? sourcesArr[i].profiles : []
                    root.profilesByKey = profMap
                    root.channelsByKey = chMap

                    root._reconcileModel(sinksListModel, sinksArr, "sink")
                    root._reconcileModel(sourcesListModel, sourcesArr, "source")
                } catch (e) {
                }
            }
        }
        onExited: root.loading = false
    }

    Process {
        id: outputTestProc
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (s.indexOf("CHANNEL:") === 0)
                    root.testingChannel = s.slice(8)
                else if (s === "DONE") {
                    root.testingChannel = ""
                    root.testingSweep = false
                }
            }
        }
        onExited: {
            root.testingSinkId = ""
            root.testingChannel = ""
            root.testingSweep = false
        }
    }

    Process {
        id: micMeterProc
        stdout: SplitParser {
            onRead: line => {
                const v = parseInt(line.trim(), 10)
                if (!isNaN(v)) {
                    root.micLevel = Math.max(0, Math.min(100, v))
                    PanelActivity.touch()
                }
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

    function cycleOutput() {
        Quickshell.execDetached(["bash", root.script, "cycle_output"])
        if (root.anyActive)
            refreshSoon.restart()
    }

    IpcHandler {
        target: "audio"

        function nextOutput(): void {
            root.cycleOutput()
        }
    }
}
