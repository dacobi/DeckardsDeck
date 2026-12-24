// Unit & integration tests for Echoes Of XMMS (EOX) audio player:
// EoxMath.js, EoxService.qml, EoxFace.qml, EoxWindow.qml, EoxPlaylistWindow.qml,
// EditEoxBoard.qml, EditTray.qml, EditMode.qml, SettingsService.qml,
// Dock.qml, WorkspaceClip.qml, shell.qml, eox-mime.sh, eox-open.sh, eox.svg, eox.desktop, and rules.lua.
"use strict";
const assert = require("assert");
const cp = require("child_process");
const crypto = require("crypto");
const fs = require("fs");
const os = require("os");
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
eq(def.shown, false, "EOX defaults to shown: false");
eq(def.mainX, null, "EOX defaults to null mainX");
eq(def.mainY, null, "EOX defaults to null mainY");
eq(def.mainWs, -1, "EOX defaults to mainWs: -1");
eq(def.playlistOpen, false, "playlist defaults closed");
eq(def.vizMode, "bars", "default visualizer mode is bars");
eq(def.volume, 0.85, "default volume is 0.85");
eq(def.balance, 0.0, "default balance is centered");

const norm = EM.normalizeState({
    shown: true,
    mainX: 4120.4,
    mainY: 740.6,
    mainWs: 21,
    freePlX: 4600,
    freePlY: 740,
    freePlWs: 21,
    playlistOpen: true,
    vizMode: "bogus",
    repeatMode: "bogus",
    volume: 5.0,
    balance: -9.0,
    currentIndex: 99,
    playlist: ["/a/one.mp3", { path: "/b/two.flac", title: "Two", duration: 120 }, null]
});
eq(norm.shown, true, "explicit shown:true honored");
eq(norm.mainX, 4120, "normalizeState rounds persisted mainX");
eq(norm.mainY, 741, "normalizeState rounds persisted mainY");
eq(norm.mainWs, 21, "normalizeState preserves mainWs");
eq(norm.freePlX, 4600, "normalizeState preserves freePlX");
eq(norm.freePlY, 740, "normalizeState preserves freePlY");
eq(norm.freePlWs, 21, "normalizeState preserves freePlWs");
eq(norm.playlistOpen, true, "playlistOpen honored");
eq(norm.vizMode, "bars", "invalid vizMode falls back to bars");
eq(norm.repeatMode, "off", "invalid repeatMode falls back to off");
eq(norm.volume, 1.0, "volume clamped to 1.0");
eq(norm.balance, -1.0, "balance clamped to -1.0");
eq(norm.playlist.length, 2, "invalid playlist entries filtered");
eq(norm.currentIndex, 0, "out-of-range currentIndex normalized to 0");

// Missing `shown` preserves default false
eq(EM.normalizeState({}).shown, false, "missing shown defaults to false");
eq(EM.normalizeState({ mainX: 100 }).mainX, null, "partial mainX without mainY normalizes to null");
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

// Opposite-axis alignment overlap (10%..90%, default 50%) prevents corner flicker:
// Near top-right corner (only 20px vertical overlap = ~10% of 196px): rejected at 50%, accepted at 10%
eq(EM.detectPlaylistSnap(mainRect, { x: 1465, y: 220, w: 460, h: 300 }, 20, 24, 50), null, "corner graze (~10% Y overlap) rejected at 50% alignment");
const cornerLow = EM.detectPlaylistSnap(mainRect, { x: 1465, y: 220, w: 460, h: 300 }, 20, 24, 10);
ok(cornerLow !== null && cornerLow.side === "right", "10% Y overlap accepted when alignment set to 10%");
// Near bottom-right corner with 75% X overlap (345/460) passes at 50% and fails at 90%
const midAlign = EM.detectPlaylistSnap(mainRect, { x: 1115, y: 700, w: 460, h: 300 }, 20, 24, 50);
ok(midAlign !== null && midAlign.side === "bottom", "75% X overlap passes at 50% alignment");
eq(EM.detectPlaylistSnap(mainRect, { x: 1115, y: 700, w: 460, h: 300 }, 20, 24, 90), null, "75% X overlap rejected at 90% alignment");
// Custom snap distance (e.g. 40px) accepts 32px gap while default 20px rejects it
eq(EM.detectPlaylistSnap(mainRect, { x: 1000, y: 728, w: 460, h: 300 }, 20, 24, 50), null, "32px gap rejected at 20px snap distance");
const wideDist = EM.detectPlaylistSnap(mainRect, { x: 1000, y: 728, w: 460, h: 300 }, 40, 44, 50);
ok(wideDist !== null && wideDist.side === "bottom", "32px gap accepted at 40px snap distance");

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
ok(/property\s+bool\s+shown:\s*false/.test(svcSrc), "EoxService.shown defaults to false");
ok(svcSrc.includes("_beginMappedRestore") && svcSrc.includes("_recordMainClientPos") && svcSrc.includes("savedMainPos") && svcSrc.includes("revealMainTimer"),
    "EoxService persists and zero-flash restores Main/Playlist window coordinates across reload & reopen");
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
ok(svcSrc.includes("function _isList(") && svcSrc.includes("root._isList(rawPaths)") && svcSrc.includes("root._isList(paths)") && svcSrc.includes("root._isList(rawTracks)"), "EoxService accepts Qt6 QVariantList across QObject/IPC boundaries");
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
ok(winSrc.includes("PopupWindow") && winSrc.includes("grabFocus: false") && winSrc.includes("PopupAdjustment.None") && winSrc.includes("EoxPlaylistFace"),
    "EoxWindow hosts docked EoxPlaylistFace in a non-grabbing PopupWindow (zero L-shaped focus-stealing dead zone)");
ok(!winSrc.includes("mask: Region"), "EoxWindow is strictly Main-sized with no L-shaped bounding-box cutout");
ok(winSrc.includes("minimumSize: Qt.size(eoxWin.winW, eoxWin.winH)") && winSrc.includes("maximumSize: Qt.size(eoxWin.winW, eoxWin.winH)"),
    "EoxWindow locks min/max strictly to Main (460 x mainDesignH)");
ok(winSrc.includes("dockedPl.handleExternalKey(event)"), "EoxWindow forwards URL-bar keystrokes to docked PopupWindow playlist");

const plFaceSrc = read("modules/sekai/eox/EoxPlaylistFace.qml");
ok(plFaceSrc.includes("tearGhostBegin") && plFaceSrc.includes("Math.hypot(dx, dy) >= 16"), "EoxPlaylistFace drives 144 Hz EoxTearGhost past 16px");
ok(plFaceSrc.includes("EoxService.togglePlaylistShade()") && plFaceSrc.includes("keyboard_arrow_up") && plFaceSrc.includes("keyboard_arrow_down"), "EoxPlaylistFace supports independent shade mode toggle & double-click");
ok(plFaceSrc.includes("function handleExternalKey("), "EoxPlaylistFace handles forwarded keystrokes when docked in non-grabbing PopupWindow");
ok(plFaceSrc.includes("model: EoxService.playlist.length") && plFaceSrc.includes("savedContentY"), "EoxPlaylistFace uses integer ListView model and preserves scroll position across metadata/track updates");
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
ok(!editModeSrc.includes('id: "eox"'), "EditMode.widgetList does NOT treat EOX as a desktop widget");
ok(editModeSrc.includes('o.title === "Echoes Of XMMS" || o.title === "EOX Playlist"'), "EditMode.appsOn ignores EOX windows so Edit Desktop still opens");
ok(!fs.existsSync(path.join(top, "modules/sekai/editMode/EoxThumb.qml")), "EoxThumb.qml removed with widget shelf entry");

const traySrc = read("modules/sekai/editMode/EditTray.qml");
ok(traySrc.includes('label: "EOX"') && traySrc.includes("EditEoxBoard"), "EditTray adds dedicated EOX tab and board");

const eoxBoardSrc = read("modules/sekai/editMode/EditEoxBoard.qml");
ok(eoxBoardSrc.includes("EoxService.setEnabled(") && eoxBoardSrc.includes("EoxService.registerMimeTypes()") && eoxBoardSrc.includes("EoxService.restoreMimeTypes()"), "EditEoxBoard exposes enable/disable, MIME register, and MIME restore");
ok(eoxBoardSrc.includes('"append_play"') && eoxBoardSrc.includes('"replace_play"') && eoxBoardSrc.includes('"enqueue"'), "EditEoxBoard exposes all 3 file-open modes");
ok(eoxBoardSrc.includes("EoxService.setSnapDistance(") && eoxBoardSrc.includes("EoxService.setSnapAlignment(") && eoxBoardSrc.includes("minVal: 10") && eoxBoardSrc.includes("maxVal: 90"), "EditEoxBoard exposes +/- snap distance and 10%-90% alignment slider");

const settingsSrc = read("services/SettingsService.qml");
ok(settingsSrc.includes('"eox.enabled": true') && settingsSrc.includes('"eox.openMode": "append_play"'), "SettingsService defines eox.enabled and eox.openMode defaults");
ok(settingsSrc.includes('"eox.snapDistance": 20') && settingsSrc.includes('"eox.snapAlignment": 50'), "SettingsService defines eox.snapDistance and eox.snapAlignment defaults");

const presetSvcSrc = read("services/DesktopPresetService.qml");
ok(presetSvcSrc.includes('"eox."'), "DesktopPresetService keeps eox.* keys out of visual presets");
const presetSrc = read("services/PresetWidgets.qml");
ok(!presetSrc.includes('id: "eox"'), "PresetWidgets does not treat EOX as a desktop widget");

const shellSrc = read("shell.qml");
ok(shellSrc.includes("import qs.modules.sekai.eox"), "shell.qml imports qs.modules.sekai.eox");
ok(shellSrc.includes("EoxService.enabled && EoxService.shown"), "shell.qml gates EOX windows on EoxService.enabled");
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
ok(desktopSrc.includes("Name=Echoes Of XMMS") && desktopSrc.includes("Icon=eox") && desktopSrc.includes("MimeType=audio/mpeg;"), "eox.desktop has branding, Icon=eox, and audio MimeType list");

const openShPath = path.join(top, "scripts/audio/eox-open.sh");
const mimeShPath = path.join(top, "scripts/audio/eox-mime.sh");
ok(fs.existsSync(openShPath) && fs.existsSync(mimeShPath), "eox-open.sh and eox-mime.sh exist");
const openShSrc = fs.readFileSync(openShPath, "utf8");
ok(openShSrc.includes("printf '%s\\n'") && openShSrc.includes("ipc call eox openUrls"), "eox-open.sh forwards newline-delimited paths to EOX openUrls IPC");

// ===== 8. End-to-end sandboxed eox-mime.sh register / backup / restore test =====
const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "eox-mime-test-"));
try {
    const cfgDir = path.join(tmpRoot, "config");
    const dataDir = path.join(tmpRoot, "data");
    const stateDir = path.join(tmpRoot, "state");
    fs.mkdirSync(cfgDir, { recursive: true });
    const mimeapps = path.join(cfgDir, "mimeapps.list");
    const initialMimeapps = [
        "[Added Associations]",
        "text/plain=org.gnome.gedit.desktop;",
        "audio/mpeg=vlc.desktop;audacity.desktop;",
        "audio/flac=org.gnome.Rhythmbox3.desktop;",
        "",
        "[Default Applications]",
        "inode/directory=org.gnome.Nautilus.desktop",
        "audio/mpeg=audacity.desktop",
        "audio/flac=org.gnome.Rhythmbox3.desktop",
        ""
    ].join("\n");
    fs.writeFileSync(mimeapps, initialMimeapps, "utf8");

    const env = Object.assign({}, process.env, {
        HOME: tmpRoot,
        XDG_CONFIG_HOME: cfgDir,
        XDG_DATA_HOME: dataDir,
        XDG_STATE_HOME: stateDir
    });
    const runMime = cmd => JSON.parse(cp.execFileSync("bash", [mimeShPath, cmd], { env, encoding: "utf8" }).trim());

    const st0 = runMime("status");
    eq(st0.registered, false, "initial status not registered");
    eq(st0.hasBackup, false, "initial status has no backup");
    eq(st0.desktopInstalled, false, "initial status desktop not installed");
    ok(st0.totalCount >= 30, "covers >= 30 audio/playlist MIME types (" + st0.totalCount + ")");

    // Register -> installs desktop, writes backup, sets all MIMEs to eox.desktop
    const st1 = runMime("register");
    eq(st1.registered, true, "register marks all MIME types registered");
    eq(st1.registeredCount, st1.totalCount, "registeredCount === totalCount");
    eq(st1.hasBackup, true, "register creates backup file");
    eq(st1.desktopInstalled, true, "register installs eox.desktop");
    const installedDesktop = fs.readFileSync(path.join(dataDir, "applications", "eox.desktop"), "utf8");
    ok(installedDesktop.includes("eox-open.sh %U") && installedDesktop.includes("audio/flac;"), "installed eox.desktop invokes eox-open.sh %U with MimeType list");
    const regMimeapps = fs.readFileSync(mimeapps, "utf8");
    ok(regMimeapps.includes("audio/mpeg=eox.desktop") && regMimeapps.includes("audio/flac=eox.desktop") && regMimeapps.includes("audio/x-mpegurl=eox.desktop"), "mimeapps.list defaults point to eox.desktop");
    ok(regMimeapps.includes("inode/directory=org.gnome.Nautilus.desktop"), "unrelated mimeapps.list entries preserved");

    // Re-registering does NOT clobber the original backup
    const st2 = runMime("register");
    eq(st2.registered, true, "second register stays registered");
    const backup = JSON.parse(fs.readFileSync(path.join(stateDir, "sekaipop", "eox-mime-backup.json"), "utf8"));
    eq(backup.defaults["audio/mpeg"], "audacity.desktop", "backup preserves original audio/mpeg handler");
    eq(backup.defaults["audio/flac"], "org.gnome.Rhythmbox3.desktop", "backup preserves original audio/flac handler");
    eq(backup.defaults["audio/opus"], null, "backup records originally absent audio/opus as null");

    // Restore -> puts exact prior handlers back & deletes previously absent keys
    const st3 = runMime("restore");
    eq(st3.registered, false, "restore clears EOX registration");
    eq(st3.registeredCount, 0, "restore leaves 0 EOX default entries");
    eq(st3.hasBackup, false, "restore removes backup file");
    const restoredMimeapps = fs.readFileSync(mimeapps, "utf8");
    ok(restoredMimeapps.includes("audio/mpeg=audacity.desktop"), "restored audio/mpeg back to audacity.desktop");
    ok(restoredMimeapps.includes("audio/flac=org.gnome.Rhythmbox3.desktop"), "restored audio/flac back to org.gnome.Rhythmbox3.desktop");
    ok(!restoredMimeapps.includes("audio/opus="), "restored previously absent audio/opus removed cleanly");
    ok(!restoredMimeapps.includes("eox.desktop"), "no eox.desktop entries remain in mimeapps.list after restore");

    // Remove desktop entry
    const st4 = runMime("remove-desktop");
    eq(st4.desktopInstalled, false, "remove-desktop deletes eox.desktop");
} finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
}

const rulesSrc = fs.readFileSync(path.join(repoRoot, "hypr/hyprland/rules.lua"), "utf8");
ok(rulesSrc.includes('title = "^(Echoes Of XMMS|EOX Playlist)$"'), "Hyprland rules.lua has EOX float/borderless rules");
ok(rulesSrc.includes('no_anim = true'), "Hyprland rules.lua disables swoop animations on EOX windows");
ok(rulesSrc.includes('no_dim = true') && rulesSrc.includes('rounding = 0'), "Hyprland rules.lua disables dim box and rounding on EOX windows");
ok(rulesSrc.includes('namespace = "^sekaipop-eox-tear$"') && rulesSrc.includes('no_anim = true'), "Hyprland rules.lua disables layer popin/fade animation on EoxTearGhost");

const engineSrc = read("native/eox-engine/eox_engine.c");
ok(engineSrc.includes("libavformat/avformat.h") && engineSrc.includes("pulse/simple.h"), "eox_engine.c uses FFmpeg + libpulse-simple");
ok(engineSrc.includes("org.mpris.MediaPlayer2.eox") && engineSrc.includes("systemd/sd-bus.h"), "eox_engine.c exposes native MPRIS2 via sd-bus");
ok(engineSrc.includes("AV_DISPOSITION_ATTACHED_PIC") && engineSrc.includes("mpris:artUrl"), "eox_engine.c extracts embedded/folder cover art for MPRIS");
ok(engineSrc.includes("avformat_network_init()") && engineSrc.includes("avformat_network_deinit()"), "eox_engine.c initializes/deinitializes FFmpeg networking");
ok(engineSrc.includes("reconnect_streamed") && engineSrc.includes("\"headers\"") && engineSrc.includes("\"sourcePath\""), "eox_engine.c supports HTTP reconnect, headers, and canonical sourcePath");

// ===== 9. Opt-in yt-dlp streaming, GitHub installer & update-checker tests =====
eq(EM.isStreamUrl("https://www.youtube.com/watch?v=dQw4w9WgXcQ"), true, "isStreamUrl detects https:// URLs");
eq(EM.isStreamUrl("http://example.com/audio.mp3"), true, "isStreamUrl detects http:// URLs");
eq(EM.isStreamUrl("/music/track.flac"), false, "isStreamUrl rejects local paths");

const normStream = EM.normalizeTrack({
    path: "https://soundcloud.com/artist/track",
    title: "Neon Rain",
    artist: "Vangelis",
    artUrl: "file:///tmp/art.jpg",
    duration: 215
});
eq(normStream.isStream, true, "normalizeTrack marks http(s) URL as isStream");
eq(normStream.artUrl, "file:///tmp/art.jpg", "normalizeTrack preserves artUrl");
eq(EM.trackLabel({ path: "https://youtu.be/abc123", title: "", artist: "" }), "youtu.be/abc123", "trackLabel strips scheme for untitled stream URL");

const m3uStream = EM.serializeM3u([normStream, EM.normalizeTrack({ path: "/music/local.flac", title: "Local", artist: "A", duration: 90 })]);
const parsedStream = EM.parseM3u(m3uStream, "/playlists");
eq(parsedStream.length, 2, "M3U round-trip preserves stream + local tracks");
eq(parsedStream[0].path, "https://soundcloud.com/artist/track", "M3U round-trip preserves https:// URL verbatim");
eq(parsedStream[0].isStream, true, "M3U round-trip sets isStream=true on https:// entry");
eq(parsedStream[1].isStream, false, "M3U round-trip keeps local track isStream=false");

// Sandboxed install-ytdlp.sh offline release test (mirroring hyprflow_install_test.js)
const ytdlpInstaller = path.join(top, "scripts/system/install-ytdlp.sh");
const eoxYtdlpSh = path.join(top, "scripts/audio/eox-ytdlp.sh");
ok(fs.existsSync(ytdlpInstaller) && fs.existsSync(eoxYtdlpSh), "install-ytdlp.sh and eox-ytdlp.sh exist");

const ytArch = os.arch() === "arm64" ? "yt-dlp_linux_aarch64" : "yt-dlp_linux";
const ytTmp = fs.mkdtempSync(path.join(os.tmpdir(), "eox-ytdlp-test-"));
try {
    const makeMockYtdlpRelease = (dir, ver, corruptSum) => {
        fs.mkdirSync(dir, { recursive: true });
        const binPath = path.join(dir, ytArch);
        fs.writeFileSync(binPath, `#!/bin/sh\nif [ "$1" = "--version" ]; then echo "${ver}"; exit 0; fi\nexit 0\n`, { mode: 0o755 });
        const hash = crypto.createHash("sha256").update(fs.readFileSync(binPath)).digest("hex");
        fs.writeFileSync(path.join(dir, "SHA2-256SUMS"), `${corruptSum ? "0".repeat(64) : hash}  ${ytArch}\n`);
    };

    const r1Dir = path.join(ytTmp, "rel1");
    const r2Dir = path.join(ytTmp, "rel2");
    const rBadDir = path.join(ytTmp, "relBad");
    const binDir = path.join(ytTmp, "bin");
    const stateDir = path.join(ytTmp, "state");
    makeMockYtdlpRelease(r1Dir, "2026.08.19", false);
    makeMockYtdlpRelease(r2Dir, "2026.09.01", false);
    makeMockYtdlpRelease(rBadDir, "2026.09.02", true);

    const runYtInstall = (args, extraEnv) => cp.spawnSync("bash", [ytdlpInstaller, ...args], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            NO_COLOR: "1",
            YTDLP_BIN_DIR: binDir,
            YTDLP_STATE_DIR: stateDir
        }, extraEnv || {})
    });

    const dry = runYtInstall(["--dry-run"], { YTDLP_BASE_URL: "file://" + r1Dir, YTDLP_TAG_OVERRIDE: "2026.08.19" });
    eq(dry.status, 0, "install-ytdlp.sh --dry-run exits 0");
    eq(fs.existsSync(path.join(binDir, "yt-dlp")), false, "install-ytdlp.sh --dry-run creates no binary");

    const chkMiss = runYtInstall(["--check"], { YTDLP_BASE_URL: "file://" + r1Dir, YTDLP_TAG_OVERRIDE: "2026.08.19" });
    ok(chkMiss.status === 0 && chkMiss.stdout.includes("status=missing") && chkMiss.stdout.includes("latest=2026.08.19"),
        "install-ytdlp.sh --check reports status=missing before install");

    const inst1 = runYtInstall([], { YTDLP_BASE_URL: "file://" + r1Dir, YTDLP_TAG_OVERRIDE: "2026.08.19" });
    eq(inst1.status, 0, "install-ytdlp.sh fresh install exits 0: " + inst1.stderr);
    ok(inst1.stdout.includes("SHA-256 verified"), "install-ytdlp.sh verifies SHA2-256SUMS");
    eq(cp.execFileSync(path.join(binDir, "yt-dlp"), ["--version"], { encoding: "utf8" }).trim(), "2026.08.19", "installed yt-dlp runs --version");
    eq(fs.readFileSync(path.join(stateDir, "yt-dlp.tag"), "utf8").trim(), "2026.08.19", "install-ytdlp.sh records yt-dlp.tag");

    // Verify eox-ytdlp.sh check reads installed binary
    const chkHelper = JSON.parse(cp.execFileSync("bash", [eoxYtdlpSh, "check"], {
        encoding: "utf8",
        env: Object.assign({}, process.env, { YTDLP_BIN: path.join(binDir, "yt-dlp") })
    }).trim());
    eq(chkHelper.available, true, "eox-ytdlp.sh check detects installed yt-dlp");
    eq(chkHelper.version, "2026.08.19", "eox-ytdlp.sh check reports yt-dlp version");

    const same = runYtInstall([], { YTDLP_BASE_URL: "file://" + r1Dir, YTDLP_TAG_OVERRIDE: "2026.08.19" });
    ok(same.status === 0 && same.stdout.includes("already up to date"), "install-ytdlp.sh skips download when already current");

    const chkCur = runYtInstall(["--check"], { YTDLP_BASE_URL: "file://" + r1Dir, YTDLP_TAG_OVERRIDE: "2026.08.19" });
    ok(chkCur.status === 0 && chkCur.stdout.includes("status=current"), "install-ytdlp.sh --check reports status=current");

    const chkBeh = runYtInstall(["--check"], { YTDLP_BASE_URL: "file://" + r2Dir, YTDLP_TAG_OVERRIDE: "2026.09.01" });
    ok(chkBeh.status === 0 && chkBeh.stdout.includes("status=behind") && chkBeh.stdout.includes("latest=2026.09.01"),
        "install-ytdlp.sh --check reports status=behind on newer release");

    const upg = runYtInstall([], { YTDLP_BASE_URL: "file://" + r2Dir, YTDLP_TAG_OVERRIDE: "2026.09.01" });
    eq(upg.status, 0, "install-ytdlp.sh upgrade exits 0");
    eq(cp.execFileSync(path.join(binDir, "yt-dlp"), ["--version"], { encoding: "utf8" }).trim(), "2026.09.01", "upgraded yt-dlp reports new version");

    const bad = runYtInstall([], { YTDLP_BASE_URL: "file://" + rBadDir, YTDLP_TAG_OVERRIDE: "2026.09.02" });
    ok(bad.status !== 0 && bad.stderr.includes("SHA-256 mismatch"), "install-ytdlp.sh aborts on SHA-256 mismatch");
    eq(cp.execFileSync(path.join(binDir, "yt-dlp"), ["--version"], { encoding: "utf8" }).trim(), "2026.09.01", "existing yt-dlp preserved on SHA-256 mismatch");

    const off = runYtInstall([], { YTDLP_BASE_URL: "file://" + path.join(ytTmp, "missing"), YTDLP_TAG_OVERRIDE: "2026.10.01" });
    ok(off.status === 0 && off.stdout.includes("keeping existing yt-dlp"), "install-ytdlp.sh keeps existing yt-dlp gracefully when offline");
} finally {
    fs.rmSync(ytTmp, { recursive: true, force: true });
}

// Wiring assertions across settings, installer, update checker, service & UI
{
    const sSrc = read("services/SettingsService.qml");
    ok(sSrc.includes('"eox.ytdlpEnabled": false') && sSrc.includes('"eox.ytdlpRetries": 5'), "SettingsService defaults eox.ytdlpEnabled=false and eox.ytdlpRetries=5");

    const ytHelperSrc = read("scripts/audio/eox-ytdlp.sh");
    ok(ytHelperSrc.includes("protocol!=m3u8_native") && ytHelperSrc.includes("--retries"), "eox-ytdlp.sh prefers direct progressive HTTPS audio streams with retries");

    const installShSrc = fs.readFileSync(path.join(repoRoot, "install.sh"), "utf8");
    ok(installShSrc.includes("--ytdlp") && installShSrc.includes("install-ytdlp.sh") && installShSrc.includes("eox.ytdlpEnabled"),
        "install.sh supports --ytdlp opt-in, invokes install-ytdlp.sh, and writes eox.ytdlpEnabled");

    const updateCheckSrc = read("scripts/system/update-check.sh");
    ok(updateCheckSrc.includes("seen-ytdlp") && updateCheckSrc.includes("install-ytdlp.sh") && updateCheckSrc.includes("ytdlp_opted_in"),
        "update-check.sh persists seen-ytdlp and updates yt-dlp on shell apply when opted in");

    const updateSvcSrc = read("services/UpdateService.qml");
    ok(updateSvcSrc.includes("ytdlpOptedIn") && updateSvcSrc.includes("checkYtdlp") && updateSvcSrc.includes("updateYtdlp") && updateSvcSrc.includes("ytdlpNeedsUpdate"),
        "UpdateService integrates opt-in yt-dlp release checking and updating");

    const aboutPageSrc = read("modules/sekai/settings/SettingsPageAbout.qml");
    ok(aboutPageSrc.includes("yt-dlp · ") && aboutPageSrc.includes("UpdateService.updateYtdlp()") && aboutPageSrc.includes("UpdateService.ytdlpOptedIn"),
        "SettingsPageAbout displays opt-in yt-dlp status and Install/Update action");

    const settingsFaceSrc = read("modules/sekai/settings/SettingsFace.qml");
    ok(settingsFaceSrc.includes("UpdateService.ytdlpNeedsUpdate"), "SettingsFace badges About tab when opted-in yt-dlp has an update");

    const ebSrc = read("modules/sekai/editMode/EditEoxBoard.qml");
    ok(ebSrc.includes('title: "YT-DLP"') && ebSrc.includes("EoxService.setYtdlpEnabled") && ebSrc.includes('title: "YT-DLP RETRIES"') && ebSrc.includes("EoxService.setYtdlpRetries"),
        "EditEoxBoard has opt-in YT-DLP toggle and YT-DLP RETRIES stepper");

    const esSrc = read("services/EoxService.qml");
    ok(esSrc.includes("setYtdlpEnabled") && esSrc.includes("setYtdlpRetries") && esSrc.includes("addStreamUrl") && esSrc.includes("install-ytdlp.sh") && esSrc.includes("function openUrl("),
        "EoxService wires setYtdlpEnabled, setYtdlpRetries, install-ytdlp.sh, addStreamUrl, and openUrl IPC");
    ok(esSrc.includes("_handleStreamLoadFailure") && esSrc.includes("streamRetryTimer") && esSrc.includes("ytdlpPrefetchProc") && esSrc.includes("_scheduleNextPrefetch") && esSrc.includes("isStreamCached"),
        "EoxService retries failed streams and pre-resolves remaining playlist streams in the background");

    const pfSrc = read("modules/sekai/eox/EoxPlaylistFace.qml");
    ok(pfSrc.includes("+ADD") && pfSrc.includes("+ URL") && pfSrc.includes("urlBar") && pfSrc.includes("NET") && pfSrc.includes("isCachedStream"),
        "EoxPlaylistFace renders +ADD menu, inline URL bar, and cached mint NET stream badge");

    const ewSrc = read("modules/sekai/eox/EoxWindow.qml");
    const pwSrc = read("modules/sekai/eox/EoxPlaylistWindow.qml");
    ok(ewSrc.includes("Qt.Key_U") && ewSrc.includes("urlInputActive"), "EoxWindow handles Ctrl+U and guards keys during URL input");
    ok(pwSrc.includes("Qt.Key_U") && pwSrc.includes("urlInputActive"), "EoxPlaylistWindow handles Ctrl+U and guards keys during URL input");
}

// ===== 11. Shaded EOX top/bar snapping + Cyberpunk Bar & MediaPopup checks =====
{
    // detectTopEdgeSnap: snaps to screenTop within snapDist (no bar present)
    const topOnly = EM.detectTopEdgeSnap({ x: 320, y: 14, w: 460, h: 36 }, 0, 0, 20);
    ok(topOnly !== null, "detectTopEdgeSnap snaps near screen top without bar");
    eq(topOnly.target, "screenTop", "target is screenTop");
    eq(topOnly.x, 320, "preserves horizontal x");
    eq(topOnly.y, 0, "snaps y to monitor top 0");

    // detectTopEdgeSnap: snaps to barBottom when bar is present (e.g. y=58)
    const underBar = EM.detectTopEdgeSnap({ x: 500, y: 71, w: 460, h: 36 }, 0, 58, 20);
    ok(underBar !== null, "detectTopEdgeSnap snaps near top bar lower edge");
    eq(underBar.target, "barBottom", "target is barBottom");
    eq(underBar.x, 500, "preserves horizontal x under bar");
    eq(underBar.y, 58, "snaps y flush to bar bottom 58");

    // detectTopEdgeSnap: chooses closer target when both screenTop and barBottom are within snapDist (capsule bar ~44px)
    const closerTop = EM.detectTopEdgeSnap({ x: 100, y: 15, w: 460, h: 36 }, 0, 44, 30);
    eq(closerTop.target, "screenTop", "picks screenTop when closer than barBottom");
    eq(closerTop.y, 0, "y=0 when screenTop is closer");
    const closerBar = EM.detectTopEdgeSnap({ x: 100, y: 31, w: 460, h: 36 }, 0, 44, 30);
    eq(closerBar.target, "barBottom", "picks barBottom when closer than screenTop");
    eq(closerBar.y, 44, "y=44 when barBottom is closer");

    // detectTopEdgeSnap: multi-monitor vertical offset (monTopY = 1080, barBottomY = 1138)
    const mon2Snap = EM.detectTopEdgeSnap({ x: 200, y: 1126, w: 460, h: 36 }, 1080, 1138, 20);
    ok(mon2Snap !== null, "detectTopEdgeSnap handles non-zero monitor top Y");
    eq(mon2Snap.target, "barBottom", "multi-monitor barBottom target");
    eq(mon2Snap.y, 1138, "snaps to monTopY + barHeight");

    // detectTopEdgeSnap: returns null outside snapDist
    eq(EM.detectTopEdgeSnap({ x: 320, y: 120, w: 460, h: 36 }, 0, 58, 20), null, "outside snapDist returns null");

    // Wiring: Playing popout has zero rotated widgets and uses CyberBox tabs
    const mpSrc = read("modules/sekai/mediaControls/MediaPopup.qml");
    ok(!/\brotation\s*:/.test(mpSrc), "MediaPopup contains zero rotated widgets");
    const mtSrc = read("modules/sekai/mediaControls/MediaTab.qml");
    ok(mtSrc.includes("CyberBox") && !mtSrc.includes("Slant {"), "MediaTab uses cyberpunk CyberBox instead of Slant");

    // Wiring: Bar Capsule & Float cyberpunk borders, 50% transparency, uniform capsule workspace pills
    const wbSrc = read("modules/sekai/bar/WorkspaceBadges.qml");
    ok(wbSrc.includes("CyberBox") && wbSrc.includes("dot.isActive ? mt.accentCyan : mt.hudSurface"),
        "WorkspaceBadges capsule mode uses cyberpunk CyberBox with only selected pill accent-colored");
    const sbSrc = read("modules/sekai/bar/Status_Bar.qml");
    ok(sbSrc.includes("bgHudFace") && sbSrc.includes("capHudFace") && sbSrc.includes("bgHudInner") && sbSrc.includes("capHudInner") && sbSrc.includes("Qt.alpha(mt.hudSurface, 0.50)"),
        "Status_Bar uses CyberBox outer + inner chamfered HUD outlines in Float/Capsule modes and 50% inner transparency on non-transparent styles");
    const pillSrc = read("modules/common/widgets/Pill.qml");
    ok(pillSrc.includes("hudInnerOutline") && pillSrc.includes("capHudChip"),
        "Pill renders cyberpunk chamfered corners and inner outlines for both Standard and Capsule bar pills");
    const ukSrc = read("modules/sekai/bar/UtilKey.qml");
    const btSrc = read("modules/sekai/bar/BarTip.qml");
    const shSrc = read("modules/sekai/bar/ScrollHint.qml");
    ok(ukSrc.includes("CyberBox") && btSrc.includes("CyberBox") && shSrc.includes("CyberBox"),
        "UtilKey, BarTip, and ScrollHint use cyberpunk CyberBox cut corners");
    const tsSrc = read("modules/common/ThemeSet.qml");
    ok(tsSrc.includes("capPadX: edgy ? 14 : 7") && tsSrc.includes("capVPadY: edgy ? 14 : 8"),
        "ThemeSet moves Capsule outer pill margins inward for cyberpunk corner cuts");

    // Wiring: Bar layers below shaded EOX and publishes topBarBottom to BarPositionService
    const barSrc = read("modules/sekai/bar/Bar.qml");
    ok(barSrc.includes("WlrLayershell.layer:") && barSrc.includes("EoxService.shadeMode") && barSrc.includes("WlrLayer.Bottom"),
        "Bar drops to WlrLayer.Bottom when shaded EOX is active so shaded EOX always displays above Bar");
    ok(barSrc.includes("layerCommitTimer") && barSrc.includes("_layerCommitFlip"),
        "Bar forces a Wayland surface commit when WlrLayershell.layer changes while idle");
    ok(shellSrc.includes("BarPositionService.loaded && GameModeService.loaded && EoxService.loaded"),
        "shell.qml waits for EoxService.loaded before constructing Bar so shaded EOX starts above Bar on reload");
    ok(barSrc.includes("visualTopBarBottom") && barSrc.includes("BarPositionService.setTopBarBottom"),
        "Bar publishes live top-bar lower edge to BarPositionService");
    const bpsSrc = read("services/BarPositionService.qml");
    ok(bpsSrc.includes("topBarBottomFor(") && bpsSrc.includes("setTopBarBottom("),
        "BarPositionService tracks per-monitor topBarBottom coordinates");
    const esSrc = read("services/EoxService.qml");
    ok(esSrc.includes("EM.detectTopEdgeSnap(") && esSrc.includes("_monitorSnapEdgesAt(") && esSrc.includes("BarPositionService.topBarBottomFor("),
        "EoxService snaps shaded EOX Main and free shaded Playlist to screenTop / barBottom");

    // Wiring: systemd-inhibit --what=sleep while EOX is playing + EditEoxBoard toggle
    const ssSrc = read("services/SettingsService.qml");
    ok(ssSrc.includes('"eox.inhibitSleep": true'),
        "SettingsService defaults eox.inhibitSleep to true");
    ok(esSrc.includes('SettingsService.flag("eox.inhibitSleep")') && esSrc.includes("function setInhibitSleep(")
        && esSrc.includes("id: sleepInhibitor") && esSrc.includes('"--what=sleep"')
        && esSrc.includes("sekaipop-eox-sleep-inhibit") && esSrc.includes("sleepInhibitCleanupProc"),
        "EoxService wires systemd-inhibit --what=sleep while playing with reload cleanup and setInhibitSleep()");
    const ebSleepSrc = read("modules/sekai/editMode/EditEoxBoard.qml");
    ok(ebSleepSrc.includes('title: "PREVENT SLEEP"') && ebSleepSrc.includes("EoxService.setInhibitSleep")
        && ebSleepSrc.includes("EoxService.inhibitSleep"),
        "EditEoxBoard exposes PREVENT SLEEP toggle wired to EoxService.setInhibitSleep()");

    // ===== 12. Native internet radio (.m3u/.pls/Icecast/ICY) =====
    ok(EM.isPlaylistFile("/tmp/cryosleep.m3u") && EM.isPlaylistFile("/tmp/groovesalad.pls"),
        "isPlaylistFile accepts .m3u, .m3u8, and .pls");
    const plsText = [
        "[playlist]",
        "NumberOfEntries=2",
        "File1=http://ice1.somafm.com/groovesalad-128-mp3",
        "Title1=SomaFM: Groove Salad (#1)",
        "Length1=-1",
        "File2=http://ice2.somafm.com/groovesalad-128-mp3",
        "Title2=SomaFM: Groove Salad (#2)",
        "Length2=-1"
    ].join("\n");
    const plsTracks = EM.parsePlaylist(plsText, "/tmp/groovesalad.pls");
    eq(plsTracks.length, 2, "parsePlaylist parses both PLS radio entries");
    eq(plsTracks[0].path, "http://ice1.somafm.com/groovesalad-128-mp3", "PLS entry 1 URL preserved");
    eq(plsTracks[0].title, "SomaFM: Groove Salad (#1)", "PLS entry 1 station title preserved");
    eq(plsTracks[0].directStream, true, "PLS stream entry flagged directStream");
    eq(plsTracks[0].isLive, true, "PLS length -1 entry flagged isLive");

    const liveMarquee = EM.displayTitle(
        { path: "http://streams.echoesofbluemars.org/cryosleep", title: "Echoes of BLUEMARS - Cryosleep", isStream: true, directStream: true, isLive: true, duration: 0 },
        0, "Somnium", "Robert Rich", "Echoes of BLUEMARS - Cryosleep"
    );
    ok(liveMarquee.includes("ROBERT RICH - SOMNIUM") && liveMarquee.includes("ECHOES OF BLUEMARS - CRYOSLEEP") && liveMarquee.includes("[LIVE]"),
        "displayTitle formats live ICY song + station + [LIVE] tag");
    const stationOnlyMarquee = EM.displayTitle(
        { path: "http://streams.echoesofbluemars.org/cryosleep", title: "Echoes of BLUEMARS - Cryosleep", isStream: true, directStream: true, isLive: true, duration: 0 },
        0
    );
    ok(stationOnlyMarquee.includes("ECHOES OF BLUEMARS - CRYOSLEEP") && stationOnlyMarquee.includes("[LIVE]"),
        "displayTitle shows station name + [LIVE] before StreamTitle arrives");

    const engineC = read("native/eox-engine/eox_engine.c");
    ok(engineC.includes('"icy", "1"') && engineC.includes("check_icy_metadata") && engineC.includes("emit_icy_meta") && engineC.includes("AVFMT_EVENT_FLAG_METADATA_UPDATED"),
        "eox_engine.c enables FFmpeg ICY metadata and emits live icy_meta events");

    const ytdlpSh = read("scripts/audio/eox-ytdlp.sh");
    ok(ytdlpSh.includes("resolve_native_inspect") && ytdlpSh.includes("try_native_resolve") && ytdlpSh.includes("parse_pls_entries") && ytdlpSh.includes("Icy-MetaData"),
        "eox-ytdlp.sh handles remote .m3u/.pls and direct Icecast/Shoutcast streams natively before yt-dlp");

    ok(esSrc.includes('msg.type === "icy_meta"') && esSrc.includes("liveStreamTitle") && esSrc.includes("tr.directStream === true") && esSrc.includes("EM.parsePlaylist("),
        "EoxService plays direct streams natively, handles live icy_meta without overwriting station names, and parses PLS playlists");
    ok(esSrc.includes("function bringToFocusedMonitor(") && esSrc.includes("function _focusedMonitorRect(") && esSrc.includes("function _placeMainOnMonitor("),
        "EoxService brings already-open or cross-monitor EOX to the currently focused monitor on open()");
    ok(esSrc.includes("function restoreToHomeMonitor(") && esSrc.includes("function _monitorByName(")
        && esSrc.includes('event.name === "monitorremoved"') && esSrc.includes('event.name === "monitoradded"')
        && esSrc.includes("_monitorTransitionUntil"),
        "EoxService remembers home monitor across DPMS disconnect and auto-returns on monitoradded");
    const normMon = EM.normalizeState({ mainX: 4379, mainY: 560, mainWs: 21, mainMonitor: "DP-3", freePlMonitor: "DP-3" });
    eq(normMon.mainMonitor, "DP-3", "normalizeState preserves mainMonitor");
    eq(normMon.freePlMonitor, "DP-3", "normalizeState preserves freePlMonitor");

    const pfRadioSrc = read("modules/sekai/eox/EoxPlaylistFace.qml");
    ok(pfRadioSrc.includes('rowItem.isLive') && pfRadioSrc.includes('"LIVE"') && !pfRadioSrc.includes('visible: face.urlBarOpen && !face.shaded && EoxService.ytdlpEnabled'),
        "EoxPlaylistFace always enables +ADD/+URL and renders LIVE duration for live radio streams");
}

// ===== 13. yt-dlp retry delay/jitter, error visibility & prefetch pacing =====
{
    // Flat continuous-float delay: base + rng() * jitter (ms resolution)
    eq(EM.ytdlpRetryDelayMs(2.0, 2.0, () => 0.0), 2000, "retry delay at rng=0 equals base (2000ms)");
    eq(EM.ytdlpRetryDelayMs(2.0, 2.0, () => 1.0), 4000, "retry delay at rng=1 equals base+jitter (4000ms)");
    eq(EM.ytdlpRetryDelayMs(2.0, 2.0, () => 0.3715), 2743, "retry delay supports continuous float ms precision");
    eq(EM.ytdlpRetryDelayMs(2.0, 0.0, () => 0.9), 2000, "zero jitter yields exact base delay");
    eq(EM.ytdlpRetryDelayMs(0.1, 20.0, () => 1.0), 15500, "retry delay clamps base>=0.5s and jitter<=15.0s");
    eq(EM.ytdlpRetryDelayMs(99, 0.0, () => 0.0), 30000, "retry delay clamps base<=30.0s");
    eq(EM.ytdlpRetryDelayMs(undefined, undefined, () => 0.5), 3000, "undefined base/jitter defaults to 2.0s + 0.5*2.0s");

    // Jittered background prefetch delay (4.0..8.0s)
    eq(EM.ytdlpPrefetchDelayMs(4.0, 8.0, () => 0.0), 4000, "prefetch delay min bound is 4000ms");
    eq(EM.ytdlpPrefetchDelayMs(4.0, 8.0, () => 1.0), 8000, "prefetch delay max bound is 8000ms");
    eq(EM.ytdlpPrefetchDelayMs(4.0, 8.0, () => 0.25), 5000, "prefetch delay interpolates continuously");

    // Retry status formatting includes countdown + request error
    eq(EM.formatRetryStatus(1, 5, 3420, "ERROR: HTTP Error 429: Too Many Requests"),
        "RETRY 1/5 (3.4s) \u00b7 HTTP ERROR 429: TOO MANY REQUESTS",
        "formatRetryStatus strips ERROR: prefix and shows delay + error");
    eq(EM.formatRetryStatus(2, 5, 0, "HTTP Error 403: Forbidden"),
        "RETRY 2/5 \u00b7 HTTP ERROR 403: FORBIDDEN",
        "formatRetryStatus omits delay while request is in flight");
    eq(EM.formatRetryStatus(1, 5, 2500, ""),
        "RETRY 1/5 (2.5s)...",
        "formatRetryStatus falls back cleanly when errMsg is empty");

    // eox-ytdlp.sh: --retries 0 and ERROR: line prioritization over trailing hint lines
    const ytTmp2 = fs.mkdtempSync(path.join(os.tmpdir(), "eox-ytdlp-err-"));
    const fakeBin2 = path.join(ytTmp2, "yt-dlp");
    fs.writeFileSync(fakeBin2,
        "#!/usr/bin/env bash\n" +
        "printf 'WARNING: some warning\\n' >&2\n" +
        "printf 'ERROR: [youtube] xyz: HTTP Error 429: Too Many Requests\\n' >&2\n" +
        "printf 'Use --cookies-from-browser for authentication\\n' >&2\n" +
        "exit 1\n"
    );
    fs.chmodSync(fakeBin2, 0o755);
    const ytHelper = path.join(top, "scripts/audio/eox-ytdlp.sh");
    const errRes = JSON.parse(cp.execFileSync(
        "bash", [ytHelper, "resolve", "http://127.0.0.1:1/video", "1"],
        { env: Object.assign({}, process.env, { YTDLP_BIN: fakeBin2 }), encoding: "utf8" }
    ));
    eq(errRes.ok, false, "resolve fails cleanly when fake yt-dlp exits 1");
    ok(errRes.error.includes("HTTP Error 429: Too Many Requests") && !errRes.error.includes("cookies-from-browser"),
        "eox-ytdlp.sh surfaces ERROR: line instead of trailing hint line");
    fs.rmSync(ytTmp2, { recursive: true, force: true });

    // Wiring across SettingsService, eox-ytdlp.sh, EoxService, EditEoxBoard, EoxFace, EoxPlaylistFace
    const sSrc2 = read("services/SettingsService.qml");
    ok(sSrc2.includes('"eox.ytdlpRetryDelay": 2.0') && sSrc2.includes('"eox.ytdlpRetryJitter": 2.0'),
        "SettingsService defaults eox.ytdlpRetryDelay=2.0 and eox.ytdlpRetryJitter=2.0");

    const ytSh2 = read("scripts/audio/eox-ytdlp.sh");
    ok(ytSh2.includes('"--retries", "0"'), "eox-ytdlp.sh disables internal retries so EoxService controls backoff");

    const esSrc2 = read("services/EoxService.qml");
    ok(esSrc2.includes("setYtdlpRetryDelay") && esSrc2.includes("setYtdlpRetryJitter")
        && esSrc2.includes("ytdlpRetrying") && esSrc2.includes("EM.ytdlpRetryDelayMs(")
        && esSrc2.includes("EM.ytdlpPrefetchDelayMs(") && esSrc2.includes("EM.formatRetryStatus(")
        && esSrc2.includes("playIndex(nextIdx, true, true)"),
        "EoxService wires configurable retry delay/jitter, retry error formatting, jittered prefetch, and error preservation on auto-advance");

    const ebSrc2 = read("modules/sekai/editMode/EditEoxBoard.qml");
    ok(ebSrc2.includes('title: "RETRY DELAY"') && ebSrc2.includes("EoxService.setYtdlpRetryDelay")
        && ebSrc2.includes('title: "RETRY JITTER"') && ebSrc2.includes("EoxService.setYtdlpRetryJitter"),
        "EditEoxBoard exposes RETRY DELAY and RETRY JITTER steppers");

    const efSrc2 = read("modules/sekai/eox/EoxFace.qml");
    ok(efSrc2.includes("EoxService.ytdlpRetrying"), "EoxFace highlights active yt-dlp retries in marquee & shade bar");

    const epfSrc2 = read("modules/sekai/eox/EoxPlaylistFace.qml");
    ok(epfSrc2.includes("EoxService.ytdlpRetrying") && epfSrc2.includes("EoxService.lastError"),
        "EoxPlaylistFace reflects yt-dlp retry status and lastError in URL bar");

    // Same-URL retry eligibility (fresh <60s & <3 attempts vs stale >=60s)
    const t0 = 1_700_000_000_000;
    eq(EM.shouldRetrySameStreamUrl(t0, 0, t0 + 1000), true, "fresh URL attempt 0 retries same URL");
    eq(EM.shouldRetrySameStreamUrl(t0, 2, t0 + 10000), true, "fresh URL attempt 2 retries same URL");
    eq(EM.shouldRetrySameStreamUrl(t0, 3, t0 + 10000), false, "fresh URL at attempt 3 falls back to re-resolve");
    eq(EM.shouldRetrySameStreamUrl(t0, 0, t0 + 60000), false, "cached URL >=60s old evicts & re-resolves immediately");
    eq(EM.shouldRetrySameStreamUrl(0, 0, t0), false, "missing resolvedAt does not retry same URL");
    eq(EM.formatAdGateStatus(5800), "AD GATE \u00b7 READY IN 5.8s...", "formatAdGateStatus formats countdown cleanly");

    // eox-ytdlp.sh: parses tv_samsung ad-gate wait hint from --verbose stderr
    const ytTmp3 = fs.mkdtempSync(path.join(os.tmpdir(), "eox-ytdlp-adgate-"));
    const fakeBin3 = path.join(ytTmp3, "yt-dlp");
    fs.writeFileSync(fakeBin3,
        "#!/usr/bin/env bash\n" +
        "printf '[debug] [youtube] abc: Detected a 10s ad skippable after 5s for tv_samsung\\n' >&2\n" +
        "printf '{\"url\":\"https://example.invalid/audio.webm\",\"title\":\"Ad Track\",\"duration\":120}\\n'\n"
    );
    fs.chmodSync(fakeBin3, 0o755);
    const adRes = JSON.parse(cp.execFileSync(
        "bash", [ytHelper, "resolve", "http://127.0.0.1:1/adtrack", "1"],
        { env: Object.assign({}, process.env, { YTDLP_BIN: fakeBin3 }), encoding: "utf8" }
    ));
    eq(adRes.ok, true, "ad-gate resolve succeeds");
    eq(adRes.adWaitSec, 5.8, "eox-ytdlp.sh reports skippable adWaitSec = 5 + 0.8s");
    fs.rmSync(ytTmp3, { recursive: true, force: true });

    // Wiring checks for ad-gate readyAt, same-URL retry, and eox_engine.c av_strerror
    ok(esSrc2.includes("function _openResolvedStream(") && esSrc2.includes("EM.shouldRetrySameStreamUrl(")
        && esSrc2.includes("EM.formatAdGateStatus(") && esSrc2.includes("readyAt:") && esSrc2.includes('retryMode === "same_url"'),
        "EoxService wires ad-gate readyAt wait and same-URL retry before evicting");
    const engSrc2 = read("native/eox-engine/eox_engine.c");
    ok(engSrc2.includes("av_strerror(open_rc") && engSrc2.includes("av_strerror(info_rc"),
        "eox_engine.c surfaces FFmpeg av_strerror details on open/info failures");
}

console.log("eox_unit: all " + n + " checks passed");
