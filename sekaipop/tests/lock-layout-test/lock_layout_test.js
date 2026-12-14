// The keyboard layout tag on the lockscreen (issue #110): one service says which layout is
// active, the bar's pill and both lock looks read it, and the tag hides when there is
// nothing to switch between. Node cannot load QML, so this reads the real files and cuts
// the real expression for the code out of the service.
// Run:  node tests/lock-layout-test/lock_layout_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

const service = read("services/KeyboardLayoutService.qml");
const tag = read("modules/sekai/lock/LockLayoutTag.qml");
const gacha = read("modules/sekai/lock/LockSurface.qml");
const calendar = read("modules/sekai/lock/LockCalendar.qml");
const bar = read("modules/sekai/bar/Bar.qml");

// ---- the code: two letters, upper case, defaults to EN ----
const m = /readonly property string code: ([^\n]+\n[^\n]+)/.exec(service);
ok(m, "KeyboardLayoutService.code is declared");
const code = (layoutName, layoutCount) => new Function("root", "return " + m[1])({ layoutName, layoutCount });
ok(code("English (US)", 2) === "EN", "English (US) shows EN");
ok(code("Russian", 3) === "RU", "Russian shows RU");
ok(code("Danish", 2) === "DA", "Danish shows DA");
ok(code("English (US)", 1) === "EN", "one layout defaults to EN");
ok(code("", 0) === "EN", "no active keymap read yet defaults to EN");

// ---- the service keeps what the bar used to keep for itself ----
ok(/^pragma Singleton/.test(service), "the service is a singleton");
ok(/command: \["hyprctl", "-j", "devices"\]/.test(service), "reads the active keymap from hyprctl devices");
ok(/event\.name === "activelayout"/.test(service), "follows the activelayout event");
ok(/event\.name === "configreloaded"/.test(service), "reads again after a config reload");
ok(/path\.indexOf\("input\.kb_"\) === 0/.test(service), "reads again after the Hyprland page changes kb_layout");
ok(/\["hyprctl", "switchxkblayout", "all", "next"\]/.test(service), "cycles every keyboard together");
ok(/target: LockState[\s\S]{0,120}LockState\.locked[\s\S]{0,40}root\.refresh\(\)/.test(service), "reads again when the screen locks");

ok(/\+\+root\.failures < \d+\)\s*refetch\.restart\(\)/.test(service) && /root\.failures = 0/.test(service), "a failed read is retried a few times, and a good one resets the count");

ok(/if \(fetch\.running\)\s*root\.again = true\s*else\s*fetch\.running = true/.test(service) && /onExited: \{\s*if \(root\.again\)/.test(service), "an ask while a read is running waits for it instead of killing it");
ok(!/fetch\.running = false/.test(service), "a read is never cut short");

// ---- the bar reads the service and no longer keeps a copy ----
ok(/keyboardLayoutCode: KeyboardLayoutService\.code/.test(bar), "Bar: the pill shows the service's code");
ok(/onKeyboardLayoutClicked:[\s\S]{0,260}KeyboardLayoutService\.secondLayout === ""[\s\S]{0,160}openSettingsAt\(win\.screen, "bar", "Dual language"\)[\s\S]{0,120}KeyboardLayoutService\.cycle\(\)/.test(bar),
    "Bar: a click opens Settings > Bar > Dual language when no second language is set, else cycles through the service");
ok(!/xkbLayout|xkbFetch|cycleKeyboardLayout/.test(bar), "Bar: no second copy of the layout state");

// ---- the tag: hidden with no code, drawn from the service ----
ok(/readonly property string code: KeyboardLayoutService\.code/.test(tag), "tag reads the service");
ok(/visible: root\.code !== ""/.test(tag), "tag hides itself when there is no code");
ok(/text: root\.code/.test(tag), "tag says the code");
ok(/import qs\.modules\.common/.test(tag), "tag imports Theme");
ok(/onClicked: \{\s*root\.toggle\(\)\s*root\.activated\(\)/.test(tag), "a click on the tag opens or closes the list and says so");
ok(/cursorShape: Qt\.PointingHandCursor/.test(tag), "the tag looks clickable");
ok(/model: KeyboardLayoutService\.layouts/.test(tag), "the list shows the service's layouts");
ok(/KeyboardLayoutService\.select\(row\.modelData\.index\)\s*root\.open = false\s*root\.activated\(\)/.test(tag), "a row picks its layout, puts the list away and keeps the keyboard");
ok(/parent: root\.overlay\s*anchors\.fill: parent\s*z: 998\s*visible: root\.open\s*onPressed: \{\s*root\.open = false/.test(tag), "a press anywhere else closes the list");
ok(/parent: root\.overlay\s*z: 999/.test(tag), "the list is drawn in the look, above everything (a session lock cannot host a popup window)");
ok(/onVisibleChanged: if \(!root\.visible\) root\.open = false/.test(tag), "a tag that hides takes its list with it");
ok(!/PopupWindow|Popup \{/.test(tag), "no popup window on the lock surface");

// ---- choosing a layout: by place in kb_layout, on every keyboard ----
ok(/\["hyprctl", "switchxkblayout", "all", String\(index\)\]/.test(service), "select() goes to a layout by index on every keyboard");
ok(/root\.activeIndex = kb\.active_layout_index \|\| 0/.test(service), "the active place comes from active_layout_index");
ok(/root\.layoutIds = ids/.test(service), "the codes come from kb_layout");
const settingsPage = read("modules/sekai/settings/SettingsPageHyprland.qml");
ok(/commonLayouts: KeyboardLayoutService\.commonLayouts/.test(settingsPage), "the Hyprland page and the list share one catalogue of layout names");
const names = [...service.matchAll(/\{ id: "(\w+)", label: "([^"]+)" \}/g)];
ok(names.length >= 15 && names[0][1] === "us" && names[0][2] === "English (US)", "the catalogue starts with English (US) and includes common layouts");

// ---- both lock looks carry it, on the password plate, and make room for it ----
for (const [name, src, id] of [["LockSurface", gacha, "layoutTag"], ["LockCalendar", calendar, "calLayoutTag"]]) {
    ok(new RegExp("id: " + id + "\\b\\s*overlay: root\\b").test(src), name + ": the tag's list is drawn in the look itself");
    ok(new RegExp("LockLayoutTag \\{\\s*id: " + id + "\\b").test(src), name + ": has the layout tag");
    ok(new RegExp("id: " + id + "\\b[\\s\\S]{0,900}onActivated: root\\.forceActiveFocus\\(\\)").test(src), name + ": a click on the tag keeps the keyboard on the look");
    ok(new RegExp(id + "\\.visible \\? " + id + "\\.width").test(src), name + ": the label gives the tag room when it shows");
    ok(new RegExp("x: parent\\.width - width - root\\.px\\(\\d+\\)").test(src.slice(src.indexOf("id: " + id))), name + ": the tag sits on the plate's right edge");
}
// the tag is inside the plate that shakes, not beside the controls
ok(gacha.indexOf("id: layoutTag") > gacha.indexOf("id: pwGroup") && gacha.indexOf("id: layoutTag") < gacha.indexOf("id: unlockPill"), "LockSurface: the tag is on the password pill");
ok(calendar.indexOf("id: calLayoutTag") > calendar.indexOf("id: pwGroup"), "LockCalendar: the tag is on the password plate");

// ---- persistence across logout/login via SettingsService ("kb.layouts", "kb.active") ----
ok(/SettingsService\.get\("kb\.layouts"\)/.test(service) && /SettingsService\.set\("kb\.layouts"/.test(service), "persists configured layouts in SettingsService");
ok(/SettingsService\.get\("kb\.active"\)/.test(service) && /SettingsService\.set\("kb\.active"/.test(service), "persists active layout in SettingsService");
ok(/function restoreSaved\(\)/.test(service) && /target: SettingsService[\s\S]{0,120}root\.restoreSaved\(\)/.test(service), "restores saved layouts and active layout on startup when SettingsService loads");
ok(!/event\.name === "configreloaded"[\s\S]{0,200}HyprlandSettings\.set/.test(service), "configreloaded never writes sekaipop_overrides.lua (avoids infinite reload loop)");
ok(/function applyLayoutsLive\(layouts\)/.test(service) && /hyprctl eval/.test(service) && /hyprctl keyword input:kb_layout/.test(service), "applies saved layouts via Hyprland Lua eval with keyword fallback");
ok(/property string pendingActiveTarget: ""/.test(service) && /root\.restoreRetries < 6/.test(service), "gates active-layout restore on confirmation with bounded retries (prevents clobbering kb.active)");
const settingsSvc = read("services/SettingsService.qml");
ok(/loader\.streamDone = true[\s\S]{0,160}root\.loaded = true/.test(settingsSvc) && /if \(!loader\.streamDone\)\s*root\.loaded = true/.test(settingsSvc), "SettingsService sets loaded after StdioCollector parses settings.json");

// ---- sleep / wake / VT-switch / unlock layout preservation ----
ok(/readonly property bool sessionAway: LockState\.systemSleeping \|\| LockState\.sessionInactive \|\| LockState\.renderPaused/.test(service)
    && /readonly property bool protectActive: root\.sessionAway \|\| root\.wakeGuardActive/.test(service),
    "tracks sessionAway and wakeGuardActive to protect kb.active across sleep/wake/VT switches");
ok(/function beginWakeRestore\(\)/.test(service)
    && /function onRenderPausedChanged\(\)/.test(service)
    && /function onSystemSleepingChanged\(\)/.test(service)
    && /function onSessionInactiveChanged\(\)/.test(service)
    && /else\s*root\.beginWakeRestore\(\)/.test(service),
    "arms wake restore on wake from sleep, VT return, and unlock");
ok(/id: wakePulseTimer[\s\S]{0,80}interval: 1500/.test(service)
    && /id: wakeGuardTimer[\s\S]{0,80}interval: 5000/.test(service),
    "re-verifies USB keyboard layout across a 5 s post-wake settle window");
ok(/if \(root\.protectActive && root\.savedActive !== ""\)/.test(service)
    && /else if \(!root\.protectActive && ids\.length > 0/.test(service),
    "never overwrites kb.active during sleep/wake/VT-return USB re-enumeration while keeping XKB hotkeys working when awake");
ok(/const anyMismatch = expectedIdx >= 0 && kbs\.some\(k => \(k\.active_layout_index \|\| 0\) !== expectedIdx\)/.test(service),
    "restores all keyboards if any re-attached USB keyboard resets to layout 0");
ok(/function cycle\(\) \{\s*root\.clearWakeGuard\(\)/.test(service)
    && /function select\(index\) \{\s*root\.clearWakeGuard\(\)/.test(service),
    "explicit UI layout switches clear the wake guard immediately");

console.log("lock layout: " + n + " checks passed");
