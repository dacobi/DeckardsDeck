// The privacy badge's sorting of PipeWire streams (services/PrivacyService.qml): the
// functions are cut out of the .qml and run against nodes shaped like real ones (taken from
// pw-dump), and the wiring is checked as text (Quickshell can't run here).
// Run: node privacy_unit.js
// (PipeWire gives booleans, as pw-dump shows; prop() reads them as "true".)
const fs = require("fs"), assert = require("assert")
const read = f => fs.readFileSync(require("../lib/locate")(f), "utf8")
const src = read("services/PrivacyService.qml")
function grab(name) {
    const start = src.indexOf("    function " + name + "(")
    assert(start >= 0, "no function " + name)
    return src.slice(start, src.indexOf("\n    }\n", start) + 7).replace(/^    function /, "function ")
}

const node = (id, props) => ({ id, properties: props })
const headsetOut = node(65, { "media.class": "Audio/Sink", "node.name": "alsa_output.usb-HS80.analog-stereo" })
const headsetMic = node(66, { "media.class": "Audio/Source", "node.name": "alsa_input.usb-HS80.mono-fallback" })
// A VNC / screen-recorder feed: recording the headset's output (what is playing).
const vncAudio = node(111, { "media.class": "Stream/Input/Audio", "application.name": "Lavf63.1.101",
    "application.process.binary": "ffmpeg", "media.name": "record", "stream.capture.sink": true,
    "target.object": "alsa_output.usb-HS80.analog-stereo" })
// The same without PipeWire's mark: its target still says it is an output.
const unmarked = node(112, { "media.class": "Stream/Input/Audio", "application.name": "obs",
    "target.object": "alsa_output.usb-HS80.analog-stereo" })
// A real microphone stream.
const discordMic = node(120, { "media.class": "Stream/Input/Audio", "application.name": "WEBRTC VoiceEngine",
    "target.object": "alsa_input.usb-HS80.mono-fallback" })
// A filter chain's own capture (passive): neither.
const boost = node(36, { "media.class": "Stream/Input/Audio", "media.name": "HS80 Boosted Mic", "node.passive": true,
    "target.object": "alsa_input.usb-HS80.mono-fallback" })
// Built-in Visualizer via cava (tagged via PIPEWIRE_PROPS, or untagged native PipeWire node).
const cavaTagged = node(130, { "media.class": "Stream/Input/Audio", "node.name": "cava-in",
    "stream.capture.sink": true, "sekaipop.internal": "visualizer", "application.id": "sekaipop.visualizer" })
const cavaUntagged = node(131, { "media.class": "Stream/Input/Audio", "node.name": "cava-in", "media.name": "cava-in",
    "stream.capture.sink": true, "target.object": "alsa_output.usb-HS80.analog-stereo" })
// Built-in Visualizer via sekai_analyzer.py (parec / pw-record).
const analyzerParec = node(132, { "media.class": "Stream/Input/Audio", "application.name": "sekaipop-visualizer",
    "application.process.binary": "pacat", "stream.capture.sink": true,
    "sekaipop.internal": "visualizer", "application.id": "sekaipop.visualizer" })
const analyzerClientOnly = node(133, { "media.class": "Stream/Input/Audio", "application.name": "sekaipop-visualizer",
    "stream.capture.sink": true })
// Built-in Screen Record Util via region-action.sh (system audio and mic audio).
const builtinRecSys = node(134, { "media.class": "Stream/Input/Audio", "application.name": "wf-recorder",
    "stream.capture.sink": true, "sekaipop.internal": "recorder", "application.id": "sekaipop.recorder",
    "target.object": "alsa_output.usb-HS80.analog-stereo" })
const builtinRecMic = node(135, { "media.class": "Stream/Input/Audio", "application.name": "wf-recorder",
    "sekaipop.internal": "recorder", "application.id": "sekaipop.recorder",
    "target.object": "alsa_input.usb-HS80.mono-fallback" })
// External / third-party wf-recorder (untagged): MUST still trigger privacy warning.
const externalRecSys = node(136, { "media.class": "Stream/Input/Audio", "application.name": "wf-recorder",
    "stream.capture.sink": true, "target.object": "alsa_output.usb-HS80.analog-stereo" })

const root = { nodes: [headsetOut, headsetMic, vncAudio, unmarked, discordMic, boost,
    cavaTagged, cavaUntagged, analyzerParec, analyzerClientOnly, builtinRecSys, builtinRecMic, externalRecSys] }
for (const n of ["prop", "mediaClass", "appName", "isMeter", "isShellInternal", "isDesktopCapture", "isMicStream", "isAudioCapture"])
    root[n] = new Function("root", "return (" + grab(n) + ")")(root)

assert.ok(root.isAudioCapture(vncAudio) && !root.isMicStream(vncAudio), "recording what plays is desktop audio, not the mic")
assert.ok(root.isAudioCapture(unmarked) && !root.isMicStream(unmarked), "...also when only its target says so")
assert.ok(root.isMicStream(discordMic) && !root.isAudioCapture(discordMic), "a real microphone stays the microphone")
assert.ok(!root.isMicStream(boost) && !root.isAudioCapture(boost), "a passive filter capture is neither")
assert.ok(root.isMeter(boost) === true)

// Built-in Visualizer & Screen Record Util streams are ignored; external wf-recorder is still flagged.
assert.ok(!root.isAudioCapture(cavaTagged) && !root.isMicStream(cavaTagged) && root.isShellInternal(cavaTagged),
    "tagged built-in cava visualizer never triggers privacy warning")
assert.ok(!root.isAudioCapture(cavaUntagged) && !root.isMicStream(cavaUntagged) && root.isMeter(cavaUntagged),
    "untagged cava spectrum meter fallback never triggers privacy warning")
assert.ok(!root.isAudioCapture(analyzerParec) && !root.isMicStream(analyzerParec) && root.isShellInternal(analyzerParec),
    "sekai_analyzer parec stream never triggers privacy warning")
assert.ok(!root.isAudioCapture(analyzerClientOnly) && !root.isMicStream(analyzerClientOnly) && root.isShellInternal(analyzerClientOnly),
    "sekaipop- client name fallback never triggers privacy warning")
assert.ok(!root.isAudioCapture(builtinRecSys) && !root.isMicStream(builtinRecSys) && root.isShellInternal(builtinRecSys),
    "built-in Screen Record Util (system audio) never triggers privacy warning")
assert.ok(!root.isAudioCapture(builtinRecMic) && !root.isMicStream(builtinRecMic) && root.isShellInternal(builtinRecMic),
    "built-in Screen Record Util (mic audio) never triggers privacy warning")
assert.ok(root.isAudioCapture(externalRecSys) && !root.isShellInternal(externalRecSys),
    "external untagged wf-recorder still triggers desktop-audio privacy warning")

// Producer tagging wiring checks.
const pcCava = read("services/PcCavaService.qml")
const visWidget = read("modules/sekai/visualizer/VisualizerWidget.qml")
const analyzerPy = read("scripts/cava/sekai_analyzer.py")
const regionAct = read("scripts/system/region-action.sh")
assert.ok(/PIPEWIRE_PROPS=.*sekaipop\.internal.*visualizer/.test(pcCava) && /PULSE_PROP=.*sekaipop\.internal=visualizer/.test(pcCava),
    "PcCavaService tags its cava stream as sekaipop.internal=visualizer")
assert.ok((visWidget.match(/sekaipop\.internal = "visualizer"/g) || []).length >= 2,
    "VisualizerWidget tags both sekai_analyzer and fallback cava streams")
assert.ok(/--client-name=sekaipop-visualizer/.test(analyzerPy) && /--property=sekaipop\.internal=visualizer/.test(analyzerPy) && /sekaipop\.internal="visualizer"/.test(analyzerPy),
    "sekai_analyzer.py tags both parec and pw-record capture streams")
assert.ok(/PIPEWIRE_PROPS=.*sekaipop\.internal.*recorder/.test(regionAct) && /PULSE_PROP=.*sekaipop\.internal=recorder/.test(regionAct),
    "region-action.sh tags built-in Screen Record Util wf-recorder streams")

// The wiring: a list of its own, not hidden by the mic's mute, through the bar to the badge.
assert.ok(/readonly property var audioApps:/.test(src) && !/audioApps[\s\S]{0,400}micMuted/.test(src.slice(src.indexOf("readonly property var audioApps:"), src.indexOf("readonly property var audioApps:") + 400)),
    "desktop audio is listed on its own, and a muted mic doesn't hide it")
assert.ok(/readonly property bool active: micLive \|\| audioLive \|\| screenLive/.test(src))
const bar = read("modules/sekai/bar/Bar.qml")
assert.ok(/privacyAudio: PrivacyService\.audioLive/.test(bar) && /Desktop audio recorded by: /.test(bar), "the bar passes it and says so on hover")
assert.ok(/audioLive: status_Bar\.privacyAudio/.test(read("modules/sekai/bar/Status_Bar.qml")))
const pill = read("modules/sekai/bar/PrivacyIndicator.qml")
assert.ok(/readonly property bool live: micLive \|\| audioLive \|\| screenLive/.test(pill) && (pill.match(/visible: root\.audioShown/g) || []).length === 2,
    "the pill has the desktop-audio icon, on a flat and on a standing bar")
console.log("privacy_unit: all checks passed")
