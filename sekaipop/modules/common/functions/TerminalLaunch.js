.pragma library

// Pure terminal-launch argv builder (no Quickshell imports; tested in Node).
// Used by DefaultAppsService.qml to launch DesktopEntry items with Terminal=true
// (entry.runInTerminal === true), since Quickshell's DesktopEntry.execute()
// ignores runInTerminal and XDG Exec field codes.

var GHOSTTY_CLASS_RE = /^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*)+$/

function basenameOf(str) {
    var s = String(str || "").trim()
    if (s === "")
        return ""
    var idx = s.lastIndexOf("/")
    return (idx >= 0 ? s.slice(idx + 1) : s).toLowerCase()
}

function shouldRunInTerminal(entry) {
    return !!(entry && entry.runInTerminal === true)
}

function cleanTitle(entry) {
    if (!entry)
        return ""
    return String(entry.name || "").replace(/[\r\n\t]+/g, " ").trim()
}

function cleanAppClass(entry) {
    if (!entry)
        return ""
    var raw = String(entry.startupClass || "").trim()
    if (raw === "") {
        raw = String(entry.id || "").trim()
        if (/\.desktop$/i.test(raw))
            raw = raw.slice(0, -8)
    }
    raw = raw.replace(/[\r\n\t]+/g, "").trim()
    if (raw === "" || /[^A-Za-z0-9._-]/.test(raw))
        return ""
    return raw
}

function cleanWorkingDirectory(entry) {
    if (!entry)
        return ""
    return String(entry.workingDirectory || "").replace(/[\r\n]+/g, "").trim()
}

function isGhosttyValidClass(cls) {
    return GHOSTTY_CLASS_RE.test(String(cls || ""))
}

// Builds { command: string[], workingDirectory: string } to launch `argv`
// inside `termBin`. Closes cleanly when the wrapped app exits.
// Returns null if `argv` is empty.
function buildTerminalLaunch(termBin, argv, opts) {
    if (!argv || argv.length === 0)
        return null
    var cleanArgv = []
    for (var i = 0; i < argv.length; i++) {
        var tok = String(argv[i] || "")
        if (tok !== "")
            cleanArgv.push(tok)
    }
    if (cleanArgv.length === 0)
        return null

    var term = String(termBin || "").trim() || "kitty"
    var base = basenameOf(term)
    var o = opts || {}
    var title = String(o.title || "").replace(/[\r\n\t]+/g, " ").trim()
    var appClass = String(o.appClass || "").replace(/[\r\n\t]+/g, "").trim()
    if (/[^A-Za-z0-9._-]/.test(appClass))
        appClass = ""
    var wd = String(o.workingDirectory || "").replace(/[\r\n]+/g, "").trim()

    var cmd = [term]

    if (base === "kitty") {
        if (appClass !== "")
            cmd.push("--class", appClass)
        if (title !== "")
            cmd.push("--title", title)
        if (wd !== "")
            cmd.push("--directory", wd)
        cmd.push("--")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "foot" || base === "footclient") {
        if (appClass !== "")
            cmd.push("--app-id=" + appClass)
        if (title !== "")
            cmd.push("--title=" + title)
        if (wd !== "")
            cmd.push("--working-directory=" + wd)
        cmd.push("--")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "alacritty") {
        if (appClass !== "")
            cmd.push("--class", appClass)
        if (title !== "")
            cmd.push("--title", title)
        if (wd !== "")
            cmd.push("--working-directory", wd)
        cmd.push("-e")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "ghostty") {
        // Ghostty rejects --class unless it is a valid reverse-DNS GTK app-id.
        if (isGhosttyValidClass(appClass))
            cmd.push("--class=" + appClass)
        if (title !== "")
            cmd.push("--title=" + title)
        if (wd !== "")
            cmd.push("--working-directory=" + wd)
        cmd.push("-e")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "wezterm") {
        cmd.push("start")
        if (appClass !== "")
            cmd.push("--class", appClass)
        if (wd !== "")
            cmd.push("--cwd", wd)
        cmd.push("--")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "konsole") {
        if (wd !== "")
            cmd.push("--workdir", wd)
        cmd.push("-e")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "kgx" || base === "gnome-terminal" || base === "ptyxis") {
        if (title !== "")
            cmd.push("--title", title)
        if (wd !== "")
            cmd.push("--working-directory", wd)
        cmd.push("--")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "xfce4-terminal") {
        if (title !== "")
            cmd.push("--title", title)
        if (wd !== "")
            cmd.push("--working-directory", wd)
        cmd.push("-x")
        cmd = cmd.concat(cleanArgv)
    } else if (base === "xterm" || base === "urxvt" || base === "rxvt") {
        if (title !== "")
            cmd.push("-T", title)
        cmd.push("-e")
        cmd = cmd.concat(cleanArgv)
    } else {
        cmd.push("-e")
        cmd = cmd.concat(cleanArgv)
    }

    return {
        command: cmd,
        workingDirectory: wd
    }
}
