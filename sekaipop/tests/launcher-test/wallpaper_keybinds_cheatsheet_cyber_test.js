// node tests/launcher-test/wallpaper_keybinds_cheatsheet_cyber_test.js
//
// Source verification for cyberifying Wallpaper Changer, Keybinds, and Cheat Sheet:
// ensures CyberBox HUD framing, zero WashiTape / ScrapbookTheme paper/cork decor,
// zero decorative rotations, theme-derived Keybinds colors, and no rounded capsule
// switches/chips/buttons remain.
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const read = rel => fs.readFileSync(locate(rel), "utf8")

// 1. Cheat Sheet & CorkBoard
const cork = read("modules/common/widgets/CorkBoard.qml")
assert.ok(/CyberBox\s*\{/.test(cork) && /CyberStripe\s*\{/.test(cork), "CorkBoard uses CyberBox + CyberStripe HUD")
assert.ok(!/ScrapbookTheme/.test(cork), "CorkBoard drops ScrapbookTheme wood/cork")

const cs = read("modules/sekai/cheatSheet/CheatSheet.qml")
assert.ok(/SearchPill\s*\{[\s\S]{0,80}edgy:\s*true/.test(cs), "CheatSheet SearchPill runs in edgy HUD mode")
assert.ok(!/ScrapbookTheme/.test(cs), "CheatSheet drops ScrapbookTheme colors")
assert.ok(!/rotation:/.test(cs), "CheatSheet has no rotated tags or cards")
assert.ok(!/radius:\s*height\s*\/\s*2/.test(cs), "CheatSheet modifier chips are not rounded capsules")

const cn = read("modules/sekai/cheatSheet/CheatNote.qml")
assert.ok(/CyberBox\s*\{/.test(cn), "CheatNote uses CyberBox smoked-glass cards & keycaps")
assert.ok(/hud-dot-tile\.png/.test(cn), "CheatNote tiles hud-dot-tile.png")
assert.ok(!/WashiTape|ScrapbookTheme|rotation:/.test(cn), "CheatNote removes WashiTape, ScrapbookTheme, and tilts")

// 2. Keybinds
const kl = read("modules/sekai/keybinds/KeybindsLayout.js")
assert.ok(/function themeColorOf\(group, mt\)/.test(kl), "KeybindsLayout exports themeColorOf(group, mt)")

const kp = read("modules/sekai/keybinds/KeybindsPanel.qml")
assert.ok(/CyberBox\s*\{\s*id:\s*strip/.test(kp), "KeybindsPanel strip uses CyberBox")
assert.ok(/hud-dot-tile\.png/.test(kp), "KeybindsPanel strip tiles hud-dot-tile.png")
assert.ok(/KL\.themeColorOf\(/.test(kp), "KeybindsPanel footer legend uses themeColorOf")
assert.ok(!/radius:\s*34|radius:\s*30/.test(kp), "KeybindsPanel has no giant rounded stadium/cards")

const kb = read("modules/sekai/keybinds/KeybindsBoard.qml")
assert.ok(/KL\.themeColorOf\(/.test(kb), "KeybindsBoard uses themeColorOf")

const klst = read("modules/sekai/keybinds/KeybindsList.qml")
assert.ok(/CyberBox\s*\{/.test(klst) && /KL\.themeColorOf\(/.test(klst), "KeybindsList uses CyberBox and themeColorOf")

for (const rel of [
    "modules/sekai/keybinds/SlabButton.qml",
    "modules/sekai/keybinds/SlabKey.qml",
    "modules/sekai/settings/KeyRoundButton.qml",
    "modules/sekai/settings/KeyCaps.qml"
]) {
    const src = read(rel)
    assert.ok(/CyberBox\s*\{/.test(src), rel + " uses CyberBox")
    assert.ok(!/property color [^:\n]*:\s*""/.test(src), rel + " uses valid color defaults (never empty string)")
    assert.ok(!/radius:\s*(height|width)\s*\/\s*2|radius:\s*22/.test(src), rel + " has no circular/capsule pills")
}

// 3. Wallpaper Changer
const wf = read("modules/sekai/wallpaperSelector/WallpaperFace.qml")
assert.ok(/readonly property bool edgy:\s*mt\.settingsEdgy/.test(wf), "WallpaperFace tracks mt.settingsEdgy")
assert.ok(/readonly property bool classicPanel:\s*!edgy/.test(wf), "WallpaperFace sets classicPanel: !edgy")
assert.ok(!/rotation:/.test(wf), "WallpaperFace removes rotated diamond/star decorations")
assert.ok(!/radius:\s*height\s*\/\s*2/.test(wf), "WallpaperFace has no capsule bars")

const ww = read("modules/sekai/wallpaperSelector/WallpaperWheel.qml")
assert.ok(/CyberBox\s*\{/.test(ww), "WallpaperWheel uses CyberBox frames and HUD tags")
assert.ok(!/WashiTape|ScrapbookTheme|rotation:\s*-3|rotation:\s*-14/.test(ww),
          "WallpaperWheel removes WashiTape, ScrapbookTheme, and tilted stickers/star")

for (const rel of [
    "modules/sekai/wallpaperSelector/WallpaperSourceSwitch.qml",
    "modules/sekai/wallpaperSelector/WallpaperTargetSwitch.qml",
    "modules/sekai/wallpaperSelector/SortChip.qml",
    "modules/sekai/wallpaperSelector/WallhavenFilterChip.qml",
    "modules/sekai/wallpaperSelector/MagnetButton.qml",
    "modules/sekai/launcher/GallerySortCard.qml",
    "modules/sekai/wallpaperSelector/WallhavenSortCard.qml",
    "modules/sekai/wallpaperSelector/WallhavenFilterCard.qml",
    "modules/sekai/wallpaperSelector/WallhavenChip.qml",
    "modules/sekai/wallpaperSelector/WallhavenMessage.qml"
]) {
    const src = read(rel)
    assert.ok(/CyberBox\s*\{/.test(src), rel + " uses CyberBox")
    assert.ok(!/ScrapbookTheme/.test(src), rel + " drops ScrapbookTheme")
    assert.ok(!/radius:\s*(height|width)\s*\/\s*2/.test(src), rel + " has no capsule pills")
}

assert.ok(!/rotation:/.test(read("modules/sekai/wallpaperSelector/WallhavenMessage.qml")),
          "WallhavenMessage removes 45-deg tilted icon box")

console.log("wallpaper_keybinds_cheatsheet_cyber_test: ok")
