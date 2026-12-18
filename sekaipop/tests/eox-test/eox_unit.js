// Unit & integration tests for Echoes Of XMMS (EOX) audio player:
// EoxMath.js, EoxService.qml, EoxFace.qml, EoxWindow.qml, EoxPlaylistWindow.qml,
// EoxThumb.qml, EditTraySlot.qml, EditDragGhost.qml, EditMode.qml, PresetWidgets.qml,
// Dock.qml, WorkspaceClip.qml, shell.qml, eox.svg, eox.desktop, and hypr/hyprland/rules.lua.
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const top = path.join(__dirname, "..", "..");
const repoRoot = path.join(top, "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.strictEqual(a, b, msg); n++; };

const mathSrc = read("modules/common/functions/EoxMath.js");
ok(/^\.pragma library/.test(mathSrc), "EoxMath.js starts with .pragma library");

const sandbox = {};
vm.runInNewContext(mathSrc.replace(/^\.pragma library\s*/, ""), sandbox);
const EM = sandbox;

// ===== 1. Audio & playlist file extension detection =====
for (const f of ["/music/song.mp3", "/a/b/Track.FLAC", "/x/y.opus", "/z/ambient.ogg", "/t/test.wav", "/m/demo.xm", "/m/tune.m4a"])
    eq(EM.isAudioFile(f), true, "isAudioFile true: " + f);
for (const f of ["/music/cover.jpg", "/music/list.m3u", "/music/readme.txt", "/music/noext", ""])
    eq(EM.isAudioFile(f), false, "isAudioFile false: " + f);
eq(EM.isPlaylistFile("/music/mix.m3u"), true, "m3u recognized");
eq(EM.isPlaylistFile("/music/mix.M3U8"), true, "m3u8 recognized");
eq(EM.isPlaylistFile("/music/song.mp3"), false, "mp3 not playlist");

// ===== 2. Time formatting (elapsed & remaining) =====
eq(EM.formatTime(0, false, 0), "00:00", "zero elapsed");
eq(EM.formatTime(65.9, false, 180), "01:05", "mm:ss elapsed");
eq(EM.formatTime(3661, false, 4000), "1:01:01", "h:mm:ss elapsed");
eq(EM.formatTime(60, true, 185), "-02:05", "remaining mode with total");
eq(EM.formatTime(200, true, 185), "-00:00", "remaining clamps to 0");
eq(EM.formatTime(-5, false, 0), "00:00", "negative sec clamps to 0");

// ===== 3. Track labels & marquee displayTitle =====
eq(EM.trackLabel({ artist: "Vangelis", title: "Blade Runner Blues", path: "/m/01.flac" }), "Vangelis - Blade Runner Blues", "artist - title");
eq(EM.trackLabel({ artist: "", title: "Tears in Rain", path: "/m/02.flac" }), "Tears in Rain", "title only");
eq(EM.trackLabel({ artist: "", title: "", path: "/m/03_neon_city.mp3" }), "03_neon_city", "basename fallback");
ok(EM.displayTitle(null, -1).includes("ECHOES OF XMMS"), "empty track banner");
eq(
    EM.displayTitle({ artist: "Vangelis", title: "Main Titles", duration: 222, path: "/m/01.flac" }, 0),
    "1. VANGELIS - MAIN TITLES (03:42)",
    "marquee formatted uppercase with index and duration"
);

// ===== 4. Playlist navigation (linear, repeat all/one, shuffle) =====
eq(EM.nextTrackIndex(0, 0, false, "off", false), -1, "empty playlist -> -1");
eq(EM.nextTrackIndex(0, 3, false, "off", false), 1, "linear advance 0 -> 1");
eq(EM.nextTrackIndex(2, 3, false, "off", false), -1, "auto EOF at end with repeat off -> -1");
eq(EM.nextTrackIndex(2, 3, false, "off", true), 0, "manual next wraps at end");
eq(EM.nextTrackIndex(2, 3, false, "all", false), 0, "auto EOF with repeat all wraps to 0");
eq(EM.nextTrackIndex(1, 3, false, "one", false), 1, "auto EOF with repeat one replays current");
eq(EM.nextTrackIndex(1, 3, false, "one", true), 2, "manual next advances even under repeat one");
// Shuffle never repeats current index when n > 1
for (let cur = 0; cur < 4; cur++) {
    for (const r of [0.0, 0.25, 0.5, 0.75, 0.99]) {
        const nxt = EM.nextTrackIndex(cur, 4, true, "off", false, r);
        ok(nxt >= 0 && nxt < 4 && nxt !== cur, "shuffle avoids repeating current (" + cur + " -> " + nxt + ")");
    }
}
eq(EM.prevTrackIndex(2, 4, "off"), 1, "prev decrements");
eq(EM.prevTrackIndex(0, 4, "off"), 3, "prev wraps to last track");
eq(EM.prevTrackIndex(0, 0, "off"), -1, "prev on empty -> -1");

// ===== 5. M3U parse & serialize round-trip =====
const sampleM3u = [
    "#EXTM3U",
    "#EXTINF:222,Vangelis - Main Titles",
    "01_main.flac",
    "#EXTINF:180,Perturbator - Future Club",
    "file:///home/user/Music/Future%20Club.mp3",
    "/abs/path/track3.ogg"
].join("\n");
const parsed = EM.parseM3u(sampleM3u, "/home/user/Music");
eq(parsed.length, 3, "parseM3u parses 3 tracks");
eq(parsed[0].path, "/home/user/Music/01_main.flac", "relative path resolved against baseDir");
eq(parsed[0].artist, "Vangelis", "EXTINF artist parsed");
eq(parsed[0].title, "Main Titles", "EXTINF title parsed");
eq(parsed[0].duration, 222, "EXTINF duration parsed");
eq(parsed[1].path, "/home/user/Music/Future Club.mp3", "file:// URI decoded");
eq(parsed[2].path, "/abs/path/track3.ogg", "absolute path preserved");

const serialized = EM.serializeM3u(parsed);
ok(serialized.startsWith("#EXTM3U\n"), "serializeM3u writes header");
const reparsed = EM.parseM3u(serialized, "");
eq(reparsed.length, 3, "M3U round-trip count");
eq(reparsed[0].artist, "Vangelis", "M3U round-trip artist");
eq(reparsed[1].path, "/home/user/Music/Future Club.mp3", "M3U round-trip path");

// ===== 6. State defaults & normalization (default ON) =====
const def = EM.defaultState();
eq(def.shown, true, "EOX defaults to shown: true");
eq(def.playlistOpen, false, "playlist defaults closed");
eq(def.vizMode, "bars", "default visualizer mode is bars");
eq(def.volume, 0.85, "default volume is 0.85");
eq(def.balance, 0.0, "default balance is centered");

const norm = EM.normalizeState({
    shown: false,
    playlistOpen: true,
    vizMode: "bogus",
    repeatMode: "bogus",
    volume: 5.0,
    balance: -9.0,
    currentIndex: 99,
    playlist: ["/a/one.mp3", { path: "/b/two.flac", title: "Two", duration: 120 }, null]
});
eq(norm.shown, false, "explicit shown:false honored");
eq(norm.playlistOpen, true, "playlistOpen honored");
eq(norm.vizMode, "bars", "invalid vizMode falls back to bars");
eq(norm.repeatMode, "off", "invalid repeatMode falls back to off");
eq(norm.volume, 1.0, "volume clamped to 1.0");
eq(norm.balance, -1.0, "balance clamped to -1.0");
eq(norm.playlist.length, 2, "invalid playlist entries filtered");
eq(norm.currentIndex, 0, "out-of-range currentIndex normalized to 0");

// Missing `shown` preserves default true
eq(EM.normalizeState({}).shown, true, "missing shown defaults to true");

// ===== 7. Integration wiring checks across shell, Edit Desktop, presets, Dock/Clip, Hyprland =====
const svcSrc = read("services/EoxService.qml");
ok(svcSrc.includes("pragma Singleton"), "EoxService is a Singleton");
ok(/property\s+bool\s+shown:\s*true/.test(svcSrc), "EoxService.shown defaults to true");
for (const fn of ["setShown", "snapshot", "restore", "persist", "play", "pause", "stop", "seek", "next", "prev", "togglePlaylist", "openEqualizer"])
    ok(new RegExp("function\\s+" + fn + "\\s*\\(").test(svcSrc), "EoxService defines " + fn + "()");
ok(svcSrc.includes("EqualizerService.openRequested()"), "EoxService opens Settings -> Equalizer");
ok(svcSrc.includes('target: "eox"'), "EoxService exposes IPC target eox");

const faceSrc = read("modules/sekai/eox/EoxFace.qml");
ok(faceSrc.includes("EqualizerService") || faceSrc.includes("EoxService.openEqualizer()"), "EoxFace EQ button opens Equalizer");
ok(faceSrc.includes("EoxService.togglePlaylist()"), "EoxFace PL button toggles Playlist");
ok(faceSrc.includes('text: "ECHOES OF XMMS"') && faceSrc.includes('text: "EOX"'), "EoxFace titlebar shows EOX / ECHOES OF XMMS branding");
ok(faceSrc.includes("CyberBox"), "EoxFace uses cyberpunk CyberBox geometry");

const winSrc = read("modules/sekai/eox/EoxWindow.qml");
ok(winSrc.includes("FloatingWindow"), "EoxWindow uses Quickshell FloatingWindow");
ok(winSrc.includes('title: "Echoes Of XMMS"'), "EoxWindow title is Echoes Of XMMS");
ok(winSrc.includes("startSystemMove()"), "EoxWindow supports native Wayland dragging");
ok(winSrc.includes("onClosed: EoxService.close()"), "EoxWindow syncs compositor close");

const plSrc = read("modules/sekai/eox/EoxPlaylistWindow.qml");
ok(plSrc.includes("FloatingWindow"), "EoxPlaylistWindow uses Quickshell FloatingWindow");
ok(plSrc.includes('title: "EOX Playlist"'), "EoxPlaylistWindow title is EOX Playlist");
ok(plSrc.includes("startSystemResize("), "EoxPlaylistWindow supports native resize");
ok(plSrc.includes("onClosed: EoxService.setPlaylistOpen(false)"), "EoxPlaylistWindow syncs compositor close");

const editModeSrc = read("services/EditMode.qml");
ok(editModeSrc.includes('{ id: "eox", title: "EOX", icon: "music_note", thumb: "eox" }'), "EditMode.widgetList has EOX card");
ok(editModeSrc.includes('o.title === "Echoes Of XMMS" || o.title === "EOX Playlist"'), "EditMode.appsOn ignores EOX windows so Edit Desktop still opens");

const traySlotSrc = read("modules/sekai/editMode/EditTraySlot.qml");
ok(traySlotSrc.includes('root.thumb === "eox"'), "EditTraySlot renders static EoxThumb");
const ghostSrc = read("modules/sekai/editMode/EditDragGhost.qml");
ok(ghostSrc.includes('win.thumb === "eox"'), "EditDragGhost renders static EoxThumb");
ok(fs.existsSync(path.join(top, "modules/sekai/editMode/EoxThumb.qml")), "EoxThumb.qml exists");

const presetSrc = read("services/PresetWidgets.qml");
ok(presetSrc.includes('id: "eox", service: EoxService'), "PresetWidgets registers eox");

const shellSrc = read("shell.qml");
ok(shellSrc.includes("import qs.modules.sekai.eox"), "shell.qml imports qs.modules.sekai.eox");
ok(shellSrc.includes("EoxWindow {}"), "shell.qml instantiates EoxWindow");
ok(shellSrc.includes("EoxPlaylistWindow {}"), "shell.qml instantiates EoxPlaylistWindow");

const dockSrc = read("modules/sekai/dock/Dock.qml");
ok(dockSrc.includes('"Echoes Of XMMS"') && dockSrc.includes('return "eox"'), "Dock maps EOX windows to eox icon");
const clipSrc = read("modules/sekai/clip/WorkspaceClip.qml");
ok(clipSrc.includes('"Echoes Of XMMS"') && clipSrc.includes('return "eox"'), "WorkspaceClip maps EOX windows to eox icon");

const svgSrc = read("assets/icons/eox.svg");
ok(svgSrc.includes("<svg") && svgSrc.includes("viewBox"), "eox.svg is valid SVG");
const desktopSrc = read("assets/eox.desktop");
ok(desktopSrc.includes("Name=Echoes Of XMMS") && desktopSrc.includes("Icon=eox") && desktopSrc.includes("ipc call eox open"), "eox.desktop launches EOX with Icon=eox");

const rulesSrc = fs.readFileSync(path.join(repoRoot, "hypr/hyprland/rules.lua"), "utf8");
ok(rulesSrc.includes('title = "^(Echoes Of XMMS|EOX Playlist)$"'), "Hyprland rules.lua has EOX float/borderless rules");

const engineSrc = read("native/eox-engine/eox_engine.c");
ok(engineSrc.includes("libavformat/avformat.h") && engineSrc.includes("pulse/simple.h"), "eox_engine.c uses FFmpeg + libpulse-simple");

console.log("eox_unit: all " + n + " checks passed");
