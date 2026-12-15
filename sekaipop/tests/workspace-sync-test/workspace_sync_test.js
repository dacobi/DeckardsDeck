// Multi-mode workspace synchronization: verifies logical/physical workspace
// mapping, per-monitor occupied/scope isolation across all four modes
// (default, combined, separate, partial), legacy combineScreens migration,
// startup normalization, IPC handlers, Settings UI, and keybind wiring.
// Run:  node tests/workspace-sync-test/workspace_sync_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const repoRoot = path.join(top, "..");
const src = fs.readFileSync(path.join(top, "services/WorkspaceSyncService.qml"), "utf8");
const barSrc = fs.readFileSync(path.join(top, "modules/sekai/bar/Bar.qml"), "utf8");
const overviewSrc = fs.readFileSync(path.join(top, "modules/sekai/overview/Overview.qml"), "utf8");
const controlSrc = fs.readFileSync(path.join(top, "modules/sekai/settings/WorkspaceModeControl.qml"), "utf8");
const hyprPageSrc = fs.readFileSync(path.join(top, "modules/sekai/settings/SettingsPageHyprland.qml"), "utf8");
const barPageSrc = fs.readFileSync(path.join(top, "modules/sekai/settings/SettingsPageBar.qml"), "utf8");
const settingsSrc = fs.readFileSync(path.join(top, "services/SettingsService.qml"), "utf8");
const presetSrc = fs.readFileSync(path.join(top, "services/DesktopPresetService.qml"), "utf8");
const keybindsSrc = fs.readFileSync(path.join(repoRoot, "hypr/hyprland/keybinds.lua"), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

// ---- Mode resolution & legacy fallback ----
const resolveMode = (rawMode, legacyCombine) => {
    const raw = String(rawMode || "").trim();
    if (raw === "default" || raw === "combined" || raw === "separate" || raw === "partial")
        return raw;
    return legacyCombine ? "combined" : "default";
};

ok(resolveMode("", false) === "default", "empty mode + combineScreens=false resolves to default");
ok(resolveMode("", true) === "combined", "empty mode + combineScreens=true falls back to combined");
ok(resolveMode("separate", false) === "separate", "explicit separate mode resolves to separate");
ok(resolveMode("partial", false) === "partial", "explicit partial mode resolves to partial");
ok(resolveMode("default", true) === "default", "explicit default overrides legacy flag");

// ---- Logical/physical slice math across modes ----
const usesSlices = mode => mode === "combined" || mode === "separate" || mode === "partial";
const logicalId = (rawId, mode) => {
    const id = Number(rawId);
    if (!Number.isFinite(id) || id <= 0) return rawId;
    if (!usesSlices(mode)) return id;
    return ((id - 1) % 10) + 1;
};
const physicalIdFor = (idx, logicalWs, mode) => {
    const ws = Math.max(1, Math.round(Number(logicalWs) || 1));
    if (!usesSlices(mode)) return ws;
    const k = ((ws - 1) % 10) + 1;
    return idx * 10 + k;
};

for (const mode of ["combined", "separate", "partial"]) {
    ok(logicalId(1, mode) === 1 && logicalId(11, mode) === 1 && logicalId(21, mode) === 1,
        mode + ": physical workspaces 1, 11, 21 all map to logical workspace 1");
    ok(logicalId(2, mode) === 2 && logicalId(12, mode) === 2 && logicalId(22, mode) === 2,
        mode + ": physical workspaces 2, 12, 22 all map to logical workspace 2");
    ok(physicalIdFor(0, 1, mode) === 1 && physicalIdFor(1, 1, mode) === 11 && physicalIdFor(2, 1, mode) === 21,
        mode + ": logical workspace 1 maps to 1, 11, 21 across 3 monitors");
}
ok(logicalId(12, "default") === 12 && physicalIdFor(1, 3, "default") === 3,
    "default mode preserves raw Hyprland workspace IDs");

// ---- Scope isolation math (belongsToScope / occupiedWorkspacesFor) ----
const mons = [
    { id: 0, name: "DP-1" },
    { id: 1, name: "DP-2" },
    { id: 2, name: "HDMI-A-1" }
];
const isCombined = (mode, excluded, name) =>
    mode === "combined" || (mode === "partial" && !excluded.includes(name));
const belongsToScope = (rawId, monName, mode, excluded) => {
    if (mode === "default" || mode === "combined") return true;
    const sliceIdx = Math.floor((rawId - 1) / 10);
    const monIdx = mons.findIndex(m => m.name === monName);
    if (mode === "separate") return sliceIdx === monIdx;
    if (mode === "partial") {
        if (!isCombined(mode, excluded, monName)) return sliceIdx === monIdx;
        if (sliceIdx < 0 || sliceIdx >= mons.length) return false;
        return isCombined(mode, excluded, mons[sliceIdx].name);
    }
    return true;
};
const occupiedFor = (rawOccupied, monName, mode, excluded) =>
    Array.from(new Set(rawOccupied
        .filter(id => belongsToScope(id, monName, mode, excluded))
        .map(id => logicalId(id, mode))));

// Windows on DP-1 ws 1 (1), DP-2 ws 2 (12), HDMI-A-1 ws 3 (23)
const sampleOccupied = [1, 12, 23];
assert.deepStrictEqual(occupiedFor(sampleOccupied, "DP-1", "combined", []), [1, 2, 3]);
assert.deepStrictEqual(occupiedFor(sampleOccupied, "DP-1", "separate", []), [1]);
assert.deepStrictEqual(occupiedFor(sampleOccupied, "DP-2", "separate", []), [2]);
assert.deepStrictEqual(occupiedFor(sampleOccupied, "HDMI-A-1", "separate", []), [3]);
// Partial combine with HDMI-A-1 excluded: DP-1 + DP-2 share [1, 2]; HDMI-A-1 sees only [3]
assert.deepStrictEqual(occupiedFor(sampleOccupied, "DP-1", "partial", ["HDMI-A-1"]), [1, 2]);
assert.deepStrictEqual(occupiedFor(sampleOccupied, "DP-2", "partial", ["HDMI-A-1"]), [1, 2]);
assert.deepStrictEqual(occupiedFor(sampleOccupied, "HDMI-A-1", "partial", ["HDMI-A-1"]), [3]);
n += 7;

// ---- WorkspaceSyncService wiring ----
ok(/readonly property string mode:/.test(src), "exposes effective mode property");
ok(/readonly property bool usesSlices:/.test(src), "exposes usesSlices property across combined/separate/partial");
ok(/readonly property var excludedMonitors:/.test(src), "parses excludedMonitors list from settings");
ok(/function setMode\(nextMode\)/.test(src), "provides setMode() syncing mode and legacy combineScreens");
ok(/function toggleExcludedMonitor\(name\)/.test(src), "provides toggleExcludedMonitor()");
ok(/function clearExcludedMonitors\(\)/.test(src), "provides clearExcludedMonitors()");
ok(/function isMonitorExcluded\(monOrNameOrId\)/.test(src), "provides isMonitorExcluded()");
ok(/function isMonitorCombined\(monOrNameOrId\)/.test(src), "provides isMonitorCombined()");
ok(/function belongsToScope\(rawWorkspaceId,\s*monitor\)/.test(src), "provides belongsToScope() for bar/overview isolation");
ok(/function occupiedWorkspacesFor\(monitor\)/.test(src), "provides per-monitor occupiedWorkspacesFor()");
ok(/function syncGroupToLogical\(logicalWs/.test(src), "provides syncGroupToLogical() for combined group only");
ok(/function focusSingleMonitorLogical\(monOrName,\s*logicalWs\)/.test(src), "provides focusSingleMonitorLogical() for separate/excluded monitors");
ok(/function enterSlicedMode\(targetMode\)/.test(src), "provides enterSlicedMode() for default -> sliced transitions");
ok(/function moveActiveWindowToLogical\(logicalWs\)/.test(src), "provides moveActiveWindowToLogical()");
ok(/function stepWorkspace\(delta\)/.test(src), "provides stepWorkspace()");

// ---- Startup sync & IPC wiring ----
ok(/property bool _startupSyncDone: false/.test(src), "tracks whether initial login workspace-1 sync has settled");
ok(/Timer \{\s*id: startupSyncTimer/.test(src), "has bounded startupSyncTimer for verification retries");
ok(/function allMonitorsAtLogical\(logicalWs\)/.test(src), "verifies every monitor matches i * 10 + k");
ok(/function ensureStartupWorkspaceOne\(\)/.test(src), "defines ensureStartupWorkspaceOne()");
ok(/root\.syncAllToLogical\(1,\s*focusName,\s*true\)/.test(src), "startup sync targets logical workspace 1 across all sliced modes");
ok(/Component\.onCompleted:[\s\S]{0,240}root\.ensureStartupWorkspaceOne\(\)/.test(src), "runs startup sync from Component.onCompleted if SettingsService is already loaded");
ok(/target: SettingsService[\s\S]{0,240}root\.ensureStartupWorkspaceOne\(\)/.test(src), "runs startup sync when SettingsService finishes loading");
ok(/if \(!SettingsService\.touched && !root\._startupSyncDone\)\s*\{\s*root\.ensureStartupWorkspaceOne\(\)/.test(src), "restored sliced mode on login syncs to workspace 1 while live toggle preserves current workspace");
ok(/function focus\(ws: string\): void/.test(src) && /function moveWindow\(ws: string\): void/.test(src) && /function step\(delta: string\): void/.test(src),
    "exposes workspaces IPC focus, moveWindow, and step");

// ---- Settings, Bar, Overview, UI & Keybinds wiring ----
ok(/"workspaces\.mode":\s*""/.test(settingsSrc), "SettingsService defines workspaces.mode default");
ok(/"workspaces\.excludedMonitors":\s*""/.test(settingsSrc), "SettingsService defines workspaces.excludedMonitors default");
ok(/"workspaces\.excludedMonitors"/.test(presetSrc), "DesktopPresetService preserves workspaces.excludedMonitors across presets");
ok(/WorkspaceSyncService\.occupiedWorkspacesFor\(monitor\)/.test(barSrc), "Bar queries per-monitor occupiedWorkspacesFor(monitor)");
ok(/WorkspaceSyncService\.belongsToScope\(d\.workspace\.id,\s*root\.overviewMonitor\)/.test(overviewSrc), "Overview filters windows by monitor scope");
ok(/WorkspaceSyncService\.activeWorkspaceFor\(m\)/.test(overviewSrc), "Overview reads activeWorkspaceFor(m)");
ok(/id:\s*"separate"/.test(controlSrc) && /id:\s*"partial"/.test(controlSrc) && /WorkspaceSyncService\.toggleExcludedMonitor/.test(controlSrc),
    "WorkspaceModeControl offers all 4 modes and clickable monitor exclusion");
ok(/DM\.view\(root\.screens/.test(controlSrc), "WorkspaceModeControl renders scaled monitor layout via DisplayMath.view");
ok(/WorkspaceModeControl\s*\{/.test(hyprPageSrc), "SettingsPageHyprland embeds WorkspaceModeControl");
ok(/WorkspaceModeControl\s*\{/.test(barPageSrc), "SettingsPageBar embeds WorkspaceModeControl");
ok(/workspaces focus /.test(keybindsSrc) && /workspaces moveWindow /.test(keybindsSrc),
    "keybinds.lua routes Super+1..0 and Super+Alt+1..0 through workspaces IPC with fallback");

console.log("workspace-sync: " + n + " checks passed");
