// Hover tags on the bar: every module that opens a popup (or a flyout) on a press also says what it is
// when the pointer rests on it, and the tag's own pointer check cannot hide it by mistake.
// Node cannot load QML, so this reads the source for the pieces that make that work.
//   node tests/bar-tip-test/bar_tip_test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "..", "..")
const read = f => fs.readFileSync(path.join(root, "modules/sekai/bar", f), "utf8")
const statusBar = read("Status_Bar.qml")

// each of these gets a tag, hover on its press area, the bar's edge from Status_Bar
const modules = ["BatteryIndicator", "ResourceIndicator", "WeatherIndicator", "DateIndicator", "KeyboardLayoutIndicator", "NotificationBadge"]
for (const m of modules) {
    const src = read(m + ".qml")
    assert.ok(/MouseArea \{[^}]*hoverEnabled: true/.test(src), m + ": its press area listens for hover")
    assert.ok(/BarTip \{[^}]*shown: area\.containsMouse[^}]*pressed: area\.pressed[^}]*text: root\.tipText[^}]*barPosition: root\.barPosition/.test(src), m + ": has a BarTip wired to its area")
    assert.ok(/property string barPosition: "top"/.test(src), m + ": knows which edge the bar is on")
    assert.ok(/readonly property string tipText:/.test(src), m + ": says something")
    const at = statusBar.indexOf("        " + m + " {")
    assert.ok(at >= 0, m + " is in Status_Bar.qml")
    const block = statusBar.slice(at, statusBar.indexOf("\n        }\n", at))
    assert.ok(/barPosition: status_Bar\.barPosition/.test(block), m + ": Status_Bar hands it the bar's edge")
}

// the utility keys (mic, screen snip, record, ..., dual language) name themselves on the bar's pill, not in the flyout
const key = read("UtilKey.qml"), keys = read("UtilKeys.qml"), buttons = read("UtilButtons.qml")
assert.ok(/HoverHandler \{[\s\S]{0,40}id: hover/.test(key), "UtilKey: uses passive HoverHandler")
assert.ok(/readonly property bool hovered: root\.rawHovered && \(!root\.tip \|\| barTip\.pointerOver\)/.test(key), "UtilKey: hover wash clears when pointer leaves")
assert.ok(/BarTip \{[^}]*id: barTip[^}]*shown: root\.tip && root\.rawHovered[^}]*text: root\.label/.test(key), "UtilKey: tag shows the key's label when tip is on")
assert.ok(/property string textLabel: ""/.test(key), "UtilKey: supports textLabel for Dual language code")
assert.strictEqual((keys.match(/tip: grid\.tips; barPosition: grid\.barPosition/g) || []).length, 9, "UtilKeys: all nine keys (8 icons + Dual language) get tip + edge")
assert.ok(/tips: true/.test(buttons) && /barPosition: root\.barPosition/.test(buttons), "UtilButtons: the bar's keys have tags on")
assert.ok(!/tips: true/.test(read("UtilPopup.qml")), "UtilPopup: the flyout keeps its caption, no tags")
assert.ok(/barPosition: status_Bar\.barPosition/.test(statusBar.slice(statusBar.indexOf("UtilButtons {"), statusBar.indexOf("UtilButtons {") + 1100)), "Status_Bar hands UtilButtons the edge")

// BarTip: the pointer check knows where a bottom / right bar's window really is, a pointer that is
// visibly moving over the module is never "outside", and it uses a passive HoverHandler (never a
// MouseArea that swallows hover events from sibling buttons)
const tip = read("BarTip.qml")
assert.ok(/barPosition === "bottom"[\s\S]{0,60}scr\.height - win\.height/.test(tip), "BarTip: bottom bar window origin")
assert.ok(/barPosition === "right"[\s\S]{0,60}scr\.width - win\.width/.test(tip), "BarTip: right bar window origin")
assert.ok(/inside \|\| \(Date\.now\(\) - root\.lastMove < \d+\)/.test(tip), "BarTip: recent hover movement beats the cursor guess")
assert.ok(/HoverHandler \{[\s\S]{0,80}parent: root\.host[\s\S]{0,80}onPointChanged:[\s\S]{0,360}root\.lastMove = Date\.now\(\)/.test(tip), "BarTip: attaches HoverHandler directly to root.host so sibling MouseAreas still receive hover")
assert.ok(/win\.windowOffsetX !== undefined && win\.windowOffsetY !== undefined/.test(tip), "BarTip: uses host PanelWindow compositor origin offsets when provided")
assert.ok(/Math\.abs\(px - root\.lastMoveX\) >= 1 \|\| Math\.abs\(py - root\.lastMoveY\) >= 1/.test(tip), "BarTip: ignores stationary synthetic pointer events to prevent tooltip blinking")
assert.ok(!/MouseArea\s*\{/.test(tip), "BarTip: has no MouseArea that could swallow sibling hover events")
const barQml = read("Bar.qml")
assert.ok(!/Item\s*\{\s*anchors\.fill:\s*parent\s*HoverHandler\s*\{[\s\S]{0,60}win\.hoverWin/.test(barQml), "Bar.qml: does not wrap auto-hide HoverHandler in a sibling overlay Item that blocks hover to Status_Bar")
assert.ok(/HoverHandler\s*\{\s*onHoveredChanged:\s*win\.hoverWin = hovered\s*\}/.test(barQml), "Bar.qml: attaches auto-hide HoverHandler directly to the window contentItem")

console.log("bar-tip-test: all passed")
