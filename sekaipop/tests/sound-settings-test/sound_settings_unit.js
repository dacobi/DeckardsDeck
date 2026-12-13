#!/usr/bin/env node
"use strict";

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFileSync } = require("child_process");

const REPO = path.resolve(__dirname, "../../..");
const SEKAIPOP = path.join(REPO, "sekaipop");
const EQ_SH = path.join(SEKAIPOP, "scripts/eq/equalizer.sh");
const AUDIO_SH = path.join(SEKAIPOP, "scripts/audio/audio-control.sh");

let passed = 0;
function test(name, fn) {
    try {
        fn();
        console.log(`  ok  ${name}`);
        passed++;
    } catch (err) {
        console.error(`  FAIL ${name}`);
        console.error(err);
        process.exitCode = 1;
    }
}

function makeTempEnv() {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), "deckards-sound-test-"));
    const bin = path.join(root, "bin");
    const home = path.join(root, "home");
    const state = path.join(root, "state");
    const log = path.join(root, "calls.log");
    fs.mkdirSync(bin, { recursive: true });
    fs.mkdirSync(home, { recursive: true });
    fs.mkdirSync(state, { recursive: true });
    fs.writeFileSync(log, "");
    return {
        root,
        bin,
        home,
        state,
        log,
        env: {
            ...process.env,
            HOME: home,
            XDG_DATA_HOME: path.join(home, ".local/share"),
            XDG_STATE_HOME: path.join(home, ".local/state"),
            PATH: `${bin}:${process.env.PATH}`,
            EE_STARTUP_SETTLE: "0",
            TEST_LOG: log,
        },
        cleanup() {
            fs.rmSync(root, { recursive: true, force: true });
        },
    };
}

function writeStub(binDir, name, scriptBody) {
    const p = path.join(binDir, name);
    fs.writeFileSync(p, `#!/usr/bin/env bash\n${scriptBody}\n`, { mode: 0o755 });
    return p;
}

// =========================================================================
// 1. equalizer.sh: init_default, set_enabled, disabled guards
// =========================================================================
test("equalizer.sh init_default seeds valid deckards-deck preset with eq_enabled=false and no EasyEffects launch", () => {
    const t = makeTempEnv();
    try {
        writeStub(t.bin, "easyeffects", `echo "easyeffects $*" >> "$TEST_LOG"`);
        writeStub(t.bin, "pgrep", `exit 1`);

        execFileSync("bash", [EQ_SH, t.state, "init_default"], { env: t.env });

        const presetPath = path.join(t.home, ".local/share/easyeffects/output/deckards-deck.json");
        assert.ok(fs.existsSync(presetPath), "deckards-deck.json should be created");
        const preset = JSON.parse(fs.readFileSync(presetPath, "utf8"));
        assert.ok(Array.isArray(preset.output.plugins_order));
        assert.ok(preset.output.plugins_order.includes("equalizer#0"));
        const eq = preset.output["equalizer#0"];
        assert.strictEqual(eq["num-bands"], 32);
        assert.strictEqual(Object.keys(eq.left).length, 32);
        assert.strictEqual(eq.left.band0.frequency, 32);
        assert.strictEqual(eq.left.band27.frequency, 16000);
        assert.strictEqual(eq.bypass, false);

        const enabled = execFileSync("bash", [EQ_SH, t.state, "get_enabled"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(enabled, "false");
        const active = execFileSync("bash", [EQ_SH, t.state, "get_active_preset"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(active, "deckards-deck");

        const calls = fs.readFileSync(t.log, "utf8").trim();
        assert.strictEqual(calls, "", "init_default must never invoke easyeffects");

        // Must be non-destructive if deckards-deck.json already exists
        preset.output.plugins_order.push("limiter#0");
        fs.writeFileSync(presetPath, JSON.stringify(preset, null, 4));
        execFileSync("bash", [EQ_SH, t.state, "init_default"], { env: t.env });
        const after = JSON.parse(fs.readFileSync(presetPath, "utf8"));
        assert.ok(after.output.plugins_order.includes("limiter#0"), "existing preset must not be overwritten");
    } finally {
        t.cleanup();
    }
});

test("equalizer.sh init_default migrates orphaned legacy 'output' active_preset to 'deckards-deck'", () => {
    const t = makeTempEnv();
    try {
        fs.writeFileSync(path.join(t.state, "active_preset"), "output\n");
        execFileSync("bash", [EQ_SH, t.state, "init_default"], { env: t.env });
        const active = execFileSync("bash", [EQ_SH, t.state, "get_active_preset"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(active, "deckards-deck");
        const needs = execFileSync("bash", [EQ_SH, t.state, "get_needs_save"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(needs, "false");
    } finally {
        t.cleanup();
    }
});

test("equalizer.sh disabled guard prevents easyeffects calls; set_enabled true/false manages lifecycle", () => {
    const t = makeTempEnv();
    try {
        writeStub(t.bin, "easyeffects", `echo "easyeffects $*" >> "$TEST_LOG"`);
        writeStub(t.bin, "pgrep", `exit 1`);

        execFileSync("bash", [EQ_SH, t.state, "init_default"], { env: t.env });

        // While disabled, preset / preview / save / revert_preview must NOT invoke easyeffects
        execFileSync("bash", [EQ_SH, t.state, "preset", "Bass"], { env: t.env });
        execFileSync("bash", [EQ_SH, t.state, "set_band", "1", "6"], { env: t.env });
        execFileSync("bash", [EQ_SH, t.state, "preview"], { env: t.env });
        execFileSync("bash", [EQ_SH, t.state, "save"], { env: t.env });
        execFileSync("bash", [EQ_SH, t.state, "revert_preview"], { env: t.env });

        assert.strictEqual(fs.readFileSync(t.log, "utf8").trim(), "", "disabled EQ must never invoke easyeffects");

        // Enable EQ -> starts service mode, loads active preset, disables bypass (-b 2)
        execFileSync("bash", [EQ_SH, t.state, "set_enabled", "true"], { env: t.env });
        const enabledOn = execFileSync("bash", [EQ_SH, t.state, "get_enabled"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(enabledOn, "true");

        const onLog = fs.readFileSync(t.log, "utf8");
        assert.ok(onLog.includes("easyeffects --hide-window --service-mode"), `expected service launch, got:\n${onLog}`);
        assert.ok(onLog.includes("easyeffects -l deckards-deck"), `expected preset load, got:\n${onLog}`);
        assert.ok(onLog.includes("easyeffects -b 2"), `expected bypass off (-b 2), got:\n${onLog}`);

        // Disable EQ -> sends easyeffects -q
        fs.writeFileSync(t.log, "");
        execFileSync("bash", [EQ_SH, t.state, "set_enabled", "false"], { env: t.env });
        const enabledOff = execFileSync("bash", [EQ_SH, t.state, "get_enabled"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(enabledOff, "false");
        const offLog = fs.readFileSync(t.log, "utf8");
        assert.ok(offLog.includes("easyeffects -q"), `expected clean quit (-q), got:\n${offLog}`);
    } finally {
        t.cleanup();
    }
});

// =========================================================================
// 2. audio-control.sh: snapshot, volume/port/profile, output & mic tests
// =========================================================================
test("audio-control.sh snapshot parses pactl JSON, excludes monitors, tags EasyEffects, attaches card profiles", () => {
    const t = makeTempEnv();
    try {
        const fakeSinks = [
            {
                index: 51,
                name: "alsa_output.pci-0000_0b_00.4.analog-stereo",
                description: "Starship/Matisse Analog Stereo",
                state: "RUNNING",
                mute: false,
                card: 44,
                volume: { "front-left": { value_percent: "78%" }, "front-right": { value_percent: "78%" } },
                sample_specification: "s32le 2ch 48000Hz",
                channel_map: "front-left,front-right",
                active_port: "analog-output-headphones",
                ports: [
                    { name: "analog-output-lineout", description: "Line Out", availability: "not available" },
                    { name: "analog-output-headphones", description: "Headphones", availability: "available" },
                ],
                properties: { "device.description": "Analog Stereo" },
            },
            {
                index: 52,
                name: "easyeffects_sink",
                description: "Easy Effects Sink",
                state: "IDLE",
                mute: false,
                card: -1,
                volume: { "front-left": { value_percent: "100%" } },
                sample_specification: "float32le 2ch 48000Hz",
                channel_map: "front-left,front-right",
                active_port: "",
                ports: [],
                properties: { "node.name": "easyeffects_sink" },
            },
        ];
        const fakeSources = [
            {
                index: 61,
                name: "alsa_output.pci-0000_0b_00.4.analog-stereo.monitor",
                description: "Monitor of Analog Stereo",
                state: "IDLE",
                mute: false,
                card: 44,
                volume: { "front-left": { value_percent: "100%" } },
                sample_specification: "s32le 2ch 48000Hz",
                channel_map: "front-left,front-right",
                ports: [],
                properties: { "device.class": "monitor" },
            },
            {
                index: 62,
                name: "alsa_input.usb-Blue_Microphones-00.mono-fallback",
                description: "Blue Yeti Stereo Microphone",
                state: "IDLE",
                mute: false,
                card: 45,
                volume: { mono: { value_percent: "85%" } },
                sample_specification: "s16le 1ch 48000Hz",
                channel_map: "mono",
                active_port: "analog-input-mic",
                ports: [{ name: "analog-input-mic", description: "Microphone", availability: "available" }],
                properties: { "device.class": "sound" },
            },
        ];
        const fakeCards = [
            {
                index: 44,
                name: "alsa_card.pci-0000_0b_00.4",
                active_profile: "output:analog-stereo",
                profiles: {
                    "output:analog-stereo": { description: "Analog Stereo Output", sinks: 1, sources: 0, priority: 6500, available: true },
                    "output:iec958-stereo": { description: "Digital Stereo (IEC958) Output", sinks: 1, sources: 0, priority: 5500, available: true },
                    "off": { description: "Off", sinks: 0, sources: 0, priority: 0, available: true },
                },
            },
        ];
        fs.writeFileSync(path.join(t.root, "sinks.json"), JSON.stringify(fakeSinks));
        fs.writeFileSync(path.join(t.root, "sources.json"), JSON.stringify(fakeSources));
        fs.writeFileSync(path.join(t.root, "cards.json"), JSON.stringify(fakeCards));

        writeStub(t.bin, "pactl", `
case "$*" in
  "get-default-sink") echo "alsa_output.pci-0000_0b_00.4.analog-stereo" ;;
  "get-default-source") echo "alsa_input.usb-Blue_Microphones-00.mono-fallback" ;;
  "-f json list sinks") cat "${t.root}/sinks.json" ;;
  "-f json list sources") cat "${t.root}/sources.json" ;;
  "-f json list cards") cat "${t.root}/cards.json" ;;
  *) echo "pactl $*" >> "$TEST_LOG" ;;
esac
`);

        const out = execFileSync("bash", [AUDIO_SH, "snapshot"], { env: t.env, encoding: "utf8" });
        const snap = JSON.parse(out);
        assert.strictEqual(snap.defaultSink, "alsa_output.pci-0000_0b_00.4.analog-stereo");
        assert.strictEqual(snap.defaultSource, "alsa_input.usb-Blue_Microphones-00.mono-fallback");
        assert.strictEqual(snap.sinks.length, 2);
        assert.strictEqual(snap.sinks[0].active, true);
        assert.strictEqual(snap.sinks[0].volume, 78);
        assert.strictEqual(snap.sinks[0].ports.length, 2);
        assert.strictEqual(snap.sinks[0].profiles.length, 2);
        assert.strictEqual(snap.sinks[0].cardId, "alsa_card.pci-0000_0b_00.4");
        assert.strictEqual(snap.sinks[1].isEasyEffects, true);

        // Monitor source must be filtered out
        assert.strictEqual(snap.sources.length, 1);
        assert.strictEqual(snap.sources[0].id, "alsa_input.usb-Blue_Microphones-00.mono-fallback");
        assert.strictEqual(snap.sources[0].active, true);
        assert.strictEqual(snap.sources[0].volume, 85);
    } finally {
        t.cleanup();
    }
});

test("audio-control.sh routes volume, port, profile, output channel test, and mic loopback test", () => {
    const t = makeTempEnv();
    try {
        writeStub(t.bin, "pactl", `echo "pactl $*" >> "$TEST_LOG"`);
        writeStub(t.bin, "paplay", `echo "paplay $*" >> "$TEST_LOG"`);
        writeStub(t.bin, "parecord", `
echo "parecord $*" >> "$TEST_LOG"
# Write a tiny dummy wav file to last arg
for last; do true; done
printf 'RIFF....WAVE' > "$last"
`);
        writeStub(t.bin, "timeout", `shift; "$@"`);

        execFileSync("bash", [AUDIO_SH, "set_sink_volume", "sinkA", "180"], { env: t.env }); // clamped to 150
        execFileSync("bash", [AUDIO_SH, "set_sink_port", "sinkA", "analog-output-headphones"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "set_card_profile", "cardA", "output:iec958-stereo"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "left"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "right"], { env: t.env });
        const micOut = execFileSync("bash", [AUDIO_SH, "mic_loopback_test", "srcA", "sinkA"], { env: t.env, encoding: "utf8" });

        const log = fs.readFileSync(t.log, "utf8");
        assert.ok(log.includes("pactl set-sink-volume sinkA 150%"), `expected clamped 150% volume:\n${log}`);
        assert.ok(log.includes("pactl set-sink-port sinkA analog-output-headphones"));
        assert.ok(log.includes("pactl set-card-profile cardA output:iec958-stereo"));
        assert.ok(log.includes("--device=sinkA") && log.includes("--channel-map=front-left"), `expected left test:\n${log}`);
        assert.ok(log.includes("--device=sinkA") && log.includes("--channel-map=front-right"), `expected right test:\n${log}`);
        assert.ok(micOut.includes("RECORDING") && micOut.includes("PLAYING") && micOut.includes("DONE"), `unexpected mic test output: ${micOut}`);
    } finally {
        t.cleanup();
    }
});

// =========================================================================
// 3. QML, installer, execs.lua, and legacy Gameboy EQ removal wiring
// =========================================================================
test("SettingsPageHyprland places Sound card directly below Input & display with Devices + EQ", () => {
    const src = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SettingsPageHyprland.qml"), "utf8");
    const inputIdx = src.indexOf('title: "Input & display"');
    const soundIdx = src.indexOf('title: "Sound"');
    const keybindsIdx = src.indexOf('title: "Keybinds"');
    assert.ok(inputIdx > 0 && soundIdx > inputIdx && keybindsIdx > soundIdx,
        "Sound SectionCard must appear after Input & display and before Keybinds");
    assert.ok(src.includes("SoundDevicesPanel"));
    assert.ok(src.includes("SoundEqPanel"));
    assert.ok(src.includes("EqualizerService.discardIfPending()"));
});

test("SoundEqPanel puts master Equalizer On/Off toggle first and defaults off in EqualizerService", () => {
    const panel = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SoundEqPanel.qml"), "utf8");
    const toggleIdx = panel.indexOf('label: "Equalizer"');
    const bandsIdx = panel.indexOf("EqBandSlider");
    assert.ok(toggleIdx > 0 && bandsIdx > toggleIdx, "Master Equalizer toggle must appear before EqBandSlider");
    assert.ok(panel.includes("visible: EqualizerService.enabled"));
    assert.ok(panel.includes("EqualizerService.toggleEnabled()"));
    assert.ok(panel.includes("EqualizerService.clearGenreCache()"));
    assert.ok(panel.includes("EqualizerService.deleteActiveChain("));

    const svc = fs.readFileSync(path.join(SEKAIPOP, "services/EqualizerService.qml"), "utf8");
    assert.ok(svc.includes("property bool enabled: false"));
    assert.ok(svc.includes('property string activePreset: "deckards-deck"'));
    assert.ok(svc.includes("function setEnabled(on: bool): void"));

    const qs = fs.readFileSync(path.join(SEKAIPOP, "services/QuickSource.qml"), "utf8");
    assert.ok(qs.includes("readonly property bool easyEffectsOn: EqualizerService.enabled"));
    assert.ok(qs.includes("EqualizerService.setEnabled(!EqualizerService.enabled)"));
});

test("Gameboy EQ removed and turntable / IPC entry points route to Settings -> Hyprland -> Sound", () => {
    assert.ok(!fs.existsSync(path.join(SEKAIPOP, "modules/sekai/equalizer")), "modules/sekai/equalizer must be deleted");
    assert.ok(!fs.existsSync(path.join(SEKAIPOP, "modules/common/PadPalette.qml")), "PadPalette.qml must be deleted");

    const bar = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/bar/Bar.qml"), "utf8");
    assert.ok(!bar.includes("EqualizerPopup"), "Bar.qml must not reference EqualizerPopup");
    assert.ok(!bar.includes("sekai.equalizer"), "Bar.qml must not import sekai.equalizer");
    assert.ok(bar.includes('openSettingsAt(win.screen, "hyprland", "Sound")'));

    const qp = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/quickPanel/QuickPanel.qml"), "utf8");
    assert.ok(qp.includes('openSettingsAt(root.focusedScreen(), "hyprland", "Sound")'));

    const face = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SettingsFace.qml"), "utf8");
    assert.ok(face.includes("Windows, workspaces, input and sound"));
    assert.ok(face.includes("function openSection("));
});

test("install.sh seeds default EasyEffects preset and execs.lua no longer unconditionally autostart EasyEffects", () => {
    const inst = fs.readFileSync(path.join(REPO, "install.sh"), "utf8");
    assert.ok(inst.includes("init_default"), "install.sh must run equalizer.sh init_default");
    assert.ok(inst.includes("deckards-deck"), "install.sh must mention deckards-deck preset");

    const execs = fs.readFileSync(path.join(REPO, "hypr/hyprland/execs.lua"), "utf8");
    assert.ok(!execs.includes('hl.exec_cmd("easyeffects'), "execs.lua must not unconditionally launch easyeffects");
});

console.log(`\nsound-settings: ${passed} passed`);
