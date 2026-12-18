// Edit Desktop's VIEWS tab (the sixth one) holds the Quick Panel phone's style and the overview's
// style / side / size. The QML can't be run here, so the wiring is read from source.
// Run: node edit_views_test.js
const fs = require('fs'), assert = require('assert')
const root = __dirname + '/../../'
const T = fs.readFileSync(root + 'modules/sekai/editMode/EditTray.qml', 'utf8')
const B = fs.readFileSync(root + 'modules/sekai/editMode/EditViewsBoard.qml', 'utf8')
const S = fs.readFileSync(root + 'services/SettingsService.qml', 'utf8')
const Q = fs.readFileSync(root + 'modules/sekai/settings/SettingsPageQuick.qml', 'utf8')
const H = fs.readFileSync(root + 'modules/sekai/settings/SettingsPageHyprland.qml', 'utf8')

// seven tabs (including CLIP), three per row
const keys = T.match(/TabKey \{\s*icon: "[^"]+"\s*label: "[^"]+"/g) || []
assert.strictEqual(keys.length, 7, 'seven tab keys')
assert.deepStrictEqual(keys.map(k => k.match(/label: "([^"]+)"/)[1]),
    ['WIDGETS', 'BAR', 'DOCK', 'CLIP', 'VIEWS', 'THEME', 'PRESETS'], 'the order of the tabs')
assert.ok(/columns:\s*(?:win\.stacked\s*\?\s*7\s*:\s*)?4/.test(T), 'four columns in the wide tab grid (seven in stacked portrait mode)')
assert.ok(/onActivated: \{\s*EditMode\.select\(""\)\s*win\.tab = "views"/.test(T), 'the key opens the tab and lets go of the widget being edited')
assert.ok(/EditViewsBoard \{\s*visible: win\.tab === "views"/.test(T), 'the board shows on its tab only')
assert.ok(/win\.tab === "views"\s*\? "[^"]+"/.test(T), 'the heading has a subtitle for it')
assert.ok(/pickTab: win\.tab === "dock" \|\| win\.tab === "clip" \|\| win\.tab === "views"/.test(T), 'the hint rows read like the dock/clip tabs')

// the keys are the very switches Settings uses
const settingKeys = ['overview.style', 'overview.position', 'overview.workspaces']
for (const k of settingKeys) {
    assert.ok(S.includes('"' + k + '"'), k + ' is a real setting')
    assert.ok(B.includes('"' + k + '"'), 'the VIEWS board uses ' + k)
}
assert.ok(/set\("overview\.style", modelData\.id\)/.test(B) && /set\("overview\.style", id\)/.test(H), 'overview style: same write as Settings')
assert.ok(/set\("overview\.position", modelData\.id\)/.test(B) && /set\("overview\.position", id\)/.test(H), 'board side: same write as Settings')

// same option ids as Settings
for (const id of ['board', 'scroll', 'left', 'center', 'right'])
    assert.ok(B.includes('id: "' + id + '"'), 'option ' + id)

// the board's own options hide while Scroll is picked, as in Settings
assert.strictEqual((B.match(/visible: !root\.scroll/g) || []).length, 2, 'board side and size hide under Scroll')
assert.ok(/visible: !overviewCard\.scroll/.test(H), 'Settings hides them too')

// the count is kept in 1 - 10 (what the Settings slider allows)
assert.ok(/from: 1\s*to: 10/.test(H), 'Settings allows 1 - 10')
const clamp = n => Math.max(1, Math.min(10, n))
assert.strictEqual(clamp(0), 1); assert.strictEqual(clamp(11), 10); assert.strictEqual(clamp(5), 5)
assert.ok(/Math\.max\(1, Math\.min\(10, n\)\)/.test(B), 'the stepper clamps to 1 - 10')

// every symbol the board names exists
for (const f of ['GameModeService', 'ScrollOverviewService'])
    assert.ok(fs.existsSync(root + 'services/' + f + '.qml'), f + ' exists')
assert.ok(/Flow \{\s*id: groups/.test(B) && !/Flickable/.test(B), 'groups wrap, nothing is cut off')
console.log('edit_views_test: all checks passed')

// The bar's workspace pills (same setting as Settings' slider) are on the VIEWS tab; the BAR tab keeps its original room.
{
    const L = fs.readFileSync(root + 'modules/sekai/editMode/EditBarLayout.qml', 'utf8')
    const SB = fs.readFileSync(root + 'modules/sekai/settings/SettingsPageBar.qml', 'utf8')
    assert.ok(S.includes('"bar.workspaceCount"') && /bar\.workspaceCount/.test(SB), 'the setting Settings uses')
    assert.ok(/set\("bar\.workspaceCount", Math\.max\(1, Math\.min\(10, n\)\)\)/.test(B), 'the stepper writes it, clamped to 1 - 10')
    assert.ok(/title: "BAR PILLS"/.test(B) && /setBarCount\(root\.barCount - 1\)/.test(B) && /setBarCount\(root\.barCount \+ 1\)/.test(B), 'a - and a + key')
    assert.ok(/title: "BOARD CARDS"/.test(B) && !/title: "WORKSPACES"/.test(B), 'the two counts have different names')
    assert.ok(/readonly property real ctlW: 244/.test(L) && !/WORKSPACES|workspaceCount/.test(L), 'the BAR tab is back to its original width, with nothing added')
}
console.log('bar pills checks passed')

// Shell style is permanently locked to Cyberpunk (no SekaiPop revert UI in Quick/General/Desktop/Edit Desktop).
{
    const D = fs.readFileSync(root + 'modules/sekai/settings/SettingsPageDesktop.qml', 'utf8')
    const G = fs.readFileSync(root + 'modules/sekai/settings/SettingsPageGeneral.qml', 'utf8')
    const TS = fs.readFileSync(root + 'modules/common/ThemeSet.qml', 'utf8')
    const P = fs.readFileSync(root + 'modules/common/widgets/Pill.qml', 'utf8')
    const U = fs.readFileSync(root + 'services/UpdateService.qml', 'utf8')
    assert.ok(/readonly property string widgetStyle:\s*"cyberpunk"/.test(TS) && /readonly property bool edgy:\s*true/.test(TS), 'ThemeSet locks widgetStyle/edgy to Cyberpunk')
    assert.ok(/readonly property bool quickEdgy:\s*true/.test(TS) && /readonly property bool settingsEdgy:\s*true/.test(TS), 'ThemeSet locks Cyberdeck and Settings Panel to Cyberpunk')
    assert.ok(/readonly property bool edgy:\s*true/.test(U), 'UpdateService locks edgy to true')
    assert.ok(/readonly property real effectiveRadius:\s*root\.edgy/.test(P), 'Pill clamps cornerRadius via effectiveRadius when edgy')
    for (const [label, src] of [['Settings Quick', Q], ['Settings General', G], ['Settings Desktop', D], ['Edit Desktop VIEWS', B]]) {
        assert.ok(!/appearance\.style|quick\.style|settings\.style/.test(src), label + ' no longer exposes SekaiPop style switcher')
        assert.ok(!/id:\s*"sekaipop"/.test(src), label + ' has no SekaiPop style option')
    }
    // Multi-hue Cyberpunk HUD roles & chamfered Shape geometry
    for (const role of ['accentFrame', 'accentYellow', 'accentGreen', 'accentAmber', 'hudSurface', 'hudTint'])
        assert.ok(TS.includes(role), 'ThemeSet exposes HUD role ' + role)
    assert.ok(fs.existsSync(root + 'modules/common/widgets/CyberStripe.qml'), 'CyberStripe HUD primitive exists')
    assert.ok(/id:\s*hudFace/.test(P) && /id:\s*hudShadow/.test(P), 'Pill renders 45-degree chamfered HUD Shape and wireframe shadow when edgy')
}
console.log('cyberpunk-only style checks passed')
