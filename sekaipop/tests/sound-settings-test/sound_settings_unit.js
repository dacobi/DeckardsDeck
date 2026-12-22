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

test("equalizer.sh check_plugin detects missing vs installed lsp-plugins.lv2", () => {
    const t = makeTempEnv();
    try {
        const emptyLv2 = path.join(t.root, "lv2-empty");
        const fullLv2 = path.join(t.root, "lv2-full");
        fs.mkdirSync(emptyLv2, { recursive: true });
        fs.mkdirSync(path.join(fullLv2, "lsp-plugins.lv2"), { recursive: true });
        writeStub(t.bin, "easyeffects", `exit 0`);

        const missing = execFileSync("bash", [EQ_SH, t.state, "check_plugin"], {
            env: { ...t.env, EQ_LV2_DIRS: emptyLv2 },
            encoding: "utf8",
        }).trim();
        assert.strictEqual(missing, "missing_lsp");

        const present = execFileSync("bash", [EQ_SH, t.state, "check_plugin"], {
            env: { ...t.env, EQ_LV2_DIRS: `${emptyLv2}:${fullLv2}` },
            encoding: "utf8",
        }).trim();
        assert.strictEqual(present, "ok");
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

        // Case A: Disable EQ while music IS playing -> instant Global Bypass (-b 1), does NOT quit EasyEffects
        fs.writeFileSync(t.log, "");
        const eeSinks = [
            { index: 10, name: "easyeffects_sink", state: "RUNNING" },
            { index: 30, name: "alsa_output.pci-0000_09_00.1.hdmi-surround71", state: "RUNNING" },
        ];
        const eeInputsPlaying = [
            { index: 101, sink: 30, corked: false, properties: { "application.name": "Easy Effects", "application.process.binary": "easyeffects" } },
            { index: 202, sink: 10, corked: false, properties: { "application.name": "Rhythmbox", "application.process.binary": "rhythmbox" } },
        ];
        const eeInputsIdle = [
            { index: 101, sink: 30, corked: false, properties: { "application.name": "Easy Effects", "application.process.binary": "easyeffects" } },
            { index: 202, sink: 10, corked: true, properties: { "application.name": "Rhythmbox", "application.process.binary": "rhythmbox" } },
        ];
        fs.writeFileSync(path.join(t.root, "ee_sinks.json"), JSON.stringify(eeSinks));
        fs.writeFileSync(path.join(t.root, "ee_inputs.json"), JSON.stringify(eeInputsPlaying));
        writeStub(t.bin, "pactl", `
case "$*" in
  "-f json list sinks") cat "${t.root}/ee_sinks.json" ;;
  "-f json list sink-inputs") cat "${t.root}/ee_inputs.json" ;;
  *) echo "pactl $*" >> "$TEST_LOG" ;;
esac
`);
        execFileSync("bash", [EQ_SH, t.state, "set_enabled", "false"], {
            env: { ...t.env, EE_NO_IDLE_WATCHER: "1" },
        });
        const enabledOff = execFileSync("bash", [EQ_SH, t.state, "get_enabled"], { env: t.env, encoding: "utf8" }).trim();
        assert.strictEqual(enabledOff, "false");
        const bypassLog = fs.readFileSync(t.log, "utf8");
        assert.ok(bypassLog.includes("easyeffects -b 1"), `expected instant bypass (-b 1) while playing:\n${bypassLog}`);
        assert.ok(!bypassLog.includes("easyeffects -q"), `must NOT quit EasyEffects while audio is playing:\n${bypassLog}`);

        // Case B: Once playback stops while EQ is STILL Off, _watch_idle_quit cleanly quits EasyEffects
        fs.writeFileSync(t.log, "");
        fs.writeFileSync(path.join(t.root, "ee_inputs.json"), JSON.stringify(eeInputsIdle));
        writeStub(t.bin, "pgrep", `exit 0`);
        writeStub(t.bin, "pkill", `exit 0`);
        execFileSync("bash", [EQ_SH, t.state, "_watch_idle_quit"], {
            env: { ...t.env, EE_IDLE_POLL_SEC: "0", EE_IDLE_CONFIRM_SEC: "0" },
        });
        const idleQuitLog = fs.readFileSync(t.log, "utf8");
        assert.ok(idleQuitLog.includes("easyeffects -q"), `expected deferred quit once playback stopped:\n${idleQuitLog}`);

        // Case C: When EQ is ON and playback stops, _watch_idle_quit must NEVER quit EasyEffects
        fs.writeFileSync(t.log, "");
        execFileSync("bash", [EQ_SH, t.state, "set_enabled", "true"], { env: t.env });
        fs.writeFileSync(t.log, "");
        execFileSync("bash", [EQ_SH, t.state, "_watch_idle_quit"], {
            env: { ...t.env, EE_IDLE_POLL_SEC: "0", EE_IDLE_CONFIRM_SEC: "0" },
        });
        assert.strictEqual(fs.readFileSync(t.log, "utf8").trim(), "", "EQ ON must never auto-quit when idle");

        // Case D: Disable EQ while nothing is playing -> quits EasyEffects immediately
        fs.writeFileSync(t.log, "");
        execFileSync("bash", [EQ_SH, t.state, "set_enabled", "false"], { env: t.env });
        const immediateQuitLog = fs.readFileSync(t.log, "utf8");
        assert.ok(immediateQuitLog.includes("easyeffects -q"), `expected immediate quit when idle:\n${immediateQuitLog}`);
        assert.ok(!immediateQuitLog.includes("easyeffects -b 1"), `no need for bypass when idle:\n${immediateQuitLog}`);
    } finally {
        t.cleanup();
    }
});

// =========================================================================
// 2. audio-control.sh: GNOME-parity card-port snapshot, activate, controls, mic meter
// =========================================================================
test("audio-control.sh snapshot enumerates GNOME-parity card ports with friendly names, hides unplugged by default", () => {
    const t = makeTempEnv();
    try {
        const fakeSinks = [
            {
                index: 60,
                name: "alsa_output.pci-0000_0b_00.4.iec958-stereo",
                description: "Starship/Matisse HD Audio Controller Digital Stereo (IEC958)",
                state: "RUNNING",
                mute: false,
                volume: { "front-left": { value_percent: "78%" }, "front-right": { value_percent: "78%" } },
                sample_specification: "s32le 2ch 48000Hz",
                channel_map: "front-left,front-right",
                active_port: "iec958-stereo-output",
                ports: [{ name: "iec958-stereo-output", description: "Digital Output (S/PDIF)", availability: "availability unknown" }],
                properties: { "device.id": "50" },
            },
            {
                index: 2737,
                name: "alsa_output.pci-0000_09_00.1.hdmi-surround71",
                description: "GA102 High Definition Audio Controller Digital Surround 7.1 (HDMI) [LG TV]",
                state: "IDLE",
                mute: false,
                volume: { "front-left": { value_percent: "100%" } },
                sample_specification: "s32le 8ch 48000Hz",
                channel_map: "front-left,front-right,rear-left,rear-right,front-center,lfe,side-left,side-right",
                active_port: "hdmi-output-0",
                ports: [{ name: "hdmi-output-0", description: "HDMI / DisplayPort", availability: "available" }],
                properties: { "device.id": "49" },
            },
            {
                index: 99,
                name: "easyeffects_sink",
                description: "Easy Effects Sink",
                state: "IDLE",
                mute: false,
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
                index: 60,
                name: "alsa_output.pci-0000_0b_00.4.iec958-stereo.monitor",
                description: "Monitor of S/PDIF",
                state: "IDLE",
                mute: false,
                volume: { "front-left": { value_percent: "100%" } },
                sample_specification: "s32le 2ch 48000Hz",
                ports: [],
                properties: { "device.id": "50" },
            },
            {
                index: 58,
                name: "alsa_input.usb-Sony-00.Direct__Direct__source",
                description: "DualSense Direct",
                state: "IDLE",
                mute: false,
                volume: { mono: { value_percent: "85%" } },
                sample_specification: "s16le 1ch 48000Hz",
                active_port: "[In] Direct",
                ports: [{ name: "[In] Direct", description: "Direct DualSense Wireless Controller", availability: "availability unknown" }],
                properties: { "device.id": "48" },
            },
        ];
        const fakeCards = [
            {
                index: 48,
                name: "alsa_card.usb-Sony-00",
                active_profile: "Direct",
                properties: { "device.description": "DualSense wireless controller (PS5)" },
                profiles: {
                    "Direct": { description: "Direct", sinks: 1, sources: 1, priority: 2000, available: true },
                    "Default (Mic, Speaker)": { description: "Default (Mic, Speaker)", sinks: 1, sources: 1, priority: 200, available: true },
                },
                ports: {
                    "[Out] Speaker": { description: "Internal Mono Speaker", type: "Speaker", availability: "availability unknown", profiles: ["Default (Mic, Speaker)"] },
                    "[In] Mic": { description: "Internal Microphone", type: "Mic", availability: "availability unknown", profiles: ["Default (Mic, Speaker)"] },
                    "[In] Direct": { description: "Direct DualSense Wireless Controller", type: "Unknown", availability: "availability unknown", profiles: ["Direct"] },
                },
            },
            {
                index: 901, // intentionally different from PipeWire device.id (49) to catch index mismatch like hypr2
                name: "alsa_card.pci-0000_09_00.1",
                active_profile: "output:hdmi-surround71",
                properties: { "device.description": "GA102 High Definition Audio Controller", "object.id": "49", "alsa.card": "0" },
                profiles: {
                    "output:hdmi-stereo": { description: "HDMI Stereo", sinks: 1, sources: 0, priority: 5900, available: true },
                    "output:hdmi-surround71": { description: "HDMI 7.1", sinks: 1, sources: 0, priority: 5800, available: true },
                    "output:hdmi-stereo-extra1": { description: "HDMI 2 Stereo", sinks: 1, sources: 0, priority: 5700, available: true },
                    "off": { description: "Off", sinks: 0, sources: 0, priority: 0, available: true },
                },
                ports: {
                    "hdmi-output-0": { description: "HDMI / DisplayPort", type: "HDMI", availability: "available", properties: { "device.product.name": "LG TV" }, profiles: ["output:hdmi-stereo", "output:hdmi-surround71"] },
                    "hdmi-output-1": { description: "HDMI / DisplayPort 2", type: "HDMI", availability: "available", properties: { "device.product.name": "ROG PG278QR" }, profiles: ["output:hdmi-stereo-extra1"] },
                    "hdmi-output-3": { description: "HDMI / DisplayPort 4", type: "HDMI", availability: "not available", profiles: ["output:hdmi-stereo"] },
                },
            },
            {
                index: 50,
                name: "alsa_card.pci-0000_0b_00.4",
                active_profile: "output:iec958-stereo",
                properties: { "device.description": "Starship/Matisse HD Audio Controller" },
                profiles: {
                    "output:iec958-stereo": { description: "Digital Stereo (IEC958)", sinks: 1, sources: 0, priority: 5500, available: true },
                    "output:analog-stereo": { description: "Analog Stereo", sinks: 1, sources: 0, priority: 6500, available: true },
                },
                ports: {
                    "iec958-stereo-output": { description: "Digital Output (S/PDIF)", type: "SPDIF", availability: "availability unknown", profiles: ["output:iec958-stereo"] },
                    "analog-output-headphones": { description: "Headphones", type: "Headphones", availability: "not available", profiles: ["output:analog-stereo"] },
                },
            },
        ];
        fs.writeFileSync(path.join(t.root, "sinks.json"), JSON.stringify(fakeSinks));
        fs.writeFileSync(path.join(t.root, "sources.json"), JSON.stringify(fakeSources));
        fs.writeFileSync(path.join(t.root, "cards.json"), JSON.stringify(fakeCards));

        writeStub(t.bin, "pactl", `
case "$*" in
  "get-default-sink") echo "alsa_output.pci-0000_0b_00.4.iec958-stereo" ;;
  "get-default-source") echo "alsa_input.usb-Sony-00.Direct__Direct__source" ;;
  "-f json list sinks") cat "${t.root}/sinks.json" ;;
  "-f json list sources") cat "${t.root}/sources.json" ;;
  "-f json list cards") cat "${t.root}/cards.json" ;;
  *) echo "pactl $*" >> "$TEST_LOG" ;;
esac
`);

        const out = execFileSync("bash", [AUDIO_SH, "snapshot"], { env: t.env, encoding: "utf8" });
        const snap = JSON.parse(out);
        assert.strictEqual(snap.defaultSink, "alsa_output.pci-0000_0b_00.4.iec958-stereo");

        // 4 available hardware ports (S/PDIF, HDMI 1, HDMI 2, DualSense Speaker); internal easyeffects_sink is filtered out
        assert.strictEqual(snap.sinks.length, 4);
        assert.strictEqual(snap.sinks[0].active, true);
        assert.strictEqual(snap.sinks[0].online, true);
        assert.strictEqual(snap.sinks[0].volume, 78);
        assert.ok(snap.sinks[0].label.includes("Digital Output (S/PDIF)"));
        assert.ok(snap.sinks[0].label.includes("Starship/Matisse"));

        const hdmi1 = snap.sinks.find(s => s.portName === "hdmi-output-0");
        assert.ok(hdmi1 && hdmi1.online && hdmi1.label.includes("LG TV") && hdmi1.profiles.length === 2);
        // Already-online sink must keep its active profile (7.1) instead of forcing a Stereo switch
        assert.strictEqual(hdmi1.switchProfile, "output:hdmi-surround71");
        assert.deepStrictEqual(hdmi1.channels, [
            "front-left", "front-center", "front-right",
            "side-right", "rear-right", "rear-left", "side-left", "lfe",
        ]);

        const hdmi2 = snap.sinks.find(s => s.portName === "hdmi-output-1");
        assert.ok(hdmi2 && !hdmi2.online && hdmi2.label.includes("ROG PG278QR"));
        assert.strictEqual(hdmi2.switchProfile, "output:hdmi-stereo-extra1");

        assert.ok(!snap.sinks.some(s => s.isEasyEffects || s.id === "easyeffects_sink"), "internal easyeffects_sink must be hidden");

        // Unplugged ports hidden by default, shown with --all
        assert.ok(!snap.sinks.some(s => s.portName === "analog-output-headphones"));
        const snapAll = JSON.parse(execFileSync("bash", [AUDIO_SH, "snapshot", "--all"], { env: t.env, encoding: "utf8" }));
        assert.ok(snapAll.sinks.some(s => s.portName === "analog-output-headphones" && s.unplugged));

        // Inputs: Direct (online default) + Internal Microphone (inactive profile); monitor excluded
        assert.strictEqual(snap.sources.length, 2);
        assert.strictEqual(snap.sources[0].active, true);
        assert.strictEqual(snap.sources[0].volume, 85);
        assert.strictEqual(snap.sources[1].online, false);
        assert.strictEqual(snap.sources[1].switchProfile, "Default (Mic, Speaker)");

        // activate_output on already-online LG TV must NOT call set-card-profile; must call set-default-sink directly
        fs.writeFileSync(t.log, "");
        execFileSync("bash", [AUDIO_SH, "activate_output", hdmi1.cardId, hdmi1.switchProfile, hdmi1.portName, hdmi1.id], { env: t.env });
        const onlineLog = fs.readFileSync(t.log, "utf8");
        assert.ok(!onlineLog.includes("set-card-profile"), `online sink must not switch card profile:\n${onlineLog}`);
        assert.ok(onlineLog.includes("pactl set-default-sink alsa_output.pci-0000_09_00.1.hdmi-surround71"), `expected direct set-default-sink:\n${onlineLog}`);

        // activate_output on inactive HDMI 2 must switch card profile and NOT target old hdmi-output-0 sink
        fs.writeFileSync(t.log, "");
        const switchedSinks = [
            fakeSinks[0],
            {
                index: 2800,
                name: "alsa_output.pci-0000_09_00.1.hdmi-stereo-extra1",
                description: "GA102 HDMI 2",
                state: "IDLE",
                mute: false,
                volume: { "front-left": { value_percent: "100%" } },
                active_port: "hdmi-output-1",
                ports: [{ name: "hdmi-output-1", description: "HDMI / DisplayPort 2", availability: "available" }],
                properties: { "device.id": "49" },
            },
        ];
        fs.writeFileSync(path.join(t.root, "sinks_after.json"), JSON.stringify(switchedSinks));
        writeStub(t.bin, "pactl", `
case "$*" in
  "get-default-sink") [ -f "${t.root}/def_sink" ] && cat "${t.root}/def_sink" || echo "alsa_output.pci-0000_0b_00.4.iec958-stereo" ;;
  "get-default-source") echo "alsa_input.usb-Sony-00.Direct__Direct__source" ;;
  "-f json list sinks") [ -f "${t.root}/switched" ] && cat "${t.root}/sinks_after.json" || cat "${t.root}/sinks.json" ;;
  "-f json list sources") cat "${t.root}/sources.json" ;;
  "-f json list cards") cat "${t.root}/cards.json" ;;
  set-card-profile*) touch "${t.root}/switched"; echo "pactl $*" >> "$TEST_LOG" ;;
  set-default-sink*) echo "$2" > "${t.root}/def_sink"; echo "pactl $*" >> "$TEST_LOG" ;;
  *) echo "pactl $*" >> "$TEST_LOG" ;;
esac
`);
        execFileSync("bash", [AUDIO_SH, "activate_output", "alsa_card.pci-0000_09_00.1", "output:hdmi-stereo-extra1", "hdmi-output-1", ""], { env: t.env });
        const log = fs.readFileSync(t.log, "utf8");
        assert.ok(log.includes("pactl set-card-profile alsa_card.pci-0000_09_00.1 output:hdmi-stereo-extra1"));
        assert.ok(log.includes("pactl set-default-sink alsa_output.pci-0000_09_00.1.hdmi-stereo-extra1"), `expected new sink set as default:\n${log}`);
        assert.ok(!log.includes("hdmi-surround71"), `must never target old dying sink:\n${log}`);
    } finally {
        t.cleanup();
    }
});

test("audio-control.sh mic_meter uses low-latency parecord flags and unbuffered os.read", () => {
    const src = fs.readFileSync(AUDIO_SH, "utf8");
    assert.ok(src.includes("--latency-msec=25"), "mic_meter must set --latency-msec=25");
    assert.ok(src.includes("--process-time-msec=20"), "mic_meter must set --process-time-msec=20");
    assert.ok(src.includes("os.read(fd, 640)"), "mic_meter must use unbuffered os.read");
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
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "front-center"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "rear-left"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "side-right"], { env: t.env });
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkA", "lfe"], { env: t.env });
        const micOut = execFileSync("bash", [AUDIO_SH, "mic_loopback_test", "srcA", "sinkA"], { env: t.env, encoding: "utf8" });

        const log = fs.readFileSync(t.log, "utf8");
        assert.ok(log.includes("pactl set-sink-volume sinkA 150%"), `expected clamped 150% volume:\n${log}`);
        assert.ok(log.includes("pactl set-sink-port sinkA analog-output-headphones"));
        assert.ok(log.includes("pactl set-card-profile cardA output:iec958-stereo"));
        assert.ok(log.includes("--device=sinkA") && log.includes("--raw --rate=48000 --format=s16le --channels=1"), `expected cold sink wake preroll:\n${log}`);
        assert.ok(log.includes("--device=sinkA") && log.includes("--channel-map=front-left"), `expected left test:\n${log}`);
        assert.ok(log.includes("--device=sinkA") && log.includes("--channel-map=front-right"), `expected right test:\n${log}`);
        assert.ok(log.includes("--channel-map=front-center"), `expected front-center test:\n${log}`);
        assert.ok(log.includes("--channel-map=rear-left"), `expected rear-left test:\n${log}`);
        assert.ok(log.includes("--channel-map=side-right"), `expected side-right test:\n${log}`);
        assert.ok(log.includes("--channel-map=lfe"), `expected lfe subwoofer test:\n${log}`);
        assert.ok(micOut.includes("RECORDING") && micOut.includes("PLAYING") && micOut.includes("DONE"), `unexpected mic test output: ${micOut}`);

        // Verify RUNNING sink skips silent wake preroll (0 ms delay)
        fs.writeFileSync(t.log, "");
        fs.writeFileSync(path.join(t.root, "running.json"), JSON.stringify([{ name: "sinkRun", state: "RUNNING" }]));
        writeStub(t.bin, "pactl", `
case "$*" in
  "-f json list sinks") cat "${t.root}/running.json" ;;
  *) echo "pactl $*" >> "$TEST_LOG" ;;
esac
`);
        execFileSync("bash", [AUDIO_SH, "test_output", "sinkRun", "left"], { env: t.env });
        const runLog = fs.readFileSync(t.log, "utf8");
        assert.ok(!runLog.includes("--raw --rate=48000"), `RUNNING sink must skip wake preroll:\n${runLog}`);
        assert.ok(runLog.includes("--device=sinkRun") && runLog.includes("--channel-map=front-left"));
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
    assert.ok(panel.includes("EqualizerService.pluginMissing"));

    const svc = fs.readFileSync(path.join(SEKAIPOP, "services/EqualizerService.qml"), "utf8");
    assert.ok(svc.includes("property bool enabled: false"));
    assert.ok(svc.includes("property bool pluginMissing: false"));
    assert.ok(svc.includes('"check_plugin"'));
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

    const so = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SettingsOverlay.qml"), "utf8");
    assert.ok(so.includes('openSettingsAt(root.focusedScreen(), "hyprland", "Sound")'));

    const face = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SettingsFace.qml"), "utf8");
    assert.ok(face.includes("Windows, workspaces, input and sound"));
    assert.ok(face.includes("function openSection("));
});

test("AudioService, OSD, and SoundDevicesPanel wire live PipeWire sync, ListModel, and GPU VU bar", () => {
    const audioSvc = fs.readFileSync(path.join(SEKAIPOP, "services/AudioService.qml"), "utf8");
    assert.ok(audioSvc.includes("import Quickshell.Services.Pipewire"));
    assert.ok(audioSvc.includes("Pipewire.defaultAudioSink"));
    assert.ok(audioSvc.includes("ListModel { id: sinksListModel }"));
    assert.ok(audioSvc.includes("OSDSource.continuousDrag"));
    assert.ok(audioSvc.includes("PanelActivity.touch()"));

    const osdSrc = fs.readFileSync(path.join(SEKAIPOP, "services/OSDSource.qml"), "utf8");
    assert.ok(osdSrc.includes("property bool continuousDrag: false"));

    const osdPopup = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/onScreenDisplay/OSDPopup.qml"), "utf8");
    assert.ok(osdPopup.includes("smooth: OSDSource.continuousDrag"));

    const osdInd = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/onScreenDisplay/OSDIndicator.qml"), "utf8");
    assert.ok(osdInd.includes("property bool smooth: false"));

    const panel = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SoundDevicesPanel.qml"), "utf8");
    assert.ok(panel.includes("AudioService.sinksModel"));
    assert.ok(panel.includes("AudioService.liveSinkVolume"));
    assert.ok(panel.includes("AudioService.profilesByKey[sinkCard.key]"));
    assert.ok(panel.includes("AudioService.channelsByKey[sinkCard.key]"));
    assert.ok(panel.includes('"sweep"'));
    assert.ok(panel.includes("readonly property int segCount: 28"));
    assert.ok(!panel.includes("CyberStripe"), "VU meter should use GPU-native Rectangle segments instead of Canvas");

    const quickPage = fs.readFileSync(path.join(SEKAIPOP, "modules/sekai/settings/SettingsPageQuick.qml"), "utf8");
    assert.ok(quickPage.includes('title: "Sound"'));
    assert.ok(quickPage.includes("AudioService.sinksModel"));
    assert.ok(quickPage.includes("AudioService.sourcesModel"));
    assert.ok(quickPage.includes('openSection("hyprland", "Sound")'));

    const qs = fs.readFileSync(path.join(SEKAIPOP, "services/QuickSource.qml"), "utf8");
    assert.ok(qs.includes("audio/audio-control.sh"));
    assert.ok(qs.includes("activate_output"));
    assert.ok(qs.includes("activate_input"));
});

test("install.sh seeds default EasyEffects preset and execs.lua no longer unconditionally autostart EasyEffects", () => {
    const inst = fs.readFileSync(path.join(REPO, "install.sh"), "utf8");
    assert.ok(inst.includes("init_default"), "install.sh must run equalizer.sh init_default");
    assert.ok(inst.includes("deckards-deck"), "install.sh must mention deckards-deck preset");

    const execs = fs.readFileSync(path.join(REPO, "hypr/hyprland/execs.lua"), "utf8");
    assert.ok(!execs.includes('hl.exec_cmd("easyeffects'), "execs.lua must not unconditionally launch easyeffects");

    const deps = fs.readFileSync(path.join(REPO, "check-deps.sh"), "utf8");
    assert.ok(deps.includes("lsp-plugins-lv2"), "check-deps.sh must check/install lsp-plugins-lv2");
});

console.log(`\nsound-settings: ${passed} passed`);
