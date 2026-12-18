// Source-invariant tests verifying cyberpunk cut-corner geometry, zero badge/day
// rotations, and sharp-cornered angled meter bars across bar popups.
// Run: node tests/bar-popups-test/bar_popups_cyber_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");
const stripComments = s => s.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'])\/\/.*$/gm, "$1");

let passed = 0;
function ok(name, fn) {
    fn();
    passed++;
    console.log("  ok  " + name);
}

function assertBalanced(rel) {
    const clean = stripComments(read(rel)).replace(/"(?:[^"\\\n]|\\.)*"/g, '""').replace(/'(?:[^'\\\n]|\\.)*'/g, "''");
    for (const [o, c] of [["{", "}"], ["(", ")"], ["[", "]"]])
        assert.strictEqual(clean.split(o).length, clean.split(c).length, rel + ": unbalanced " + o + c);
}

ok("CyberBox.qml defines a CurveRenderer asymmetric 45-degree chamfer polygon", () => {
    const src = stripComments(read("modules/common/widgets/CyberBox.qml"));
    assertBalanced("modules/common/widgets/CyberBox.qml");
    assert.ok(/preferredRendererType:\s*Shape\.CurveRenderer/.test(src));
    assert.ok(/property real cutTR/.test(src) && /property real cutBL/.test(src));
    assert.ok(/PathLine\s*\{\s*x:\s*Math\.max\(0,\s*root\.width - root\.effTR\);\s*y:\s*0\s*\}/.test(src));
});

ok("CalendarPopup removes all day/sticker rotations and replaces capsule rectangles with CyberBox", () => {
    const src = stripComments(read("modules/sekai/bar/CalendarPopup.qml"));
    assertBalanced("modules/sekai/bar/CalendarPopup.qml");
    assert.ok(!/\brotation:/.test(src), "CalendarPopup has zero tilted/rotated elements");
    assert.ok(!/radius:\s*(1[4-9]|[2-9]\d)/.test(src), "CalendarPopup has no large capsule radii");
    assert.ok((src.match(/\bCyberBox\s*\{/g) || []).length >= 7, "CalendarPopup uses CyberBox for strips, ribbons, day cells, and lane track");
});

ok("SectionTab uses CyberBox instead of rounded Slant", () => {
    const src = stripComments(read("modules/sekai/bar/SectionTab.qml"));
    assertBalanced("modules/sekai/bar/SectionTab.qml");
    assert.ok(/\bCyberBox\s*\{/.test(src) && !/\bSlant\s*\{/.test(src));
});

ok("LoadGauge removes stamp rotation, uses CyberBox for meter frame, and sets radius: 0 on angled Slant segments", () => {
    const src = stripComments(read("modules/sekai/bar/LoadGauge.qml"));
    assertBalanced("modules/sekai/bar/LoadGauge.qml");
    assert.ok(!/\brotation:/.test(src), "LoadGauge stamp is straight");
    assert.ok(/CyberBox\s*\{\s*id:\s*track/.test(src), "LoadGauge outer meter outline is a CyberBox");
    const slants = [...src.matchAll(/Slant\s*\{[\s\S]*?\}/g)].map(m => m[0]);
    assert.strictEqual(slants.length, 2, "two Slant meter layers");
    for (const s of slants)
        assert.ok(/radius:\s*0\b/.test(s), "angled meter segment uses sharp corners (radius: 0)");
});

ok("BatteryPopup removes stamp rotation, uses CyberBox for meter & power-mode tracks, and sharpens Slant segments", () => {
    const src = stripComments(read("modules/sekai/bar/BatteryPopup.qml"));
    assertBalanced("modules/sekai/bar/BatteryPopup.qml");
    assert.ok(!/\brotation:/.test(src), "BatteryPopup has zero rotated stamps");
    assert.ok(/CyberBox\s*\{\s*id:\s*track/.test(src), "BatteryPopup outer meter outline is a CyberBox");
    assert.ok(/CyberBox\s*\{\s*id:\s*modes/.test(src), "BatteryPopup power mode switch uses CyberBox");
    const slants = [...src.matchAll(/Slant\s*\{[\s\S]*?\}/g)].map(m => m[0]);
    assert.strictEqual(slants.length, 2, "two Slant meter layers");
    for (const s of slants)
        assert.ok(/radius:\s*0\b/.test(s), "angled battery segment uses sharp corners (radius: 0)");
});

ok("WeatherPopup removes decorative tilts and replaces capsule cards/tabs with CyberBox", () => {
    const src = stripComments(read("modules/sekai/bar/WeatherPopup.qml"));
    assertBalanced("modules/sekai/bar/WeatherPopup.qml");
    const rots = [...src.matchAll(/rotation:[^\n]*/g)].map(m => m[0]);
    assert.ok(rots.every(r => /windArrow|refreshIcon/.test(r)), "only functional compass arrow & refresh spinner rotate");
    assert.ok(/CyberBox\s*\{\s*id:\s*placeTab/.test(src) && /CyberBox\s*\{\s*id:\s*strip/.test(src) && /CyberBox\s*\{\s*id:\s*rowBg/.test(src));
});

console.log("bar_popups_cyber_test: all " + passed + " checks passed");
