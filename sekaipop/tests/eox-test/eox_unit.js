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
eq(def.dockSide, "bottom", "default dockSide is bottom");
eq(EM.normalizeState({ dockSide: "right" }).dockSide, "right", "dockSide right preserved");
eq(EM.normalizeState({ dockSide: "left" }).dockSide, "left", "dockSide left preserved");
eq(EM.normalizeState({ dockSide: "free" }).dockSide, "free", "dockSide free preserved");
eq(EM.normalizeState({ dockSide: "top" }).dockSide, "bottom", "dockSide top is disallowed and falls back to bottom");
eq(def.playlistW, 460, "default playlistW is 460");
eq(def.playlistH, 300, "default playlistH is 300");
eq(EM.normalizeState({ playlistW: 100, playlistH: 50 }).playlistW, 380, "playlistW clamps to min 380");
eq(EM.normalizeState({ playlistW: 100, playlistH: 50 }).playlistH, 210, "playlistH clamps to min 210");
eq(EM.snapPlaylistWidth(456, 460, 8), 460, "width 456 snaps to exact 460");
eq(EM.snapPlaylistWidth(466, 460, 8), 460, "width 466 snaps to exact 460");
eq(EM.snapPlaylistWidth(475, 460, 8), 475, "width 475 outside ±8px stays 475");
eq(EM.snapPlaylistWidth(445, 460, 8), 445, "width 445 outside ±8px stays 445");

// ===== 6a. Composite single-window layout (0ms lag, 0px seam) =====
const layBottom = EM.compositeLayout(460, 196, 620, 320, "bottom", true);
eq(layBottom.docked, true, "bottom layout is docked");
eq(layBottom.winW, 620, "bottom wider playlist expands composite width");
eq(layBottom.winH, 516, "bottom composite height = mainH + plH");
eq(layBottom.mainX, 0, "bottom main at x=0");
eq(layBottom.plX, 0, "bottom wider playlist left-aligned at x=0");
eq(layBottom.plY, 196, "bottom playlist flush at y=mainH");

const layRight = EM.compositeLayout(460, 196, 480, 420, "right", true);
eq(layRight.docked, true, "right layout is docked");
eq(layRight.winW, 940, "right composite width = mainW + plW");
eq(layRight.winH, 420, "right taller playlist expands composite height");
eq(layRight.mainX, 0, "right main at x=0");
eq(layRight.plX, 460, "right playlist flush at x=mainW");
eq(layRight.plY, 0, "right taller playlist top-aligned at y=0");

const layLeft = EM.compositeLayout(460, 196, 500, 420, "left", true);
eq(layLeft.docked, true, "left layout is docked");
eq(layLeft.winW, 960, "left composite width = plW + mainW");
eq(layLeft.winH, 420, "left taller playlist expands composite height");
eq(layLeft.plX, 0, "left playlist at x=0");
eq(layLeft.plY, 0, "left taller playlist top-aligned at y=0");
eq(layLeft.mainX, 500, "left main flush at x=plW");
eq(layLeft.mainY, 0, "left main top-aligned at y=0");

const layFree = EM.compositeLayout(460, 196, 620, 320, "free", true);
eq(layFree.docked, false, "free layout is not docked");
eq(layFree.winW, 460, "free composite shrinks to mainW");
eq(layFree.winH, 196, "free composite shrinks to mainH");

// Shaded dual-strip mini-dock (36px Main + 36px Playlist)
const layMiniRight = EM.compositeLayout(460, 36, 460, 36, "right", true);
eq(layMiniRight.winW, 920, "shaded side-by-side mini-dock width = 920");
eq(layMiniRight.winH, 36, "shaded side-by-side mini-dock height = 36");
eq(layMiniRight.plH, 36, "shaded docked playlist keeps exact 36px height");
const layMiniBottom = EM.compositeLayout(460, 36, 460, 36, "bottom", true);
eq(layMiniBottom.winW, 460, "shaded stacked mini-dock width = 460");
eq(layMiniBottom.winH, 72, "shaded stacked mini-dock height = 72");
eq(layMiniBottom.plY, 36, "shaded stacked playlist flush at y=36");

// ===== 6b. XMMS magnetic window snapping (bottom, right, left — never top) =====
const mainRect = { x: 1000, y: 500, w: 460, h: 196 };

// dockedPlaylistPos: bottom aligns left edge, right/left align top edge
const posB = EM.dockedPlaylistPos(mainRect, { x: 0, y: 0, w: 620, h: 320 }, "bottom");
eq(posB.x, 1000, "bottom docked wider playlist aligns left edge");
eq(posB.y, 696, "bottom docked flush under main");

const posR = EM.dockedPlaylistPos(mainRect, { x: 0, y: 0, w: 460, h: 420 }, "right");
eq(posR.x, 1460, "right docked flush beside main");
eq(posR.y, 500, "right docked taller playlist aligns top edge");

const posL = EM.dockedPlaylistPos(mainRect, { x: 0, y: 0, w: 500, h: 420 }, "left");
eq(posL.x, 500, "left docked flush to left of main");
eq(posL.y, 500, "left docked taller playlist aligns top edge");

eq(EM.dockedPlaylistPos(mainRect, { x: 0, y: 0, w: 460, h: 300 }, "top"), null, "top dock side not supported");
eq(EM.dockedPlaylistPos(mainRect, { x: 0, y: 0, w: 460, h: 300 }, "free"), null, "free dock side returns null");

// detectPlaylistSnap: bottom with wider playlist -> aligns left edge (default 20px radius)
const snapBottomWide = EM.detectPlaylistSnap(mainRect, { x: 1012, y: 714, w: 640, h: 300 });
ok(snapBottomWide !== null, "detects bottom snap within 20px");
eq(snapBottomWide.side, "bottom", "snap side is bottom");
eq(snapBottomWide.x, 1000, "wider playlist on bottom aligns along left edge");
eq(snapBottomWide.y, 696, "wider playlist snaps flush under main");

// Verify 20px radius rejects 28px gap
eq(EM.detectPlaylistSnap(mainRect, { x: 1000, y: 724, w: 460, h: 300 }), null, "28px gap outside 20px snap radius does NOT snap");

// detectPlaylistSnap: side-by-side right with taller playlist -> aligns top edge
const snapRightTall = EM.detectPlaylistSnap(mainRect, { x: 1476, y: 492, w: 460, h: 420 });
ok(snapRightTall !== null, "detects right snap within 20px");
eq(snapRightTall.side, "right", "snap side is right");
eq(snapRightTall.x, 1460, "right snap x flush to main right edge");
eq(snapRightTall.y, 500, "taller playlist on right aligns along top edge");

// detectPlaylistSnap: side-by-side left with taller playlist -> aligns top edge
const snapLeftTall = EM.detectPlaylistSnap(mainRect, { x: 524, y: 510, w: 460, h: 420 });
ok(snapLeftTall !== null, "detects left snap within 20px");
eq(snapLeftTall.side, "left", "snap side is left");
eq(snapLeftTall.x, 540, "left snap x flush to main left edge");
eq(snapLeftTall.y, 500, "taller playlist on left aligns along top edge");

// detectPlaylistSnap: NEVER snaps on top of main
const snapTopAttempt = EM.detectPlaylistSnap(mainRect, { x: 1000, y: 195, w: 460, h: 300 });
eq(snapTopAttempt, null, "playlist placed directly above main does NOT snap");

// detectPlaylistSnap: far away undocks
const snapFar = EM.detectPlaylistSnap(mainRect, { x: 1800, y: 900, w: 460, h: 300 });
eq(snapFar, null, "playlist dragged far away returns null (undocked)");

// detachedPlaylistPos guarantees >=30px separation outside 20px snap zone
const detB = EM.detachedPlaylistPos(1000, 696, "bottom", 2, 18, 34);
ok(detB.y >= 696 + 30, "bottom detach clears 20px snap radius (" + detB.y + ")");
const detR = EM.detachedPlaylistPos(1460, 500, "right", 20, 4, 34);
ok(detR.x >= 1460 + 30, "right detach clears 20px snap radius (" + detR.x + ")");
const detL = EM.detachedPlaylistPos(540, 500, "left", -20, 0, 34);
ok(detL.x <= 540 - 30, "left detach clears 20px snap radius (" + detL.x + ")");

// ===== 6c. MediaOwner.js title resolution for EOX Quickshell window =====
const ownerSrc = read("modules/sekai/mediaControls/MediaOwner.js");
const ownerBox = {};
vm.runInNewContext(ownerSrc.replace(/^\.pragma library\s*/, ""), ownerBox);
const eoxPlayer = { identity: "Echoes Of XMMS", desktopEntry: "eox", dbusName: "org.mpris.MediaPlayer2.eox", playbackState: 1 };
const otherQsWin = { title: "QuickPanel", lastIpcObject: { class: "org.quickshell", title: "QuickPanel" } };
const eoxWinTl = { title: "Echoes Of XMMS", lastIpcObject: { class: "org.quickshell", title: "Echoes Of XMMS" } };
const resolved = ownerBox.resolve(eoxPlayer, [otherQsWin, eoxWinTl]);
eq(resolved.matches.length, 1, "MediaOwner resolves EOX by title");
eq(resolved.matches[0], eoxWinTl, "MediaOwner picks Echoes Of XMMS window");

// ===== 7. Integration wiring checks across shell, Edit Desktop, presets, Dock/Clip, Hyprland =====
const svcSrc = read("services/EoxService.qml");
ok(svcSrc.includes("pragma Singleton"), "EoxService is a Singleton");
ok(/property\s+bool\s+shown:\s*true/.test(svcSrc), "EoxService.shown defaults to true");
for (const fn of ["setShown", "snapshot", "restore", "persist", "play", "pause", "stop", "seek", "next", "prev", "togglePlaylist", "setPlaylistOpen", "openEqualizer", "raiseWindow", "handleMprisCmd", "notifyWindowActivity"])
    ok(new RegExp("function\\s+" + fn + "\\s*\\(").test(svcSrc), "EoxService defines " + fn + "()");
ok(svcSrc.includes("EqualizerService.openRequested()"), "EoxService opens Settings -> Equalizer");
ok(svcSrc.includes('target: "eox"'), "EoxService exposes IPC target eox");
ok(svcSrc.includes("EM.detectPlaylistSnap(") && svcSrc.includes("EM.compositeLayout("), "EoxService runs composite snap controller");
ok(svcSrc.includes("detachDockedPlaylist(") && svcSrc.includes("_batchResizeMoveCmd("), "EoxService uses atomic hyprctl --batch resize+move on detach/merge");
ok(svcSrc.includes("EM.snapPlaylistWidth(") && svcSrc.includes("root.playlistW = 460"), "EoxService snaps width to 460 and resets width on Playlist close");
ok(svcSrc.includes("_beginDoubleBufferSwap(") && svcSrc.includes("_commitWindowSwap(") && svcSrc.includes("_finishSwapCleanup(") && svcSrc.includes("pointerResyncTimer"), "EoxService uses 2-phase overlap zero-resize double-buffered EoxWindow swap with pointer re-sync");
ok(svcSrc.includes("_visualMainRect("), "EoxService uses visual EoxFace bounds for free-window snap detection");
ok(svcSrc.includes('"hyprctl", "clients", "-j"') && svcSrc.includes("isLiveWindow("), "EoxService polls live hyprctl clients directly to avoid Hyprland.toplevels zombies");
ok(svcSrc.includes("beginTearGhost(") && svcSrc.includes("updateTearGhost(") && svcSrc.includes("finishTearGhost("), "EoxService drives 144 Hz EoxTearGhost drag");
ok(svcSrc.includes('event.name !== "openwindow"') && svcSrc.includes("freePlaylistReady"), "EoxService places detached Playlist on openwindow before revealing");

const eqSvcSrc = read("services/EqualizerService.qml");
ok(eqSvcSrc.includes('"echoes of xmms"') && eqSvcSrc.includes('"eox"'), "EqualizerService Auto-EQ recognizes EOX");

const faceSrc = read("modules/sekai/eox/EoxFace.qml");
ok(faceSrc.includes("EqualizerService") || faceSrc.includes("EoxService.openEqualizer()"), "EoxFace EQ button opens Equalizer");
ok(faceSrc.includes("EoxService.togglePlaylist()"), "EoxFace PL button toggles Playlist");
ok(faceSrc.includes('text: "ECHOES OF XMMS"') && faceSrc.includes('text: "EOX"'), "EoxFace titlebar shows EOX / ECHOES OF XMMS branding");
ok(faceSrc.includes("CyberBox"), "EoxFace uses cyberpunk CyberBox geometry");
ok(faceSrc.includes("onDoubleClicked: EoxService.toggleShade()") && !faceSrc.includes("face.minimizeRequested()"), "EoxFace has single shade arrow toggle and double-click titlebar shade");

const winSrc = read("modules/sekai/eox/EoxWindow.qml");
ok(winSrc.includes("FloatingWindow"), "EoxWindow uses Quickshell FloatingWindow");
ok(winSrc.includes('title: "Echoes Of XMMS"'), "EoxWindow title is Echoes Of XMMS");
ok(winSrc.includes("startSystemMove()"), "EoxWindow supports native Wayland dragging");
ok(winSrc.includes("onClosed:") && winSrc.includes("EoxService.close()"), "EoxWindow syncs compositor close");
ok(winSrc.includes("EoxPlaylistFace") && winSrc.includes("mask: Region"), "EoxWindow hosts composite snapped EoxPlaylistFace with L-shaped click-through mask");
ok(winSrc.includes("Qt.size(eoxWin.winW, eoxWin.winH)") && winSrc.includes("resizingDocked"), "EoxWindow locks min/max to exact (winW x winH) except during docked corner-grip resize");

const plFaceSrc = read("modules/sekai/eox/EoxPlaylistFace.qml");
ok(plFaceSrc.includes("tearGhostBegin") && plFaceSrc.includes("Math.hypot(dx, dy) >= 16"), "EoxPlaylistFace drives 144 Hz EoxTearGhost past 16px");
ok(plFaceSrc.includes("EoxService.togglePlaylistShade()") && plFaceSrc.includes("keyboard_arrow_up") && plFaceSrc.includes("keyboard_arrow_down"), "EoxPlaylistFace supports independent shade mode toggle & double-click");
const ghostFileSrc = read("modules/sekai/eox/EoxTearGhost.qml");
ok(ghostFileSrc.includes("WlrLayer.Overlay") && ghostFileSrc.includes("sekaipop-eox-tear"), "EoxTearGhost is a click-through Overlay PanelWindow");

const plSrc = read("modules/sekai/eox/EoxPlaylistWindow.qml");
ok(plSrc.includes("FloatingWindow"), "EoxPlaylistWindow uses Quickshell FloatingWindow");
ok(plSrc.includes('title: "EOX Playlist"'), "EoxPlaylistWindow title is EOX Playlist");
ok(plSrc.includes("startSystemResize("), "EoxPlaylistWindow supports native resize");
ok(plSrc.includes("onClosed:") && plSrc.includes("EoxService.setPlaylistOpen(false)"), "EoxPlaylistWindow syncs compositor close");
ok(plSrc.includes("EoxService.freePlaylistMapped"), "EoxPlaylistWindow visibility gated by overlap handoff freePlaylistMapped");
ok(plSrc.includes("EoxService.freePlaylistReady ? 1.0 : 0.0"), "EoxPlaylistWindow stays invisible until placed at detach coordinates");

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
ok(shellSrc.includes("EoxWindow { slot: 0 }") && shellSrc.includes("EoxWindow { slot: 1 }"), "shell.qml instantiates double-buffered EoxWindow slots");
ok(shellSrc.includes("EoxTearGhost {}"), "shell.qml instantiates EoxTearGhost");
ok(shellSrc.includes("EoxPlaylistWindow {}"), "shell.qml instantiates EoxPlaylistWindow");

const dockSrc = read("modules/sekai/dock/Dock.qml");
ok(dockSrc.includes('"Echoes Of XMMS"') && dockSrc.includes("EoxService.isLiveWindow(t)"), "Dock maps live EOX windows to eox icon and filters zombies");
const clipSrc = read("modules/sekai/clip/WorkspaceClip.qml");
ok(clipSrc.includes('"Echoes Of XMMS"') && clipSrc.includes("EoxService.isLiveWindow(t)"), "WorkspaceClip maps live EOX windows to eox icon and filters zombies");

const svgSrc = read("assets/icons/eox.svg");
ok(svgSrc.includes("<svg") && svgSrc.includes("viewBox"), "eox.svg is valid SVG");
const desktopSrc = read("assets/eox.desktop");
ok(desktopSrc.includes("Name=Echoes Of XMMS") && desktopSrc.includes("Icon=eox") && desktopSrc.includes("ipc call eox open"), "eox.desktop launches EOX with Icon=eox");

const rulesSrc = fs.readFileSync(path.join(repoRoot, "hypr/hyprland/rules.lua"), "utf8");
ok(rulesSrc.includes('title = "^(Echoes Of XMMS|EOX Playlist)$"'), "Hyprland rules.lua has EOX float/borderless rules");
ok(rulesSrc.includes('no_anim = true'), "Hyprland rules.lua disables swoop animations on EOX windows");
ok(rulesSrc.includes('no_dim = true') && rulesSrc.includes('rounding = 0'), "Hyprland rules.lua disables dim box and rounding on EOX windows");
ok(rulesSrc.includes('namespace = "^sekaipop-eox-tear$"') && rulesSrc.includes('no_anim = true'), "Hyprland rules.lua disables layer popin/fade animation on EoxTearGhost");

const engineSrc = read("native/eox-engine/eox_engine.c");
ok(engineSrc.includes("libavformat/avformat.h") && engineSrc.includes("pulse/simple.h"), "eox_engine.c uses FFmpeg + libpulse-simple");
ok(engineSrc.includes("org.mpris.MediaPlayer2.eox") && engineSrc.includes("systemd/sd-bus.h"), "eox_engine.c exposes native MPRIS2 via sd-bus");
ok(engineSrc.includes("AV_DISPOSITION_ATTACHED_PIC") && engineSrc.includes("mpris:artUrl"), "eox_engine.c extracts embedded/folder cover art for MPRIS");

console.log("eox_unit: all " + n + " checks passed");
