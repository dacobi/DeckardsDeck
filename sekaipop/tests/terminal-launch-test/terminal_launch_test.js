// Terminal Launch: verifies TerminalLaunch.js argv building across all
// supported terminal emulators, DesktopEntry metadata extraction, XDG field
// code stripping via BrowserLaunch.cleanCommand, and DefaultAppsService wiring.
// Run:  node tests/terminal-launch-test/terminal_launch_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const tlSrc = fs.readFileSync(path.join(top, "modules/common/functions/TerminalLaunch.js"), "utf8")
    .replace(".pragma library", "");
const TL = new Function(tlSrc + `; return {
    basenameOf, shouldRunInTerminal, cleanTitle, cleanAppClass,
    cleanWorkingDirectory, isGhosttyValidClass, buildTerminalLaunch
}`)();

const blSrc = fs.readFileSync(path.join(top, "modules/common/functions/BrowserLaunch.js"), "utf8")
    .replace(".pragma library", "");
const BL = new Function(blSrc + `; return { cleanCommand }`)();

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };
const eq = (a, b, msg) => { assert.deepStrictEqual(a, b, msg); n++; };

// ---- 1. Entry inspection helpers ----
ok(TL.shouldRunInTerminal({ runInTerminal: true }), "runInTerminal: true triggers terminal wrap");
ok(!TL.shouldRunInTerminal({ runInTerminal: false }), "runInTerminal: false does not trigger terminal wrap");
ok(!TL.shouldRunInTerminal({}), "missing runInTerminal does not trigger terminal wrap");
ok(!TL.shouldRunInTerminal(null), "null entry does not trigger terminal wrap");

eq(TL.cleanAppClass({ startupClass: "WhatsAppCLI", id: "whatsappgo-tui.desktop" }),
    "WhatsAppCLI", "startupClass takes precedence over desktop id");
eq(TL.cleanAppClass({ id: "whatsappgo-tui.desktop" }),
    "whatsappgo-tui", "id strips .desktop suffix when startupClass is absent");
eq(TL.cleanAppClass({ id: "bad class/name" }),
    "", "unsafe characters in class are rejected");

eq(TL.cleanTitle({ name: "WhatsAppCLI\n" }), "WhatsAppCLI", "cleanTitle strips newlines");
eq(TL.cleanWorkingDirectory({ workingDirectory: "/home/dacobi/src\n" }),
    "/home/dacobi/src", "cleanWorkingDirectory strips newlines");

ok(TL.isGhosttyValidClass("org.whatsappgo.Tui"), "reverse-DNS class valid for Ghostty");
ok(!TL.isGhosttyValidClass("whatsappgo-tui"), "single-label class rejected for Ghostty");

// ---- 2. Terminal argv builders ----
const waEntry = {
    id: "whatsappgo-tui.desktop",
    name: "WhatsAppCLI",
    runInTerminal: true,
    command: ["/home/dacobi/Applications/WhatsAppGo.AppImage", "--tui", "%u"],
    workingDirectory: ""
};
const waArgv = BL.cleanCommand(waEntry);
eq(waArgv, ["/home/dacobi/Applications/WhatsAppGo.AppImage", "--tui"],
    "cleanCommand strips %u while preserving --tui");

eq(TL.buildTerminalLaunch("kitty", waArgv, {
    title: TL.cleanTitle(waEntry),
    appClass: TL.cleanAppClass(waEntry),
    workingDirectory: TL.cleanWorkingDirectory(waEntry)
}), {
    command: [
        "kitty", "--class", "whatsappgo-tui", "--title", "WhatsAppCLI", "--",
        "/home/dacobi/Applications/WhatsAppGo.AppImage", "--tui"
    ],
    workingDirectory: ""
}, "kitty uses --class, --title, and -- separator before program flags like --tui");

eq(TL.buildTerminalLaunch("/usr/bin/kitty", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: "/tmp"
}), {
    command: ["/usr/bin/kitty", "--class", "htop", "--title", "htop", "--directory", "/tmp", "--", "htop"],
    workingDirectory: "/tmp"
}, "full terminal path is preserved while basename selects kitty flags");

eq(TL.buildTerminalLaunch("foot", ["btop"], {
    title: "btop", appClass: "btop", workingDirectory: "/home/user"
}), {
    command: ["foot", "--app-id=btop", "--title=btop", "--working-directory=/home/user", "--", "btop"],
    workingDirectory: "/home/user"
}, "foot uses --app-id=, --title=, --working-directory=, and --");

eq(TL.buildTerminalLaunch("alacritty", ["nvim", "file.txt"], {
    title: "Neovim", appClass: "nvim", workingDirectory: "/work"
}), {
    command: ["alacritty", "--class", "nvim", "--title", "Neovim", "--working-directory", "/work", "-e", "nvim", "file.txt"],
    workingDirectory: "/work"
}, "alacritty uses --class, --title, --working-directory, and -e");

eq(TL.buildTerminalLaunch("ghostty", ["yazi"], {
    title: "Yazi", appClass: "yazi", workingDirectory: "/work"
}), {
    command: ["ghostty", "--title=Yazi", "--working-directory=/work", "-e", "yazi"],
    workingDirectory: "/work"
}, "ghostty omits non-dotted --class so it never fails GTK app-id validation");

eq(TL.buildTerminalLaunch("ghostty", ["yazi"], {
    title: "Yazi", appClass: "org.example.Yazi", workingDirectory: ""
}), {
    command: ["ghostty", "--class=org.example.Yazi", "--title=Yazi", "-e", "yazi"],
    workingDirectory: ""
}, "ghostty includes --class when reverse-DNS app-id is valid");

eq(TL.buildTerminalLaunch("wezterm", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: "/work"
}), {
    command: ["wezterm", "start", "--class", "htop", "--cwd", "/work", "--", "htop"],
    workingDirectory: "/work"
}, "wezterm uses start --class --cwd --");

eq(TL.buildTerminalLaunch("konsole", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: "/work"
}), {
    command: ["konsole", "--workdir", "/work", "-e", "htop"],
    workingDirectory: "/work"
}, "konsole uses --workdir and -e");

eq(TL.buildTerminalLaunch("gnome-terminal", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: "/work"
}), {
    command: ["gnome-terminal", "--title", "htop", "--working-directory", "/work", "--", "htop"],
    workingDirectory: "/work"
}, "gnome-terminal uses --title, --working-directory, and --");

eq(TL.buildTerminalLaunch("kgx", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: ""
}), {
    command: ["kgx", "--title", "htop", "--", "htop"],
    workingDirectory: ""
}, "kgx uses --title and --");

eq(TL.buildTerminalLaunch("xfce4-terminal", ["htop", "-d", "10"], {
    title: "htop", appClass: "htop", workingDirectory: "/work"
}), {
    command: ["xfce4-terminal", "--title", "htop", "--working-directory", "/work", "-x", "htop", "-d", "10"],
    workingDirectory: "/work"
}, "xfce4-terminal uses -x for raw argv");

eq(TL.buildTerminalLaunch("xterm", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: ""
}), {
    command: ["xterm", "-T", "htop", "-e", "htop"],
    workingDirectory: ""
}, "xterm uses -T and -e");

eq(TL.buildTerminalLaunch("custom-term", ["htop"], {
    title: "htop", appClass: "htop", workingDirectory: ""
}), {
    command: ["custom-term", "-e", "htop"],
    workingDirectory: ""
}, "unknown terminal falls back to -e");

eq(TL.buildTerminalLaunch("", ["htop"], {}), {
    command: ["kitty", "--", "htop"],
    workingDirectory: ""
}, "empty terminal falls back to kitty");

eq(TL.buildTerminalLaunch("kitty", [], {}), null, "empty argv returns null");

// ---- 3. Shell wiring checks ----
const defaultAppsSrc = fs.readFileSync(path.join(top, "services/DefaultAppsService.qml"), "utf8");
ok(defaultAppsSrc.includes('TerminalLaunch.js" as TL'), "DefaultAppsService imports TerminalLaunch.js");
ok(defaultAppsSrc.includes("TL.shouldRunInTerminal(entry)") && defaultAppsSrc.includes("TL.buildTerminalLaunch("),
    "DefaultAppsService.launchDesktopEntry wraps Terminal=true apps via TerminalLaunch.js");

console.log("terminal-launch: " + n + " checks passed");
