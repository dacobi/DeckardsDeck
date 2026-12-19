pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// What version this shell is, whether a newer one exists, and what changed.
// The work is scripts/system/update-check.sh (a git checkout, an installed copy
// or an optional URL to a VERSION file; see its header). The changelog is
// CHANGELOG.md next to shell.qml.
//
// It also looks by itself (while "updates.shellNotify" is on, the default): once
// shortly after the shell starts and then every "updates.shellHours" hours. When
// such a look finds a newer version it sends ONE notification for it (the shell
// is the notification daemon, so it shows on the phone like any other) and
// remembers which version that was (`seen`, kept in ~/.cache/sekaipop/update-seen
// by the script), so it never repeats for the same one, also after a restart. A
// look you asked for yourself (the page, the button) counts as seen and sends
// nothing. Nothing is sent for an installed copy with no version mark yet
// (`unknown`: it can't tell if it is behind), and not while Game Mode is on
// (it waits for the next look). With the setting off nothing here touches the
// network until you press Check for updates.
//
//   status   "idle"      never asked yet
//            "checking"  asking
//            "current"   up to date
//            "behind"    a newer version exists (`behind` commits, or `latest`)
//            "nosource"  nothing to compare with (no git, no URL)
//            "error"     couldn't ask (`reason` says why)
Singleton {
    id: root

    property string version: ""
    // A git checkout (the shell folder is a clone, or the sekaipop/ folder of one).
    property bool isGit: false
    // An installed copy (what install.sh makes): updated by downloading the
    // newest commit from GitHub and swapping the folder. See update-check.sh.
    property bool managed: false
    // Installed copy with no commit mark yet: can't tell if it is current.
    property bool unknown: false
    readonly property bool canApply: isGit || managed
    property string branch: ""
    property string commit: ""
    property string remote: ""

    property string status: "idle"
    property int behind: 0
    property string latest: ""
    // Short id of the newest version out there (a commit, or the VERSION text).
    property string rev: ""
    // The id the user was last told about (or looked at themselves).
    property string seen: ""
    // True while the look in progress was asked for by the user.
    property bool byUser: false
    readonly property bool watching: SettingsService.flag("updates.shellNotify")
    readonly property bool edgy: true
    property string reason: ""
    property double checkedAt: 0
    // Commits an update would bring: [{ hash, subject, age }]
    property var pending: []
    // CHANGELOG.md as [{ title, items: [text] }], newest first.
    property var changelog: []

    property bool updating: false
    property string updateMessage: ""
    // Why the last Update now didn't apply ("" while it worked or hasn't run).
    // Kept apart from updateMessage so the page can show it whole, not elided
    // into a button's subtitle (issue #21).
    property string updateError: ""

    // ===== Forked dacobi/hyprflow release status =====
    property string hyprflowRepo: "dacobi/hyprflow"
    property string hyprflowStatus: "idle"   // idle | checking | current | behind | missing | error
    property string hyprflowVersion: ""
    property string hyprflowTag: ""
    property string hyprflowLatest: ""
    property string hyprflowReason: ""
    property bool hyprflowInstalled: false
    property bool hyprflowFork: false
    property double hyprflowCheckedAt: 0
    property string hyprflowSeen: ""
    property bool hyprflowByUser: false
    property bool hyprflowUpdating: false
    property string hyprflowUpdateMessage: ""
    property string hyprflowUpdateError: ""

    readonly property bool hyprflowNeedsUpdate: root.hyprflowStatus === "behind" || root.hyprflowStatus === "missing"

    // ===== Opt-in yt-dlp (yt-dlp/yt-dlp) release status for EOX =====
    readonly property bool ytdlpOptedIn: SettingsService.flag("eox.ytdlpEnabled")
    property string ytdlpRepo: "yt-dlp/yt-dlp"
    property string ytdlpStatus: "idle"      // idle | checking | current | behind | missing | error
    property string ytdlpVersion: ""
    property string ytdlpTag: ""
    property string ytdlpLatest: ""
    property string ytdlpReason: ""
    property bool ytdlpInstalled: false
    property double ytdlpCheckedAt: 0
    property string ytdlpSeen: ""
    property bool ytdlpByUser: false
    property bool ytdlpUpdating: false
    property string ytdlpUpdateMessage: ""
    property string ytdlpUpdateError: ""

    readonly property bool ytdlpNeedsUpdate: root.ytdlpOptedIn && (root.ytdlpStatus === "behind" || root.ytdlpStatus === "missing")
    readonly property bool anyUpdateAvailable: (root.status === "behind" && !root.unknown) || root.hyprflowNeedsUpdate || root.ytdlpNeedsUpdate

    readonly property string script: Directories.script("system/update-check.sh")
    readonly property string hyprflowScript: Directories.script("system/install-hyprflow.sh")
    readonly property string ytdlpScript: Directories.script("system/install-ytdlp.sh")

    function parseKv(text) {
        const out = {}
        for (const line of text.split("\n")) {
            const i = line.indexOf("=")
            if (i > 0)
                out[line.slice(0, i)] = line.slice(i + 1).trim()
        }
        return out
    }

    // `byUser` is true for a look somebody asked for (the page, the button).
    function check(byUser) {
        root.checkHyprflow(byUser)
        if (root.ytdlpOptedIn)
            root.checkYtdlp(byUser)
        if (checker.running) {
            if (byUser === true)
                root.byUser = true
            return
        }
        root.byUser = byUser === true
        // A look the timers start leaves a known answer on screen (so the About tab's
        // badge does not blink every few hours); only the first one shows "checking".
        if (byUser === true || root.status === "idle" || root.status === "error")
            root.status = "checking"
        root.reason = ""
        checker.running = true
    }

    function checkHyprflow(byUser) {
        if (hyprflowChecker.running) {
            if (byUser === true)
                root.hyprflowByUser = true
            return
        }
        root.hyprflowByUser = byUser === true
        if (byUser === true || root.hyprflowStatus === "idle" || root.hyprflowStatus === "error")
            root.hyprflowStatus = "checking"
        root.hyprflowReason = ""
        hyprflowChecker.running = true
    }

    function announceHyprflow() {
        if (!root.hyprflowNeedsUpdate || root.hyprflowLatest === "" || root.hyprflowLatest === root.hyprflowSeen)
            return
        if (!root.hyprflowByUser && root.watching && GameModeService.enabled)
            return
        root.hyprflowSeen = root.hyprflowLatest
        hyprflowSeenWriter.exec(["sh", root.script, "seen-hyprflow", root.hyprflowLatest])
        if (!root.watching || root.hyprflowByUser)
            return
        const what = root.hyprflowStatus === "missing"
            ? "hyprflow " + root.hyprflowLatest + " is ready to install."
            : "hyprflow " + root.hyprflowLatest + " is available on " + root.hyprflowRepo + "."
        const title = root.edgy ? "SYSTEM // HYPRFLOW UPDATE" : "hyprflow update available"
        Quickshell.execDetached(["notify-send", "-a", "Deckard's Deck", "-i", "material:system_update",
            title, what + " Open Settings \u2192 About / Update to install it."])
    }

    function updateHyprflow() {
        if (hyprflowUpdater.running)
            return
        root.hyprflowUpdating = true
        root.hyprflowUpdateMessage = ""
        root.hyprflowUpdateError = ""
        hyprflowUpdater.running = true
    }

    function checkYtdlp(byUser) {
        if (!root.ytdlpOptedIn) {
            root.ytdlpStatus = "idle"
            root.ytdlpReason = ""
            return
        }
        if (ytdlpChecker.running) {
            if (byUser === true)
                root.ytdlpByUser = true
            return
        }
        root.ytdlpByUser = byUser === true
        if (byUser === true || root.ytdlpStatus === "idle" || root.ytdlpStatus === "error")
            root.ytdlpStatus = "checking"
        root.ytdlpReason = ""
        ytdlpChecker.running = true
    }

    function announceYtdlp() {
        if (!root.ytdlpNeedsUpdate || root.ytdlpLatest === "" || root.ytdlpLatest === root.ytdlpSeen)
            return
        if (!root.ytdlpByUser && root.watching && GameModeService.enabled)
            return
        root.ytdlpSeen = root.ytdlpLatest
        ytdlpSeenWriter.exec(["sh", root.script, "seen-ytdlp", root.ytdlpLatest])
        if (!root.watching || root.ytdlpByUser)
            return
        const what = root.ytdlpStatus === "missing"
            ? "yt-dlp " + root.ytdlpLatest + " is ready to install."
            : "yt-dlp " + root.ytdlpLatest + " is available on " + root.ytdlpRepo + "."
        const title = root.edgy ? "SYSTEM // YT-DLP UPDATE" : "yt-dlp update available"
        Quickshell.execDetached(["notify-send", "-a", "Deckard's Deck", "-i", "material:system_update",
            title, what + " Open Settings \u2192 About / Update to install it."])
    }

    function updateYtdlp() {
        if (ytdlpUpdater.running)
            return
        root.ytdlpUpdating = true
        root.ytdlpUpdateMessage = ""
        root.ytdlpUpdateError = ""
        ytdlpUpdater.running = true
    }

    // One notification per newer version (whether found by timer or manual check).
    function announce() {
        if (root.status !== "behind" || root.unknown || root.rev === "" || root.rev === root.seen)
            return
        if (!root.byUser && root.watching && GameModeService.enabled)
            return
        root.seen = root.rev
        seenWriter.exec(["sh", root.script, "seen", root.rev])
        if (!root.watching)
            return
        const what = root.isGit && root.behind > 0
            ? root.behind + (root.behind === 1 ? " new commit is" : " new commits are") + " waiting upstream."
            : (!root.isGit && !root.managed && root.latest !== "" ? "Version " + root.latest + " is out." : "A newer version is on GitHub.")
        const title = root.edgy ? "SYSTEM // UPDATE AVAILABLE" : "Deckard's Deck update available"
        Quickshell.execDetached(["notify-send", "-a", "Deckard's Deck", "-i", "material:system_update",
            title, what + " Open Settings \u2192 About / Update to install it."])
    }

    function update() {
        if (updater.running)
            return
        root.updating = true
        root.updateMessage = ""
        root.updateError = ""
        updater.running = true
    }

    // Cheap and local; runs once at startup.
    Process {
        running: true
        command: ["sh", root.script, "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const kv = root.parseKv(text)
                root.version = kv.version || ""
                root.isGit = kv.git === "yes"
                root.managed = kv.managed === "yes"
                root.branch = kv.branch || ""
                root.commit = kv.commit || ""
                root.remote = kv.remote || ""
            }
        }
    }

    // Talks to the network (git fetch / curl), only when asked.
    Process {
        id: checker
        command: ["sh", root.script, "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const kv = root.parseKv(text)
                root.behind = Number(kv.behind || 0)
                root.latest = kv.latest || ""
                root.rev = kv.rev || ""
                root.unknown = kv.unknown === "yes"
                root.reason = kv.reason || ""
                root.status = kv.status || "error"
                root.checkedAt = Date.now()
                if (root.status === "behind" && root.isGit)
                    logger.running = true
                else
                    root.pending = []
                root.announce()
            }
        }
        onExited: code => {
            if (code !== 0 && root.status === "checking") {
                root.status = "error"
                root.reason = "the update check failed"
            }
        }
    }

    // What the user was last told about: read once at startup, written when it changes.
    Process {
        running: true
        command: ["sh", root.script, "seen"]
        stdout: StdioCollector {
            onStreamFinished: root.seen = text.trim()
        }
    }

    Process {
        id: seenWriter
    }

    Process {
        running: true
        command: ["sh", root.script, "seen-hyprflow"]
        stdout: StdioCollector {
            onStreamFinished: root.hyprflowSeen = text.trim()
        }
    }

    Process {
        id: hyprflowSeenWriter
    }

    Process {
        id: hyprflowChecker
        command: ["bash", root.hyprflowScript, "--check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const kv = root.parseKv(text)
                if (kv.repo)
                    root.hyprflowRepo = kv.repo
                root.hyprflowInstalled = kv.installed === "yes"
                root.hyprflowFork = kv.fork === "yes"
                root.hyprflowVersion = kv.version || ""
                root.hyprflowTag = kv.tag || ""
                root.hyprflowLatest = kv.latest || ""
                root.hyprflowReason = kv.reason || ""
                root.hyprflowStatus = kv.status || "error"
                root.hyprflowCheckedAt = Date.now()
                root.announceHyprflow()
            }
        }
        onExited: code => {
            if (code !== 0 && root.hyprflowStatus === "checking") {
                root.hyprflowStatus = "error"
                root.hyprflowReason = "couldn't check hyprflow release"
            }
        }
    }

    Process {
        id: hyprflowUpdater
        command: ["env", "NO_COLOR=1", "bash", root.hyprflowScript, "--force"]
        property string lastErr: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(s => s.trim()).filter(s => s !== "")
                root.hyprflowUpdateMessage = lines.length > 0 ? lines[lines.length - 1].replace(/^[•✔!✘]\s*/, "") : ""
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(s => s.trim()).filter(s => s !== "")
                hyprflowUpdater.lastErr = lines.length > 0 ? lines[lines.length - 1].replace(/^[•✔!✘]\s*/, "") : ""
            }
        }
        onExited: code => {
            root.hyprflowUpdating = false
            if (code === 0) {
                root.hyprflowUpdateError = ""
                root.checkHyprflow(true)
            } else {
                root.hyprflowUpdateError = hyprflowUpdater.lastErr || root.hyprflowUpdateMessage || "couldn't update hyprflow"
            }
        }
    }

    Process {
        running: true
        command: ["sh", root.script, "seen-ytdlp"]
        stdout: StdioCollector {
            onStreamFinished: root.ytdlpSeen = text.trim()
        }
    }

    Process {
        id: ytdlpSeenWriter
    }

    Process {
        id: ytdlpChecker
        command: ["bash", root.ytdlpScript, "--check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const kv = root.parseKv(text)
                if (kv.repo)
                    root.ytdlpRepo = kv.repo
                root.ytdlpInstalled = kv.installed === "yes"
                root.ytdlpVersion = kv.version || ""
                root.ytdlpTag = kv.tag || ""
                root.ytdlpLatest = kv.latest || ""
                root.ytdlpReason = kv.reason || ""
                root.ytdlpStatus = kv.status || "error"
                root.ytdlpCheckedAt = Date.now()
                root.announceYtdlp()
            }
        }
        onExited: code => {
            if (code !== 0 && root.ytdlpStatus === "checking") {
                root.ytdlpStatus = "error"
                root.ytdlpReason = "couldn't check yt-dlp release"
            }
        }
    }

    Process {
        id: ytdlpUpdater
        command: ["env", "NO_COLOR=1", "bash", root.ytdlpScript, "--force"]
        property string lastErr: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(s => s.trim()).filter(s => s !== "")
                root.ytdlpUpdateMessage = lines.length > 0 ? lines[lines.length - 1].replace(/^[•✔!✘]\s*/, "") : ""
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(s => s.trim()).filter(s => s !== "")
                ytdlpUpdater.lastErr = lines.length > 0 ? lines[lines.length - 1].replace(/^[•✔!✘]\s*/, "") : ""
            }
        }
        onExited: code => {
            root.ytdlpUpdating = false
            if (code === 0) {
                root.ytdlpUpdateError = ""
                root.checkYtdlp(true)
            } else {
                root.ytdlpUpdateError = ytdlpUpdater.lastErr || root.ytdlpUpdateMessage || "couldn't update yt-dlp"
            }
        }
    }

    // A first look a little after the start (the network is often not up yet in the
    // very first seconds), then regularly. Both only run while the setting is on.
    Timer {
        interval: 10 * 1000
        running: root.watching
        onTriggered: root.check()
    }

    Timer {
        interval: Math.max(1, SettingsService.get("updates.shellHours")) * 3600 * 1000
        running: root.watching
        repeat: true
        onTriggered: root.check()
    }

    Process {
        id: logger
        command: ["sh", root.script, "log"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = []
                for (const line of text.split("\n")) {
                    const p = line.split("|")
                    if (p.length >= 3)
                        list.push({ hash: p[0], subject: p.slice(1, -1).join("|"), age: p[p.length - 1] })
                }
                root.pending = list
            }
        }
    }

    Process {
        id: updater
        command: ["sh", root.script, "apply"]
        stdout: StdioCollector {
            onStreamFinished: root.updateMessage = text.trim().split("\n").slice(-1)[0] || ""
        }
        onExited: code => {
            if (code === 0) {
                // The new files are on disk: start the shell again from them, as a new
                // process. A reload in this one can keep failing on Qt state left from
                // the old files ("FaceKey is not a type", issue #79), which only a new
                // process clears; see restart-shell.sh. `updating` stays true on
                // purpose, so the file watcher (see shell.qml) stays paused until then.
                Quickshell.execDetached(["setsid", "sh", Directories.script("system/restart-shell.sh"), Quickshell.shellDir])
            } else {
                root.updating = false
                root.updateMessage = root.updateMessage || "the update didn't apply"
                root.updateError = root.updateMessage
            }
        }
    }

    // ===== changelog =====
    function parseChangelog(text) {
        const out = []
        let cur = null
        for (const raw of text.split("\n")) {
            const line = raw.trim()
            if (line.startsWith("## ")) {
                cur = { title: line.slice(3), items: [] }
                out.push(cur)
            } else if (cur && line.startsWith("- ")) {
                cur.items.push(line.slice(2).replace(/`/g, ""))
            }
        }
        return out
    }

    FileView {
        path: Quickshell.shellDir + "/CHANGELOG.md"
        onLoaded: root.changelog = root.parseChangelog(text())
        onLoadFailed: root.changelog = []
    }
}
