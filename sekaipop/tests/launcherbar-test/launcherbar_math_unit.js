// Pure-JS unit tests for modules/common/functions/LauncherBarMath.js
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");

const mathPath = path.join(__dirname, "..", "..", "modules", "common", "functions", "LauncherBarMath.js");
const src = fs.readFileSync(mathPath, "utf8").replace(".pragma library", "");
const names = [
    "POSITIONS", "ORIENTATIONS", "STYLES", "HIDE_MODES",
    "MIN_ICON_SIZE", "MAX_ICON_SIZE", "DEFAULT_ICON_SIZE",
    "MIN_HOVER_DELAY_MS", "MAX_HOVER_DELAY_MS", "DEFAULT_HOVER_DELAY_MS",
    "MIN_SHRINK_HOVER_MS", "MAX_SHRINK_HOVER_MS", "DEFAULT_SHRINK_HOVER_MS",
    "MIN_SHRINK_STAY_MS", "MAX_SHRINK_STAY_MS", "DEFAULT_SHRINK_STAY_MS",
    "clamp", "num", "pick", "newId",
    "isEdgeVertical", "defaultOrientation", "isVertical", "isAnchorAtEnd", "anchorThickness",
    "normalizeApp", "defaults", "normalize", "migrateState",
    "nearestEdge", "clampEdgeOffset", "checkCornerTurn", "pickNewPlacement",
    "normClassKey", "classTokens", "appTokens", "matchesApp"
];
const LBM = new Function(src + "; return {" + names.map(n => n + ":" + n).join(",") + "};")();

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.deepStrictEqual(a, b, msg); n++; };

// 1. Anchor strip thickness is 1/3 of bar thickness (with 12px floor)
eq(LBM.anchorThickness(60), 20, "60px bar -> 20px anchor strip");
eq(LBM.anchorThickness(74), 25, "74px bar -> 25px anchor strip");
eq(LBM.anchorThickness(90), 30, "90px bar -> 30px anchor strip");
eq(LBM.anchorThickness(24), 12, "small bar respects 12px minimum floor");

// 2. Orientation & alignment helpers
ok(LBM.isEdgeVertical("left") && LBM.isEdgeVertical("right"), "left/right are vertical edges");
ok(!LBM.isEdgeVertical("top") && !LBM.isEdgeVertical("bottom"), "top/bottom are horizontal edges");
eq(LBM.defaultOrientation("left"), "horizontal", "left defaults to horizontal (grows outward into screen)");
eq(LBM.defaultOrientation("right"), "horizontal", "right defaults to horizontal (grows outward into screen)");
eq(LBM.defaultOrientation("top"), "vertical", "top defaults to vertical (grows outward into screen)");
eq(LBM.defaultOrientation("bottom"), "vertical", "bottom defaults to vertical (grows outward into screen)");
ok(!LBM.isVertical("left") && !LBM.isVertical("right"), "left/right default to horizontal");
ok(LBM.isVertical("top") && LBM.isVertical("bottom"), "top/bottom default to vertical");
ok(LBM.isVertical("left", "vertical"), "explicit vertical overrides left");
ok(!LBM.isVertical("top", "horizontal"), "explicit horizontal overrides top");
ok(LBM.isAnchorAtEnd("right", "horizontal"), "right+horizontal places anchor at far (right) end");
ok(LBM.isAnchorAtEnd("bottom", "vertical"), "bottom+vertical places anchor at far (bottom) end");
ok(!LBM.isAnchorAtEnd("left", "horizontal"), "left+horizontal keeps anchor at left end");
ok(!LBM.isAnchorAtEnd("top", "vertical"), "top+vertical keeps anchor at top end");
ok(!LBM.isAnchorAtEnd("left", "vertical", false), "left+vertical grow down keeps anchor at top");
ok(LBM.isAnchorAtEnd("left", "vertical", true), "left+vertical grow up flips anchor to bottom");
ok(!LBM.isAnchorAtEnd("top", "horizontal", false), "top+horizontal grow right keeps anchor at left");
ok(LBM.isAnchorAtEnd("top", "horizontal", true), "top+horizontal grow left flips anchor to right");

// 3. normalize() bounds & legacy reserve mapping
const norm = LBM.normalize({
    id: "lb1",
    position: "bogus",
    iconSize: 200,
    addHoverDelayMs: 50,
    hideMode: "reserve",
    locked: true,
    alwaysOnTop: false,
    apps: [
        { id: "kitty", name: "Kitty", icon: "kitty" },
        { id: "KITTY", name: "Kitty Dup", icon: "kitty" },
        { id: "firefox", name: "Firefox", icon: "firefox", wmClass: "org.mozilla.firefox" }
    ]
});
eq(norm.position, "left", "invalid position falls back to left");
eq(norm.orientation, "horizontal", "missing orientation defaults to outward edge orientation");
eq(norm.growReverse, false, "growReverse defaults to false");
const normOverride = LBM.normalize({ id: "lb2", position: "left", orientation: "vertical", growReverse: true });
eq(normOverride.orientation, "vertical", "explicit parallel orientation preserved");
eq(normOverride.growReverse, true, "growReverse=true preserved");
const normTopDefault = LBM.normalize({ id: "lb3", position: "top" });
eq(normTopDefault.orientation, "vertical", "top position without orientation defaults to vertical");
eq(norm.iconSize, LBM.MAX_ICON_SIZE, "iconSize clamped to MAX");
eq(norm.addHoverDelayMs, LBM.MIN_HOVER_DELAY_MS, "addHoverDelayMs clamped to MIN");
eq(norm.hideMode, "off", "legacy hideMode='reserve' maps to hideMode='off'");
eq(norm.reserveSpace, true, "legacy hideMode='reserve' sets reserveSpace=true");
eq(norm.locked, true, "locked preserved");
eq(norm.collapsed, false, "collapsed defaults to false");
eq(norm.autoShrink, false, "autoShrink defaults to false");
eq(norm.shrinkHoverOpen, false, "shrinkHoverOpen defaults to false");
eq(norm.shrinkHoverDelayMs, 0, "shrinkHoverDelayMs defaults to 0 (instant when hover-to-open is on)");
eq(norm.shrinkStayMs, LBM.DEFAULT_SHRINK_STAY_MS, "shrinkStayMs defaults to 2000ms");
const normShrink = LBM.normalize({
    id: "lb4", locked: true, collapsed: true, autoShrink: true,
    shrinkHoverOpen: true, shrinkHoverDelayMs: -100, shrinkStayMs: 100
});
eq(normShrink.collapsed, true, "collapsed preserved when locked");
eq(normShrink.autoShrink, true, "autoShrink preserved");
eq(normShrink.shrinkHoverOpen, true, "shrinkHoverOpen preserved");
eq(normShrink.shrinkHoverDelayMs, LBM.MIN_SHRINK_HOVER_MS, "shrinkHoverDelayMs clamped to 0");
eq(normShrink.shrinkStayMs, LBM.MIN_SHRINK_STAY_MS, "shrinkStayMs clamped to MIN_SHRINK_STAY_MS");
const normUnlockedCollapse = LBM.normalize({ id: "lb5", locked: false, collapsed: true });
eq(normUnlockedCollapse.collapsed, false, "unlocked launcher cannot be collapsed");
eq(norm.alwaysOnTop, false, "alwaysOnTop=false preserved");
eq(norm.apps.length, 2, "duplicate apps deduplicated case-insensitively");
eq(norm.apps[1].wmClass, "org.mozilla.firefox", "wmClass preserved");

// 4. migrateState(): v1 -> v2 migration
const migrated = LBM.migrateState({
    x: -1, y: -1, scale: 1.25, screen: "DP-1", shown: true,
    apps: [{ id: "kitty", name: "Kitty", icon: "kitty", exec: "kitty" }]
}, { position: "right", style: "capsule", hideMode: "auto", iconSize: 42 });
eq(migrated.version, 2, "migrated state is version 2");
eq(migrated.shown, true, "migrated shown preserved");
eq(migrated.items.length, 1, "legacy single launcher becomes 1 item");
eq(migrated.items[0].position, "right", "migrated position uses fallback setting");
eq(migrated.items[0].style, "capsule", "migrated style uses fallback setting");
eq(migrated.items[0].hideMode, "auto", "migrated hideMode uses fallback setting");
eq(migrated.items[0].iconSize, 42, "migrated iconSize uses fallback setting");
eq(migrated.items[0].apps.length, 1, "migrated apps preserved");

// v2 pass-through with multiple launchers
const v2 = LBM.migrateState({
    version: 2,
    shown: true,
    items: [
        { id: "a", position: "left", apps: [] },
        { id: "b", position: "top", locked: true, addHoverDelayMs: 2500, apps: [] },
        { id: "a", position: "bottom", apps: [] }
    ]
});
eq(v2.items.length, 2, "v2 deduplicates launcher ids");
eq(v2.items[1].position, "top", "second launcher keeps position");
eq(v2.items[1].addHoverDelayMs, 2500, "second launcher keeps addHoverDelayMs");

// 5. nearestEdge() & clampEdgeOffset()
eq(LBM.nearestEdge(40, 500, 1920, 1080), { position: "left", orientation: "horizontal", edgeOffset: 500 }, "near left edge");
eq(LBM.nearestEdge(1880, 320, 1920, 1080), { position: "right", orientation: "horizontal", edgeOffset: 320 }, "near right edge");
eq(LBM.nearestEdge(900, 30, 1920, 1080), { position: "top", orientation: "vertical", edgeOffset: 900 }, "near top edge");
eq(LBM.nearestEdge(640, 1050, 1920, 1080), { position: "bottom", orientation: "vertical", edgeOffset: 640 }, "near bottom edge");
eq(LBM.clampEdgeOffset(-1, 200, 1000), 400, "negative offset centers along edge");
eq(LBM.clampEdgeOffset(950, 200, 1000), 800, "offset clamped to edgeLen - pillLen");
eq(LBM.clampEdgeOffset(-50, 200, 1000), 400, "any negative offset centers");

// 5b. checkCornerTurn(): preserves orientation & prevents growing off-screen
// Right + Vertical dragged to top-right corner and pulled left -> snaps to Top + Vertical (grows down)
const turnRVTop = LBM.checkCornerTurn("right", "vertical", true, 1838, 10, 74, 200, 1920, 1080, -40, 0);
ok(turnRVTop !== null, "right+vertical at top-right pulling left snaps to top");
eq(turnRVTop.position, "top", "snapped to top edge");
eq(turnRVTop.orientation, "vertical", "orientation preserved as vertical");
eq(turnRVTop.growReverse, false, "top+vertical anchors at top edge and grows down into desktop");

// Right + Horizontal dragged to top-right corner and pulled left -> snaps to Top + Horizontal (grows left)
const turnRHTop = LBM.checkCornerTurn("right", "horizontal", false, 1712, 10, 200, 74, 1920, 1080, -40, 0);
ok(turnRHTop !== null, "right+horizontal at top-right pulling left snaps to top");
eq(turnRHTop.position, "top", "snapped to top edge");
eq(turnRHTop.orientation, "horizontal", "orientation preserved as horizontal");
eq(turnRHTop.growReverse, true, "top+horizontal entering from right corner reverses growth to grow left");

// Bottom + Vertical dragged to bottom-right corner and pulled up -> snaps to Right + Vertical (grows up)
const turnBVRight = LBM.checkCornerTurn("bottom", "vertical", false, 1840, 872, 74, 200, 1920, 1080, 0, -40);
ok(turnBVRight !== null, "bottom+vertical at bottom-right pulling up snaps to right");
eq(turnBVRight.position, "right", "snapped to right edge");
eq(turnBVRight.orientation, "vertical", "orientation preserved as vertical");
eq(turnBVRight.growReverse, true, "right+vertical entering from bottom corner reverses growth to grow up");

// Mid-edge pull does NOT trigger corner turn
eq(LBM.checkCornerTurn("right", "vertical", false, 1838, 400, 74, 200, 1920, 1080, -60, 0), null, "mid-edge inward pull does not snap");

// 6. pickNewPlacement() avoids occupied edges first
eq(LBM.pickNewPlacement([], "DP-1").position, "left", "first launcher defaults to left");
eq(LBM.pickNewPlacement([{ screen: "DP-1", position: "left" }], "DP-1").position, "right", "second picks right");
eq(LBM.pickNewPlacement([
    { screen: "DP-1", position: "left" },
    { screen: "DP-1", position: "right" }
], "DP-1").position, "top", "third picks top");

// 7. matchesApp() handles exact, reverse-domain, wmClass, and heuristic desktopId
const ff = { id: "org.mozilla.firefox", name: "Firefox", icon: "firefox", exec: "firefox", wmClass: "" };
ok(LBM.matchesApp("firefox", ff), "matches reverse-domain tail 'firefox'");
ok(LBM.matchesApp("org.mozilla.firefox", ff), "matches full reverse-domain id");
ok(!LBM.matchesApp("kitty", ff), "does not match unrelated class");

const vs = { id: "code", name: "Visual Studio Code", icon: "code", exec: "code", wmClass: "code-url-handler" };
ok(LBM.matchesApp("code-url-handler", vs), "matches explicit wmClass");
ok(LBM.matchesApp("Code", vs), "matches case-insensitive id");
ok(LBM.matchesApp("unknown-class", vs, "code.desktop"), "matches via heuristic desktopId");

console.log("launcherbar_math_unit: all " + n + " checks passed");
