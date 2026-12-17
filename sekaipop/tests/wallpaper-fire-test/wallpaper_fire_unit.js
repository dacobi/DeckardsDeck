// Unit and source-invariant tests for the fullscreen Wallpaper Change
// wide fire-front transition (WallpaperFireColors.js, WallpaperFireOverlay.qml,
// wallpaper_fire_ring.{vert,frag}, WallpaperService.qml, WallpaperLayer.qml).
// Run: node tests/wallpaper-fire-test/wallpaper_fire_unit.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");
const stripComments = s => s.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'])\/\/.*$/gm, "$1");

const pmSrc = read("modules/common/functions/PaletteMath.js").replace(".pragma library", "");
const PM = new Function(pmSrc + "; return { SLOTS, norm, toRgb, fromRgb, toHsl, fromHsl, mix, lum, contrast, dist, pick, toShell };")();

const wfcSrc = read("modules/common/functions/WallpaperFireColors.js")
    .replace(".pragma library", "")
    .replace(/\.import\s+"PaletteMath\.js"\s+as\s+PM/, "");
const WFC = new Function("PM", wfcSrc + "; return { FIRE_DURATION_MS, FIRE_FLAME_SCALE, FIRE_RIPPLE_STRENGTH, FIRE_RIPPLE_TIME_TO, defaultColors, fromThemePalette, fromQuantized, globalBlastGeometry };")(PM);

const HEX = /^#[0-9a-f]{6}$/;
let passed = 0;
function ok(name, fn) {
    fn();
    passed++;
    console.log("  ok  " + name);
}

// ===== 1. Palette color extraction mapping =====
ok("timing and wide fire-front constants match Welcome Page 1 -> 2", () => {
    assert.strictEqual(WFC.FIRE_DURATION_MS, 2200);
    assert.strictEqual(WFC.FIRE_FLAME_SCALE, 2.35);
    assert.strictEqual(WFC.FIRE_RIPPLE_STRENGTH, 0.60);
    assert.strictEqual(WFC.FIRE_RIPPLE_TIME_TO, 2.2);
});

ok("neon cyan + magenta wallpaper yields vivid cyan/magenta front and bright core", () => {
    const out = WFC.fromQuantized(["#070b12", "#1e3448", "#00f0ff", "#38bdf8", "#9d176d", "#ff2a85"]);
    for (const k of ["colDeep", "colCool", "colMid", "colHot"])
        assert.ok(HEX.test(out[k]), k + " valid hex: " + out[k]);
    assert.ok(PM.toHsl(out.colHot).l > 0.85, "hot core is bright incandescent");
    assert.ok(PM.toHsl(out.colDeep).l < 0.30, "deep ember is dark");
    assert.ok(PM.dist(out.colMid, out.colCool) > 40, "primary and secondary front colors are clearly distinct");
});

ok("warm amber + crimson wallpaper produces warm flame palette", () => {
    const out = WFC.fromQuantized(["#140b06", "#3d2210", "#ff9e2c", "#ffcc4d", "#d9381e"]);
    for (const k of ["colDeep", "colCool", "colMid", "colHot"])
        assert.ok(HEX.test(out[k]), k + " valid hex");
    const hMid = PM.toHsl(out.colMid).h;
    assert.ok(hMid < 65 || hMid > 330, "mid hue stays warm (" + hMid.toFixed(1) + ")");
});

ok("monochrome wallpaper stays neutral without fabricated neon hue", () => {
    const out = WFC.fromQuantized(["#080808", "#262626", "#666666", "#aaaaaa", "#efefef"]);
    for (const k of ["colDeep", "colCool", "colMid", "colHot"])
        assert.ok(PM.toHsl(out[k]).s < 0.25, k + " stays neutral greyscale");
});

ok("empty / invalid quantized input falls back gracefully to theme palette", () => {
    const fb = WFC.fromQuantized(["junk", null], { A: "#00ff7f", B: "#00e5c3", C: "#14b886", deep: "#060e0a" });
    assert.strictEqual(fb.colMid, "#00ff7f");
    assert.strictEqual(fb.colCool, "#14b886");
    assert.ok(HEX.test(fb.colDeep) && HEX.test(fb.colHot));
    const def = WFC.fromQuantized([], null);
    for (const k of ["colDeep", "colCool", "colMid", "colHot"])
        assert.ok(HEX.test(def[k]));
});

// ===== 2. Multi-monitor global blast geometry =====
ok("globalBlastGeometry originates at active monitor center and covers all monitors + padding", () => {
    const screens = [
        { name: "DP-3", x: 0, y: 0, width: 3440, height: 1440 },
        { name: "DP-2", x: 3440, y: 0, width: 2560, height: 1440 }
    ];
    const g1 = WFC.globalBlastGeometry(screens, "DP-3", 300);
    assert.strictEqual(g1.originX, 1720);
    assert.strictEqual(g1.originY, 720);
    const farDist1 = Math.hypot(6000 - 1720, 1440 - 720);
    assert.ok(g1.maxRadius >= Math.ceil(farDist1 + 300), "covers far corner of DP-2 from DP-3");

    const g2 = WFC.globalBlastGeometry(screens, "DP-2", 300);
    assert.strictEqual(g2.originX, 3440 + 1280);
    assert.strictEqual(g2.originY, 720);
    const farDist2 = Math.hypot(0 - g2.originX, 0 - g2.originY);
    assert.ok(g2.maxRadius >= Math.ceil(farDist2 + 300), "covers far corner of DP-3 from DP-2");
});

// ===== 3. Shader & QSB parity =====
function blockLines(src) {
    const m = /uniform buf \{([\s\S]*?)\} ubuf;/.exec(src);
    assert.ok(m, "uniform buf block present");
    return m[1].split("\n").map(l => l.replace(/\/\/.*/, "").trim()).filter(Boolean);
}

ok("wallpaper_fire_ring vert/frag exist, compiled .qsb exist, and std140 blocks match", () => {
    const v = read("shaders/wallpaper_fire_ring.vert");
    const f = read("shaders/wallpaper_fire_ring.frag");
    assert.deepStrictEqual(blockLines(v), blockLines(f), "vert and frag std140 uniform blocks match");
    assert.ok(fs.existsSync(path.join(top, "shaders/wallpaper_fire_ring.vert.qsb")), "vert.qsb exists");
    assert.ok(fs.existsSync(path.join(top, "shaders/wallpaper_fire_ring.frag.qsb")), "frag.qsb exists");
    for (const c of ["colDeep", "colCool", "colMid", "colHot"])
        assert.ok(f.includes("ubuf." + c), "frag uses ubuf." + c);
});

ok("WallpaperFireOverlay supplies every declared shader uniform and uses frozen PPM Image + ColorQuantizer", () => {
    const ov = stripComments(read("modules/sekai/background/WallpaperFireOverlay.qml"));
    const f = read("shaders/wallpaper_fire_ring.frag");
    const effect = ov.slice(ov.indexOf("ShaderEffect {"));
    const supplied = new Set([...effect.matchAll(/property \w+ (\w+):/g)].map(m => m[1]));
    for (const line of blockLines(f)) {
        const name = line.split(/[ ;]+/)[1];
        if (name === "qt_Matrix" || name === "qt_Opacity")
            continue;
        assert.ok(supplied.has(name), "ShaderEffect supplies uniform " + name);
    }
    assert.ok(/active:\s*root\.overlayMapped/.test(ov), "overlay only maps AFTER pre-map grim capture completes");
    assert.ok(/Image\s*\{[\s\S]{0,220}id:\s*shotImage[\s\S]{0,220}cache:\s*false[\s\S]{0,220}layer\.enabled:\s*true/.test(ov), "direct frozen PPM Image texture provider");
    assert.ok(/id:\s*presentSettle[\s\S]{0,320}WallpaperService\.markFireCoverPresented/.test(ov), "settles frozen cover on Wayland before committing wallpaper");
    assert.ok(/WlrLayershell\.layer:\s*WlrLayer\.Overlay/.test(ov), "Overlay layer");
    assert.ok(/WlrLayershell\.keyboardFocus:\s*WlrKeyboardFocus\.None/.test(ov), "no keyboard steal");
    assert.ok(/mask:\s*Region\s*\{\s*\}/.test(ov), "click-through empty input mask");
    assert.ok(/ColorQuantizer\s*\{/.test(ov), "extracts new wallpaper colors via ColorQuantizer");
    assert.ok(/RegionService\.ensureNoAnim\(\)/.test(ov), "ensures Hyprland no_anim layer rule on load");
    assert.ok(/root\.revealDone = true[\s\S]{0,120}Qt\.callLater\([\s\S]{0,80}finishFireTransition/.test(ov), "latches revealDone transparent state before unmapping overlay");
    assert.ok(/visible:\s*!root\.revealDone/.test(ov) && /ringActive:\s*\(root\.revealing \|\| root\.revealDone\)/.test(ov), "fireEffect never flashes ringActive=0 old screenshot on teardown");
    assert.ok(/wallpaper-fire-no-anim:sekaipop-wallpaper-fire/.test(read("scripts/system/region-action.sh")), "region-action.sh registers no_anim layer rule for sekaipop-wallpaper-fire");
});

// ===== 4. Service, Layer, Settings & Shell wiring =====
ok("WallpaperService runs pre-map grim capture, freezes cover, commits underneath, and cleans up temp shots", () => {
    const svc = stripComments(read("services/WallpaperService.qml"));
    assert.ok(/function shouldUseFireFront/.test(svc) && /EditMode\.active/.test(svc) && /WelcomeService\.active/.test(svc) && /LockState\.phase !== "idle"/.test(svc));
    assert.ok(/grim -t ppm -o/.test(svc), "captures monitors in parallel with uncompressed grim -t ppm");
    assert.ok(/fireOverlayMapped:/.test(svc) && /function onFireCaptureDone/.test(svc) && /function markFireCoverPresented/.test(svc) && /function commitFireWallpaper/.test(svc) && /function cleanupFireShots/.test(svc));
    const wl = read("modules/sekai/background/WallpaperLayer.qml");
    assert.ok(/WallpaperService\.fireInstantSwapFor/.test(wl));
    assert.ok(/id:\s*fireSettleTimer[\s\S]{0,160}WallpaperService\.markFireWallpaperReady/.test(wl), "WallpaperLayer settles new background on Wayland before signaling ready");
    assert.ok(/"wallpaper\.transition":\s*"fireFront"/.test(read("services/SettingsService.qml")), "fireFront is the new default transition");
    assert.ok(/id:\s*"fireFront"[\s\S]{0,80}label:\s*"Fire Front"/.test(read("modules/sekai/settings/SettingsPageDesktop.qml")), "Fire Front option present in Settings -> Desktop -> Wallpaper");
    assert.ok(/WallpaperFireOverlay\s*\{\s*\}/.test(read("shell.qml")), "WallpaperFireOverlay mounted in shell.qml");
});

console.log("wallpaper_fire_unit: all " + passed + " checks passed");
