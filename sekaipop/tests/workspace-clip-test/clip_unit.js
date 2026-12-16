// Unit tests for the built-in Workspace Clip desktop control widget
// (ClipMath.js, ClipService.qml, WorkspaceClip.qml, ClipAnchorMenu.qml,
// EditClipBoard.qml, EditTray.qml, Dock.qml handoff, WorkspaceSyncService.qml, shell.qml).
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.strictEqual(a, b, msg); n++; };

const mathSrc = read("modules/common/functions/ClipMath.js");
ok(/^\.pragma library/.test(mathSrc), "ClipMath.js starts with .pragma library");

// Execute ClipMath.js in a clean VM context (stripping QML pragma line)
const sandbox = {};
vm.runInNewContext(mathSrc.replace(/^\.pragma library\s*/, ""), sandbox);
const CM = sandbox;

// ===== 1. Auto-placement matrix (4 corners x 4 Bar edges = 16 cases) =====
const barCases = [
    // Bar on top (63px clearance) -> vertical clips on left/right edges
    { bar: "top",    corner: "top-left",     pos: "left",   orient: "vertical",   rev: false, off: 71 },
    { bar: "top",    corner: "top-right",    pos: "right",  orient: "vertical",   rev: false, off: 71 },
    { bar: "top",    corner: "bottom-left",  pos: "left",   orient: "vertical",   rev: true,  off: 1072 },
    { bar: "top",    corner: "bottom-right", pos: "right",  orient: "vertical",   rev: true,  off: 1072 },
    // Bar on bottom (63px clearance) -> vertical clips on left/right edges
    { bar: "bottom", corner: "top-left",     pos: "left",   orient: "vertical",   rev: false, off: 8 },
    { bar: "bottom", corner: "top-right",    pos: "right",  orient: "vertical",   rev: false, off: 8 },
    { bar: "bottom", corner: "bottom-left",  pos: "left",   orient: "vertical",   rev: true,  off: 1009 },
    { bar: "bottom", corner: "bottom-right", pos: "right",  orient: "vertical",   rev: true,  off: 1009 },
    // Bar on left (74px clearance) -> horizontal clips on top/bottom edges
    { bar: "left",   corner: "top-left",     pos: "top",    orient: "horizontal", rev: false, off: 82 },
    { bar: "left",   corner: "bottom-left",  pos: "bottom", orient: "horizontal", rev: false, off: 82 },
    { bar: "left",   corner: "top-right",    pos: "top",    orient: "horizontal", rev: true,  off: 1912 },
    { bar: "left",   corner: "bottom-right", pos: "bottom", orient: "horizontal", rev: true,  off: 1912 },
    // Bar on right (74px clearance) -> horizontal clips on top/bottom edges
    { bar: "right",  corner: "top-left",     pos: "top",    orient: "horizontal", rev: false, off: 8 },
    { bar: "right",  corner: "bottom-left",  pos: "bottom", orient: "horizontal", rev: false, off: 8 },
    { bar: "right",  corner: "top-right",    pos: "top",    orient: "horizontal", rev: true,  off: 1838 },
    { bar: "right",  corner: "bottom-right", pos: "bottom", orient: "horizontal", rev: true,  off: 1838 }
];

for (const tc of barCases) {
    const bc = (tc.bar === "left" || tc.bar === "right") ? 74 : 63;
    const p = CM.autoPlacementForCorner(tc.corner, tc.bar, 1920, 1080, bc, 8);
    eq(p.position, tc.pos, `bar=${tc.bar} corner=${tc.corner} -> position`);
    eq(p.orientation, tc.orient, `bar=${tc.bar} corner=${tc.corner} -> orientation`);
    eq(p.growReverse, tc.rev, `bar=${tc.bar} corner=${tc.corner} -> growReverse`);
    eq(p.edgeOffset, tc.off, `bar=${tc.bar} corner=${tc.corner} -> edgeOffset`);
}

// ===== 2. Anchor placement & far-edge pinning =====
eq(CM.isAnchorAtEnd("left", "vertical", false), false, "left+vertical down: anchor at top");
eq(CM.isAnchorAtEnd("left", "vertical", true), true, "left+vertical up: anchor at bottom");
eq(CM.isAnchorAtEnd("top", "horizontal", false), false, "top+horizontal right: anchor at left");
eq(CM.isAnchorAtEnd("top", "horizontal", true), true, "top+horizontal left: anchor at right");

// ===== 3. Break-loose threshold from all 4 walls =====
eq(CM.shouldBreakLoose("left", 30, 200, 8, 200, 42), false, "left wall 22px pull stays docked");
eq(CM.shouldBreakLoose("left", 52, 200, 8, 200, 42), true, "left wall 44px pull breaks loose");
eq(CM.shouldBreakLoose("right", 1830, 200, 1860, 200, 42), false, "right wall 30px pull stays docked");
eq(CM.shouldBreakLoose("right", 1810, 200, 1860, 200, 42), true, "right wall 50px pull breaks loose");
eq(CM.shouldBreakLoose("top", 400, 40, 400, 8, 42), false, "top wall 32px pull stays docked");
eq(CM.shouldBreakLoose("top", 400, 55, 400, 8, 42), true, "top wall 47px pull breaks loose");
eq(CM.shouldBreakLoose("bottom", 400, 990, 400, 1020, 42), false, "bottom wall 30px pull stays docked");
eq(CM.shouldBreakLoose("bottom", 400, 970, 400, 1020, 42), true, "bottom wall 50px pull breaks loose");

// ===== 4. Corner snap detection & open-space spring-back =====
eq(CM.detectCornerSnap(40, 45, 1920, 1080), "top-left", "near top-left snaps to top-left");
eq(CM.detectCornerSnap(1880, 50, 1920, 1080), "top-right", "near top-right snaps to top-right");
eq(CM.detectCornerSnap(50, 1040, 1920, 1080), "bottom-left", "near bottom-left snaps to bottom-left");
eq(CM.detectCornerSnap(1870, 1030, 1920, 1080), "bottom-right", "near bottom-right snaps to bottom-right");
eq(CM.detectCornerSnap(960, 540, 1920, 1080), "", "screen center returns empty (spring back)");
eq(CM.detectCornerSnap(960, 40, 1920, 1080), "", "top-edge middle returns empty (spring back)");

// ===== 5. Square anchor triangle hit zones =====
eq(CM.anchorHitZone(0.95, 0.05), "next", "top-right corner hits next triangle");
eq(CM.anchorHitZone(0.05, 0.95), "prev", "bottom-left corner hits prev triangle");
eq(CM.anchorHitZone(0.50, 0.50), "center", "center hits toggle zone");
eq(CM.anchorHitZone(0.05, 0.05), "center", "top-left decorative corner hits center");
eq(CM.anchorHitZone(0.95, 0.95), "center", "bottom-right decorative corner hits center");

// ===== 6. State normalization =====
const normAuto = CM.normalize({ corner: "bottom-left", customPlaced: false, position: "top" }, "DP-3", "top-right", "top");
eq(normAuto.screen, "DP-3", "normalize preserves screen name");
eq(normAuto.corner, "bottom-left", "normalize preserves corner");
eq(normAuto.position, "left", "auto-placed record recomputes edge from corner + bar");
eq(normAuto.orientation, "vertical", "auto-placed record recomputes orientation from corner + bar");
eq(normAuto.growReverse, true, "auto-placed bottom-left grows up when bar is top");
eq(normAuto.edgeOffset, -1, "auto-placed record keeps edgeOffset=-1 for dynamic corner pinning");

const normCustom = CM.normalize({ corner: "bottom-left", customPlaced: true, position: "top", orientation: "horizontal", edgeOffset: 320, hideHoverDelayMs: 5000, hideDelayMs: 100 }, "DP-3", "top-right", "top");
eq(normCustom.customPlaced, true, "custom-placed record stays custom");
eq(normCustom.position, "top", "custom-placed record preserves custom edge");
eq(normCustom.orientation, "horizontal", "custom-placed record preserves custom orientation");
eq(normCustom.edgeOffset, 320, "custom-placed record preserves custom edgeOffset");
eq(normCustom.hideHoverDelayMs, CM.MAX_HIDE_HOVER_MS, "hideHoverDelayMs clamped to MAX_HIDE_HOVER_MS");
eq(normCustom.hideDelayMs, CM.MIN_HIDE_DELAY_MS, "hideDelayMs clamped to MIN_HIDE_DELAY_MS");
eq(normAuto.hideHoverDelayMs, 0, "hideHoverDelayMs defaults to 0ms");
eq(normAuto.hideDelayMs, CM.DEFAULT_HIDE_DELAY_MS, "hideDelayMs defaults to 2000ms");

// ===== 7. Wiring & integration assertions =====
const svcSrc = read("services/ClipService.qml");
const clipSrc = read("modules/sekai/clip/WorkspaceClip.qml");
const menuSrc = read("modules/sekai/clip/ClipAnchorMenu.qml");
const boardSrc = read("modules/sekai/editMode/EditClipBoard.qml");
const traySrc = read("modules/sekai/editMode/EditTray.qml");
const chromeSrc = read("modules/sekai/editMode/EditChrome.qml");
const editSrc = read("services/EditMode.qml");
const dockSrc = read("modules/sekai/dock/Dock.qml");
const wsSrc = read("services/WorkspaceSyncService.qml");
const pageSrc = read("modules/sekai/settings/SettingsPageDesktop.qml");
const shellSrc = read("shell.qml");

ok(/^pragma Singleton/.test(svcSrc), "ClipService is a singleton");
ok(/hidesDockAutoSlots/.test(svcSrc), "ClipService exposes hidesDockAutoSlots");
ok(/syncBarPosition/.test(svcSrc), "ClipService updates auto-placed Clips on Bar position change");
ok(/anchorLength:\s*clipWin\.pillThickness/.test(clipSrc), "WorkspaceClip uses a complete square anchor");
ok(/anchorHitZone/.test(clipSrc), "WorkspaceClip uses exact triangle hit testing");
ok(/cyanCol/.test(clipSrc) && /clickFlashTimer/.test(clipSrc), "WorkspaceClip highlights triangles cyan on hover and fully cyan on click");
ok(/edgeRevealTimer/.test(clipSrc) && /hideDelayMs/.test(clipSrc) && /hideHoverDelayMs/.test(clipSrc), "WorkspaceClip uses configurable Smart Hide hover-appear and hide delays");
ok(/stepWorkspaceFor\(clipWin\.screen,\s*clipWin\.hyprMonitor,\s*1,\s*true\)/.test(clipSrc), "WorkspaceClip disables cursor warp when stepping workspaces");
ok(/saveWorkspaceFor/.test(clipSrc) && /restoreWorkspaceFor/.test(clipSrc), "WorkspaceClip wires Save/Restore Workspace");
ok(/springBackAnim/.test(clipSrc) && /shouldBreakLoose/.test(clipSrc) && /detectCornerSnap/.test(clipSrc), "WorkspaceClip supports break-loose, corner snap & spring-back");
ok(!/dragRemoveReady/.test(clipSrc) && !/actionSlot/.test(clipSrc), "WorkspaceClip omits Launcher +/-/X/drag-app features");
ok(/WlrLayershell\.layer:\s*WlrLayer\.Top/.test(clipSrc), "WorkspaceClip stays on Top layer across all hiding modes");
ok(/Save Workspace/.test(menuSrc) && /Restore Workspace/.test(menuSrc), "ClipAnchorMenu exposes Save & Restore Workspace");
ok(/Never hide/.test(menuSrc) && !/Always on top/.test(menuSrc), "ClipAnchorMenu labels off mode as Never hide and removes redundant Always on top toggle");
ok(/Auto recreate on first create/.test(menuSrc) && /Hover appear/.test(menuSrc) && /Hide delay/.test(menuSrc), "ClipAnchorMenu exposes auto-recreate and Smart Hide timing controls");
ok(/EditClipBoard/.test(traySrc) && /label:\s*"CLIP"/.test(traySrc), "EditTray adds dedicated CLIP tab");
ok(/CornerPickKey/.test(boardSrc) && /workspaces\.autoRecreate/.test(boardSrc), "EditClipBoard provides visual corner picker and auto-recreate toggle");
ok(/property bool removable:\s*true/.test(chromeSrc) && /property bool snapToGrid:\s*true/.test(chromeSrc), "EditChrome supports removable & snapToGrid flags");
ok(/id\.indexOf\("clip:"\) === 0/.test(editSrc), "EditMode recognizes clip:<screen> targets");
ok(/ClipService\.hidesDockAutoSlots/.test(dockSrc), "Dock suppresses unpinned autoSlots when Clip owns open apps");
ok(/function stepWorkspaceFor\(/.test(wsSrc) && /function saveWorkspaceFor\(/.test(wsSrc) && /function restoreWorkspaceFor\(/.test(wsSrc) && /function dispatchBatch\(/.test(wsSrc) && /cursor:no_warps/.test(wsSrc), "WorkspaceSyncService exposes monitor-targeted step/save/restore and atomic no-warp dispatch");
ok(/title:\s*"Workspace Clip"/.test(pageSrc) && /Hover appear delay/.test(pageSrc) && /Delay before hide/.test(pageSrc) && /workspaces\.autoRecreate/.test(pageSrc), "SettingsPageDesktop exposes Workspace Clip, Smart Hide timing & auto-recreate");
ok(/import qs\.modules\.sekai\.clip/.test(shellSrc) && /WorkspaceClip\s*\{\}/.test(shellSrc) && /target:\s*"clip"/.test(shellSrc), "shell.qml wires WorkspaceClip per monitor and clip IPC");

console.log(`clip_unit: ${n} checks passed`);
