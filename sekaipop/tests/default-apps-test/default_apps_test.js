// Default Apps: verifies scripts/system/default-apps.sh detect/apply against
// isolated temporary Lua and classic Hyprland configs, plus SettingsService,
// DesktopPresetService, DefaultAppsService, and SettingsPageGeneral wiring.
// Run:  node tests/default-apps-test/default_apps_test.js
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { execFileSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const repoRoot = path.join(top, "..");
const script = path.join(top, "scripts/system/default-apps.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

// ---- 1. detect outputs valid JSON with all 5 categories ----
const detectOut = execFileSync("bash", [script, "detect"], { encoding: "utf8" });
const detected = JSON.parse(detectOut);
for (const k of ["terminal", "browser", "fileManager", "codeEditor", "textEditor"]) {
    ok(Array.isArray(detected[k]), "detect returns array for " + k);
}

// ---- 2. apply in Lua config mode (preserves existing overrides, writes sekaipop_apps.lua & block) ----
const tmpLua = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-apps-lua-"));
try {
    const hdir = path.join(tmpLua, "hypr");
    fs.mkdirSync(hdir, { recursive: true });
    fs.writeFileSync(path.join(hdir, "hyprland.lua"), "-- test\n");
    const existingOverrides = "-- sekaipop:keys:begin\n-- sekaipop:keys {}\n-- sekaipop:keys:end\n";
    fs.writeFileSync(path.join(hdir, "sekaipop_overrides.lua"), existingOverrides);

    const env = Object.assign({}, process.env, { XDG_CONFIG_HOME: tmpLua, HYPRLAND_INSTANCE_SIGNATURE: "" });
    execFileSync("bash", [script, "apply", "kitty", "firefox", "nautilus", "code", "gnome-text-editor"], { env });

    const appsLua = fs.readFileSync(path.join(hdir, "sekaipop_apps.lua"), "utf8");
    ok(appsLua.includes("terminal = [==[kitty]==]"), "sekaipop_apps.lua writes terminal");
    ok(appsLua.includes("launch-browser.sh firefox]==]"), "sekaipop_apps.lua wraps browser with launch-browser.sh");
    ok(appsLua.includes("fileManager = [==[nautilus]==]"), "sekaipop_apps.lua writes fileManager");
    ok(appsLua.includes("codeEditor = [==[code]==]"), "sekaipop_apps.lua writes codeEditor");
    ok(appsLua.includes("textEditor = [==[gnome-text-editor]==]"), "sekaipop_apps.lua writes textEditor");

    const ovLua = fs.readFileSync(path.join(hdir, "sekaipop_overrides.lua"), "utf8");
    ok(ovLua.includes("-- sekaipop:keys:begin") && ovLua.includes("-- sekaipop:keys:end"), "preserves existing keys override block");
    ok(ovLua.includes("-- sekaipop:apps:begin") && ovLua.includes("-- sekaipop:apps:end"), "writes apps override block");
    ok(ovLua.includes('hl.env("TERMINAL", [==[kitty]==])'), "sets TERMINAL env in Lua override");
    ok(ovLua.includes("[==[SUPER + Return]==]") && ovLua.includes("[==[SUPER + W]==]") && ovLua.includes("[==[SUPER + E]==]"),
        "rebinds app shortcuts in Lua override");

    // Reset all back to Automatic -> removes sekaipop_apps.lua and strips apps block while keeping keys block
    execFileSync("bash", [script, "apply", "", "", "", "", ""], { env });
    ok(!fs.existsSync(path.join(hdir, "sekaipop_apps.lua")), "removes sekaipop_apps.lua when all Automatic");
    const ovCleared = fs.readFileSync(path.join(hdir, "sekaipop_overrides.lua"), "utf8");
    ok(!ovCleared.includes("sekaipop:apps:begin"), "removes apps override block when all Automatic");
    ok(ovCleared.includes("-- sekaipop:keys:begin"), "keeps keys override block intact after clearing apps");
} finally {
    fs.rmSync(tmpLua, { recursive: true, force: true });
}

// ---- 3. apply in classic hyprland.conf mode ----
const tmpConf = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-apps-conf-"));
try {
    const hdir = path.join(tmpConf, "hypr");
    fs.mkdirSync(hdir, { recursive: true });
    fs.writeFileSync(path.join(hdir, "hyprland.conf"), "# test\n");
    const env = Object.assign({}, process.env, { XDG_CONFIG_HOME: tmpConf, HYPRLAND_INSTANCE_SIGNATURE: "" });
    execFileSync("bash", [script, "apply", "foot", "zen-browser", "", "", ""], { env });

    const ovConf = fs.readFileSync(path.join(hdir, "sekaipop_overrides.conf"), "utf8");
    ok(ovConf.includes("env = TERMINAL,foot"), "conf override sets TERMINAL");
    ok(ovConf.includes("bindd = SUPER, Return, Apps: Terminal, exec, foot"), "conf override binds terminal");
    ok(ovConf.includes("bindd = SUPER, W, Apps: Browser, exec, bash ") && ovConf.includes("launch-browser.sh zen-browser"),
        "conf override wraps browser with launch-browser.sh");
    ok(!ovConf.includes("SUPER, E"), "conf override omits unset fileManager");
} finally {
    fs.rmSync(tmpConf, { recursive: true, force: true });
}

// ---- 4. QML / Settings / Hyprland wiring ----
const settingsSrc = fs.readFileSync(path.join(top, "services/SettingsService.qml"), "utf8");
const presetSrc = fs.readFileSync(path.join(top, "services/DesktopPresetService.qml"), "utf8");
const svcSrc = fs.readFileSync(path.join(top, "services/DefaultAppsService.qml"), "utf8");
const genSrc = fs.readFileSync(path.join(top, "modules/sekai/settings/SettingsPageGeneral.qml"), "utf8");
const hyprLuaSrc = fs.readFileSync(path.join(repoRoot, "hypr/hyprland.lua"), "utf8");

for (const key of ["apps.terminal", "apps.browser", "apps.fileManager", "apps.codeEditor", "apps.textEditor"]) {
    ok(settingsSrc.includes('"' + key + '": ""'), "SettingsService defines default for " + key);
}
ok(presetSrc.includes('"apps."'), "DesktopPresetService preserves apps.* across presets");
ok(/IpcHandler\s*\{\s*target:\s*"apps"/.test(svcSrc), "DefaultAppsService exposes apps IPC target");
ok(/title:\s*"Default apps"/.test(genSrc) && /DefaultAppsService\.setApp/.test(genSrc), "SettingsPageGeneral exposes Default apps card");
ok(/load\("sekaipop_apps",\s*true\)/.test(hyprLuaSrc), "hyprland.lua loads optional sekaipop_apps after custom.variables");

console.log("default-apps: " + n + " checks passed");
