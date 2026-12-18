// node tests/views-test/edit_bar_portrait_test.js
//
// Verification for portrait / narrow monitor Edit Desktop tray & Bar layout:
//   1. EditMode.stackedTray & dynamic trayHeight math (portrait vs landscape)
//   2. EditTray 2-tier stacked responsive layout
//   3. EditBarLayout dedicated header strip, clipped scrollable lanes, empty-lane
//      sizing math, wrapped/elided text, and CyberBox lane wells.
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const read = rel => fs.readFileSync(locate(rel), "utf8")

// 1. EditMode.qml dynamic trayHeight & stackedTray
const em = read("services/EditMode.qml")
assert.ok(/readonly property real stackedThreshold:\s*1680/.test(em), "EditMode defines stackedThreshold: 1680")
assert.ok(/readonly property bool stackedTray:/.test(em), "EditMode computes stackedTray")
assert.ok(/readonly property real trayHeight:\s*root\.stackedTray \? 316 : 220/.test(em),
          "EditMode switches trayHeight between 316 (stacked portrait) and 220 (wide)")

// Verify the stacked threshold logic across real monitor configurations
function calcStacked(widthPx, uiScale) {
    return (widthPx / Math.max(0.25, uiScale)) < 1680
}
assert.strictEqual(calcStacked(1440, 1.0), true, "DP-2 1440x2560 portrait @ 1.0 uses stacked 2-tier tray")
assert.strictEqual(calcStacked(1080, 1.0), true, "1080x1920 portrait @ 1.0 uses stacked 2-tier tray")
assert.strictEqual(calcStacked(1920, 1.25), true, "1920px @ 1.25 scale (1536 design px) uses stacked 2-tier tray")
assert.strictEqual(calcStacked(1920, 1.0), false, "1920x1080 landscape @ 1.0 keeps single-row tray")
assert.strictEqual(calcStacked(2560, 1.0), false, "2560x1440 landscape @ 1.0 keeps single-row tray")
assert.strictEqual(calcStacked(3440, 1.0), false, "3440x1440 ultrawide @ 1.0 keeps single-row tray")

// 2. EditTray.qml 2-tier stacked layout
const tray = read("modules/sekai/editMode/EditTray.qml")
assert.ok(/readonly property bool stacked:\s*EditMode\.stackedTray/.test(tray), "EditTray binds stacked to EditMode.stackedTray")
assert.ok(/height:\s*win\.stacked \? 288 : 192/.test(tray), "EditTray expands card height in stacked mode")
assert.ok(/columns:\s*win\.stacked \? 7 : 4/.test(tray), "EditTray puts all 7 tabs in one row when stacked")
assert.ok(/columns:\s*win\.stacked \? 2 : 1/.test(tray), "EditTray places Lock All and Done side-by-side when stacked")
assert.ok(/id:\s*tabStage/.test(tray), "EditTray uses shared full-width tabStage container")

// 3. EditBarLayout.qml defensive hardening & cyberification
const bar = read("modules/sekai/editMode/EditBarLayout.qml")
assert.ok(/id:\s*laneHeader/.test(bar) && bar.indexOf("id: keyRow") < bar.indexOf("id: laneRow"),
          "EditBarLayout places RESET/CLEAR ALL in a dedicated header strip above laneRow")
assert.ok(/if \(ids\.length === 0\)\s*return compact \? 68 : 96/.test(bar),
          "EditBarLayout stops empty OFF lane from hogging 120px")
assert.ok(/Flickable\s*\{\s*id:\s*laneFlick[\s\S]{0,200}clip:\s*true/.test(bar),
          "EditBarLayout wraps each lane Flow in a clipped Flickable")
assert.ok(/WheelHandler\s*\{/.test(bar), "EditBarLayout supports mouse-wheel scrolling in overflowing lanes")
assert.ok(/elide:\s*Text\.ElideRight/.test(bar), "EditBarLayout elides narrow lane titles")
assert.ok(/wrapMode:\s*Text\.WordWrap/.test(bar), "EditBarLayout wraps empty-lane placeholder text")
assert.ok(/CyberBox\s*\{/.test(bar), "EditBarLayout uses CyberBox chamfered lane wells")

// 4. Lane width allocation math verification (portrait 2-tier ~1348px AND worst-case 568px)
function testLaneMath(totalW, counts) {
    const ctlW = 244, ctlGap = 26, laneGap = 12, flowSpacing = 6, iconW = 44, maxRows = 3
    const lanesW = Math.max(0, totalW - ctlW - ctlGap)
    const avail = lanesW - 3 * laneGap
    const zones = ["left", "center", "right", "off"]
    const rowsFor = (n, w) => {
        let rows = 1, x = 0
        for (let i = 0; i < n; i++) {
            if (x > 0 && x + iconW > w) { rows++; x = 0 }
            x += iconW + flowSpacing
        }
        return rows
    }
    const laneMin = z => {
        const n = counts[z]
        if (n === 0) return 68
        let lo = iconW, hi = n * (iconW + flowSpacing)
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2)
            if (rowsFor(n, mid) <= maxRows) hi = mid
            else lo = mid + 1
        }
        return lo + 20
    }
    const weight = z => Math.max(2, counts[z] + 0.5)
    const sumMin = zones.reduce((s, z) => s + laneMin(z), 0)
    const sumW = zones.reduce((s, z) => s + weight(z), 0)
    const widths = zones.map(z => {
        const mine = laneMin(z)
        return sumMin >= avail ? Math.max(0, avail * mine / Math.max(1, sumMin))
                               : mine + (avail - sumMin) * weight(z) / sumW
    })
    const totalAllocated = widths.reduce((a, b) => a + b, 0)
    assert.ok(totalAllocated <= avail + 0.01, `allocated (${totalAllocated.toFixed(1)}) <= avail (${avail}) at totalW=${totalW}`)
    for (let i = 0; i < zones.length; i++)
        assert.ok(widths[i] >= 44, `${zones[i]} lane width >= 44px (got ${widths[i].toFixed(1)}) at totalW=${totalW}`)
    return Object.fromEntries(zones.map((z, i) => [z, Math.round(widths[i])]))
}

const portraitWidths = testLaneMath(1348, { left: 3, center: 4, right: 4, off: 0 })
assert.ok(portraitWidths.center >= 240 && portraitWidths.right >= 240,
          "On 1440px portrait 2-tier tray, busy lanes get >= 240px each (got " + JSON.stringify(portraitWidths) + ")")
testLaneMath(568, { left: 3, center: 4, right: 4, off: 0 })
testLaneMath(1348, { left: 0, center: 0, right: 0, off: 12 })

console.log("edit_bar_portrait_test: ok", portraitWidths)
