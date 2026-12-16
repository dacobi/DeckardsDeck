// Tests scripts/hyprland/workspace-session.sh end-to-end with mock hyprflow,
// hyprctl, and notify-send binaries, plus WorkspaceSyncService, KeyBinds,
// KeybindsLayout, and Extras wiring.
// Run:  node sekaipop/tests/workspace-session-test/workspace_session_test.js
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { spawnSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const script = path.join(top, "scripts/hyprland/workspace-session.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-ws-sess-"));
try {
    const logFile = path.join(tmp, "calls.log");
    const notifyLog = path.join(tmp, "notify.log");
    const sessionsDir = path.join(tmp, "sessions");
    fs.mkdirSync(sessionsDir, { recursive: true });

    const mockHyprctl = path.join(tmp, "hyprctl");
    fs.writeFileSync(mockHyprctl, `#!/bin/sh
if [ "$1" = "activeworkspace" ] && [ "$2" = "-j" ]; then
    echo '{"id": 4, "name": "4", "monitor": "DP-3"}'
    exit 0
fi
exit 1
`, { mode: 0o755 });

    const mockNotify = path.join(tmp, "notify-send");
    fs.writeFileSync(mockNotify, `#!/bin/sh
printf '%s\\n' "$*" >> "${notifyLog}"
`, { mode: 0o755 });

    const mockHyprflow = path.join(tmp, "hyprflow");
    fs.writeFileSync(mockHyprflow, `#!/bin/sh
printf '%s\\n' "$*" >> "${logFile}"
if [ "$1" = "save" ] && [ "$2" = "--help" ]; then
    echo "Usage: hyprflow save [OPTIONS] [NAME]"
    echo "  -w, --workspace <ID>"
    exit 0
fi
if [ "$1" = "save" ]; then
    shift
    name="latest"
    while [ $# -gt 0 ]; do
        case "$1" in
            -w|--workspace) shift ;;
            -f|--force) ;;
            *) name="$1" ;;
        esac
        shift
    done
    touch "${sessionsDir}/$name"
    exit 0
fi
if [ "$1" = "restore" ]; then
    name="\${2:-latest}"
    if [ -f "${sessionsDir}/$name" ]; then
        exit 0
    fi
    echo "Error: session '$name' not found" >&2
    exit 1
fi
exit 0
`, { mode: 0o755 });

    const mockUpstream = path.join(tmp, "hyprflow-upstream");
    fs.writeFileSync(mockUpstream, `#!/bin/sh
if [ "$1" = "save" ] && [ "$2" = "--help" ]; then
    echo "Usage: hyprflow save [NAME]"
    exit 0
fi
exit 0
`, { mode: 0o755 });

    const run = (args, extraEnv) => spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            HYPRFLOW_BIN: mockHyprflow,
            HYPRCTL_BIN: mockHyprctl,
            NOTIFY_BIN: mockNotify,
        }, extraEnv || {})
    });

    const readLog = f => fs.existsSync(f) ? fs.readFileSync(f, "utf8") : "";
    const clearLogs = () => {
        if (fs.existsSync(logFile)) fs.unlinkSync(logFile);
        if (fs.existsSync(notifyLog)) fs.unlinkSync(notifyLog);
    };

    // 1. Default save-workspace resolves active workspace ID from hyprctl activeworkspace -j (4)
    clearLogs();
    const rSaveSingle = run(["save-workspace"]);
    ok(rSaveSingle.status === 0, "save-workspace via hyprctl exits 0: " + rSaveSingle.stderr);
    ok(readLog(logFile).includes("save -w 4 --force ws-4"), "calls hyprflow save -w 4 --force ws-4");
    ok(readLog(notifyLog).includes("Workspace 4 saved"), "sends Workspace 4 saved notification");

    // 2. Default restore-workspace restores ws-4 via hyprctl activeworkspace -j
    clearLogs();
    const rRestSingle = run(["restore-workspace"]);
    ok(rRestSingle.status === 0, "restore-workspace via hyprctl exits 0: " + rRestSingle.stderr);
    ok(readLog(logFile).includes("restore ws-4"), "calls hyprflow restore ws-4");
    ok(readLog(notifyLog).includes("Workspace 4 restored"), "sends Workspace 4 restored notification");

    // 3. Combined workspace saves & restores multiple monitor slices (2, 12)
    clearLogs();
    const rSaveComb = run(["save-workspace", "--label", "Workspace 2 (combined)", "2", "12"]);
    ok(rSaveComb.status === 0, "combined save-workspace exits 0");
    const combLog = readLog(logFile);
    ok(combLog.includes("save -w 2 --force ws-2") && combLog.includes("save -w 12 --force ws-12"),
        "saves both combined monitor slices ws-2 and ws-12");
    ok(readLog(notifyLog).includes("Workspace 2 (combined) saved"), "notifies with friendly combined label");

    clearLogs();
    const rRestComb = run(["restore-workspace", "--label", "Workspace 2 (combined)", "2", "12"]);
    ok(rRestComb.status === 0, "combined restore-workspace exits 0");
    const combRestLog = readLog(logFile);
    ok(combRestLog.includes("restore ws-2") && combRestLog.includes("restore ws-12"),
        "restores both combined slices");

    // 4. Restore missing workspace sends clean "No saved snapshot" notice
    clearLogs();
    const rMissing = run(["restore-workspace", "--label", "Workspace 9", "9"]);
    ok(rMissing.status !== 0, "missing workspace returns non-zero");
    ok(readLog(notifyLog).includes("No saved snapshot for Workspace 9"), "notifies when snapshot does not exist");

    // 5. Full session save & restore
    clearLogs();
    const rSaveAll = run(["save-session"]);
    ok(rSaveAll.status === 0 && readLog(logFile).includes("save --force latest"), "save-session saves latest");
    clearLogs();
    const rRestAll = run(["restore-session"]);
    ok(rRestAll.status === 0 && readLog(logFile).includes("restore latest"), "restore-session restores latest");

    // 6. Upstream non-forked hyprflow without --workspace fails cleanly with message
    clearLogs();
    const rUpstream = run(["save-workspace"], { HYPRFLOW_BIN: mockUpstream });
    ok(rUpstream.status !== 0 && rUpstream.stderr.includes("--workspace"), "detects missing --workspace fork support");
    ok(readLog(notifyLog).includes("Forked hyprflow required"), "notifies user when forked binary is missing");

    // 7. Auto recreate workspace on first create (session-scoped)
    const autoSessionsDir = path.join(tmp, "auto-sessions");
    fs.mkdirSync(autoSessionsDir, { recursive: true });
    fs.writeFileSync(path.join(autoSessionsDir, "ws-2.json"), '{"name":"ws-2"}');
    const seenFile1 = path.join(tmp, "seen-session-1");
    const seenFile2 = path.join(tmp, "seen-session-2");

    // 7a. First create with saved snapshot restores once
    clearLogs();
    const rAuto1 = run(["auto-restore-workspace", "--label", "Workspace 2", "2"], {
        HYPRFLOW_SESSIONS_DIR: autoSessionsDir,
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAuto1.status === 0, "auto-restore-workspace exits 0 on first create");
    ok(readLog(logFile).includes("restore ws-2"), "auto-restore-workspace restores existing ws-2 snapshot");
    ok(readLog(notifyLog).includes("Workspace 2 auto-restored"), "notifies on auto-restore");

    // 7b. Second visit in same session is a silent no-op (never duplicates apps)
    clearLogs();
    const rAuto2 = run(["auto-restore-workspace", "--label", "Workspace 2", "2"], {
        HYPRFLOW_SESSIONS_DIR: autoSessionsDir,
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAuto2.status === 0, "second auto-restore in same session exits 0");
    ok(readLog(logFile).trim() === "", "second auto-restore does not invoke hyprflow again");
    ok(readLog(notifyLog).trim() === "", "second auto-restore emits no notification");

    // 7c. Missing snapshot exits 0 completely silently (no error toast)
    clearLogs();
    const rAutoMissing = run(["auto-restore-workspace", "--label", "Workspace 8", "8"], {
        HYPRFLOW_SESSIONS_DIR: autoSessionsDir,
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAutoMissing.status === 0, "missing snapshot auto-restore exits 0 silently");
    ok(readLog(logFile).trim() === "", "missing snapshot auto-restore does not call hyprflow");
    ok(readLog(notifyLog).trim() === "", "missing snapshot auto-restore emits zero notification");

    // 7d. list-seen & mark-seen track session IDs cleanly
    const rMark = run(["mark-seen", "5"], { SEKAIPOP_SEEN_FILE: seenFile1 });
    ok(rMark.status === 0, "mark-seen exits 0");
    const rList = run(["list-seen"], { SEKAIPOP_SEEN_FILE: seenFile1 });
    ok(rList.status === 0 && rList.stdout.includes("2") && rList.stdout.includes("8") && rList.stdout.includes("5"),
        "list-seen returns all tracked IDs for current session");

    // 7e. Fresh login session (new seen file) allows ws-2 to auto-restore once again
    clearLogs();
    const rFresh = run(["auto-restore-workspace", "--label", "Workspace 2", "2"], {
        HYPRFLOW_SESSIONS_DIR: autoSessionsDir,
        SEKAIPOP_SEEN_FILE: seenFile2
    });
    ok(rFresh.status === 0 && readLog(logFile).includes("restore ws-2"),
        "new Hyprland session restores ws-2 again on first create");
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}

// 7. Wiring checks across WorkspaceSyncService, KeyBinds, KeybindsLayout, Extras
const wsSrc = fs.readFileSync(path.join(top, "services/WorkspaceSyncService.qml"), "utf8");
const kbSrc = fs.readFileSync(path.join(top, "modules/common/functions/KeyBinds.js"), "utf8");
const klSrc = fs.readFileSync(path.join(top, "modules/sekai/keybinds/KeybindsLayout.js"), "utf8");
const exSrc = fs.readFileSync(path.join(top, "modules/common/functions/Extras.js"), "utf8");

ok(/function saveWorkspace\(\):\s*void/.test(wsSrc) && /function restoreWorkspace\(\):\s*void/.test(wsSrc),
    "WorkspaceSyncService exposes saveWorkspace and restoreWorkspace IPC");
ok(/function saveSession\(\):\s*void/.test(wsSrc) && /function restoreSession\(\):\s*void/.test(wsSrc),
    "WorkspaceSyncService exposes saveSession and restoreSession IPC");
ok(/workspace-session\.sh/.test(wsSrc), "WorkspaceSyncService invokes workspace-session.sh");

for (const id of ["savews", "restorews", "savesession", "restoresession"]) {
    ok(kbSrc.includes('id: "' + id + '"'), "KeyBinds.js defines action " + id);
    ok(klSrc.includes(id + ":"), "KeybindsLayout.js defines short label for " + id);
    ok(exSrc.includes('id: "' + id + '"'), "Extras.js defines launcher action " + id);
}

console.log("workspace-session: " + n + " checks passed");
