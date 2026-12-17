// Window corners setting (Round / Cut / Cyberpunk Cut):
// verifies HyprlandSettings 3-way tracking/mapping, Settings Quick -> Look &
// Hyprland -> Gaps & borders UI wiring, GLSL asymmetric corner shaders,
// hyprland-settings.sh persistence, and native plugin build check.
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
const pluginSrc = read("scripts/hyprland/cyberpunk-corners/main.cpp");
const roundingShader = read("scripts/hyprland/cyberpunk-corners/shaders/rounding.glsl");
const surfaceShader = read("scripts/hyprland/cyberpunk-corners/shaders/surface.frag");
const extShader = read("scripts/hyprland/cyberpunk-corners/shaders/ext.frag");
const borderShader = read("scripts/hyprland/cyberpunk-corners/shaders/border.glsl");
const shadowShader = read("scripts/hyprland/cyberpunk-corners/shaders/shadow.glsl");
const glowShader = read("scripts/hyprland/cyberpunk-corners/shaders/inner_glow.glsl");
const scriptPath = path.join(top, "scripts/hyprland/hyprland-settings.sh");
const cornersScript = path.join(top, "scripts/hyprland/cyberpunk-corners.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

// ---- 1. Pure 3-way mapping logic ----
const cornerStyleFor = (asym, p) => (asym ? "cyberpunk" : (Number(p) <= 1.25 ? "cut" : "round"));
ok(cornerStyleFor(false, 2.5) === "round", "asym=false, power=2.5 maps to round");
ok(cornerStyleFor(false, 2.0) === "round", "asym=false, power=2.0 maps to round");
ok(cornerStyleFor(false, 1.0) === "cut", "asym=false, power=1.0 maps to cut");
ok(cornerStyleFor(false, 1.2) === "cut", "asym=false, power<=1.25 maps to cut");
ok(cornerStyleFor(true, 1.0) === "cyberpunk", "asym=true, power=1.0 maps to cyberpunk");
ok(cornerStyleFor(true, 2.5) === "cyberpunk", "asym=true always resolves to cyberpunk");

// ---- 2. HyprlandSettings.qml wiring ----
ok(/"decoration\.rounding_power"/.test(hsSrc), "HyprlandSettings reads decoration.rounding_power");
ok(/"decoration\.corner_asymmetric"/.test(hsSrc), "HyprlandSettings reads decoration.corner_asymmetric");
ok(/readonly property string windowCornerStyle:[\s\S]{0,160}decoration\.corner_asymmetric[\s\S]{0,80}"cyberpunk"/.test(hsSrc),
    "HyprlandSettings resolves windowCornerStyle across round/cut/cyberpunk");
ok(/if \(style === "cyberpunk"\)[\s\S]{0,220}decoration\.corner_asymmetric",\s*"bool",\s*true/.test(hsSrc),
    "setWindowCornerStyle enables asymmetric shader plugin + power 1.0 for cyberpunk");
ok(/else if \(style === "cut"\)[\s\S]{0,220}decoration\.corner_asymmetric",\s*"bool",\s*false[\s\S]{0,120}"1\.0"/.test(hsSrc),
    "setWindowCornerStyle disables asymmetric plugin + sets power 1.0 for cut");
ok(/decoration\.rounding_power",\s*"float",\s*"2\.5"/.test(hsSrc),
    "setWindowCornerStyle restores power 2.5 for round");

// ---- 3. Settings UI wiring ----
const lookIdx = quickSrc.indexOf('title: "Look"');
const shellIdx = quickSrc.indexOf('title: "Shell"');
ok(lookIdx >= 0 && shellIdx > lookIdx, "SettingsPageQuick has Look card");
const lookBlock = quickSrc.slice(lookIdx, shellIdx);
ok(/label:\s*"Window corners"/.test(lookBlock), "Quick -> Look includes Window corners SettingChoice");
ok(/current:\s*HyprlandSettings\.windowCornerStyle/.test(lookBlock), "Quick -> Look binds current to HyprlandSettings.windowCornerStyle");
ok(/id:\s*"round"[\s\S]{0,40}label:\s*"Round"/.test(lookBlock), "Quick -> Look offers Round option");
ok(/id:\s*"cut"[\s\S]{0,40}label:\s*"Cut"/.test(lookBlock), "Quick -> Look renames 4-corner cut option to Cut");
ok(/id:\s*"cyberpunk"[\s\S]{0,50}label:\s*"Cyberpunk Cut"/.test(lookBlock), "Quick -> Look offers new Cyberpunk Cut option");
ok(/onPicked:\s*id => HyprlandSettings\.setWindowCornerStyle\(id\)/.test(lookBlock), "Quick -> Look calls setWindowCornerStyle on pick");
ok(/visible:\s*!NiriWorkspaces\.running/.test(lookBlock), "Quick -> Look hides Hyprland-only Window corners on Niri");

const gapsIdx = hyprSrc.indexOf('title: "Gaps & borders"');
const winsIdx = hyprSrc.indexOf('title: "Windows"');
ok(gapsIdx >= 0 && winsIdx > gapsIdx, "SettingsPageHyprland has Gaps & borders card");
const gapsBlock = hyprSrc.slice(gapsIdx, winsIdx);
ok(/label:\s*"Window corners"/.test(gapsBlock) && /id:\s*"cut"[\s\S]{0,40}label:\s*"Cut"/.test(gapsBlock) && /id:\s*"cyberpunk"[\s\S]{0,50}label:\s*"Cyberpunk Cut"/.test(gapsBlock),
    "Hyprland -> Gaps & borders mirrors all three Window corners options");
ok(/windowCornerStyle === "cut" \|\| HyprlandSettings\.windowCornerStyle === "cyberpunk"/.test(gapsBlock),
    "Hyprland -> Gaps & borders uses Corner cut size label for both Cut and Cyberpunk Cut");

// ---- 4. Native shader plugin & asymmetric GLSL shaders ----
ok(/g_pHyprRenderer->reloadShaders\(shaderDir\)/.test(pluginSrc) && /g_pHyprRenderer->reloadShaders\(""\)/.test(pluginSrc),
    "cyberpunk-corners plugin reloads custom shader dir on init and restores built-ins on exit");
ok(/__hyprland_api_get_hash\(\)/.test(pluginSrc) && /__hyprland_api_get_client_hash\(\)/.test(pluginSrc),
    "cyberpunk-corners plugin verifies Hyprland ABI hash before loading");
ok(/vec4 roundingAsymmetric\(/.test(roundingShader) && /dFdx\(texcoord\.x\)/.test(roundingShader) && /if \(signProd > 0\.0\)/.test(roundingShader),
    "rounding.glsl implements rotation-invariant asymmetric rounding skipping TL/BR corners");
ok((surfaceShader.match(/roundingAsymmetric\(/g) || []).length === 2,
    "surface.frag calls roundingAsymmetric for both primary and mirror outputs");
ok(/roundingAsymmetric\(/.test(extShader), "ext.frag calls roundingAsymmetric for external textures");
ok(/\(v_texcoord\.x - 0\.5\) \* \(v_texcoord\.y - 0\.5\) <= 0\.0/.test(borderShader),
    "border.glsl gates corner cuts to TR/BL so TL/BR render sharp 90-degree borders");
ok(/pixCoord\.x < innerTL\.x && pixCoord\.y < innerTL\.y/.test(shadowShader) && /pixCoord\[0\] < range && pixCoord\[1\] < range/.test(shadowShader),
    "shadow.glsl renders sharp 90-degree shadow corners on TL/BR and 45-degree cuts on TR/BL");
ok(/float effRadius = \(rel\.x \* rel\.y > 0\.0\) \? 0\.0 : radius;/.test(glowShader),
    "inner_glow.glsl uses radius 0 on TL/BR corners");

// ---- 5. hyprland-settings.sh persistence & plugin build check ----
const tmpCfg = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-corners-"));
const tmpData = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-corners-data-"));
try {
    // Isolate from live hyprctl by pointing PATH to a minimal directory without hyprctl
    const noHyprBin = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-nohypr-"));
    for (const cmd of ["sh", "mkdir", "grep", "mktemp", "chmod", "mv", "rm", "cp", "cat", "sed", "head", "cut", "tr", "dirname", "sha256sum"]) {
        const srcBin = "/usr/bin/" + cmd;
        if (fs.existsSync(srcBin))
            fs.symlinkSync(srcBin, path.join(noHyprBin, cmd));
    }
    const env = Object.assign({}, process.env, {
        XDG_CONFIG_HOME: tmpCfg,
        XDG_DATA_HOME: tmpData,
        PATH: noHyprBin
    });

    execFileSync("sh", [scriptPath, "set", "decoration.rounding_power", "float", "1.0"], { env });
    execFileSync("sh", [scriptPath, "set", "decoration.corner_asymmetric", "bool", "true"], { env });
    const out1 = fs.readFileSync(path.join(tmpCfg, "hypr", "sekaipop_overrides.lua"), "utf8");
    ok(/hl\.config\(\{ \["decoration"\] = \{ \["rounding_power"\] = 1\.0 \} \}\) -- sekaipop:hypr:decoration\.rounding_power/.test(out1),
        "hyprland-settings.sh writes 1.0 Lua override for decoration.rounding_power");
    ok(/pcall\(hl\.plugin\.load, \[==\[.*cyberpunk-corners\.so\]==\]\) -- sekaipop:hypr:decoration\.corner_asymmetric/.test(out1),
        "hyprland-settings.sh persists pcall(hl.plugin.load, ...) for decoration.corner_asymmetric");

    execFileSync("sh", [scriptPath, "set", "decoration.corner_asymmetric", "bool", "false"], { env });
    execFileSync("sh", [scriptPath, "set", "decoration.rounding_power", "float", "2.5"], { env });
    const out2 = fs.readFileSync(path.join(tmpCfg, "hypr", "sekaipop_overrides.lua"), "utf8");
    ok(!/decoration\.corner_asymmetric/.test(out2), "disabling asymmetric corners drops plugin load line cleanly");
    ok(/hl\.config\(\{ \["decoration"\] = \{ \["rounding_power"\] = 2\.5 \} \}\) -- sekaipop:hypr:decoration\.rounding_power/.test(out2),
        "hyprland-settings.sh replaces override cleanly with 2.5 when switching back to round");

    // Verify plugin compilation when g++ and hyprland headers are available
    let hasToolchain = false;
    try {
        execFileSync("pkg-config", ["--exists", "hyprland"]);
        execFileSync("g++", ["--version"], { stdio: "ignore" });
        hasToolchain = true;
    } catch (_) {}
    if (hasToolchain) {
        const builtPath = execFileSync("sh", [cornersScript, "ensure-built"], {
            env: Object.assign({}, process.env, { XDG_DATA_HOME: tmpData }),
            encoding: "utf8"
        }).trim();
        ok(fs.existsSync(builtPath), "cyberpunk-corners.sh compiles cyberpunk-corners.so cleanly");
        ok(fs.existsSync(path.join(tmpData, "sekaipop", "hypr-shaders", "cyberpunk-cut", "border.glsl")),
            "cyberpunk-corners.sh syncs GLSL shaders into XDG_DATA_HOME");
    }

    fs.rmSync(noHyprBin, { recursive: true, force: true });
} finally {
    fs.rmSync(tmpCfg, { recursive: true, force: true });
    fs.rmSync(tmpData, { recursive: true, force: true });
}

console.log(`window-corners: ${n} checks passed`);
