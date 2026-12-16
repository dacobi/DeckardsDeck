// Window corners setting (Round vs. 45° Cyberpunk cut via Hyprland decoration.rounding_power):
// verifies HyprlandSettings tracking/mapping, Settings Quick -> Look & Hyprland -> Gaps & borders
// UI wiring, and hyprland-settings.sh float override formatting.
// Run:  node tests/window-corners-test/window_corners_test.js
const fs = require("fs");
const path = require("path");
const os = require("os");
const assert = require("assert");
const { execFileSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

const hsSrc = read("services/HyprlandSettings.qml");
const quickSrc = read("modules/sekai/settings/SettingsPageQuick.qml");
const hyprSrc = read("modules/sekai/settings/SettingsPageHyprland.qml");
const scriptPath = path.join(top, "scripts/hyprland/hyprland-settings.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

// ---- 1. Pure mapping logic ----
const cornerStyleForPower = p => (Number(p) <= 1.25 ? "cut" : "round");
ok(cornerStyleForPower(1.0) === "cut", "rounding_power 1.0 maps to cut");
ok(cornerStyleForPower(1.2) === "cut", "rounding_power <= 1.25 maps to cut");
ok(cornerStyleForPower(2.0) === "round", "rounding_power 2.0 maps to round");
ok(cornerStyleForPower(2.5) === "round", "rounding_power 2.5 maps to round");
ok(cornerStyleForPower(4.0) === "round", "rounding_power 4.0 maps to round");

// ---- 2. HyprlandSettings.qml wiring ----
ok(/"decoration\.rounding_power"/.test(hsSrc), "HyprlandSettings reads decoration.rounding_power");
ok(/readonly property string windowCornerStyle:/.test(hsSrc), "HyprlandSettings exposes windowCornerStyle");
ok(/function setWindowCornerStyle\(style\)/.test(hsSrc), "HyprlandSettings exposes setWindowCornerStyle()");
ok(/root\.set\("decoration\.rounding_power",\s*"float",\s*cut \? "1\.0" : "2\.5"\)/.test(hsSrc),
    "setWindowCornerStyle writes 1.0 for cut and 2.5 for round");
ok(/if \(root\.num\("decoration\.rounding",\s*0\) <= 0\)[\s\S]{0,80}root\.set\("decoration\.rounding",\s*"int",\s*cut \? 16 : 22\)/.test(hsSrc),
    "setWindowCornerStyle bumps rounding from 0 so chosen corner style is visible");

// ---- 3. Settings UI wiring ----
const lookIdx = quickSrc.indexOf('title: "Look"');
const shellIdx = quickSrc.indexOf('title: "Shell"');
ok(lookIdx >= 0 && shellIdx > lookIdx, "SettingsPageQuick has Look card");
const lookBlock = quickSrc.slice(lookIdx, shellIdx);
ok(/label:\s*"Window corners"/.test(lookBlock), "Quick -> Look includes Window corners SettingChoice");
ok(/current:\s*HyprlandSettings\.windowCornerStyle/.test(lookBlock), "Quick -> Look binds current to HyprlandSettings.windowCornerStyle");
ok(/id:\s*"round"[\s\S]{0,60}label:\s*"Round"/.test(lookBlock), "Quick -> Look offers Round option");
ok(/id:\s*"cut"[\s\S]{0,60}label:\s*"Cyberpunk cut"/.test(lookBlock), "Quick -> Look offers Cyberpunk cut option");
ok(/onPicked:\s*id => HyprlandSettings\.setWindowCornerStyle\(id\)/.test(lookBlock), "Quick -> Look calls setWindowCornerStyle on pick");
ok(/visible:\s*!NiriWorkspaces\.running/.test(lookBlock), "Quick -> Look hides Hyprland-only Window corners on Niri");

const gapsIdx = hyprSrc.indexOf('title: "Gaps & borders"');
const winsIdx = hyprSrc.indexOf('title: "Windows"');
ok(gapsIdx >= 0 && winsIdx > gapsIdx, "SettingsPageHyprland has Gaps & borders card");
const gapsBlock = hyprSrc.slice(gapsIdx, winsIdx);
ok(/label:\s*"Window corners"/.test(gapsBlock) && /HyprlandSettings\.setWindowCornerStyle\(id\)/.test(gapsBlock),
    "Hyprland -> Gaps & borders mirrors Window corners selector");
ok(/HyprlandSettings\.windowCornerStyle === "cut" \? "Corner cut size" : "Corner rounding"/.test(gapsBlock),
    "Hyprland -> Gaps & borders updates slider label for cut vs round corners");

// ---- 4. hyprland-settings.sh float override formatting ----
const tmpCfg = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-corners-"));
try {
    const env = Object.assign({}, process.env, { XDG_CONFIG_HOME: tmpCfg, PATH: "/usr/bin:/bin" });
    execFileSync("sh", [scriptPath, "set", "decoration.rounding_power", "float", "1.0"], { env });
    const out1 = fs.readFileSync(path.join(tmpCfg, "hypr", "sekaipop_overrides.lua"), "utf8");
    ok(/hl\.config\(\{ \["decoration"\] = \{ \["rounding_power"\] = 1\.0 \} \}\) -- sekaipop:hypr:decoration\.rounding_power/.test(out1),
        "hyprland-settings.sh writes 1.0 Lua override for decoration.rounding_power");

    execFileSync("sh", [scriptPath, "set", "decoration.rounding_power", "float", "2.5"], { env });
    const out2 = fs.readFileSync(path.join(tmpCfg, "hypr", "sekaipop_overrides.lua"), "utf8");
    ok(/hl\.config\(\{ \["decoration"\] = \{ \["rounding_power"\] = 2\.5 \} \}\) -- sekaipop:hypr:decoration\.rounding_power/.test(out2),
        "hyprland-settings.sh replaces override cleanly with 2.5 when switching back to round");
    ok(!/1\.0/.test(out2), "previous 1.0 override line is replaced rather than duplicated");
} finally {
    fs.rmSync(tmpCfg, { recursive: true, force: true });
}

console.log(`window-corners: ${n} checks passed`);
