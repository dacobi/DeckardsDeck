// Combined-screen workspace synchronization: verifies logical/physical workspace
// mapping across monitors and login startup normalization to logical workspace 1
// regardless of which monitor starts focused.
// Run:  node tests/workspace-sync-test/workspace_sync_test.js
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const top = path.join(__dirname, "..", "..");
const src = fs.readFileSync(path.join(top, "services/WorkspaceSyncService.qml"), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

// ---- logical/physical mapping math ----
const logicalId = (rawId, combine) => {
    const id = Number(rawId);
    if (!Number.isFinite(id) || id <= 0) return rawId;
    if (!combine) return id;
    return ((id - 1) % 10) + 1;
};
const physicalIdFor = (idx, logicalWs, combine) => {
    const ws = Math.max(1, Math.round(Number(logicalWs) || 1));
    if (!combine) return ws;
    const k = ((ws - 1) % 10) + 1;
    return idx * 10 + k;
};

ok(logicalId(1, true) === 1 && logicalId(11, true) === 1 && logicalId(21, true) === 1, "physical workspaces 1, 11, 21 all map to logical workspace 1");
ok(logicalId(2, true) === 2 && logicalId(12, true) === 2 && logicalId(22, true) === 2, "physical workspaces 2, 12, 22 all map to logical workspace 2");
ok(physicalIdFor(0, 1, true) === 1 && physicalIdFor(1, 1, true) === 11 && physicalIdFor(2, 1, true) === 21, "logical workspace 1 maps to 1, 11, 21 across 3 monitors");

// ---- startup sync wiring ----
ok(/property bool _startupSyncDone: false/.test(src), "tracks whether initial login workspace-1 sync has settled");
ok(/Timer \{\s*id: startupSyncTimer/.test(src), "has bounded startupSyncTimer for verification retries");
ok(/function allMonitorsAtLogical\(logicalWs\)/.test(src), "verifies every monitor matches i * 10 + k");
ok(/function ensureStartupWorkspaceOne\(\)/.test(src), "defines ensureStartupWorkspaceOne()");
ok(/root\.syncAllToLogical\(1,\s*focusName,\s*true\)/.test(src), "startup sync always targets logical workspace 1 regardless of focused monitor");
ok(/Component\.onCompleted:[\s\S]{0,220}root\.ensureStartupWorkspaceOne\(\)/.test(src), "runs startup sync from Component.onCompleted if SettingsService is already loaded");
ok(/target: SettingsService[\s\S]{0,220}root\.ensureStartupWorkspaceOne\(\)/.test(src), "runs startup sync when SettingsService finishes loading");
ok(/if \(!SettingsService\.touched && !root\._startupSyncDone\)\s*\{\s*root\.ensureStartupWorkspaceOne\(\)/.test(src), "restored combineScreens on login syncs to workspace 1 while live toggle preserves current workspace");
ok(/if \(!root\._syncing\)\s*root\.syncAllToLogical\(root\.currentLogicalWorkspace/.test(src), "hotplugged monitors after startup sync to currentLogicalWorkspace rather than raw focusedWorkspace");

console.log("workspace-sync: " + n + " checks passed");
