// Pure-JS unit tests for modules/common/functions/WindowLayoutMath.js
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");

const mathPath = path.join(__dirname, "..", "..", "modules", "common", "functions", "WindowLayoutMath.js");
const src = fs.readFileSync(mathPath, "utf8").replace(".pragma library", "");
const names = ["hexAddr", "bareAddr", "buildBspTree", "firstLeaf", "buildRestoreBatch"];
const WLM = new Function(src + "; return {" + names.map(k => k + ":" + k).join(",") + "};")();

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.deepStrictEqual(a, b, msg); n++; };

// 1. Address normalization
eq(WLM.hexAddr("abc123"), "0xabc123", "hexAddr adds 0x prefix");
eq(WLM.hexAddr("0xabc123"), "0xabc123", "hexAddr preserves 0x prefix");
eq(WLM.bareAddr("0xabc123"), "abc123", "bareAddr strips 0x prefix");

// 2. Single tiled window -> leaf node
const single = [{ address: "0x1", at: [10, 50], size: [1900, 1020] }];
const t1 = WLM.buildBspTree(single);
eq(t1.type, "leaf", "single window builds leaf");
eq(t1.client.address, "0x1", "leaf holds client");

// 3. Asymmetric 3-window layout: wide left (65%) + two stacked right (35%)
const three = [
    { address: "0xA", at: [0, 0], size: [1240, 1080] },
    { address: "0xB", at: [1250, 0], size: [670, 535] },
    { address: "0xC", at: [1250, 545], size: [670, 535] }
];
const t3 = WLM.buildBspTree(three);
eq(t3.type, "split", "3-window layout root is a split");
eq(t3.axis, "vertical", "root separates left from stacked right vertically");
ok(Math.abs(t3.ratio - 1.30) < 0.05, "root splitratio reflects ~65/35 width split");
eq(t3.first.type, "leaf", "left side is a single leaf");
eq(t3.first.client.address, "0xA", "left leaf is 0xA");
eq(t3.second.type, "split", "right side subdivides");
eq(t3.second.axis, "horizontal", "right side splits horizontally top/bottom");
eq(t3.second.first.client.address, "0xB", "right-top is 0xB");
eq(t3.second.second.client.address, "0xC", "right-bottom is 0xC");

// 4. Restore batch emits preselects, splitratio before subdividing, floating geom, fullscreen, and focus
const plan = WLM.buildRestoreBatch(
    11,
    three,
    [{ address: "0xEXTRA" }],
    [{ address: "0xFLT", at: [300, 200], size: [800, 600], fullscreen: 0 }],
    "0xB"
);
eq(plan.lua.length, plan.classic.length, "lua and classic command counts match");
ok(plan.classic[0] === "movetoworkspacesilent 11,address:0xA", "moves root leaf 0xA first");
ok(plan.classic.includes("layoutmsg preselect r"), "emits preselect r for vertical split");
ok(plan.classic.some(c => /^layoutmsg splitratio 1\.3\d exact$/.test(c)), "emits exact splitratio for asymmetric split");
ok(plan.classic.includes("layoutmsg preselect d"), "emits preselect d for horizontal split");
ok(plan.classic.includes("movetoworkspacesilent 11,address:0xEXTRA"), "restores extra previously minimized tiled window");
ok(plan.classic.includes("resizewindowpixel exact 800 600,address:0xFLT"), "restores floating window size");
ok(plan.classic.includes("movewindowpixel exact 300 200,address:0xFLT"), "restores floating window position");
ok(plan.lua.some(c => c.includes("hl.dsp.layout(\"preselect r\")")), "emits Lua preselect r");
ok(plan.lua.some(c => c.includes("hl.dsp.window.resize({ x = 800, y = 600")), "emits Lua floating resize");
eq(plan.classic[plan.classic.length - 1], "focuswindow address:0xB", "restores prior focused window last");

// 5. Quad 2x2 grid
const quad = [
    { address: "0x1", at: [0, 0], size: [950, 530] },
    { address: "0x2", at: [970, 0], size: [950, 530] },
    { address: "0x3", at: [0, 550], size: [950, 530] },
    { address: "0x4", at: [970, 550], size: [950, 530] }
];
const plan4 = WLM.buildRestoreBatch(21, quad, [], [], "0x1");
const movedAddrs = plan4.classic.filter(c => c.startsWith("movetoworkspacesilent 21,address:"));
eq(movedAddrs.length, 4, "quad grid moves all 4 tiled windows");
ok(plan4.classic.filter(c => c.startsWith("layoutmsg preselect ")).length === 3, "quad grid emits 3 preselects");

// 6. Regression test for DP-3:21 (herdr on left full-height half + 2 stacked Consoles on right half)
const dp3Ws21 = [
    { address: "0x55826a22fef0", at: [3856, 620], size: [1696, 1364] },  // herdr (left)
    { address: "0x55826a40fd10", at: [5568, 620], size: [1696, 674] },   // Console 1 (top-right)
    { address: "0x55826a343730", at: [5568, 1310], size: [1696, 674] }   // Console 2 (bottom-right)
];
const dp3Tree = WLM.buildBspTree(dp3Ws21);
eq(dp3Tree.type, "split", "DP-3:21 root is a split");
eq(dp3Tree.axis, "vertical", "DP-3:21 root splits left (herdr) from right (stacked Consoles)");
eq(dp3Tree.first.client.address, "0x55826a22fef0", "herdr stays on the left side");
eq(dp3Tree.second.axis, "horizontal", "two Consoles stack vertically on the right");
const dp3Plan = WLM.buildRestoreBatch(21, dp3Ws21, [], [], "0x55826a22fef0");
eq(dp3Plan.classic[0], "movetoworkspacesilent 21,address:0x55826a22fef0", "moves herdr first to anchor left half");
ok(dp3Plan.classic.includes("layoutmsg preselect r"), "places Console 1 to the right of herdr");
ok(dp3Plan.classic.includes("layoutmsg preselect d"), "places Console 2 below Console 1");

// 7. Source assertions for Hyprland 3rd-window rule & Show All rearrange suppression guard
const generalLuaSrc = fs.readFileSync(path.join(__dirname, "..", "..", "..", "hypr", "custom", "general.lua"), "utf8");
const dockSvcSrc = fs.readFileSync(path.join(__dirname, "..", "..", "services", "DockService.qml"), "utf8");
const wsSyncSrc = fs.readFileSync(path.join(__dirname, "..", "..", "services", "WorkspaceSyncService.qml"), "utf8");
ok(/is_already_full_half/.test(generalLuaSrc) && /on_left/.test(generalLuaSrc) && /on_top/.test(generalLuaSrc), "general.lua preserves existing full-height left or full-width top half panes");
ok(/__deckards_suppress_rearrange/.test(generalLuaSrc) && /if #others ~= 2 then return end/.test(generalLuaSrc), "general.lua checks existing 2-window pair at event time and honors restore suppression flag");
ok(/suppressRearrange/.test(wsSyncSrc) && /__deckards_suppress_rearrange/.test(wsSyncSrc), "WorkspaceSyncService.dispatchBatch supports Lua rearrange suppression");
ok(/WorkspaceSyncService\.dispatchBatch\(allLua, allClassic, true, true\)/.test(dockSvcSrc), "DockService.showAllOnWorkspaces suppresses 3rd-window rearrange during restore batch");

console.log(`window_layout_unit: ${n} checks passed`);
