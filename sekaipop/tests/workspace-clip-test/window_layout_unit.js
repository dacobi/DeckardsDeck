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

console.log(`window_layout_unit: ${n} checks passed`);
