// Browser Launch & Profile Picker: verifies BrowserLaunch.js classification,
// launch-browser.sh (--new-window, Chromium Local State last_used profile resolution,
// --profile-picker stripping, PWA/incognito passthrough, Gecko --new-window),
// and QML / KeyBinds / Extras wiring.
// Run:  node tests/browser-launch-test/browser_launch_test.js
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { execFileSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const blSrc = fs.readFileSync(path.join(top, "modules/common/functions/BrowserLaunch.js"), "utf8")
    .replace(".pragma library", "");
const BL = new Function(blSrc + `; return {
    basenameOf, normId, binKind, idKind, cleanCommand, splitExecString,
    managedBrowserKind, supportsProfilePicker, profilePickerCommand
}`)();

const script = path.join(top, "scripts/system/launch-browser.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.deepStrictEqual(a, b, msg); n++; };

// ---- 1. BrowserLaunch.js pure classification ----
eq(BL.binKind("/usr/bin/google-chrome-stable"), "chromium", "chrome-stable is chromium");
eq(BL.binKind("brave-browser"), "chromium", "brave-browser is chromium");
eq(BL.binKind("chromium"), "chromium", "chromium is chromium");
eq(BL.binKind("microsoft-edge-stable"), "chromium", "edge is chromium");
eq(BL.binKind("vivaldi-stable"), "chromium", "vivaldi is chromium");
eq(BL.binKind("/usr/bin/firefox"), "gecko", "firefox is gecko");
eq(BL.binKind("zen-browser"), "gecko", "zen-browser is gecko");
eq(BL.binKind("librewolf"), "gecko", "librewolf is gecko");
eq(BL.binKind("kitty"), "", "kitty is not a browser");

eq(BL.cleanCommand({ command: ["/usr/bin/google-chrome-stable", "%U"] }),
    ["/usr/bin/google-chrome-stable"], "cleanCommand strips %U");
eq(BL.splitExecString("/usr/bin/google-chrome-stable --foo 'bar baz' %U"),
    ["/usr/bin/google-chrome-stable", "--foo", "bar baz"], "splitExecString handles quotes and %U");

eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable"]), "chromium", "normal chrome is managed");
eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable", "--app-id=enacoimjcgeinfnnnpajinjgmkahmfgb"]),
    "", "Chrome PWA (--app-id) is left untouched");
eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable", "--app=https://example.com"]),
    "", "Chrome PWA (--app=) is left untouched");
eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable", "--incognito"]),
    "", "Chrome incognito is left untouched");
eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable", "--profile-directory=Profile 2"]),
    "", "Explicit profile-directory shortcut is left untouched");
eq(BL.managedBrowserKind(["/usr/bin/google-chrome-stable", "--user-data-dir=/tmp/x"]),
    "", "Custom user-data-dir is left untouched");
eq(BL.managedBrowserKind(["firefox"]), "gecko", "normal firefox is managed");
eq(BL.managedBrowserKind(["firefox", "--private-window"]), "", "firefox private-window is untouched");

ok(BL.supportsProfilePicker("google-chrome"), "google-chrome class supports profile picker");
ok(BL.supportsProfilePicker("brave-browser"), "brave-browser class supports profile picker");
ok(!BL.supportsProfilePicker("chrome-enacoimjcgeinfnnnpajinjgmkahmfgb-Default"),
    "Chrome PWA class does NOT show profile picker");
ok(!BL.supportsProfilePicker("firefox"), "firefox does NOT show Chromium profile picker");
ok(!BL.supportsProfilePicker("org.gnome.Console"), "terminal does NOT show profile picker");
ok(BL.supportsProfilePicker({ command: ["/usr/bin/google-chrome-stable", "%U"] }),
    "Chrome DesktopEntry supports profile picker");
ok(!BL.supportsProfilePicker({ command: ["/usr/bin/google-chrome-stable", "--app-id=abc"] }),
    "Chrome PWA DesktopEntry does NOT show profile picker");

eq(BL.profilePickerCommand({ command: ["/usr/bin/google-chrome-stable", "%U"] }),
    "/usr/bin/google-chrome-stable", "profilePickerCommand extracts Chrome executable");
eq(BL.profilePickerCommand({ command: ["firefox"] }), "", "profilePickerCommand ignores Gecko");

// ---- 2. launch-browser.sh --dry-run against isolated XDG_CONFIG_HOME ----
const tmpCfg = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-browser-"));
try {
    const dry = (args, extraEnv) => {
        const out = execFileSync("bash", [script, "--dry-run"].concat(args), {
            encoding: "utf8",
            env: Object.assign({}, process.env, { XDG_CONFIG_HOME: tmpCfg }, extraEnv || {})
        }).trim();
        return JSON.parse(out);
    };

    // No Local State yet -> only --new-window (no --profile-directory)
    eq(dry(["/usr/bin/google-chrome-stable"]),
        ["/usr/bin/google-chrome-stable", "--new-window"],
        "Chrome without Local State injects --new-window only");

    // Local State with last_used = "Profile 2"
    const chromeDir = path.join(tmpCfg, "google-chrome");
    fs.mkdirSync(chromeDir, { recursive: true });
    fs.writeFileSync(path.join(chromeDir, "Local State"), JSON.stringify({
        profile: {
            last_used: "Profile 2",
            last_active_profiles: ["Default"],
            info_cache: { Default: { name: "Main" }, "Profile 2": { name: "Work" } }
        }
    }));

    eq(dry(["/usr/bin/google-chrome-stable"]),
        ["/usr/bin/google-chrome-stable", "--new-window", "--profile-directory=Profile 2"],
        "Chrome injects --new-window and last_used profile");

    // Already has --new-window -> still injects last_used profile without duplicating --new-window
    eq(dry(["google-chrome-stable", "--new-window"]),
        ["google-chrome-stable", "--profile-directory=Profile 2", "--new-window"],
        "Chrome does not duplicate --new-window");

    // Stale last_used not in info_cache -> falls back to last_active_profiles
    fs.writeFileSync(path.join(chromeDir, "Local State"), JSON.stringify({
        profile: {
            last_used: "DeletedProfile",
            last_active_profiles: ["Default"],
            info_cache: { Default: { name: "Main" }, "Profile 2": { name: "Work" } }
        }
    }));
    eq(dry(["google-chrome-stable"]),
        ["google-chrome-stable", "--new-window", "--profile-directory=Default"],
        "Chrome falls back to last_active_profiles when last_used was removed");

    // PWA / incognito / explicit profile pass straight through untouched
    eq(dry(["/usr/bin/google-chrome-stable", "--profile-directory=Default", "--app-id=xyz"]),
        ["/usr/bin/google-chrome-stable", "--profile-directory=Default", "--app-id=xyz"],
        "Chrome PWA passes through untouched");
    eq(dry(["/usr/bin/google-chrome-stable", "--incognito"]),
        ["/usr/bin/google-chrome-stable", "--incognito"],
        "Chrome incognito passes through untouched");

    // Brave reads BraveSoftware/Brave-Browser/Local State
    const braveDir = path.join(tmpCfg, "BraveSoftware/Brave-Browser");
    fs.mkdirSync(braveDir, { recursive: true });
    fs.writeFileSync(path.join(braveDir, "Local State"), JSON.stringify({
        profile: { last_used: "Profile 1", info_cache: { Default: {}, "Profile 1": {} } }
    }));
    eq(dry(["brave"]),
        ["brave", "--new-window", "--profile-directory=Profile 1"],
        "Brave injects --new-window and its Local State last_used profile");

    // --profile-picker strips --new-window and --profile-directory
    eq(dry(["--profile-picker", "/usr/bin/google-chrome-stable", "--new-window", "--profile-directory=Profile 2"]),
        ["/usr/bin/google-chrome-stable"],
        "--profile-picker strips --new-window and --profile-directory");
    eq(dry(["--profile-picker", "/usr/bin/google-chrome-stable", "--profile-directory", "Default", "--ozone-platform=wayland"]),
        ["/usr/bin/google-chrome-stable", "--ozone-platform=wayland"],
        "--profile-picker preserves unrelated flags while stripping separate --profile-directory arg");

    // Gecko browsers get --new-window unless already present or private
    eq(dry(["firefox"]), ["firefox", "--new-window"], "Firefox injects --new-window");
    eq(dry(["zen-browser"]), ["zen-browser", "--new-window"], "Zen Browser injects --new-window");
    eq(dry(["librewolf", "--new-window"]), ["librewolf", "--new-window"], "LibreWolf does not duplicate --new-window");
    eq(dry(["firefox", "--private-window"]), ["firefox", "--private-window"], "Firefox private-window passes through");

    // Non-browser passes through untouched
    eq(dry(["kitty", "-e", "htop"]), ["kitty", "-e", "htop"], "Non-browser passes through untouched");
} finally {
    fs.rmSync(tmpCfg, { recursive: true, force: true });
}

// ---- 3. Shell wiring checks ----
const defaultAppsSrc = fs.readFileSync(path.join(top, "services/DefaultAppsService.qml"), "utf8");
const appSourceSrc = fs.readFileSync(path.join(top, "services/AppSource.qml"), "utf8");
const dockSrc = fs.readFileSync(path.join(top, "modules/sekai/dock/Dock.qml"), "utf8");
const launcherBarSrc = fs.readFileSync(path.join(top, "modules/sekai/launcherBar/LauncherBar.qml"), "utf8");
const launcherSvcSrc = fs.readFileSync(path.join(top, "services/LauncherBarService.qml"), "utf8");
const clipSrc = fs.readFileSync(path.join(top, "modules/sekai/clip/WorkspaceClip.qml"), "utf8");
const kbSrc = fs.readFileSync(path.join(top, "modules/common/functions/KeyBinds.js"), "utf8");
const kbLayoutSrc = fs.readFileSync(path.join(top, "modules/sekai/keybinds/KeybindsLayout.js"), "utf8");
const extrasSrc = fs.readFileSync(path.join(top, "modules/common/functions/Extras.js"), "utf8");

ok(defaultAppsSrc.includes("function launchDesktopEntry(") && defaultAppsSrc.includes("function chromeProfilePicker("),
    "DefaultAppsService exposes launchDesktopEntry and chromeProfilePicker IPC");
ok(appSourceSrc.includes("DefaultAppsService.launchDesktopEntry("), "AppSource routes launches through DefaultAppsService");
ok(launcherSvcSrc.includes("DefaultAppsService.launchDesktopEntry(") && launcherSvcSrc.includes("DefaultAppsService.launchExecString("),
    "LauncherBarService routes launches through DefaultAppsService");
ok(dockSrc.includes("DefaultAppsService.launchDesktopEntry(") && dockSrc.includes('id: "profilepicker"'),
    "Dock uses launchDesktopEntry and exposes Profile picker menu action");
ok(launcherBarSrc.includes('id: "profilepicker"') && launcherBarSrc.includes("DefaultAppsService.launchProfilePicker("),
    "LauncherBar exposes Profile picker menu action");
ok(clipSrc.includes("DefaultAppsService.launchDesktopEntry(") && clipSrc.includes('id: "profilepicker"'),
    "WorkspaceClip uses launchDesktopEntry and exposes Profile picker menu action");
ok(kbSrc.includes('id: "chromeprofile"') && kbSrc.includes('call: "apps chromeProfilePicker"'),
    "KeyBinds.js registers Chrome profile picker shell action");
ok(kbLayoutSrc.includes("chromeprofile:"), "KeybindsLayout.js defines short label for chromeprofile");
ok(extrasSrc.includes('id: "chromeprofile"') && extrasSrc.includes('"chromeProfilePicker"'),
    "Extras.js registers Chrome profile picker in Cyberdeck actions");

console.log("browser-launch: " + n + " checks passed");
