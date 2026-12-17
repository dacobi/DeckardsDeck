// Cyberified UpdatesBadge and NotificationBadge bar pills:
// verifies zero bouncing, centered inline icon + count layout matching CPU/RAM
// ResourceIndicator pills, utility-pill idle style, active-workspace cyan when
// reporting, and real layout implicitWidth/implicitHeight space reservation.
// Run:  node tests/bar-badges-test/bar_badges_cyber_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

const notifSrc = read("modules/sekai/bar/NotificationBadge.qml");
const updSrc = read("modules/sekai/bar/UpdatesBadge.qml");
const barSrc = read("modules/sekai/bar/Status_Bar.qml");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

for (const [name, src, activeProp] of [
    ["NotificationBadge", notifSrc, "hasNotifications"],
    ["UpdatesBadge", updSrc, "hasUpdates"]
]) {
    // Zero bouncing anywhere
    ok(!/OutBack|OutBounce|hopAnim/.test(src),
        `${name}: has zero bounce/hop animations`);
    ok(!/scale:\s*.*activeZoom/.test(src),
        `${name}: does not use visual-only scale overflow; grows real layout dimensions instead`);

    // Utility-pill idle & active-workspace cyan reporting
    ok(new RegExp(`readonly property bool ${activeProp}:`).test(src),
        `${name}: defines ${activeProp} reporting predicate`);
    ok(/ringWidth:\s*6/.test(src),
        `${name}: matches UtilButtons/ResourceIndicator ringWidth=6`);
    ok(new RegExp(`ringColorTop:\\s*root\\.${activeProp} \\? mt\\.accentCyan : mt\\.hudBorder`).test(src),
        `${name}: uses hudBorder when idle and active-workspace accentCyan when reporting`);
    ok(new RegExp(`fillColor:\\s*root\\.${activeProp} \\? mt\\.accentCyan : mt\\.chipFill`).test(src),
        `${name}: uses utility chipFill when idle and active-workspace accentCyan when reporting`);
    ok(/readonly property color activeInk:\s*Qt\.color\("#07080e"\)/.test(src),
        `${name}: uses dark #07080e ink on active cyan`);

    // Inline centered icon + count layout matching ResourceIndicator (CPU/RAM pills)
    ok(/RowLayout\s*\{\s*id:\s*row[\s\S]{0,120}anchors\.centerIn:\s*parent[\s\S]{0,60}spacing:\s*5[\s\S]{0,120}MaterialIcon[\s\S]{0,700}Text\s*\{[\s\S]{0,360}font\.pixelSize:\s*mt\.fontSizeInfo/.test(src),
        `${name}: places count right after icon in a centered RowLayout matching CPU/RAM pills`);
    ok(/Column\s*\{\s*id:\s*vcol[\s\S]{0,120}anchors\.centerIn:\s*parent[\s\S]{0,60}spacing:\s*1/.test(src),
        `${name}: provides stacked vertical bar layout matching ResourceIndicator`);
    ok(!/Rectangle\s*\{/.test(src),
        `${name}: has no colorful corner badge Rectangle around the count`);

    // Real horizontal & vertical space reservation
    ok(/readonly property real activeSize:\s*42/.test(src),
        `${name}: matches active workspace pill height (42px)`);
    ok(new RegExp(`Math\\.max\\(root\\.activeSize,\\s*row\\.implicitWidth \\+ \\(pill\\.capsule \\? 20 : 24\\)\\)`).test(src),
        `${name}: grows horizontally to reserve space for icon + count like ResourceIndicator`);
    ok(/Behavior on implicitWidth[\s\S]{0,80}Easing\.OutCubic/.test(src) && /Behavior on implicitHeight[\s\S]{0,80}Easing\.OutCubic/.test(src),
        `${name}: animates real implicitWidth and implicitHeight smoothly with Easing.OutCubic`);
    ok(/MouseArea\s*\{[\s\S]{0,80}anchors\.fill:\s*parent/.test(src),
        `${name}: MouseArea fills the real pill dimensions`);
}

ok(/!root\.doNotDisturb && root\.count > 0/.test(notifSrc),
    "NotificationBadge: only activates cyan/growth when unread count > 0 and DND is off");
ok(/opacity:\s*root\.doNotDisturb \? 0\.55 : 1\.0/.test(notifSrc),
    "NotificationBadge: dims DND icon while keeping utility-pill surface");
ok(/readonly property bool hasUpdates:\s*root\.count > 0/.test(updSrc),
    "UpdatesBadge: activates cyan/growth whenever pending updates > 0");
const blockOf = (src, tag) => {
    const i = src.indexOf("        " + tag + " {");
    return i >= 0 ? src.slice(i, src.indexOf("\n        }\n", i)) : "";
};
ok(/vertical:\s*status_Bar\.vertical/.test(blockOf(barSrc, "UpdatesBadge")),
    "Status_Bar passes vertical to UpdatesBadge");
ok(/vertical:\s*status_Bar\.vertical/.test(blockOf(barSrc, "NotificationBadge")),
    "Status_Bar passes vertical to NotificationBadge");

console.log(`bar-badges-cyber: ${n} checks passed`);
