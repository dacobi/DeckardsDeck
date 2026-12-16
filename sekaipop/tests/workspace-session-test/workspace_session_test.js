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
    echo "  -w, --workspace <MONITOR:ID>"
    exit 0
fi
if [ "$1" = "restore" ] && [ "$2" = "--help" ]; then
    echo "Usage: hyprflow restore [OPTIONS] [NAME]"
    echo "  -w, --workspace <MONITOR:ID>"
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
    touch "${sessionsDir}/\${name}.json"
    exit 0
fi
if [ "$1" = "restore" ]; then
    shift
    name="latest"
    while [ $# -gt 0 ]; do
        case "$1" in
            -w|--workspace) shift ;;
            *) name="$1" ;;
        esac
        shift
    done
    if [ -f "${sessionsDir}/\${name}.json" ]; then
        exit 0
    fi
    echo "Error: session '$name' not found" >&2
    exit 1
fi
exit 0
`, { mode: 0o755 });

    const mockOldFork = path.join(tmp, "hyprflow-old");
    fs.writeFileSync(mockOldFork, `#!/bin/sh
if [ "$1" = "save" ] && [ "$2" = "--help" ]; then
    echo "Usage: hyprflow save [--workspace <ID>] [NAME]"
    exit 0
fi
if [ "$1" = "restore" ] && [ "$2" = "--help" ]; then
    echo "Usage: hyprflow restore [NAME]"
    exit 0
fi
exit 0
`, { mode: 0o755 });

    const run = (args, extraEnv) => spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            HYPRFLOW_BIN: mockHyprflow,
            HYPRFLOW_SESSIONS_DIR: sessionsDir,
            HYPRCTL_BIN: mockHyprctl,
            NOTIFY_BIN: mockNotify,
        }, extraEnv || {})
    });

    const readLog = f => fs.existsSync(f) ? fs.readFileSync(f, "utf8") : "";
    const clearLogs = () => {
        if (fs.existsSync(logFile)) fs.unlinkSync(logFile);
        if (fs.existsSync(notifyLog)) fs.unlinkSync(notifyLog);
    };

    // 1. Default save-workspace reads both .monitor and .id from hyprctl activeworkspace -j (DP-3:4)
    clearLogs();
    const rSaveSingle = run(["save-workspace"]);
    ok(rSaveSingle.status === 0, "save-workspace via hyprctl exits 0: " + rSaveSingle.stderr);
    ok(readLog(logFile).includes("save -w DP-3:4 --force ws-DP-3-4"), "calls hyprflow save -w DP-3:4 --force ws-DP-3-4");
    ok(readLog(notifyLog).includes("Workspace 4 (DP-3) saved"), "sends Workspace 4 (DP-3) saved notification");

    // 2. Default restore-workspace restores ws-DP-3-4 with -w DP-3:4
    clearLogs();
    const rRestSingle = run(["restore-workspace"]);
    ok(rRestSingle.status === 0, "restore-workspace via hyprctl exits 0: " + rRestSingle.stderr);
    ok(readLog(logFile).includes("restore -w DP-3:4 ws-DP-3-4"), "calls hyprflow restore -w DP-3:4 ws-DP-3-4");
    ok(readLog(notifyLog).includes("Workspace 4 (DP-3) restored"), "sends Workspace 4 (DP-3) restored notification");

    // 3. Separate / partial monitors with same logical workspace 1 stay completely distinct
    clearLogs();
    const rSaveDp2 = run(["save-workspace", "--label", "Workspace 1 (DP-2)", "DP-2:1:1"]);
    const rSaveDp3 = run(["save-workspace", "--label", "Workspace 1 (DP-3)", "DP-3:11:1"]);
    ok(rSaveDp2.status === 0 && rSaveDp3.status === 0, "saving logical workspace 1 on DP-2 and DP-3 succeeds");
    const sepLog = readLog(logFile);
    ok(sepLog.includes("save -w DP-2:1 --force ws-DP-2-1"), "DP-2 ws 1 saved as ws-DP-2-1");
    ok(sepLog.includes("save -w DP-3:11 --force ws-DP-3-1"), "DP-3 ws 1 saved as ws-DP-3-1");

    // 3b. Restoring DP-3 ws 1 after monitor index changes (physical 11 -> physical 1) remaps cleanly
    clearLogs();
    const rRestRemap = run(["restore-workspace", "--label", "Workspace 1 (DP-3)", "DP-3:1:1"]);
    ok(rRestRemap.status === 0, "remapped restore-workspace exits 0");
    ok(readLog(logFile).includes("restore -w DP-3:1 ws-DP-3-1"), "remaps ws-DP-3-1 onto DP-3:1");

    // 4. Combined workspace saves & restores multiple monitor slices (DP-3:12:2, HDMI-A-1:22:2)
    clearLogs();
    const rSaveComb = run(["save-workspace", "--label", "Workspace 2 (combined)", "DP-3:12:2", "HDMI-A-1:22:2"]);
    ok(rSaveComb.status === 0, "combined save-workspace exits 0");
    const combLog = readLog(logFile);
    ok(combLog.includes("save -w DP-3:12 --force ws-DP-3-2") && combLog.includes("save -w HDMI-A-1:22 --force ws-HDMI-A-1-2"),
        "saves both combined monitor slices ws-DP-3-2 and ws-HDMI-A-1-2");
    ok(readLog(notifyLog).includes("Workspace 2 (combined) saved"), "notifies with friendly combined label");

    clearLogs();
    const rRestComb = run(["restore-workspace", "--label", "Workspace 2 (combined)", "DP-3:12:2", "HDMI-A-1:22:2"]);
    ok(rRestComb.status === 0, "combined restore-workspace exits 0");
    const combRestLog = readLog(logFile);
    ok(combRestLog.includes("restore -w DP-3:12 ws-DP-3-2") && combRestLog.includes("restore -w HDMI-A-1:22 ws-HDMI-A-1-2"),
        "restores both combined slices with monitor-qualified targets");

    // 5. Restore missing workspace sends clean "No saved snapshot" notice
    clearLogs();
    const rMissing = run(["restore-workspace", "--label", "Workspace 9 (DP-3)", "DP-3:19:9"]);
    ok(rMissing.status !== 0, "missing workspace returns non-zero");
    ok(readLog(notifyLog).includes("No saved snapshot for Workspace 9 (DP-3)"), "notifies when snapshot does not exist");

    // 6. Full session save & restore
    clearLogs();
    const rSaveAll = run(["save-session"]);
    ok(rSaveAll.status === 0 && readLog(logFile).includes("save --force latest"), "save-session saves latest");
    clearLogs();
    const rRestAll = run(["restore-session"]);
    ok(rRestAll.status === 0 && readLog(logFile).includes("restore latest"), "restore-session restores latest");

    // 7. Older hyprflow without restore --workspace fails cleanly with upgrade message
    clearLogs();
    const rOld = run(["save-workspace"], { HYPRFLOW_BIN: mockOldFork });
    ok(rOld.status !== 0 && rOld.stderr.includes("install-hyprflow.sh"), "detects outdated hyprflow lacking restore --workspace");
    ok(readLog(notifyLog).includes("Updated hyprflow fork required"), "notifies user when hyprflow needs update");

    // 8. Auto recreate workspace on first create (monitor-qualified, session-scoped)
    const seenFile1 = path.join(tmp, "seen-session-1");
    const seenFile2 = path.join(tmp, "seen-session-2");

    // 8a. First create for DP-3:1 restores ws-DP-3-1 once
    clearLogs();
    const rAuto1 = run(["auto-restore-workspace", "--label", "Workspace 1 (DP-3)", "DP-3:11:1"], {
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAuto1.status === 0, "auto-restore-workspace exits 0 on first create");
    ok(readLog(logFile).includes("restore -w DP-3:11 ws-DP-3-1"), "auto-restore-workspace restores ws-DP-3-1");
    ok(readLog(notifyLog).includes("Workspace 1 (DP-3) auto-restored"), "notifies on auto-restore");

    // 8b. DP-2:1 is tracked independently from DP-3:1 and restores its own snapshot
    clearLogs();
    const rAutoDp2 = run(["auto-restore-workspace", "--label", "Workspace 1 (DP-2)", "DP-2:1:1"], {
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAutoDp2.status === 0 && readLog(logFile).includes("restore -w DP-2:1 ws-DP-2-1"),
        "DP-2:1 auto-restores independently of DP-3:1");

    // 8c. Second visit to DP-3:1 in same session is a silent no-op
    clearLogs();
    const rAuto2 = run(["auto-restore-workspace", "--label", "Workspace 1 (DP-3)", "DP-3:11:1"], {
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAuto2.status === 0 && readLog(logFile).trim() === "" && readLog(notifyLog).trim() === "",
        "second auto-restore in same session is a silent no-op");

    // 8d. Missing snapshot exits 0 completely silently
    clearLogs();
    const rAutoMissing = run(["auto-restore-workspace", "--label", "Workspace 8 (DP-3)", "DP-3:18:8"], {
        SEKAIPOP_SEEN_FILE: seenFile1
    });
    ok(rAutoMissing.status === 0 && readLog(logFile).trim() === "" && readLog(notifyLog).trim() === "",
        "missing snapshot auto-restore exits 0 silently");

    // 8e. list-seen & mark-seen track MONITOR:LOGICAL keys cleanly
    const rMark = run(["mark-seen", "HDMI-A-1:5"], { SEKAIPOP_SEEN_FILE: seenFile1 });
    ok(rMark.status === 0, "mark-seen exits 0");
    const rList = run(["list-seen"], { SEKAIPOP_SEEN_FILE: seenFile1 });
    ok(rList.status === 0 && rList.stdout.includes("DP-3:1") && rList.stdout.includes("DP-2:1") && rList.stdout.includes("HDMI-A-1:5"),
        "list-seen returns monitor-qualified seen keys");

    // 8f. Fresh login session allows DP-3:1 to auto-restore once again
    clearLogs();
    const rFresh = run(["auto-restore-workspace", "--label", "Workspace 1 (DP-3)", "DP-3:11:1"], {
        SEKAIPOP_SEEN_FILE: seenFile2
    });
    ok(rFresh.status === 0 && readLog(logFile).includes("restore -w DP-3:11 ws-DP-3-1"),
        "new Hyprland session restores DP-3:1 again on first create");

    // 8g. Concurrent multi-monitor auto-restore calls are serialized via flock (no interleaving)
    const seqLog = path.join(tmp, "seq.log");
    const lockFile = path.join(tmp, "restore.lock");
    const seenFile3 = path.join(tmp, "seen-session-3");
    const slowHyprflow = path.join(tmp, "mock-hyprflow-slow");
    fs.writeFileSync(slowHyprflow, `#!/usr/bin/env bash
if [ "$2" = "--help" ]; then
    echo "Usage: hyprflow $1 [--workspace <MONITOR:ID>]"
    exit 0
fi
if [ "$1" = "restore" ]; then
    echo "BEGIN:$4" >> "${seqLog}"
    sleep 0.15
    echo "END:$4" >> "${seqLog}"
fi
exit 0
`, { mode: 0o755 });

    const env3 = Object.assign({}, process.env, {
        HYPRFLOW_BIN: slowHyprflow,
        HYPRFLOW_SESSIONS_DIR: sessionsDir,
        HYPRCTL_BIN: mockHyprctl,
        NOTIFY_BIN: mockNotify,
        SEKAIPOP_SEEN_FILE: seenFile3,
        SEKAIPOP_RESTORE_LOCK: lockFile
    });
    const rConc = spawnSync("bash", [
        "-c",
        `bash "$1" auto-restore-workspace --label "WS 1 (DP-2)" DP-2:1:1 &
         p1=$!
         bash "$1" auto-restore-workspace --label "WS 1 (DP-3)" DP-3:11:1 &
         p2=$!
         wait "$p1" "$p2"`,
        "sh",
        script
    ], { env: env3, encoding: "utf8" });
    ok(rConc.status === 0, "concurrent auto-restore calls both exit 0: " + rConc.stderr);
    const seqLines = readLog(seqLog).trim().split("\n").filter(Boolean);
    ok(seqLines.length === 4, "both concurrent auto-restores executed: " + JSON.stringify(seqLines));
    const first = seqLines[0].replace(/^BEGIN:/, "");
    const second = seqLines[2].replace(/^BEGIN:/, "");
    ok(seqLines[0] === "BEGIN:" + first && seqLines[1] === "END:" + first
        && seqLines[2] === "BEGIN:" + second && seqLines[3] === "END:" + second
        && first !== second,
        "concurrent auto-restores are strictly serialized without interleaving: " + JSON.stringify(seqLines));

    // 8h. Spawned background GUI children must NOT inherit FD 9 or hold the flock after hyprflow exits
    const lockFile2 = path.join(tmp, "restore-fd-leak.lock");
    const childPidFile = path.join(tmp, "spawned-app.pid");
    const spawningHyprflow = path.join(tmp, "mock-hyprflow-spawner");
    fs.writeFileSync(spawningHyprflow, `#!/usr/bin/env bash
if [ "$2" = "--help" ]; then
    echo "Usage: hyprflow $1 [--workspace <MONITOR:ID>]"
    exit 0
fi
if [ "$1" = "restore" ]; then
    sleep 10 </dev/null >/dev/null 2>&1 &
    echo $! > "${childPidFile}"
fi
exit 0
`, { mode: 0o755 });

    const env4 = Object.assign({}, process.env, {
        HYPRFLOW_BIN: spawningHyprflow,
        HYPRFLOW_SESSIONS_DIR: sessionsDir,
        HYPRCTL_BIN: mockHyprctl,
        NOTIFY_BIN: mockNotify,
        SEKAIPOP_RESTORE_LOCK: lockFile2
    });
    const rFirst = spawnSync("bash", [script, "restore-workspace", "--label", "WS 1 (DP-3)", "DP-3:11:1"], {
        env: env4, encoding: "utf8", timeout: 3000
    });
    ok(rFirst.status === 0, "first restore with detached child app exits 0");
    const t0 = Date.now();
    const rSecond = spawnSync("bash", [script, "restore-workspace", "--label", "WS 1 (DP-2)", "DP-2:1:1"], {
        env: env4, encoding: "utf8", timeout: 3000
    });
    const elapsed = Date.now() - t0;
    try {
        const pid = parseInt(fs.readFileSync(childPidFile, "utf8").trim(), 10);
        if (Number.isFinite(pid) && pid > 0) process.kill(pid, "SIGTERM");
    } catch (_) {}
    ok(rSecond.status === 0 && elapsed < 2000,
        "second restore does not block on detached child process (elapsed=" + elapsed + "ms)");
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}

// 9. Wiring checks across WorkspaceSyncService, KeyBinds, KeybindsLayout, Extras
const wsSrc = fs.readFileSync(path.join(top, "services/WorkspaceSyncService.qml"), "utf8");
const kbSrc = fs.readFileSync(path.join(top, "modules/common/functions/KeyBinds.js"), "utf8");
const klSrc = fs.readFileSync(path.join(top, "modules/sekai/keybinds/KeybindsLayout.js"), "utf8");
const exSrc = fs.readFileSync(path.join(top, "modules/common/functions/Extras.js"), "utf8");

ok(/function saveWorkspace\(\):\s*void/.test(wsSrc) && /function restoreWorkspace\(\):\s*void/.test(wsSrc),
    "WorkspaceSyncService exposes saveWorkspace and restoreWorkspace IPC");
ok(/function saveSession\(\):\s*void/.test(wsSrc) && /function restoreSession\(\):\s*void/.test(wsSrc),
    "WorkspaceSyncService exposes saveSession and restoreSession IPC");
ok(/workspace-session\.sh/.test(wsSrc), "WorkspaceSyncService invokes workspace-session.sh");
ok(/seenKey:\s*m\.name \+ ":" \+ k/.test(wsSrc) && /spec:\s*m\.name \+ ":" \+ phys \+ ":" \+ k/.test(wsSrc),
    "WorkspaceSyncService emits monitor-qualified specs and seenKeys");

for (const id of ["savews", "restorews", "savesession", "restoresession"]) {
    ok(kbSrc.includes('id: "' + id + '"'), "KeyBinds.js defines action " + id);
    ok(klSrc.includes(id + ":"), "KeybindsLayout.js defines short label for " + id);
    ok(exSrc.includes('id: "' + id + '"'), "Extras.js defines launcher action " + id);
}

console.log("workspace-session: " + n + " checks passed");
