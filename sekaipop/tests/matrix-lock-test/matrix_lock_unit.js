// Unit tests for the Matrix rain screensaver, seamless lock hand-off, and
// unlock-window incineration physics.
// Run:  node tests/matrix-lock-test/matrix_lock_unit.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

// Load the real MatrixRainMath.js (strip QML `.pragma library`).
function loadMath() {
    const src = read("modules/common/functions/MatrixRainMath.js")
        .replace(/^\s*\.pragma\s+library\s*$/m, "");
    const wrapper = new Function(src + "\nreturn { GLYPHS, getState, resetState, columnOverlapsRect, stopRowFor, visibleCellRange, spawnEmbers, stepState, paletteFor };");
    return wrapper();
}

let passed = 0;
function ok(name, fn) {
    fn();
    passed++;
    console.log("  ok  " + name);
}

const MRM = loadMath();

ok("shared per-screen state returns the same instance per monitor and isolates monitors", () => {
    MRM.resetState();
    const a1 = MRM.getState("DP-1", 1920, 1080, 18, 21);
    const a2 = MRM.getState("DP-1", 1920, 1080, 18, 21);
    const b1 = MRM.getState("HDMI-A-1", 1920, 1080, 18, 21);
    assert.strictEqual(a1, a2, "same monitor shares rain columns across overlay & lock surface");
    assert.notStrictEqual(a1, b1, "distinct monitors keep separate states");
    assert.strictEqual(a1.cols.length, Math.ceil(1920 / 18));
    MRM.resetState("DP-1");
    const a3 = MRM.getState("DP-1", 1920, 1080, 18, 21);
    assert.notStrictEqual(a1, a3, "resetState rebuilds the monitor state");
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

ok("visibleCellRange never draws characters inside or below the unlock window", () => {
    const rect = { active: true, x: 700, y: 400, w: 460, h: 280 };
    const cellH = 21;
    const stopRow = MRM.stopRowFor(rect, cellH);
    const rowCount = Math.ceil(1080 / cellH) + 2;

    // Stream head well past the unlock window (e.g. halfway through or below it)
    const blockedCol = { headRow: stopRow + 15, trailLen: 20 };
    const blockedRange = MRM.visibleCellRange(blockedCol, stopRow, true, rowCount);
    assert.ok(blockedRange !== null, "trailing cells above the card still show");
    assert.ok(blockedRange.maxRow <= stopRow, "maxRow never enters unlock card (" + blockedRange.maxRow + " <= " + stopRow + ")");
    assert.ok((blockedRange.maxRow + 1) * cellH <= rect.y, "bottom pixel stays above rect.y");

    // Once the entire tail passes stopRow, nothing is drawn at all (never reappears underneath)
    const pastTailCol = { headRow: stopRow + 30, trailLen: 15 };
    assert.strictEqual(MRM.visibleCellRange(pastTailCol, stopRow, true, rowCount), null, "zero letters below unlock card");

    // Unblocked columns beside the card still fall all the way down
    const freeCol = { headRow: stopRow + 15, trailLen: 20 };
    const freeRange = MRM.visibleCellRange(freeCol, stopRow, false, rowCount);
    assert.ok(freeRange && freeRange.maxRow > stopRow + 10, "free columns flow normally beside the card");
});

ok("stepState incinerates streams touching the unlock window and spawns embers", () => {
    MRM.resetState();
    const st = MRM.getState("DP-1", 1920, 1080, 18, 21);
    const rect = { active: true, x: 700, y: 420, w: 460, h: 280 };
    const stopRow = MRM.stopRowFor(rect, st.cellH);

    // Steady-state card open: park other columns above screen and place one column just above stopRow
    st.wasAvoidActive = true;
    for (const c of st.cols)
        c.headRow = -10;
    const targetCol = st.cols.find(c => MRM.columnOverlapsRect(c.x, st.cellW, rect));
    assert.ok(targetCol, "found a column overlapping rect");
    targetCol.headRow = stopRow - 0.1;
    targetCol.speed = 20;
    targetCol.searing = 0;

    MRM.stepState(st, 0.05, rect, 1000);
    assert.ok(targetCol.searing > 0.5, "contact column ignites searing glow");
    assert.ok(st.embers.length > 0, "incineration spawns embers");
    for (const e of st.embers) {
        assert.ok(e.y <= rect.y + 4, "top-edge ember spawns at or above the unlock window top edge");
    }
});

ok("stepState triggers a pop-in incineration burst when the unlock window opens", () => {
    MRM.resetState();
    const st = MRM.getState("DP-1", 1920, 1080, 18, 21);
    const rectOff = { active: false, x: 0, y: 0, w: 0, h: 0 };
    const rectOn = { active: true, x: 600, y: 360, w: 500, h: 300 };
    const stopRow = MRM.stopRowFor(rectOn, st.cellH);

    // Put multiple overlapping columns squarely across the card area
    for (const c of st.cols) {
        if (MRM.columnOverlapsRect(c.x, st.cellW, rectOn))
            c.headRow = stopRow + 6;
    }

    MRM.stepState(st, 0.033, rectOff, 1000);
    assert.strictEqual(st.embers.length, 0, "no embers when unlock window is hidden");

    MRM.stepState(st, 0.033, rectOn, 1050);
    assert.ok(st.embers.length >= 6, "pop-in burst spawns embers from incinerated columns");
});

ok("stepState 8ms timestamp guard prevents double-stepping across hand-off windows", () => {
    MRM.resetState();
    const st = MRM.getState("DP-1", 1920, 1080, 18, 21);
    const col = st.cols[0];
    col.headRow = 10;
    col.speed = 10;

    MRM.stepState(st, 0.1, null, 2000);
    const afterFirst = col.headRow;
    assert.ok(afterFirst > 10.5, "first step advances rain");

    // Second call 3ms later (e.g. overlapping surface during hand-off) must be ignored
    MRM.stepState(st, 0.1, null, 2003);
    assert.strictEqual(col.headRow, afterFirst, "duplicate call within 8ms is skipped");

    // Next real frame 33ms later advances again
    MRM.stepState(st, 0.1, null, 2036);
    assert.ok(col.headRow > afterFirst + 0.5, "later frame advances normally");
});

ok("paletteFor returns classic #00ff41 by default and theme accent in theme mode", () => {
    const green = MRM.paletteFor("green", "#ff2a85");
    assert.strictEqual(green.primary.toLowerCase(), "#00ff41");
    const theme = MRM.paletteFor("theme", "#ff2a85");
    assert.strictEqual(theme.primary.toLowerCase(), "#ff2a85");
    const fallback = MRM.paletteFor("theme", "");
    assert.strictEqual(fallback.primary.toLowerCase(), "#00ff41");
});

ok("QML wiring: LockState, LockContext, LockMatrixSurface, ScreensaverOverlay, Lockscreen, Settings", () => {
    const lockState = read("services/LockState.qml");
    assert.ok(/function startScreensaver\(preview\)/.test(lockState), "LockState.startScreensaver");
    assert.ok(/function stopScreensaver\(\)/.test(lockState), "LockState.stopScreensaver");
    assert.ok(/function lockFromScreensaver\(\)/.test(lockState), "LockState.lockFromScreensaver");
    assert.ok(/if \(root\.phase === "screensaver"\) \{\s*root\.lockFromScreensaver\(\)/.test(lockState), "lock() hands off seamlessly from screensaver");
    assert.ok(/id: lockDelayTimer/.test(lockState), "LockState has lockDelayTimer");
    assert.ok(/id: handoffHoldTimer/.test(lockState), "LockState has handoffHoldTimer");

    const lockCtx = read("modules/sekai/lock/LockContext.qml");
    assert.ok(/property bool promptVisible: false/.test(lockCtx), "LockContext.promptVisible");
    assert.ok(/property string promptScreen: ""/.test(lockCtx), "LockContext.promptScreen");
    assert.ok(/function wakePrompt\(screenName\)/.test(lockCtx), "LockContext.wakePrompt");
    assert.ok(/function hidePrompt\(\)/.test(lockCtx), "LockContext.hidePrompt");
    assert.ok(/id: promptIdleTimer/.test(lockCtx), "LockContext.promptIdleTimer");

    const surface = read("modules/sekai/lock/LockMatrixSurface.qml");
    assert.ok(/readonly property bool wallpaperReady: true/.test(surface), "LockMatrixSurface immediately ready");
    assert.ok(/avoidRect:\s*\(\{[\s\S]*active:\s*root\.promptHere && unlockCard\.visible/.test(surface), "avoidRect tracks unlockCard");
    assert.ok(/LockUnlockCard\s*\{[\s\S]*anchors\.centerIn: parent/.test(surface), "LockUnlockCard centered on monitor");

    const overlay = read("modules/sekai/lock/ScreensaverOverlay.qml");
    assert.ok(/WlrLayershell\.layer: WlrLayer\.Overlay/.test(overlay), "ScreensaverOverlay uses Overlay layer");
    assert.ok(/activeSaver: LockState\.phase === "screensaver"/.test(overlay)
        && /visible: win\.activeSaver \|\| LockState\.screensaverHolding/.test(overlay),
        "ScreensaverOverlay holds across hand-off");

    const lockscreen = read("modules/sekai/lock/Lockscreen.qml");
    assert.ok(/ScreensaverOverlay \{\}/.test(lockscreen), "Lockscreen mounts ScreensaverOverlay per monitor");
    assert.ok(/target: "screensaver"/.test(lockscreen), "Lockscreen exposes screensaver IPC handler");

    const settings = read("modules/sekai/settings/SettingsPageGeneral.qml");
    assert.ok(/title: "Screensaver"/.test(settings), "Settings has Screensaver card");
    assert.ok(/screensaver\.enabled/.test(settings), "Settings toggles screensaver.enabled");
    assert.ok(/screensaver\.color/.test(settings), "Settings configures screensaver.color");
    assert.ok(/idle\.screensaver/.test(settings), "Settings configures idle.screensaver");
    assert.ok(/idle\.lockDelay/.test(settings), "Settings configures idle.lockDelay");
    assert.ok(/LockState\.startScreensaver\(true\)/.test(settings), "Settings has screensaver preview action");
    assert.ok(!/Lockscreen style/.test(settings), "Legacy Gacha/Calendar style picker removed from Settings");
});

console.log("\nmatrix-lock: " + passed + " passed");
