// Cyberified UpdatesBadge and NotificationBadge bar pills:
// verifies utility-pill idle style, active-workspace cyan + 42/36 OutBack zoom
// when reporting items, and bare count without colorful corner badge boxes.
// Run:  node tests/bar-badges-test/bar_badges_cyber_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

const notifSrc = read("modules/sekai/bar/NotificationBadge.qml");
const updSrc = read("modules/sekai/bar/UpdatesBadge.qml");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

for (const [name, src, activeProp] of [
    ["NotificationBadge", notifSrc, "hasNotifications"],
    ["UpdatesBadge", updSrc, "hasUpdates"]
]) {
    ok(new RegExp(`readonly property bool ${activeProp}:`).test(src),
        `${name}: defines ${activeProp} active-report predicate`);
    ok(/readonly property real activeSize:\s*42/.test(src) && /readonly property real activeZoom:\s*root\.activeSize \/ root\.idleSize/.test(src),
        `${name}: matches WorkspaceBadges 42 / idleSize active zoom scale`);
    ok(/ringWidth:\s*mt\.edgy \? 6 : 8/.test(src),
        `${name}: matches UtilButtons ringWidth=6 in Cyberpunk mode`);
    ok(new RegExp(`ringColorTop:\\s*mt\\.edgy[\\s\\S]{0,80}root\\.${activeProp} \\? mt\\.accentCyan : mt\\.hudBorder`).test(src),
        `${name}: switches ring from hudBorder (idle) to accentCyan (reporting)`);
    ok(new RegExp(`fillColor:\\s*mt\\.edgy[\\s\\S]{0,80}root\\.${activeProp} \\? mt\\.accentCyan : mt\\.chipFill`).test(src),
        `${name}: uses chipFill (utility pill) when idle and active-workspace accentCyan when reporting`);
    ok(new RegExp(`scale:\\s*mt\\.edgy && !pill\\.capsule && root\\.${activeProp} \\? root\\.activeZoom : 1\\.0`).test(src),
        `${name}: scales pill up cleanly like active workspace badge when reporting`);
    ok(/Behavior on scale[\s\S]{0,120}Easing\.OutBack[\s\S]{0,40}overshoot:\s*1\.2/.test(src),
        `${name}: animates scale with WorkspaceBadges OutBack bounce`);
    ok(new RegExp(`root\\.${activeProp} \\? Qt\\.color\\("#07080e"\\) : mt\\.chipInk`).test(src),
        `${name}: uses chipInk when idle and dark #07080e ink on active cyan`);
    ok(/Cyberpunk bare count[\s\S]{0,420}color:\s*Qt\.color\("#07080e"\)/.test(src),
        `${name}: draws bare high-contrast dark count without colorful pill shape in Cyberpunk mode`);
    ok(/Rectangle\s*\{\s*visible:\s*!mt\.edgy\s*&&/.test(src),
        `${name}: hides classic colorful corner badge Rectangle in Cyberpunk mode`);
}

ok(/!root\.doNotDisturb && root\.count > 0/.test(notifSrc),
    "NotificationBadge: only activates cyan/zoom when unread count > 0 and DND is off");
ok(/opacity:\s*mt\.edgy && root\.doNotDisturb \? 0\.55 : 1\.0/.test(notifSrc),
    "NotificationBadge: dims DND icon while keeping utility-pill surface");
ok(/readonly property bool hasUpdates:\s*root\.count > 0/.test(updSrc),
    "UpdatesBadge: activates cyan/zoom whenever pending updates > 0");

console.log(`bar-badges-cyber: ${n} checks passed`);
