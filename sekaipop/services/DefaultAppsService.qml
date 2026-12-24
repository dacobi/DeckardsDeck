pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "../modules/common/functions/BrowserLaunch.js" as BL
import "../modules/common/functions/TerminalLaunch.js" as TL

// Unified Default Applications manager (Settings -> General -> Default apps).
// Detects installed terminals, browsers, file managers, code editors, and text
// editors, persists choices in SettingsService ("apps.*"), updates Hyprland's
// app keybinds & $TERMINAL via scripts/system/default-apps.sh, and updates XDG
// defaults (default-web-browser, inode/directory).
Singleton {
    id: root

    readonly property string script: Directories.script("system/default-apps.sh")
    readonly property string browserLauncherScript: Directories.script("system/launch-browser.sh")

    // Launches a Quickshell DesktopEntry, wrapping Terminal=true apps in the
    // configured terminal emulator (Quickshell's DesktopEntry.execute() ignores
    // runInTerminal) and routing single-instance browsers through
    // launch-browser.sh so they open a new window (and last_used profile for Chromium).
    function launchDesktopEntry(entry) {
        if (!entry)
            return
        const argv = BL.cleanCommand(entry)
        if (TL.shouldRunInTerminal(entry) && argv.length > 0) {
            const spec = TL.buildTerminalLaunch(root.effectiveTerminal, argv, {
                title: TL.cleanTitle(entry),
                appClass: TL.cleanAppClass(entry),
                workingDirectory: TL.cleanWorkingDirectory(entry)
            })
            if (spec && spec.command.length > 0) {
                if (spec.workingDirectory !== "")
                    Quickshell.execDetached({ command: spec.command, workingDirectory: spec.workingDirectory })
                else
                    Quickshell.execDetached(spec.command)
                return
            }
        }
        if (argv.length > 0 && BL.managedBrowserKind(argv) !== "") {
            Quickshell.execDetached(["bash", root.browserLauncherScript].concat(argv))
            return
        }
        if (typeof entry.execute === "function")
            entry.execute()
    }

    // Fallback launcher for a raw Exec string (e.g. LauncherBar item.exec).
    function launchExecString(execStr) {
        const s = String(execStr || "").trim()
        if (s === "")
            return
        const argv = BL.splitExecString(s)
        if (argv.length > 0 && BL.managedBrowserKind(argv) !== "") {
            Quickshell.execDetached(["bash", root.browserLauncherScript].concat(argv))
            return
        }
        Quickshell.execDetached(["sh", "-c", s])
    }

    // True when a DesktopEntry, LauncherBar item, WM class, or binary name supports
    // Chromium's native Profile Picker.
    function supportsProfilePicker(subject) {
        if (!subject)
            return false
        if (BL.supportsProfilePicker(subject))
            return true
        if (typeof subject === "string") {
            try {
                const entry = DesktopEntries.heuristicLookup(subject)
                if (entry && BL.supportsProfilePicker(entry))
                    return true
            } catch (e) {}
        }
        return false
    }

    // Opens Chromium's native Profile Picker (bare browser launch without --new-window
    // or --profile-directory). Accepts a DesktopEntry, LauncherBar item, WM class,
    // binary name, or empty string (defaults to configured Chromium browser or Chrome).
    function launchProfilePicker(subject) {
        let cmd = BL.profilePickerCommand(subject)
        if (cmd === "" && typeof subject === "string" && subject.trim() !== "") {
            try {
                const entry = DesktopEntries.heuristicLookup(subject.trim())
                if (entry)
                    cmd = BL.profilePickerCommand(entry)
            } catch (e) {}
        }
        if (cmd === "" && subject && typeof subject === "object") {
            const lookupKey = subject.id || subject.wmClass || subject["class"] || ""
            if (lookupKey !== "") {
                try {
                    const entry = DesktopEntries.heuristicLookup(String(lookupKey))
                    if (entry)
                        cmd = BL.profilePickerCommand(entry)
                } catch (e) {}
            }
        }
        if (cmd === "" && root.browser !== "" && BL.binKind(root.browser) === "chromium")
            cmd = root.browser
        const argv = ["bash", root.browserLauncherScript, "--profile-picker"]
        if (cmd !== "")
            argv.push(cmd)
        Quickshell.execDetached(argv)
    }

    readonly property string terminal: String(SettingsService.get("apps.terminal") || "").trim()
    readonly property string browser: String(SettingsService.get("apps.browser") || "").trim()
    readonly property string fileManager: String(SettingsService.get("apps.fileManager") || "").trim()
    readonly property string codeEditor: String(SettingsService.get("apps.codeEditor") || "").trim()
    readonly property string textEditor: String(SettingsService.get("apps.textEditor") || "").trim()

    property var detected: ({
        terminal: [],
        browser: [],
        fileManager: [],
        codeEditor: [],
        textEditor: [],
        systemBrowser: "",
        systemFileManager: ""
    })
    property bool loaded: false
    property bool _startupApplied: false

    readonly property string effectiveTerminal: {
        if (root.terminal !== "")
            return root.terminal
        const upd = String(SettingsService.get("updates.terminal") || "").trim()
        if (upd !== "")
            return upd
        const list = root.detected.terminal || []
        return list.length > 0 ? String(list[0].id || "kitty") : "kitty"
    }

    function iconFor(kind) {
        if (kind === "terminal") return "terminal"
        if (kind === "browser") return "public"
        if (kind === "fileManager") return "folder_open"
        if (kind === "codeEditor") return "code"
        if (kind === "textEditor") return "edit_note"
        return "apps"
    }

    function currentFor(kind) {
        if (kind === "terminal") return root.terminal
        if (kind === "browser") return root.browser
        if (kind === "fileManager") return root.fileManager
        if (kind === "codeEditor") return root.codeEditor
        if (kind === "textEditor") return root.textEditor
        return ""
    }

    function optionsFor(kind) {
        const icon = root.iconFor(kind)
        const out = [{ id: "", label: "Automatic", icon: "auto_mode" }]
        const list = (root.detected && Array.isArray(root.detected[kind])) ? root.detected[kind] : []
        const seen = {}
        for (let i = 0; i < list.length; i++) {
            const item = list[i]
            if (!item || !item.id || seen[item.id])
                continue
            seen[item.id] = true
            out.push({ id: String(item.id), label: String(item.label || item.id), icon: icon })
        }
        const cur = root.currentFor(kind)
        if (cur !== "" && !seen[cur])
            out.push({ id: cur, label: cur, icon: icon })
        return out
    }

    function setApp(kind, id) {
        if (kind !== "terminal" && kind !== "browser" && kind !== "fileManager"
                && kind !== "codeEditor" && kind !== "textEditor")
            return
        const val = String(id || "").trim()
        SettingsService.set("apps." + kind, val)
        if (kind === "terminal" && val !== "")
            SettingsService.set("updates.terminal", val)
        root.apply()
    }

    function apply() {
        applyProc.runApply([
            "bash", root.script, "apply",
            root.terminal,
            root.browser,
            root.fileManager,
            root.codeEditor,
            root.textEditor
        ])
    }

    function refresh() {
        if (!detectProc.running)
            detectProc.running = true
    }

    function ensureStartupSync() {
        if (!SettingsService.loaded || root._startupApplied)
            return
        root._startupApplied = true
        if (root.terminal !== "" || root.browser !== "" || root.fileManager !== ""
                || root.codeEditor !== "" || root.textEditor !== "") {
            root.apply()
        }
    }

    Component.onCompleted: {
        root.refresh()
        root.ensureStartupSync()
    }

    Connections {
        target: SettingsService
        function onLoadedChanged() {
            root.ensureStartupSync()
        }
    }

    Process {
        id: detectProc
        command: ["bash", root.script, "detect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim() || "{}")
                    if (parsed && typeof parsed === "object")
                        root.detected = parsed
                } catch (e) {
                    console.warn("DefaultAppsService: failed to parse detect output:", e)
                }
                root.loaded = true
            }
        }
    }

    Process {
        id: applyProc
        property var pending: null

        function runApply(argv) {
            if (applyProc.running) {
                applyProc.pending = argv
                return
            }
            applyProc.pending = null
            applyProc.exec(argv)
        }

        onExited: {
            if (applyProc.pending !== null) {
                const next = applyProc.pending
                applyProc.pending = null
                applyProc.exec(next)
            }
        }
    }

    IpcHandler {
        target: "apps"

        function get(kind: string): string {
            return root.currentFor(kind)
        }

        function set(kind: string, cmd: string): void {
            root.setApp(kind, cmd)
        }

        function chromeProfilePicker(): void {
            root.launchProfilePicker(root.browser)
        }
    }
}
