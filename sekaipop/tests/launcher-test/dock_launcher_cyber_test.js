// node tests/launcher-test/dock_launcher_cyber_test.js
//
// Source verification for Dock hover flag / stack straightening and Cyberdeck
// Apps view styling (search bar, outer smoked-glass HUD outline, individual
// large dotted smoked-glass app tiles, keyboard pickPlate, LauncherExtras rows,
// ExtraFrame, AppResultRow, and AppPlaceholder).
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const locate = require("../lib/locate")

const top = path.join(__dirname, "..", "..")
const readRaw = rel => fs.readFileSync(locate(rel), "utf8")

// 1. Dotted smoked-glass tile asset
const dotTilePath = path.join(top, "assets", "images", "hud-dot-tile.png")
assert.ok(fs.existsSync(dotTilePath), "assets/images/hud-dot-tile.png exists")
const png = fs.readFileSync(dotTilePath)
assert.strictEqual(png.slice(1, 4).toString(), "PNG", "hud-dot-tile.png is a valid PNG")
assert.strictEqual(png.readUInt32BE(16), 12, "hud-dot-tile.png width is 12")
assert.strictEqual(png.readUInt32BE(20), 12, "hud-dot-tile.png height is 12")

// 2. Dock hover flag & multi-window stack cards have no playful tilt
const dock = readRaw("modules/sekai/dock/Dock.qml")
const flagIdx = dock.indexOf("id: flag")
assert.ok(flagIdx > 0, "Dock.qml defines id: flag")
const flagSection = dock.slice(flagIdx, dock.indexOf("Row {", flagIdx))
assert.ok(!/rotation:/.test(flagSection), "Dock hover popup flag has no rotation")
const stackIdx = dock.indexOf("// The stack:")
const stackSection = dock.slice(stackIdx, dock.indexOf("Loader {", stackIdx))
assert.ok(!/rotation:/.test(stackSection), "Dock multi-window stack cards have no rotation")

// 3. LauncherFace cyberpunk styling
const face = readRaw("modules/sekai/launcher/LauncherFace.qml")
assert.ok(/readonly property bool edgy:\s*mt\.quickEdgy/.test(face), "LauncherFace tracks mt.quickEdgy")
assert.ok(/readonly property bool classicPanel:\s*!edgy/.test(face), "LauncherFace sets classicPanel: !edgy")
assert.ok(/Directories\.asset\("images\/hud-dot-tile\.png"\)/.test(face), "LauncherFace loads hud-dot-tile.png")
assert.ok(/CyberBox\s*\{\s*id:\s*pill/.test(face), "Search bar uses CyberBox")
assert.ok(/CyberBox\s*\{\s*id:\s*gridOutline/.test(face), "Outer grid outline uses CyberBox")
assert.ok(/mode:\s*"grid"/.test(face) && /mode:\s*"chevrons"/.test(face), "Outer grid outline has reticle grid and chevron telemetry")
assert.ok(/CyberBox\s*\{\s*id:\s*tileGlass/.test(face), "Each app icon tile uses its own CyberBox smoked-glass frame")
assert.ok(/fillMode:\s*Image\.Tile/.test(face), "App icon tiles tile hud-dot-tile.png")

const pickSection = face.slice(face.indexOf("id: pickPlate"), face.indexOf("id: tileDelegate"))
assert.ok(/CyberBox\s*\{/.test(pickSection), "Keyboard pickPlate uses CyberBox")
assert.ok(!/accentMint/.test(pickSection), "Keyboard pickPlate no longer uses bright mint rounded plate")

// 4. LauncherExtras rows, ExtraFrame, AppResultRow, AppPlaceholder
const extras = readRaw("modules/sekai/launcher/LauncherExtras.qml")
const rowsSection = extras.slice(extras.indexOf("id: rowItem"))
assert.ok(/CyberBox\s*\{/.test(rowsSection), "LauncherExtras action rows use CyberBox")
assert.ok(!/radius:\s*height\s*\/\s*2/.test(rowsSection), "LauncherExtras action rows have no capsule radius")

const extraFrame = readRaw("modules/sekai/launcher/ExtraFrame.qml")
assert.ok(/CyberBox\s*\{/.test(extraFrame), "ExtraFrame uses CyberBox")
assert.ok(/CyberStripe\s*\{/.test(extraFrame), "ExtraFrame includes CyberStripe HUD grid")
assert.ok(!/WashiTape/.test(extraFrame), "ExtraFrame removes WashiTape")
assert.ok(!/rotation:/.test(extraFrame), "ExtraFrame has no rotated decorations")

const resultRow = readRaw("modules/sekai/launcher/AppResultRow.qml")
assert.ok(/CyberBox\s*\{/.test(resultRow), "AppResultRow uses CyberBox")
assert.ok(!/radius:\s*height\s*\/\s*2/.test(resultRow), "AppResultRow has no capsule radius")

const placeholder = readRaw("modules/sekai/launcher/AppPlaceholder.qml")
assert.ok(/CyberBox\s*\{/.test(placeholder), "AppPlaceholder uses CyberBox")
assert.ok(!/rotation:/.test(placeholder), "AppPlaceholder has no rotated highlight")

// 5. Side Dock rotated 90° HUD outline (Pill.hudNotchEdge)
const pill = readRaw("modules/common/widgets/Pill.qml")
assert.ok(/property string hudNotchEdge:\s*"bottom"/.test(pill), "Pill defaults hudNotchEdge to bottom")
assert.ok(/readonly property bool hudVertical:\s*root\.hudNotchEdge === "left" \|\| root\.hudNotchEdge === "right"/.test(pill),
          "Pill derives hudVertical from hudNotchEdge")
assert.ok(/root\.hudVertical[\s\S]{0,80}root\.height >= 160 && root\.width >= 54/.test(pill),
          "Pill treats tall side HUD docks as isHudCard")
assert.ok(/readonly property real effCutTR:/.test(pill) && /readonly property real effCutBL:/.test(pill),
          "Pill computes effCutTR/effCutBL on root (accessible inside PathLine)")
assert.ok(!/ShapePath\s*\{\s*readonly property/.test(pill),
          "Pill does not put unqualified helper properties inside ShapePath")
assert.ok(/hudNotchEdge:\s*dockWindow\.vertical \? dockWindow\.position : "bottom"/.test(dock),
          "Dock passes vertical position to Pill.hudNotchEdge")

// 6. SearchPill & SettingRoundButton cyberpunk alignment (Settings, Wallpaper Picker, CheatSheet, Welcome Defaults)
const searchPill = readRaw("modules/common/widgets/SearchPill.qml")
assert.ok(/CyberBox\s*\{[\s\S]{0,200}cutTR:\s*root\.cutTR/.test(searchPill), "SearchPill uses CyberBox body")
assert.ok(/Directories\.asset\("images\/hud-dot-tile\.png"\)/.test(searchPill), "SearchPill tiles hud-dot-tile.png")
assert.ok(/CyberBox\s*\{\s*id:\s*clearBtn/.test(searchPill), "SearchPill clear button uses CyberBox")

const roundBtn = readRaw("modules/common/widgets/SettingRoundButton.qml")
assert.ok((roundBtn.match(/CyberBox\s*\{/g) || []).length >= 2, "SettingRoundButton uses CyberBox for shadow and cap")

// 7. Dock Shelf popup & polaroid remove decorative WashiTape / ScrapbookTheme tape
const shelfCard = readRaw("modules/sekai/dock/DockShelfCard.qml")
assert.ok(!/WashiTape/.test(shelfCard), "DockShelfCard removes top corner WashiTape")
const shelfPol = readRaw("modules/sekai/dock/ShelfPolaroid.qml")
assert.ok(!/ScrapbookTheme\.tape/.test(shelfPol), "ShelfPolaroid removes tilted tape strip")

console.log("dock_launcher_cyber_test: ok")
