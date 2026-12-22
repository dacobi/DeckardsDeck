// Unit tests for the GPU 3-layer 3D parallax Matrix rain shader, shared timing/seed,
// unlock-window incineration clipping, and screensaver/lock wiring.
// Run:  node tests/matrix-lock-test/matrix_lock_unit.js
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { spawnSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");
const exists = rel => fs.existsSync(path.join(top, rel));

// Load the real MatrixRainMath.js (strip QML `.pragma library`).
function loadMath() {
    const src = read("modules/common/functions/MatrixRainMath.js")
        .replace(/^\s*\.pragma\s+library\s*$/m, "");
    const wrapper = new Function(src + "\nreturn { ATLAS_COLS, ATLAS_ROWS, GLYPHS, speedMultiplier, screenSeed, advanceTime, currentTime, resetClock, columnOverlapsRect, stopRowFor, paletteFor };");
    return wrapper();
}

function uniformBlock(glsl) {
    const m = /uniform buf \{([\s\S]*?)\} ubuf;/.exec(glsl);
    assert.ok(m, "shader declares uniform buf");
    return m[1].split("\n").map(l => l.replace(/\/\/.*/, "").trim()).filter(Boolean);
}

let passed = 0;
function ok(name, fn) {
    fn();
    passed++;
    console.log("  ok  " + name);
}

const MRM = loadMath();

ok("glyph atlas table has exact 8x8 = 64 glyphs", () => {
    assert.strictEqual(MRM.ATLAS_COLS, 8);
    assert.strictEqual(MRM.ATLAS_ROWS, 8);
    assert.strictEqual(MRM.GLYPHS.length, 64, "GLYPHS fills all 64 atlas slots");
});

ok("screenSeed is deterministic per monitor and distinct across monitors", () => {
    const a1 = MRM.screenSeed("DP-1");
    const a2 = MRM.screenSeed("DP-1");
    const b1 = MRM.screenSeed("HDMI-A-1");
    assert.strictEqual(a1, a2, "same monitor shares identical seed across overlay & lock surface");
    assert.notStrictEqual(a1, b1, "different monitors get distinct streams");
    assert.ok(a1 >= 1 && a1 <= 997);
});

ok("speedMultiplier orders slow < normal < fast cleanly", () => {
    assert.ok(MRM.speedMultiplier("slow") < MRM.speedMultiplier("normal"));
    assert.ok(MRM.speedMultiplier("normal") < MRM.speedMultiplier("fast"));
    assert.strictEqual(MRM.speedMultiplier("unknown"), MRM.speedMultiplier("normal"));
});

ok("advanceTime shares a monotonic speed-scaled clock without double-stepping", () => {
    MRM.resetClock();
    assert.strictEqual(MRM.advanceTime(1000, 1.0), 0, "initial tick establishes baseline");
    const t1 = MRM.advanceTime(1050, 1.0);
    assert.ok(Math.abs(t1 - 0.05) < 1e-6, "50ms at 1.0x advances by 0.05s");

    // Second monitor calling at identical timestamp must NOT double-step
    const t1Dup = MRM.advanceTime(1050, 1.0);
    assert.strictEqual(t1Dup, t1, "same-frame call from second monitor does not double-step");

    // Fast mode scales delta proportionally faster than normal
    const t2 = MRM.advanceTime(1100, MRM.speedMultiplier("fast"));
    assert.ok(Math.abs((t2 - t1) - 0.05 * MRM.speedMultiplier("fast")) < 1e-6, "fast speed advances by exact scaled delta");
    assert.strictEqual(MRM.currentTime(), t2);
});

ok("columnOverlapsRect and stopRowFor identify columns intersecting the unlock window", () => {
    const rect = { active: true, x: 700, y: 400, w: 460, h: 280 };
    assert.strictEqual(MRM.columnOverlapsRect(650, 18, rect), false, "left of card");
    assert.strictEqual(MRM.columnOverlapsRect(720, 18, rect), true, "inside card horizontally");
    assert.strictEqual(MRM.columnOverlapsRect(1200, 18, rect), false, "right of card");
    const stop = MRM.stopRowFor(rect, 21);
    assert.strictEqual(stop, Math.floor(400 / 21) - 1, "stopRow sits immediately above rect.y");
    assert.ok((stop + 1) * 21 <= rect.y, "stopRow cell never crosses rect.y");
});

ok("paletteFor returns classic #00ff41 by default and theme accent in theme mode", () => {
    const green = MRM.paletteFor("green", "#ff2a85");
    assert.strictEqual(green.primary.toLowerCase(), "#00ff41");
    const theme = MRM.paletteFor("theme", "#ff2a85");
    assert.strictEqual(theme.primary.toLowerCase(), "#ff2a85");
    const fallback = MRM.paletteFor("theme", "");
    assert.strictEqual(fallback.primary.toLowerCase(), "#00ff41");
});

ok("GPU shader pair matrix_rain.vert/frag exists, compiled .qsb exist, and uniform blocks match", () => {
    assert.ok(exists("shaders/matrix_rain.vert.qsb"), "matrix_rain.vert.qsb compiled");
    assert.ok(exists("shaders/matrix_rain.frag.qsb"), "matrix_rain.frag.qsb compiled");
    assert.ok(fs.statSync(path.join(top, "shaders/matrix_rain.frag.qsb")).size > 500, "frag.qsb non-empty");

    const vert = read("shaders/matrix_rain.vert");
    const frag = read("shaders/matrix_rain.frag");
    const vBlock = uniformBlock(vert);
    const fBlock = uniformBlock(frag);
    assert.deepStrictEqual(vBlock, fBlock, "matrix_rain vert & frag std140 uniform blocks match exactly");

    const declared = new Set(fBlock.map(l => l.split(/[ ;]+/)[1]));
    const used = new Set([...frag.replace(/\/\/.*/g, "").matchAll(/ubuf\.(\w+)/g)].map(m => m[1]));
    for (const u of used)
        assert.ok(declared.has(u), "frag reads undeclared uniform ubuf." + u);

    // Every non-Qt uniform + glyphAtlas must be supplied on MatrixRainCanvas's ShaderEffect
    const canvasQml = read("modules/sekai/lock/MatrixRainCanvas.qml");
    const effect = canvasQml.slice(canvasQml.indexOf("ShaderEffect {"));
    const supplied = new Set([...effect.matchAll(/property \w+ (\w+):/g)].map(m => m[1]));
    for (const d of declared) {
        if (d === "qt_Matrix" || d === "qt_Opacity") continue;
        assert.ok(supplied.has(d), "MatrixRainCanvas ShaderEffect supplies uniform `" + d + "`");
    }
    assert.ok(supplied.has("glyphAtlas"), "MatrixRainCanvas ShaderEffect supplies sampler2D `glyphAtlas`");

    // Verify 3 parallax layers, strict unlock-card clipping, GPU incineration sparks, and radial unlock shockwave
    assert.ok(/if \(blocked && row > stopRow\)\s*\{\s*return vec3\(0\.0\);/.test(frag), "strict clipping blocks all glyphs inside/below avoidRect");
    assert.strictEqual((frag.match(/evalLayer\(/g) || []).length, 4, "1 definition + 3 parallax depth layer calls");
    assert.ok(/evalIncinerationFX\(px, scale\)/.test(frag), "GPU incineration rim glow & rising sparks evaluated");
    assert.ok(/evalRadialUnlockFire\(/.test(frag), "GPU expanding radial incineration shockwave evaluated on unlock");
    assert.ok(/if \(dEdge < -72\.0 \* scale\)\s*\{\s*fragColor = vec4\(0\.0\);/.test(frag), "cleared interior of expanding unlock circle is 100% transparent");
});

ok("QML wiring: MatrixRainCanvas, LockState, LockRing, LockContext, LockMatrixSurface, ScreensaverOverlay, Lockscreen, Settings", () => {
    assert.ok(exists("assets/images/matrix-glyphs.png"), "pre-baked matrix-glyphs.png atlas exists");
    assert.ok(fs.statSync(path.join(top, "assets/images/matrix-glyphs.png")).size > 5000, "matrix-glyphs.png non-empty");

    const canvasQml = read("modules/sekai/lock/MatrixRainCanvas.qml");
    assert.ok(/FrameAnimation\s*\{[\s\S]{0,120}!LockState\.renderPaused/.test(canvasQml), "MatrixRainCanvas pauses GPU FrameAnimation during sleep, inactive VT, and wake settle");
    assert.ok(/Directories\.asset\("images\/matrix-glyphs\.png"\)/.test(canvasQml), "MatrixRainCanvas loads pre-baked PNG atlas (zero CPU Canvas paint)");
    assert.ok(!/Canvas\s*\{/.test(canvasQml), "no slow runtime Canvas left in MatrixRainCanvas");
    assert.ok(/visible: !root\.unlockActive/.test(canvasQml), "MatrixRainCanvas hides opaque backdrop during unlock shockwave");
    assert.ok(/Directories\.shader\("matrix_rain\.frag\.qsb"\)/.test(canvasQml), "MatrixRainCanvas loads matrix_rain.frag.qsb");

    const lockState = read("services/LockState.qml");
    assert.ok(/function startScreensaver\(preview\)/.test(lockState), "LockState.startScreensaver");
    assert.ok(/function stopScreensaver\(originScreenName\)/.test(lockState), "LockState.stopScreensaver accepts cursor display");
    assert.ok(/function finishScreensaverExit\(\)/.test(lockState), "LockState.finishScreensaverExit");
    assert.ok(/function configureBlast\(originScreenName, startRadiusDesignPx\)/.test(lockState), "LockState.configureBlast shared by unlock and screensaver exit");
    assert.ok(/property string screensaverCursorScreen: ""/.test(lockState), "LockState tracks cursor display during screensaver");
    assert.ok(/function lockFromScreensaver\(\)/.test(lockState), "LockState.lockFromScreensaver");
    assert.ok(/function lockImmediate\(\)/.test(lockState), "LockState.lockImmediate");
    assert.ok(/property bool systemSleeping: false/.test(lockState)
        && /property bool sessionInactive: false/.test(lockState)
        && /property bool switchingUser: false/.test(lockState)
        && /property bool sleptWhileAway: false/.test(lockState)
        && /property bool wakeSettling: false/.test(lockState)
        && /property bool wakeAwaitingFrame: false/.test(lockState)
        && /readonly property int wakeHoldSleepMs: 900/.test(lockState)
        && /readonly property int wakeHoldResumeMs: 700/.test(lockState)
        && /readonly property int wakeSafetyCapMs: 3500/.test(lockState)
        && /readonly property bool renderPaused: root\.systemSleeping \|\| root\.switchingUser \|\| root\.sessionInactive \|\| root\.wakeSettling/.test(lockState)
        && /readonly property string standbyMode:/.test(lockState)
        && /function beginWakeSettle\(kind\)/.test(lockState)
        && /function notifyWakeFrameSwapped\(screenName\)/.test(lockState)
        && /function beginSwitchUser\(\)/.test(lockState)
        && /function setSessionActive\(active, initial\)/.test(lockState)
        && /function beginSleep\(\)/.test(lockState)
        && /function endSleep\(\)/.test(lockState), "LockState tracks frame-gated wake settle, switchingUser, sleptWhileAway, renderPaused, and standbyMode");
    assert.ok(/property bool fadeInOnLock: false/.test(lockState), "LockState.fadeInOnLock");
    assert.ok(/readonly property int lockFadeMs: 350/.test(lockState), "LockState.lockFadeMs");
    assert.ok(/readonly property int unlockBlastMs:[\s\S]*screensaver\.unlockDuration[\s\S]*1200/.test(lockState), "LockState.unlockBlastMs reads screensaver.unlockDuration (default 1200)");
    assert.ok(/readonly property string unlockEasingMode:[\s\S]*screensaver\.unlockEasing/.test(lockState), "LockState.unlockEasingMode reads screensaver.unlockEasing");
    assert.ok(/function beginUnlock\(originScreenName\)/.test(lockState), "LockState.beginUnlock computes continuous multi-monitor shockwave origin");
    assert.ok(/if \(root\.phase === "screensaver"\) \{\s*root\.lockFromScreensaver\(\)/.test(lockState), "lock() hands off seamlessly from screensaver");
    assert.ok(!/lockDelayTimer/.test(lockState), "redundant lockDelayTimer removed from LockState");
    assert.ok(/id: handoffHoldTimer/.test(lockState), "LockState has handoffHoldTimer");

    const lockRing = read("modules/sekai/lock/LockRing.qml");
    assert.ok(/\(LockState\.phase === "locked" && !LockState\.renderPaused\)/.test(lockRing), "LockRing unmaps hidden overlays while renderPaused (sleep/inactive VT/wake settle)");
    assert.ok(/id: matrixRingComp[\s\S]*MatrixRainCanvas/.test(lockRing)
        && /id: textureRingComp[\s\S]*LockTextureCanvas/.test(lockRing)
        && /id: rainLoader[\s\S]*active: win\.ringActive[\s\S]*sourceComponent: LockState\.useTextureBackground \? textureRingComp : matrixRingComp/.test(lockRing),
        "LockRing switches directly between MatrixRainCanvas and LockTextureCanvas without FBO double-pass");
    assert.ok(/unlockCenterX: LockState\.unlockOriginX - win\.screenX/.test(lockRing), "LockRing maps global unlock origin into local monitor X");
    assert.ok(/unlockCenterY: LockState\.unlockOriginY - win\.screenY/.test(lockRing), "LockRing maps global unlock origin into local monitor Y");
    assert.ok(/id: unlockBlastAnim/.test(lockRing), "LockRing drives configurable incineration blast");

    const lockCtx = read("modules/sekai/lock/LockContext.qml");
    assert.ok(/property bool promptVisible: false/.test(lockCtx), "LockContext.promptVisible");
    assert.ok(/property string promptScreen: ""/.test(lockCtx), "LockContext.promptScreen");
    assert.ok(/function wakePrompt\(screenName\)/.test(lockCtx), "LockContext.wakePrompt");
    assert.ok(/function hidePrompt\(\)/.test(lockCtx), "LockContext.hidePrompt");
    assert.ok(/function switchUser\(\)/.test(lockCtx)
        && /LockState\.beginSwitchUser\(\)/.test(lockCtx)
        && /Directories\.script\("system\/switch-user\.sh"\)/.test(lockCtx), "LockContext.switchUser pre-paints static HUD before invoking switch-user.sh");
    assert.ok(/id: promptIdleTimer/.test(lockCtx), "LockContext.promptIdleTimer");

    const surface = read("modules/sekai/lock/LockMatrixSurface.qml");
    assert.ok(/readonly property bool wallpaperReady: true/.test(surface), "LockMatrixSurface immediately ready");
    assert.ok(/id: entryFadeAnim/.test(surface) && /LockState\.fadeInOnLock/.test(surface), "LockMatrixSurface fades rain in from #030604 on manual lock");
    assert.ok(/avoidRect:\s*\(\{[\s\S]*active:\s*root\.promptHere && unlockCardLoader\.item !== null && unlockCardLoader\.item\.visible/.test(surface), "avoidRect tracks lazy unlockCardLoader");
    assert.ok(/Loader\s*\{[\s\S]*id: unlockCardLoader[\s\S]*anchors\.centerIn: parent[\s\S]*LockUnlockCard/.test(surface), "LockUnlockCard lazy-loaded and centered on cursor monitor");
    assert.ok(/property int standbyCommitTick: 0/.test(surface)
        && /root\.standbyCommitTick\+\+/.test(surface), "LockMatrixSurface forces fresh surface commit on resumed() while paused");
    assert.ok(/onFrameSwapped\(\)[\s\S]{0,120}LockState\.notifyWakeFrameSwapped\(root\.screenName\)/.test(surface), "LockMatrixSurface reports per-monitor frameSwapped to gate wake hold timer");
    assert.ok(/Loader\s*\{[\s\S]*id: standbyLoader[\s\S]*active: root\.interactive && LockState\.renderPaused[\s\S]*LockStandbyOverlay[\s\S]*mode: LockState\.standbyMode \|\| "sleep"[\s\S]*commitTick: root\.standbyCommitTick/.test(surface), "LockStandbyOverlay shown across all monitors while renderPaused with sleep/switch/wake/resume mode and commitTick");

    const standby = read("modules/sekai/lock/LockStandbyOverlay.qml");
    assert.ok(/ENTERING STANDBY/.test(standby)
        && /SWITCHING USER/.test(standby)
        && /RETURNING FROM STANDBY/.test(standby)
        && /RESUMING SESSION/.test(standby)
        && /DECKARD'S DECK/.test(standby)
        && /property string mode: "sleep"/.test(standby)
        && /property int commitTick: 0/.test(standby), "LockStandbyOverlay supports Entering Standby, Switching User, Returning From Standby, and Resuming Session HUD modes");
    assert.ok(!/\b(Timer|NumberAnimation|SequentialAnimation|ColorAnimation|FrameAnimation|Behavior)\b/.test(standby.replace(/\/\/[^\n]*/g, "")), "LockStandbyOverlay is 100% static (zero timers or animations during suspend/wake/switch)");

    const overlay = read("modules/sekai/lock/ScreensaverOverlay.qml");
    assert.ok(/WlrLayershell\.layer: WlrLayer\.Overlay/.test(overlay), "ScreensaverOverlay uses Overlay layer");
    assert.ok(/color: "transparent"/.test(overlay), "ScreensaverOverlay is transparent so exit incineration reveals live desktop");
    assert.ok(/activeSaver: LockState\.phase === "screensaver"/.test(overlay)
        && /exitingSaver: LockState\.phase === "screensaver_exiting"/.test(overlay)
        && /visible: win\.activeSaver \|\| win\.exitingSaver \|\| LockState\.screensaverHolding/.test(overlay),
        "ScreensaverOverlay stays visible across screensaver, exit incineration blast, and lock hand-off");
    assert.ok(/id: exitBlastAnim/.test(overlay) && /unlockActive: win\.exitingSaver/.test(overlay),
        "ScreensaverOverlay runs expanding incineration circle on exit");
    assert.ok(/LockState\.screensaverCursorScreen = win\.screenName/.test(overlay),
        "ScreensaverOverlay tracks cursor screen for blast origin");

    const lockscreen = read("modules/sekai/lock/Lockscreen.qml");
    assert.ok(/ScreensaverOverlay \{\}/.test(lockscreen), "Lockscreen mounts ScreensaverOverlay per monitor");
    assert.ok(/target: "screensaver"/.test(lockscreen), "Lockscreen exposes screensaver IPC handler");
    assert.ok(/LockState\.beginUnlock\(lockContext\.promptScreen\)/.test(lockscreen), "Lockscreen passes promptScreen into beginUnlock");
    assert.ok(/Directories\.script\("system\/logind-watch\.sh"\)/.test(lockscreen), "logindWatcher runs scripts/system/logind-watch.sh");
    assert.ok(/ev === "INIT_ACTIVE=false"[\s\S]{0,120}LockState\.setSessionActive\(false, true\)/.test(lockscreen), "INIT_ACTIVE initializes sessionInactive without false wake");
    assert.ok(/ev === "LOCK"[\s\S]{0,60}LockState\.lockImmediate\(\)/.test(lockscreen), "LOCK engages WlSessionLock immediately");
    assert.ok(/ev === "SLEEP_START"[\s\S]{0,80}LockState\.beginSleep\(\)/.test(lockscreen), "SLEEP_START pauses GPU rain and locks immediately");
    assert.ok(/ev === "SLEEP_END"[\s\S]{0,300}LockState\.sessionInactive[\s\S]{0,100}deferredSleepResume = true/.test(lockscreen), "SLEEP_END defers resume and DPMS nudges when waking on an inactive VT");
    assert.ok(/ev === "ACTIVE=false"[\s\S]{0,200}LockState\.setSessionActive\(false, false\)[\s\S]{0,120}lockOnSwitch[\s\S]{0,80}LockState\.lockImmediate\(\)/.test(lockscreen), "ACTIVE=false pauses GPU, stops wake timer, and locks immediately when idle.lock > 0");
    assert.ok(/ev === "ACTIVE=true"[\s\S]{0,500}LockState\.setSessionActive\(true, false\)[\s\S]{0,220}lockContext\.resumed\(\)/.test(lockscreen), "ACTIVE=true enters wake settle and refreshes render & focus on return");
    assert.ok(/id: vtWakeTimer[\s\S]{0,400}LockState\.sessionInactive \|\| LockState\.systemSleeping/.test(lockscreen) && /Directories\.script\("system\/lock-wake\.sh"\)/.test(lockscreen), "Lockscreen gates staggered lock-wake.sh pulses on active non-sleeping session");
    assert.ok(/function switchUser\(\): void\s*\{\s*lockContext\.switchUser\(\)/.test(lockscreen), "Lockscreen exposes ipc call lock switchUser");

    const unlockCard = read("modules/sekai/lock/LockUnlockCard.qml");
    assert.ok(/label: "SWITCH"[\s\S]{0,80}root\.context\.switchUser\(\)/.test(unlockCard), "LockUnlockCard power rail has SWITCH user button");

    const powerStrip = read("modules/sekai/bar/PowerStrip.qml");
    assert.ok(/signal switchUserRequested\(\)/.test(powerStrip) && /"Switch user"/.test(powerStrip), "PowerStrip includes Switch user button");

    const quickSource = read("services/QuickSource.qml");
    assert.ok(/function switchUser\(\)/.test(quickSource)
        && /LockState\.beginSwitchUser\(\)/.test(quickSource)
        && /Directories\.script\("system\/switch-user\.sh"\)/.test(quickSource), "QuickSource.switchUser pre-paints static HUD before switch-user.sh");

    const settings = read("modules/sekai/settings/SettingsPageGeneral.qml");
    assert.ok(/title: "Screensaver"/.test(settings), "Settings has Screensaver card");
    assert.ok(/screensaver\.enabled/.test(settings), "Settings toggles screensaver.enabled");
    assert.ok(/screensaver\.color/.test(settings), "Settings configures screensaver.color");
    assert.ok(/screensaver\.speed/.test(settings), "Settings configures screensaver.speed");
    assert.ok(/screensaver\.unlockEasing/.test(settings), "Settings configures screensaver.unlockEasing");
    assert.ok(/screensaver\.unlockDuration/.test(settings), "Settings configures screensaver.unlockDuration");
    assert.ok(/idle\.screensaver/.test(settings), "Settings configures idle.screensaver");
    assert.ok(!/idle\.lockDelay/.test(settings), "redundant Lock delay removed from Settings");
    assert.ok(/LockState\.startScreensaver\(true\)/.test(settings), "Settings has screensaver preview action");
    assert.ok(!/Lockscreen style/.test(settings), "Legacy Gacha/Calendar style picker removed from Settings");

    const sekaiPopup = read("modules/sekai/bar/SekaiPopup.qml");
    const settingsOverlay = read("modules/sekai/settings/SettingsOverlay.qml");
    assert.ok(/grabWanted:[\s\S]{0,80}LockState\.phase === "idle"/.test(sekaiPopup), "SekaiPopup never holds focus grab during screensaver or lock");
    assert.ok(/target: LockState[\s\S]{0,160}root\.close\(\)/.test(settingsOverlay), "SettingsOverlay closes immediately when screensaver or lock engages");
});

ok("logind-watch.sh handles EMITS_INVALIDATION Active, ActiveSession, Lock, and PrepareForSleep", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-logind-"));
    try {
        const bin = path.join(tmp, "bin");
        fs.mkdirSync(bin);
        const stateFile = path.join(tmp, "active_seq");
        // Initial query -> true; 1st invalidation (leave to GDM) -> false;
        // 2nd invalidation (duplicate seat signal) -> false (deduped);
        // 3rd invalidation (return from GDM) -> true.
        fs.writeFileSync(stateFile, "true\nfalse\nfalse\ntrue\n");

        const stub = (name, body) => fs.writeFileSync(
            path.join(bin, name),
            "#!/bin/sh\n" + body + "\n",
            { mode: 0o755 }
        );
        stub("setpriv", 'shift; shift; exec "$@"');
        stub("busctl", `
if [ "$2" = "call" ] && [ "$6" = "GetSession" ]; then
    echo 'o "/org/freedesktop/login1/session/_32"'
    exit 0
fi
if [ "$2" = "get-property" ] && [ "$6" = "Active" ]; then
    val=$(head -n 1 "${stateFile}")
    tail -n +2 "${stateFile}" > "${stateFile}.tmp" && mv "${stateFile}.tmp" "${stateFile}"
    echo "b $val"
    exit 0
fi
exit 1
`);
        // Emulates real systemd-logind EMITS_INVALIDATION output (NO boolean in PropertiesChanged!)
        stub("dbus-monitor", `
cat <<'EOF'
signal time=1.0 sender=:1.4 -> destination=(null destination) serial=10 path=/org/freedesktop/login1/session/_32; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged
   string "org.freedesktop.login1.Session"
   array [
   ]
   array [
      string "Active"
   ]
signal time=1.1 sender=:1.4 -> destination=(null destination) serial=11 path=/org/freedesktop/login1/seat/seat0; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged
   string "org.freedesktop.login1.Seat"
   array [
   ]
   array [
      string "ActiveSession"
   ]
signal time=2.0 sender=:1.4 -> destination=(null destination) serial=12 path=/org/freedesktop/login1/session/_32; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged
   string "org.freedesktop.login1.Session"
   array [
   ]
   array [
      string "Active"
   ]
signal time=3.0 sender=:1.4 -> destination=(null destination) serial=13 path=/org/freedesktop/login1/session/_32; interface=org.freedesktop.login1.Session; member=Lock
signal time=4.0 sender=:1.4 -> destination=(null destination) serial=14 path=/org/freedesktop/login1; interface=org.freedesktop.login1.Manager; member=PrepareForSleep
   boolean true
signal time=5.0 sender=:1.4 -> destination=(null destination) serial=15 path=/org/freedesktop/login1; interface=org.freedesktop.login1.Manager; member=PrepareForSleep
   boolean false
EOF
`);
        const script = path.join(top, "scripts", "system", "logind-watch.sh");
        const res = spawnSync("sh", [script], {
            env: {
                PATH: bin + ":/usr/bin:/bin",
                XDG_SESSION_ID: "2",
                XDG_SEAT: "seat0",
                USER: "hypr2"
            },
            encoding: "utf8"
        });
        assert.strictEqual(res.status, 0, "logind-watch.sh exited cleanly: " + res.stderr);
        const events = res.stdout.trim().split("\n").filter(Boolean);
        assert.deepStrictEqual(
            events,
            ["INIT_ACTIVE=true", "ACTIVE=false", "ACTIVE=true", "LOCK", "SLEEP_START", "SLEEP_END"],
            "emits initial active state, deduplicated ACTIVE transitions from EMITS_INVALIDATION, plus LOCK and SLEEP events"
        );
    } finally {
        fs.rmSync(tmp, { recursive: true, force: true });
    }
});

ok("lock-wake.sh nudges DPMS and cursor by 1px for both hyprland.lua and hyprland.conf", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-wake-"));
    try {
        const bin = path.join(tmp, "bin");
        const hyprDir = path.join(tmp, "hypr");
        fs.mkdirSync(bin);
        fs.mkdirSync(hyprDir);
        const logFile = path.join(tmp, "calls");

        fs.writeFileSync(path.join(bin, "hyprctl"), `#!/bin/sh
if [ "$1" = "cursorpos" ]; then
    echo "960, 540"
    exit 0
fi
printf '%s\\n' "$*" >> "${logFile}"
`, { mode: 0o755 });

        const script = path.join(top, "scripts", "system", "lock-wake.sh");

        // Lua config mode
        fs.writeFileSync(path.join(hyprDir, "hyprland.lua"), "-- lua\n");
        let res = spawnSync("sh", [script], {
            env: { PATH: bin + ":/usr/bin:/bin", XDG_CONFIG_HOME: tmp, HOME: tmp },
            encoding: "utf8"
        });
        assert.strictEqual(res.status, 0);
        let calls = fs.readFileSync(logFile, "utf8").trim().split("\n");
        assert.deepStrictEqual(calls, [
            'dispatch hl.dsp.dpms({ action = "enable" })',
            'dispatch hl.dsp.cursor.move({ x = 961, y = 540 })',
            'dispatch hl.dsp.cursor.move({ x = 960, y = 540 })'
        ], "hyprland.lua mode enables dpms and nudges cursor 1px and back");

        // Classic hyprland.conf mode
        fs.rmSync(path.join(hyprDir, "hyprland.lua"));
        fs.rmSync(logFile);
        res = spawnSync("sh", [script], {
            env: { PATH: bin + ":/usr/bin:/bin", XDG_CONFIG_HOME: tmp, HOME: tmp },
            encoding: "utf8"
        });
        assert.strictEqual(res.status, 0);
        calls = fs.readFileSync(logFile, "utf8").trim().split("\n");
        assert.deepStrictEqual(calls, [
            'dispatch dpms on',
            'dispatch movecursor 961 540',
            'dispatch movecursor 960 540'
        ], "hyprland.conf mode enables dpms and nudges cursor 1px and back");

        // Inactive VT guard: must NOT touch hyprctl if logind reports Active=false
        fs.rmSync(logFile);
        fs.writeFileSync(path.join(bin, "busctl"), `#!/bin/sh
if [ "$2" = "call" ] && [ "$6" = "GetSession" ]; then
    echo 'o "/org/freedesktop/login1/session/_32"'
    exit 0
fi
if [ "$2" = "get-property" ] && [ "$6" = "Active" ]; then
    echo "b false"
    exit 0
fi
exit 1
`, { mode: 0o755 });
        res = spawnSync("sh", [script], {
            env: { PATH: bin + ":/usr/bin:/bin", XDG_CONFIG_HOME: tmp, HOME: tmp, XDG_SESSION_ID: "2" },
            encoding: "utf8"
        });
        assert.strictEqual(res.status, 0);
        assert.strictEqual(fs.existsSync(logFile), false, "lock-wake.sh refuses to invoke hyprctl while VT is inactive");
    } finally {
        fs.rmSync(tmp, { recursive: true, force: true });
    }
});

ok("switch-user.sh invokes GDM CreateTransientDisplay via busctl", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-switch-"));
    try {
        const bin = path.join(tmp, "bin");
        fs.mkdirSync(bin);
        const logFile = path.join(tmp, "calls");
        fs.writeFileSync(path.join(bin, "busctl"), `#!/bin/sh
printf '%s\\n' "$*" >> "${logFile}"
echo 'o "/org/gnome/DisplayManager/Displays/1"'
exit 0
`, { mode: 0o755 });
        const script = path.join(top, "scripts", "system", "switch-user.sh");
        const res = spawnSync("sh", [script], {
            env: { PATH: bin + ":/usr/bin:/bin" },
            encoding: "utf8"
        });
        assert.strictEqual(res.status, 0, "switch-user.sh exited cleanly");
        const call = fs.readFileSync(logFile, "utf8").trim();
        assert.ok(call.includes("CreateTransientDisplay"), "calls org.gnome.DisplayManager.LocalDisplayFactory.CreateTransientDisplay");
    } finally {
        fs.rmSync(tmp, { recursive: true, force: true });
    }
});

ok("GPU shader pair lock_texture.vert/frag exists, compiled .qsb exist, and textured lockscreen pond-ripple wiring matches", () => {
    assert.ok(exists("shaders/lock_texture.vert.qsb"), "lock_texture.vert.qsb compiled");
    assert.ok(exists("shaders/lock_texture.frag.qsb"), "lock_texture.frag.qsb compiled");
    assert.ok(fs.statSync(path.join(top, "shaders/lock_texture.frag.qsb")).size > 500, "lock_texture.frag.qsb non-empty");

    const vert = read("shaders/lock_texture.vert");
    const frag = read("shaders/lock_texture.frag");
    const vBlock = uniformBlock(vert);
    const fBlock = uniformBlock(frag);
    assert.deepStrictEqual(vBlock, fBlock, "lock_texture vert & frag std140 uniform blocks match exactly");

    const declared = new Set(fBlock.map(l => l.split(/[ ;]+/)[1]));
    const used = new Set([...frag.replace(/\/\/.*/g, "").matchAll(/ubuf\.(\w+)/g)].map(m => m[1]));
    for (const u of used)
        assert.ok(declared.has(u), "lock_texture.frag reads undeclared uniform ubuf." + u);

    const texCanvas = read("modules/sekai/lock/LockTextureCanvas.qml");
    const effect = texCanvas.slice(texCanvas.indexOf("ShaderEffect {"));
    const supplied = new Set([...effect.matchAll(/property \w+ (\w+):/g)].map(m => m[1]));
    for (const d of declared) {
        if (d === "qt_Matrix" || d === "qt_Opacity") continue;
        assert.ok(supplied.has(d), "LockTextureCanvas ShaderEffect supplies uniform `" + d + "`");
    }
    assert.ok(supplied.has("source"), "LockTextureCanvas ShaderEffect supplies sampler2D `source`");
    assert.ok(/rippleDispUv/.test(frag) && /ubuf\.rippleCenter/.test(frag), "lock_texture.frag computes stone-in-a-pond refraction ripples");
    assert.ok(/evalRadialUnlockFire\(/.test(frag) && /if \(dEdge < -72\.0 \* scale\)\s*\{\s*fragColor = vec4\(0\.0\);/.test(frag),
        "lock_texture.frag retains expanding radial unlock incineration with transparent desktop interior");
    assert.ok(/live: false/.test(texCanvas) && /Directories\.shader\("lock_texture\.frag\.qsb"\)/.test(texCanvas),
        "LockTextureCanvas caches texture in non-live ShaderEffectSource and loads lock_texture.frag.qsb");

    const settingsSvc = read("services/SettingsService.qml");
    assert.ok(/"lock\.background":\s*"matrix"/.test(settingsSvc) && /"lock\.textureCleared":\s*false/.test(settingsSvc),
        "SettingsService defaults lock.background to matrix and lock.textureCleared to false");

    const presetSvc = read("services/DesktopPresetService.qml");
    assert.ok(/"lock\.background"/.test(presetSvc) && /"lock\.textureCleared"/.test(presetSvc),
        "DesktopPresetService preserves lock.background and lock.textureCleared across theme presets");

    const wpSvc = read("services/WallpaperService.qml");
    assert.ok(/readonly property bool lockTextureCleared:/.test(wpSvc)
        && /function lockTexturePathFor\(name\)/.test(wpSvc)
        && /images\/default-wallpaper\.png/.test(wpSvc)
        && /function clearLockTexture\(\)/.test(wpSvc),
        "WallpaperService provides lockTextureCleared, lockTexturePathFor with default-wallpaper fallback, and clearLockTexture");

    const wpFace = read("modules/sekai/wallpaperSelector/WallpaperFace.qml");
    assert.ok(/function setLock[\s\S]{0,600}SettingsService\.set\("lock\.textureCleared", false\)[\s\S]{0,120}SettingsService\.set\("lock\.background", "texture"\)/.test(wpFace),
        "WallpaperFace.setLock un-clears texture and switches lockscreen background to texture mode");

    const lockState = read("services/LockState.qml");
    assert.ok(/readonly property bool useTextureBackground: SettingsService\.get\("lock\.background"\) === "texture"/.test(lockState)
        && /property real rippleOriginX:/.test(lockState)
        && /property real rippleOriginY:/.test(lockState)
        && /property int rippleTrigger: 0/.test(lockState)
        && /function triggerPromptRipple\(originScreenName\)/.test(lockState),
        "LockState exposes useTextureBackground and multi-monitor pond-ripple state");

    const lockCtx = read("modules/sekai/lock/LockContext.qml");
    assert.ok(/function wakePrompt\(screenName\)[\s\S]{0,600}LockState\.useTextureBackground[\s\S]{0,160}LockState\.triggerPromptRipple\(root\.promptScreen\)/.test(lockCtx),
        "LockContext.wakePrompt triggers pond-ripple shockwave when opening/moving login window in texture mode");

    const surface = read("modules/sekai/lock/LockMatrixSurface.qml");
    assert.ok(/id: rainLoader[\s\S]{0,120}active: !LockState\.useTextureBackground[\s\S]{0,120}MatrixRainCanvas/.test(surface)
        && /id: textureLoader[\s\S]{0,120}active: LockState\.useTextureBackground[\s\S]{0,120}LockTextureCanvas/.test(surface),
        "LockMatrixSurface switches cleanly between MatrixRainCanvas and LockTextureCanvas");

    const settings = read("modules/sekai/settings/SettingsPageGeneral.qml");
    assert.ok(/title: "Launcher"/.test(settings)
        && /title: "Lockscreen"/.test(settings)
        && /label: "Lockscreen background"/.test(settings)
        && /label: "Select texture"/.test(settings)
        && /label: "Clear texture"/.test(settings)
        && /WallpaperService\.clearLockTexture\(\)/.test(settings)
        && /page\.host\.lockWallpapersRequested\(\)/.test(settings),
        "SettingsPageGeneral has dedicated Lockscreen section with background toggle, select texture, and clear texture");
});

ok("textured lockscreen login window adopts matugen texture colours while black/matrix keep default scheme", () => {
    const themeSvc = read("services/ThemeService.qml");
    assert.ok(/readonly property bool lockTextureNeedsMatugen: SettingsService\.get\("lock\.background"\) === "texture" && !WallpaperService\.lockTextureCleared/.test(themeSvc),
        "ThemeService enables lock matugen whenever lock.background is texture and not cleared");
    assert.ok(/readonly property bool lockMatugenWanted: root\.lockOwnColours \|\| root\.lockTextureNeedsMatugen/.test(themeSvc),
        "ThemeService runs lock matugen for textured lockscreens regardless of active desktop theme");
    assert.ok(/property var lockScreenMatugenColors:/.test(themeSvc)
        && /function refreshLockScreenMatugen\(\)/.test(themeSvc)
        && /function buildLockHudColors\(d\)/.test(themeSvc)
        && /function lockHudColorsFor\(screenName\)/.test(themeSvc),
        "ThemeService extracts per-monitor lockscreen texture colours and maps HUD roles");

    // Extract and run the real buildLockHudColors(d) from ThemeService.qml
    const fnIdx = themeSvc.indexOf("function buildLockHudColors(d)");
    const open = themeSvc.indexOf("{", fnIdx);
    let depth = 0, end = open;
    for (let i = open; i < themeSvc.length; i++) {
        if (themeSvc[i] === "{") depth++;
        else if (themeSvc[i] === "}" && --depth === 0) { end = i; break; }
    }
    const fakeQt = {
        color: hex => ({ hex, r: parseInt(hex.slice(1, 3), 16) / 255, g: parseInt(hex.slice(3, 5), 16) / 255, b: parseInt(hex.slice(5, 7), 16) / 255 }),
        rgba: (r, g, b, a) => ({ r, g, b, a })
    };
    const buildLockHudColors = new Function("Qt", "d", themeSvc.slice(open + 1, end)).bind(null, fakeQt);
    assert.strictEqual(buildLockHudColors(null), null, "null matugen JSON returns null");
    assert.strictEqual(buildLockHudColors({ dark: { primary: "#8dcff1" }, light: {} }), null, "incomplete matugen JSON returns null");
    const mapped = buildLockHudColors({
        dark: {
            primary: "#8dcff1",
            secondary: "#b4cad6",
            tertiary: "#c8c2ea",
            surface: "#0f1417",
            surface_container_lowest: "#0a0f12",
            surface_container: "#1b2023"
        },
        light: { surface: "#f6fafe" }
    });
    assert.strictEqual(mapped.accent.hex, "#8dcff1");
    assert.strictEqual(mapped.accent2.hex, "#c8c2ea");
    assert.strictEqual(mapped.panelBg.hex, "#1b2023");
    assert.strictEqual(mapped.inkMain.hex, "#f6fafe");
    assert.strictEqual(mapped.hudBg.a, 0.94);
    assert.strictEqual(mapped.fieldBg.a, 0.95);
    assert.strictEqual(mapped.inkDim.a, 0.78);

    const surface = read("modules/sekai/lock/LockMatrixSurface.qml");
    assert.ok(/LockUnlockCard\s*\{[\s\S]{0,160}screenName: root\.screenName/.test(surface),
        "LockMatrixSurface passes screenName into LockUnlockCard");

    const card = read("modules/sekai/lock/LockUnlockCard.qml");
    assert.ok(/property string screenName: ""/.test(card)
        && /readonly property var texColors: \(LockState\.useTextureBackground && !WallpaperService\.lockTextureCleared\)[\s\S]{0,120}ThemeService\.lockHudColorsFor\(root\.screenName\)/.test(card)
        && /readonly property color accent: root\.texColors \? root\.texColors\.accent :/.test(card)
        && /readonly property color hudBg: root\.texColors \? root\.texColors\.hudBg :/.test(card)
        && /readonly property color fieldBg: root\.texColors \? root\.texColors\.fieldBg :/.test(card)
        && /readonly property color panelBg: root\.texColors \? root\.texColors\.panelBg :/.test(card)
        && /readonly property color inkMain: root\.texColors \? root\.texColors\.inkMain :/.test(card)
        && /readonly property color inkDim: root\.texColors \? root\.texColors\.inkDim :/.test(card)
        && /panelColor: root\.panelBg/.test(card),
        "LockUnlockCard adopts matugen texture HUD colours when textured and falls back for cleared black / Matrix Rain");

    const texCanvas = read("modules/sekai/lock/LockTextureCanvas.qml");
    assert.ok(/readonly property var texColors: root\.hasTexture \? ThemeService\.lockHudColorsFor\(root\.screenName\) : null/.test(texCanvas)
        && /property color accentColor: root\.texColors \? root\.texColors\.accent : Qt\.color\(String\(Theme\.accentCyan\)\)/.test(texCanvas),
        "LockTextureCanvas harmonizes ripple crest accent with texture colours while keeping Theme.accentCyan on cleared black");
});

console.log("\nmatrix-lock: " + passed + " passed");
