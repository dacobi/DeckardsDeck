// Unit tests for the Cyberpunk Rofi Theme, Live Palette Sync, Rofi Launch Script,
// and LauncherBar flat 2D Cyberpunk App Picker.
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");
const os = require("os");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let passed = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); passed++; };

// 1. Cyberpunk Rofi theme (instant Frame-1 synchronous styling), TERM mode & emoji dataset
const rasi = read("scripts/theming/rofi-cyberpunk.rasi");
ok(/@import "sekaipop-colors\.rasi"/.test(rasi), "rofi-cyberpunk.rasi imports live sekaipop-colors.rasi");
ok(!/background-image:\s*url\(/.test(rasi) && /background-color:\s*@bg-main;/.test(rasi) && /click-to-exit:\s*false;/.test(rasi) && /drun-use-desktop-cache:\s*true;/.test(rasi) && /DECK \/\//.test(rasi), "rofi-cyberpunk.rasi renders synchronously on Frame 1 with click-to-exit disabled, desktop cache, and DECK // prompt");
ok(/display-drun:\s*"APPS"/.test(rasi) && /display-run:\s*"RUN"/.test(rasi) && /display-term:\s*"TERM"/.test(rasi) && /display-window:\s*"WINS"/.test(rasi), "rofi-cyberpunk.rasi defines separate APPS, RUN, TERM, and WINS tabs");

const termSh = read("scripts/launcher/rofi-term-mode.sh");
ok(/resolve_terminal/.test(termSh) && /ROFI_RETV/.test(termSh), "rofi-term-mode.sh resolves configured terminal and handles Rofi script mode");

const emojis = read("scripts/launcher/emojis.txt").trim().split("\n");
ok(emojis.length >= 1500 && emojis[0].includes("\t"), "emojis.txt contains full tab-separated emoji dataset");

const launchSh = read("scripts/launcher/rofi-launch.sh");
ok(/pkill -x rofi/.test(launchSh), "rofi-launch.sh toggles closed if Rofi is already open");
ok(/-no-click-to-exit/.test(launchSh) && /rofi-term-mode\.sh/.test(launchSh) && /term\|terminal\)/.test(launchSh), "rofi-launch.sh disables click-to-exit and wires separate TERM mode alongside APPS, RUN, WINS");
ok(/cliphist list/.test(launchSh) && /wl-copy/.test(launchSh), "rofi-launch.sh wires clip and emoji modes to Rofi dmenu + wl-copy");

// 2. app-theme.sh rofi apply & revert with full cyberpunk palette variables
const appThemeSh = path.join(top, "scripts/theming/app-theme.sh");
const tmpCfg = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-rofi-test-"));
try {
    const env = Object.assign({}, process.env, { XDG_CONFIG_HOME: tmpCfg });
    fs.mkdirSync(path.join(tmpCfg, "rofi"), { recursive: true });
    fs.writeFileSync(path.join(tmpCfg, "rofi/sekaipop-frame.svg"), "stale");
    fs.writeFileSync(path.join(tmpCfg, "rofi/sekaipop-frame.png"), "stale");
    execFileSync("sh", [
        appThemeSh, "apply", "rofi",
        "bg=#090c12", "surface=#0d121c", "hover=#162033", "fg=#e2f1f8",
        "muted=#7c93a8", "accent=#00f0ff", "accent2=#00ff9c",
        "frame=#9d176d", "yellow=#fcee0a", "border=#1f2f46", "ptInk=#050a10"
    ], { env });
    const cols = fs.readFileSync(path.join(tmpCfg, "rofi/sekaipop-colors.rasi"), "utf8");
    const theme = fs.readFileSync(path.join(tmpCfg, "rofi/sekaipop-cyberpunk.rasi"), "utf8");
    const conf = fs.readFileSync(path.join(tmpCfg, "rofi/config.rasi"), "utf8");
    ok(cols.includes("selected:       #00f0ff;") && cols.includes("accent-frame:   #9d176d;") && cols.includes("hud-bg:         #090c12ee;"), "app-theme.sh writes all cyberpunk Rofi palette variables");
    ok(theme.includes("DECK //") && !theme.includes("sekaipop-frame"), "app-theme.sh installs synchronous sekaipop-cyberpunk.rasi");
    ok(!fs.existsSync(path.join(tmpCfg, "rofi/sekaipop-frame.svg")) && !fs.existsSync(path.join(tmpCfg, "rofi/sekaipop-frame.png")), "app-theme.sh removes legacy async SVG/PNG frame files");
    ok(conf.includes('@theme "sekaipop-cyberpunk"'), "app-theme.sh manages @theme block in config.rasi");

    execFileSync("sh", [appThemeSh, "revert", "rofi"], { env });
    ok(!fs.existsSync(path.join(tmpCfg, "rofi/sekaipop-colors.rasi")) && !fs.existsSync(path.join(tmpCfg, "rofi/sekaipop-cyberpunk.rasi")), "app-theme.sh revert cleans up generated Rofi files");
    const confAfter = fs.readFileSync(path.join(tmpCfg, "rofi/config.rasi"), "utf8");
    ok(!confAfter.includes("sekaipop-cyberpunk"), "app-theme.sh revert removes managed block from config.rasi");
} finally {
    fs.rmSync(tmpCfg, { recursive: true, force: true });
}

// 3. Native GPU CyberLauncher, AppThemeService, Dock, LauncherBar, shell.qml wiring
const ats = read("services/AppThemeService.qml");
ok(/"frame=" \+ hex\(frame\)/.test(ats) && /"yellow=" \+ hex\(yellow\)/.test(ats), "AppThemeService passes cyberpunk frame & yellow roles");

const cyber = read("modules/sekai/launcher/CyberLauncher.qml");
ok(/WlrLayershell\.namespace:\s*"sekaipop-launcher"/.test(cyber) && /cutTR:\s*24/.test(cyber) && /cutBL:\s*20/.test(cyber) && /CyberBox/.test(cyber), "CyberLauncher renders a true 45-deg TR/BL CyberBox on sekaipop-launcher overlay");
ok(/label:\s*"APPS"/.test(cyber) && /label:\s*"RUN"/.test(cyber) && /label:\s*"TERM"/.test(cyber) && /label:\s*"WINS"/.test(cyber) && /label:\s*"CLIP"/.test(cyber) && /label:\s*"EMOJI"/.test(cyber), "CyberLauncher supports APPS, RUN, TERM, WINS, CLIP, and EMOJI modes");
ok(/property string appsView:\s*"list"/.test(cyber) && /"grid_view"/.test(cyber) && /"view_list"/.test(cyber), "CyberLauncher defaults to 2-column list with Grid/List view toggle for APPS");
ok(/cliphist decode \| wl-copy/.test(cyber) && /emojis\.txt/.test(cyber) && /DockService\.focusAddress/.test(cyber), "CyberLauncher wires cliphist, emoji copy, and Hyprland window focusing via DockService");
ok(!/asynchronous:\s*true/.test(cyber), "CyberLauncher keeps image://icon/ loads synchronous to avoid KIconLoader thread-safety crashes");

const shell = read("shell.qml");
ok(/import qs\.modules\.sekai\.launcher\b/.test(shell) && /CyberLauncher\s*\{[\s\S]*?id:\s*cyberLauncher/.test(shell), "shell.qml instantiates resident CyberLauncher");
ok(/name: "searchToggleRelease"[\s\S]*?onReleased:\s*\{[\s\S]*?cyberLauncher\.toggleMode\("apps"/.test(shell), "shell.qml binds Super tap GlobalShortcut onReleased to CyberLauncher");
ok(/target: "launcherphone"[\s\S]*?cyberLauncher\.toggleMode/.test(shell) && /target: "quickpanel"/.test(shell) && /target: "notifications"/.test(shell), "shell.qml bridges launcherphone, quickpanel, and notifications IPC");

const dock = read("modules/sekai/dock/Dock.qml");
ok(/dockWindow\.launcher\.toggleMode\("apps"/.test(dock) && /dockWindow\.launcher\.openMode\("clip"/.test(dock), "Dock Search & Clipboard 'More in search' launch CyberLauncher directly");

const picker = read("modules/sekai/launcherBar/LauncherAppPicker.qml");
ok(/PanelWindow/.test(picker) && /anchors\.centerIn: parent/.test(picker) && /CyberBox/.test(picker) && /rankEntries\(/.test(picker), "LauncherAppPicker is a centered flat 2D cyberpunk overlay backed by AppSource");
ok(/function iconUrl\(/.test(picker) && /startsWith\("file:\/\/"\)/.test(picker) && /signal appPicked\(var appObj\)/.test(picker) && /GridView/.test(picker) && /ListView/.test(picker) && /"grid_view"/.test(picker) && /"view_list"/.test(picker), "LauncherAppPicker avoids double file:// URIs, emits full app metadata, and provides Grid & List view toggles");

console.log("rofi_and_picker_test: all " + passed + " checks passed");
