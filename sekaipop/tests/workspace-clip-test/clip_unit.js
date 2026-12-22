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

// ===== 1b. Window-edge inset calculation & aligned auto-placement =====
const winIn = CM.windowEdgeInsets([0, 44, 0, 0], 14, 1, "top", 63);
eq(winIn.left, 14, "windowEdgeInsets left = reserved(0) + gaps_out(14)");
eq(winIn.top, 58, "windowEdgeInsets top = reserved(44) + gaps_out(14)");
eq(winIn.right, 14, "windowEdgeInsets right = reserved(0) + gaps_out(14)");
eq(winIn.bottom, 14, "windowEdgeInsets bottom = reserved(0) + gaps_out(14)");

const winInScaled = CM.windowEdgeInsets([0, 88, 0, 0], 28, 2, "top", 63);
eq(winInScaled.top, 58, "windowEdgeInsets scales physical px to design px");
eq(winInScaled.left, 14, "windowEdgeInsets scales gaps_out to design px");

const winInFallback = CM.windowEdgeInsets(null, 14, 1, "bottom", 63);
eq(winInFallback.bottom, 77, "windowEdgeInsets falls back to Bar reserved when monitor reserved unavailable");
eq(winInFallback.top, 14, "windowEdgeInsets fallback non-bar edge uses gaps_out");

const alignedTL = CM.autoPlacementForCorner("top-left", "top", 2560, 1440, 63, 8, winIn);
eq(alignedTL.edgeOffset, 58, "top-left with winInsets aligns to reserved.top + gaps_out (58)");
const alignedBL = CM.autoPlacementForCorner("bottom-left", "top", 2560, 1440, 63, 8, winIn);
eq(alignedBL.edgeOffset, 1426, "bottom-left with winInsets aligns to screenH - gaps_out (1426)");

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

// ===== 5. Square anchor mirrored triangle hit zones =====
eq(CM.anchorHitZone(0.05, 0.05), "next", "top-left corner hits next triangle");
eq(CM.anchorHitZone(0.95, 0.95), "prev", "bottom-right corner hits prev triangle");
eq(CM.anchorHitZone(0.50, 0.50), "center", "center hits toggle zone");
eq(CM.anchorHitZone(0.95, 0.05), "center", "top-right cut corner hits center");
eq(CM.anchorHitZone(0.05, 0.95), "center", "bottom-left cut corner hits center");

for (const sz of [42, 56, 68]) {
    const m = CM.anchorTriangleMetrics(sz);
    // Every painted vertex + hypotenuse midpoint of Next triangle must register "next"
    eq(CM.anchorHitZone(m.pad / sz, m.pad / sz, m.hitHyp, m.hitLeg), "next", `sz=${sz} next corner vertex hits next`);
    eq(CM.anchorHitZone((m.pad + m.leg) / sz, m.pad / sz, m.hitHyp, m.hitLeg), "next", `sz=${sz} next right tip hits next`);
    eq(CM.anchorHitZone(m.pad / sz, (m.pad + m.leg) / sz, m.hitHyp, m.hitLeg), "next", `sz=${sz} next bottom tip hits next`);
    eq(CM.anchorHitZone((m.pad + m.leg * 0.5) / sz, (m.pad + m.leg * 0.5) / sz, m.hitHyp, m.hitLeg), "next", `sz=${sz} next hypotenuse midpoint hits next`);
    // Every painted vertex + hypotenuse midpoint of Prev triangle must register "prev"
    eq(CM.anchorHitZone((sz - m.pad) / sz, (sz - m.pad) / sz, m.hitHyp, m.hitLeg), "prev", `sz=${sz} prev corner vertex hits prev`);
    eq(CM.anchorHitZone((sz - m.pad - m.leg) / sz, (sz - m.pad) / sz, m.hitHyp, m.hitLeg), "prev", `sz=${sz} prev left tip hits prev`);
    eq(CM.anchorHitZone((sz - m.pad) / sz, (sz - m.pad - m.leg) / sz, m.hitHyp, m.hitLeg), "prev", `sz=${sz} prev top tip hits prev`);
    eq(CM.anchorHitZone((sz - m.pad - m.leg * 0.5) / sz, (sz - m.pad - m.leg * 0.5) / sz, m.hitHyp, m.hitLeg), "prev", `sz=${sz} prev hypotenuse midpoint hits prev`);
    // Center and both chamfer corners stay cleanly in "center"
    eq(CM.anchorHitZone(0.50, 0.50, m.hitHyp, m.hitLeg), "center", `sz=${sz} center stays center`);
    eq(CM.anchorHitZone(0.95, 0.05, m.hitHyp, m.hitLeg), "center", `sz=${sz} top-right cut stays center`);
    eq(CM.anchorHitZone(0.05, 0.95, m.hitHyp, m.hitLeg), "center", `sz=${sz} bottom-left cut stays center`);
}

// ===== 6. State normalization =====
const normAuto = CM.normalize({ corner: "bottom-left", customPlaced: false, position: "top" }, "DP-3", "top-right", "top");
eq(normAuto.screen, "DP-3", "normalize preserves screen name");
eq(normAuto.corner, "bottom-left", "normalize preserves corner");
eq(normAuto.position, "left", "auto-placed record recomputes edge from corner + bar");
eq(normAuto.orientation, "vertical", "auto-placed record recomputes orientation from corner + bar");
eq(normAuto.growReverse, true, "auto-placed bottom-left grows up when bar is top");
eq(normAuto.edgeOffset, -1, "auto-placed record keeps edgeOffset=-1 for dynamic corner pinning");

const normCustom = CM.normalize({ corner: "bottom-left", customPlaced: true, position: "top", orientation: "horizontal", edgeOffset: 320, hideHoverDelayMs: 5000, hideDelayMs: 100, idleFade: true, idleFadeDelayMs: 99999, idleFadeTransparency: 150 }, "DP-3", "top-right", "top");
eq(normCustom.customPlaced, true, "custom-placed record stays custom");
eq(normCustom.position, "top", "custom-placed record preserves custom edge");
eq(normCustom.orientation, "horizontal", "custom-placed record preserves custom orientation");
eq(normCustom.edgeOffset, 320, "custom-placed record preserves custom edgeOffset");
eq(normCustom.hideHoverDelayMs, CM.MAX_HIDE_HOVER_MS, "hideHoverDelayMs clamped to MAX_HIDE_HOVER_MS");
eq(normCustom.hideDelayMs, CM.MIN_HIDE_DELAY_MS, "hideDelayMs clamped to MIN_HIDE_DELAY_MS");
eq(normAuto.hideHoverDelayMs, 0, "hideHoverDelayMs defaults to 0ms");
eq(normAuto.hideDelayMs, CM.DEFAULT_HIDE_DELAY_MS, "hideDelayMs defaults to 2000ms");
eq(normAuto.idleFade, false, "idleFade defaults to false");
eq(normAuto.idleFadeDelayMs, CM.DEFAULT_IDLE_FADE_DELAY_MS, "idleFadeDelayMs defaults to 3000ms");
eq(normAuto.idleFadeTransparency, CM.DEFAULT_IDLE_FADE_TRANSPARENCY, "idleFadeTransparency defaults to 65%");
eq(normCustom.idleFade, true, "idleFade preserves true");
eq(normCustom.idleFadeDelayMs, CM.MAX_IDLE_FADE_DELAY_MS, "idleFadeDelayMs clamped to MAX_IDLE_FADE_DELAY_MS");
eq(normCustom.idleFadeTransparency, CM.MAX_IDLE_FADE_TRANSPARENCY, "idleFadeTransparency clamped to MAX_IDLE_FADE_TRANSPARENCY");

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
const barTipSrc = read("modules/sekai/bar/BarTip.qml");
const shellSrc = read("shell.qml");

// ===== 6b. Compositor LayerShell insets & Bar-mode window-edge alignment =====
{
    // DP-3 Bar mode with reserveSpace=true: top Bar reserves 44px, LayerShell shrinks clipWin to 1396px
    const comp = CM.compositorWindowInsets(3440, 1440, 3440, 1396, [0, 44, 0, 0], "top", 44);
    eq(comp.left, 0, "DP-3 reserveSpace=true compInset.left is 0");
    eq(comp.top, 44, "DP-3 reserveSpace=true compInset.top matches 44px top Bar shrink");
    eq(comp.bottom, 0, "DP-3 reserveSpace=true compInset.bottom is 0");

    const local = CM.localWindowEdgeInsets([0, 44, 0, 0], 14, 1, comp, "top", 44);
    eq(local.top, 14, "DP-3 reserveSpace=true local top inset is gaps_out (14px) without double-counting top Bar");
    eq(local.bottom, 14, "DP-3 reserveSpace=true local bottom inset is gaps_out (14px)");
    const pillH = 1396 - local.top - local.bottom;
    eq(comp.top + local.top, 58, "DP-3 reserveSpace=true screen-relative Bar top aligns with tiled window upper edge (44 + 14 = 58)");
    eq(comp.top + local.top + pillH, 1440 - 14, "DP-3 reserveSpace=true screen-relative Bar bottom cuts off at tiled window lower edge (1426)");
}
{
    // DP-3 Bar mode with reserveSpace=false: clipWin is full 1440px, no compositor shrink
    const comp = CM.compositorWindowInsets(3440, 1440, 3440, 1440, [0, 44, 0, 0], "top", 44);
    eq(comp.top, 0, "DP-3 reserveSpace=false compInset.top is 0");
    const local = CM.localWindowEdgeInsets([0, 44, 0, 0], 14, 1, comp, "top", 44);
    eq(local.top, 58, "DP-3 reserveSpace=false local top inset is top Bar + gaps_out (58px)");
    eq(local.bottom, 14, "DP-3 reserveSpace=false local bottom inset is gaps_out (14px)");
    const pillH = 1440 - local.top - local.bottom;
    eq(local.top + pillH, 1440 - 14, "DP-3 reserveSpace=false Bar bottom cuts off at exact same tiled window lower edge (1426)");
}
{
    // Dual reserved (top Bar 44px + bottom Dock 60px) + uiScale 1.25
    const comp = CM.compositorWindowInsets(3840, 2160, 3840, 2056, [0, 44, 0, 60], "top", 44);
    eq(comp.top, 44, "dual-reserved compInset.top takes top Bar 44px");
    eq(comp.bottom, 60, "dual-reserved compInset.bottom takes bottom Dock 60px");
    const local = CM.localWindowEdgeInsets([0, 44, 0, 60], 15, 1.25, comp, "top", 44);
    eq(local.top, 12, "scaled dual-reserved local top inset is 15/1.25 = 12");
    eq(local.bottom, 12, "scaled dual-reserved local bottom inset is 15/1.25 = 12");
}
{
    // Bottom Bar pushing PanelWindow up without top offset
    const comp = CM.compositorWindowInsets(1920, 1080, 1920, 1036, [0, 0, 0, 44], "bottom", 44);
    eq(comp.top, 0, "bottom-bar compInset.top is 0");
    eq(comp.bottom, 44, "bottom-bar compInset.bottom is 44");
}

ok(/^pragma Singleton/.test(svcSrc), "ClipService is a singleton");
ok(/hidesDockAutoSlots/.test(svcSrc), "ClipService exposes hidesDockAutoSlots");
ok(/syncBarPosition/.test(svcSrc), "ClipService updates auto-placed Clips on Bar position change");
ok(/anchorLength:\s*clipWin\.pillThickness/.test(clipSrc), "WorkspaceClip uses a complete square anchor");
ok(/anchorHitZone/.test(clipSrc) && /anchorTriangleMetrics/.test(clipSrc), "WorkspaceClip uses exact shared triangle metrics and hit testing");
ok(/id:\s*barGlassBody/.test(clipSrc) && /hud-dot-tile\.png/.test(clipSrc) && /Qt\.alpha\(pillBox\.clipBaseFill,\s*0\.64\)/.test(clipSrc), "WorkspaceClip renders Bar mode with palette-tinted transparent dotted smoked glass");
ok(/id:\s*barGlassContextArea/.test(clipSrc) && /toggleAnchorMenuAt/.test(clipSrc), "WorkspaceClip opens Clip menu at cursor when right-clicking empty Bar smoked glass");
ok(!/id:\s*anchorFrame[\s\S]{0,1800}hudDotTile/.test(clipSrc), "WorkspaceClip keeps square Anchor clean without Bar micro-dot overlay");
ok(/localWindowEdgeInsets/.test(clipSrc) && /compositorWindowInsets/.test(clipSrc) && /general\.gaps_out/.test(clipSrc), "WorkspaceClip aligns Clip & Bar mode to Hyprland tiled window edges with LayerShell inset compensation");
ok(/windowOffsetX:\s*clipWin\.compInsets\.left/.test(clipSrc) && /windowOffsetY:\s*clipWin\.compInsets\.top/.test(clipSrc), "WorkspaceClip exposes compositor window offsets for BarTip and EditStage");
ok(/clipWin\.edgeLen - clipWin\.wallMinPad - clipWin\.wallMaxPad/.test(clipSrc) && /return Math\.round\(clipWin\.wallMinPad\)/.test(clipSrc), "WorkspaceClip Bar mode aligns top with upper window edge and cuts bottom off at lower window edge");
ok(/anchorHoverFill:\s*Qt\.tint\(pillBox\.clipBaseFill/.test(clipSrc) && !/anchorFillCol:[\s\S]{0,120}Qt\.rgba\(mt\.accentCyan/.test(clipSrc), "WorkspaceClip uses opaque palette-derived Qt.tint hover highlight instead of obsidian or translucent anchor fill");
ok(/readonly property color clipBaseFill:/.test(clipSrc) && /mt\.pal\.wallDark/.test(clipSrc) && /mt\.colBorder/.test(clipSrc), "WorkspaceClip derives base and anchor fill from a darker tone of the active theme palette");
ok(/LauncherBarService\.ownershipRev/.test(clipSrc) && /LauncherBarService\.ownsRunningClass\(cls\)/.test(clipSrc) && /LauncherBarService\.ownsWindowAddress\(t\.address\)/.test(clipSrc), "WorkspaceClip excludes running apps owned by or launched from an active Launcher");
ok(/function liveAxisCoord\(/.test(clipSrc) && /id:\s*anchorMask/.test(clipSrc) && /scheduleAnchorPointerResync\(/.test(clipSrc) && /id:\s*anchorCursorProc/.test(clipSrc), "WorkspaceClip keeps Anchor Strip stationary across workspace resizes and resyncs Wayland pointer hover on workspace step");
ok(/id:\s*anchorFrameShape[\s\S]{0,600}fillColor:\s*anchorStrip\.anchorFillCol/.test(clipSrc) && !/anchorFillCol\.b,\s*0\.45/.test(clipSrc), "WorkspaceClip keeps square Anchor solid/opaque in Clear mode");
ok(/if \(centerHot\)/.test(clipSrc), "WorkspaceClip draws inner cyan highlight rim on anchor center hover");
ok(/win\.windowOffsetX !== undefined && win\.windowOffsetY !== undefined/.test(barTipSrc), "BarTip accounts for host PanelWindow compositor origin offsets");
ok(/Math\.abs\(px - root\.lastMoveX\) >= 1 \|\| Math\.abs\(py - root\.lastMoveY\) >= 1/.test(barTipSrc), "BarTip filters stationary synthetic pointer events to prevent tooltip blink loops");
ok(/anchorFrameShape/.test(clipSrc) && /Shape\.CurveRenderer/.test(clipSrc) && /readonly property real anchorCut:\s*mt\.edgy\s*\?/.test(clipSrc), "WorkspaceClip retains cyberpunk 45-degree cut corners via CurveRenderer in all styles including Bar mode");
ok(/PinnedAppsService\.dockPinned/.test(clipSrc) && /Hyprland\.refreshMonitors\(\)/.test(clipSrc) && /scheduleReservedRefresh/.test(clipSrc), "WorkspaceClip refreshes Hyprland monitor reserved insets when Dock pin or Bar/Dock layout changes");
ok(/cyanCol/.test(clipSrc) && /magCol/.test(clipSrc) && /magHot/.test(clipSrc) && /clickFlashTimer/.test(clipSrc), "WorkspaceClip styles Next/Prev triangles with cyan outline, dim->bright magenta hover, and cyan click flash");
ok(/idleFadeTimer/.test(clipSrc) && /idleFadeTransparency/.test(clipSrc) && /duration:\s*clipWin\.idleFaded\s*\?\s*420\s*:\s*0/.test(clipSrc) && /layer\.enabled:\s*pillBox\.opacity\s*<\s*0\.999/.test(clipSrc), "WorkspaceClip supports Never-hide hover fade with unified layer compositing and instant unfade");
ok(/edgeRevealTimer/.test(clipSrc) && /hideDelayMs/.test(clipSrc) && /hideHoverDelayMs/.test(clipSrc), "WorkspaceClip uses configurable Smart Hide hover-appear and hide delays");
ok(/stepWorkspaceFor\(clipWin\.screen,\s*clipWin\.hyprMonitor,\s*1,\s*true\)/.test(clipSrc), "WorkspaceClip disables cursor warp when stepping workspaces");
ok(/saveWorkspaceFor/.test(clipSrc) && /restoreWorkspaceFor/.test(clipSrc), "WorkspaceClip wires Save/Restore Workspace");
ok(/springBackAnim/.test(clipSrc) && /shouldBreakLoose/.test(clipSrc) && /detectCornerSnap/.test(clipSrc), "WorkspaceClip supports break-loose, corner snap & spring-back");
ok(!/dragRemoveReady/.test(clipSrc) && !/actionSlot/.test(clipSrc), "WorkspaceClip omits Launcher +/-/X/drag-app features");
ok(/WlrLayershell\.layer:\s*WlrLayer\.Top/.test(clipSrc), "WorkspaceClip stays on Top layer across all hiding modes");
ok(/Save Workspace/.test(menuSrc) && /Restore Workspace/.test(menuSrc), "ClipAnchorMenu exposes Save & Restore Workspace");
ok(/Hide All/.test(menuSrc) && /Show All/.test(menuSrc) && /hideAllRequested/.test(menuSrc) && /showAllRequested/.test(menuSrc), "ClipAnchorMenu exposes Hide All & Show All actions");
ok(/hideAllOnWorkspaces/.test(clipSrc) && /showAllOnWorkspaces/.test(clipSrc) && /scopedWorkspaceIds/.test(clipSrc), "WorkspaceClip wires Hide All & Show All via DockService on scoped workspaces");
ok(/CLIP · WORKSPACE "\s*\+\s*root\.workspaceNumber[\s\S]{0,80}" · "\s*\+\s*root\.screenName/.test(menuSrc), "ClipAnchorMenu header displays CLIP · WORKSPACE # · MONITOR-ID");
ok(/Never hide/.test(menuSrc) && !/Always on top/.test(menuSrc), "ClipAnchorMenu labels off mode as Never hide and removes redundant Always on top toggle");
ok(/Fade enabled/.test(menuSrc) && /Fade delay/.test(menuSrc) && /Final transparency/.test(menuSrc) && /SliderRow/.test(menuSrc), "ClipAnchorMenu exposes Never-hide Fade enabled toggle, Fade delay, and Transparency slider");
ok(/Auto recreate on first create/.test(menuSrc) && /Hover appear/.test(menuSrc) && /Hide delay/.test(menuSrc), "ClipAnchorMenu exposes auto-recreate and Smart Hide timing controls");
ok(/EditClipBoard/.test(traySrc) && /label:\s*"CLIP"/.test(traySrc), "EditTray adds dedicated CLIP tab");
ok(/CornerPickKey/.test(boardSrc) && /workspaces\.autoRecreate/.test(boardSrc), "EditClipBoard provides visual corner picker and auto-recreate toggle");
ok(/property bool removable:\s*true/.test(chromeSrc) && /property bool snapToGrid:\s*true/.test(chromeSrc), "EditChrome supports removable & snapToGrid flags");
ok(/id\.indexOf\("clip:"\) === 0/.test(editSrc), "EditMode recognizes clip:<screen> targets");
ok(/ClipService\.hidesDockAutoSlots/.test(dockSrc), "Dock suppresses unpinned autoSlots when Clip owns open apps");
ok(/function stepWorkspaceFor\(/.test(wsSrc) && /function saveWorkspaceFor\(/.test(wsSrc) && /function restoreWorkspaceFor\(/.test(wsSrc) && /function dispatchBatch\(/.test(wsSrc) && /cursor:no_warps/.test(wsSrc), "WorkspaceSyncService exposes monitor-targeted step/save/restore and atomic no-warp dispatch");
ok(/title:\s*"Workspace Clip"/.test(pageSrc) && /Hover appear delay/.test(pageSrc) && /Delay before hide/.test(pageSrc) && /Fade enabled/.test(pageSrc) && /Fade delay/.test(pageSrc) && /Final transparency/.test(pageSrc) && /workspaces\.autoRecreate/.test(pageSrc), "SettingsPageDesktop exposes Workspace Clip, Smart Hide timing, Never-hide fade & auto-recreate");
ok(/import qs\.modules\.sekai\.clip/.test(shellSrc) && /WorkspaceClip\s*\{\}/.test(shellSrc) && /target:\s*"clip"/.test(shellSrc), "shell.qml wires WorkspaceClip per monitor and clip IPC");

console.log(`clip_unit: ${n} checks passed`);
