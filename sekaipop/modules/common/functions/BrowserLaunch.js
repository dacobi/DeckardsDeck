.pragma library

// Pure browser-launch classification helpers (no Quickshell imports; tested in Node).
// Used by AppSource.qml, Dock.qml, LauncherBar.qml, LauncherBarService.qml, and
// WorkspaceClip.qml to ensure single-instance browsers open a new window in the
// last-used profile instead of trapping the user in Chrome's Profile Picker, while
// leaving xdg-open link handling and PWAs untouched.

var CHROMIUM_BINS = {
    "google-chrome": true,
    "google-chrome-stable": true,
    "google-chrome-beta": true,
    "google-chrome-unstable": true,
    "chromium": true,
    "chromium-browser": true,
    "ungoogled-chromium": true,
    "brave": true,
    "brave-browser": true,
    "brave-browser-stable": true,
    "microsoft-edge": true,
    "microsoft-edge-stable": true,
    "microsoft-edge-beta": true,
    "microsoft-edge-dev": true,
    "vivaldi": true,
    "vivaldi-stable": true,
    "vivaldi-snapshot": true,
    "opera": true,
    "opera-beta": true,
    "opera-developer": true,
    "thorium-browser": true
}

var CHROMIUM_IDS = {
    "google-chrome": true,
    "google-chrome-stable": true,
    "google-chrome-beta": true,
    "google-chrome-unstable": true,
    "chromium": true,
    "chromium-browser": true,
    "ungoogled-chromium": true,
    "brave": true,
    "brave-browser": true,
    "com.brave.browser": true,
    "microsoft-edge": true,
    "microsoft-edge-stable": true,
    "microsoft-edge-beta": true,
    "microsoft-edge-dev": true,
    "com.microsoft.edge": true,
    "vivaldi": true,
    "vivaldi-stable": true,
    "vivaldi-snapshot": true,
    "opera": true,
    "thorium-browser": true
}

var GECKO_BINS = {
    "firefox": true,
    "firefox-esr": true,
    "firefox-developer-edition": true,
    "firefox-nightly": true,
    "zen-browser": true,
    "zen": true,
    "librewolf": true,
    "waterfox": true,
    "floorp": true
}

var GECKO_IDS = {
    "firefox": true,
    "org.mozilla.firefox": true,
    "firefox-esr": true,
    "firefox-developer-edition": true,
    "firefox-nightly": true,
    "zen": true,
    "zen-browser": true,
    "app.zen_browser.zen": true,
    "librewolf": true,
    "io.gitlab.librewolf-community": true,
    "waterfox": true,
    "floorp": true,
    "one.ablaze.floorp": true
}

var FIELD_CODE_RE = /^%[fFuUdDnNickvm]$/

function basenameOf(str) {
    var s = String(str || "").trim()
    if (s === "")
        return ""
    var idx = s.lastIndexOf("/")
    return (idx >= 0 ? s.slice(idx + 1) : s).toLowerCase()
}

function normId(str) {
    var s = String(str || "").trim().toLowerCase()
    if (s.endsWith(".desktop"))
        s = s.slice(0, -8)
    return s
}

function binKind(exe) {
    var b = basenameOf(exe)
    if (b === "")
        return ""
    if (CHROMIUM_BINS[b])
        return "chromium"
    if (GECKO_BINS[b])
        return "gecko"
    return ""
}

function idKind(idOrClass) {
    var k = normId(idOrClass)
    if (k === "")
        return ""
    // Chrome/Chromium PWAs have ids/classes like chrome-<appid>-Default or crx_<id>.
    if (k.indexOf("chrome-") === 0 || k.indexOf("crx_") === 0 || k.indexOf("msedge-") === 0 || k.indexOf("brave-") === 0 && k.indexOf("-default") > 0)
        return ""
    if (CHROMIUM_IDS[k] || CHROMIUM_BINS[k])
        return "chromium"
    if (GECKO_IDS[k] || GECKO_BINS[k])
        return "gecko"
    return ""
}

// Extract clean argv from a Quickshell DesktopEntry (strips desktop Exec field codes).
function cleanCommand(entry) {
    if (!entry)
        return []
    var raw = entry.command
    if (!raw || raw.length === undefined)
        return []
    var out = []
    for (var i = 0; i < raw.length; i++) {
        var tok = String(raw[i] || "")
        if (tok === "" || FIELD_CODE_RE.test(tok))
            continue
        out.push(tok)
    }
    return out
}

// Parse a simple shell exec string (e.g. LauncherBar item.exec fallback) into argv.
function splitExecString(execStr) {
    var s = String(execStr || "").trim()
    if (s === "")
        return []
    var out = []
    var cur = ""
    var quote = ""
    for (var i = 0; i < s.length; i++) {
        var ch = s[i]
        if (quote !== "") {
            if (ch === quote) {
                quote = ""
            } else if (quote === "\"" && ch === "\\" && i + 1 < s.length) {
                cur += s[++i]
            } else {
                cur += ch
            }
        } else if (ch === "'" || ch === "\"") {
            quote = ch
        } else if (ch === " " || ch === "\t") {
            if (cur !== "") {
                if (!FIELD_CODE_RE.test(cur))
                    out.push(cur)
                cur = ""
            }
        } else {
            cur += ch
        }
    }
    if (cur !== "" && !FIELD_CODE_RE.test(cur))
        out.push(cur)
    return out
}

// Returns "chromium", "gecko", or "" when argv should be launched through launch-browser.sh.
// Leaves PWAs (--app / --app-id), incognito/guest/private shortcuts, custom user-data-dir,
// and explicit profile shortcuts untouched.
function managedBrowserKind(argv) {
    if (!argv || argv.length === 0)
        return ""
    var kind = binKind(argv[0])
    if (kind === "")
        return ""
    for (var i = 1; i < argv.length; i++) {
        var a = String(argv[i] || "")
        if (kind === "chromium") {
            if (a === "--incognito" || a === "--guest" || a === "--temp-profile"
                    || a.indexOf("--app=") === 0 || a.indexOf("--app-id=") === 0
                    || a === "--app" || a === "--app-id"
                    || a === "--user-data-dir" || a.indexOf("--user-data-dir=") === 0
                    || a === "--profile-directory" || a.indexOf("--profile-directory=") === 0) {
                return ""
            }
        } else if (kind === "gecko") {
            if (a === "--private-window" || a === "-private-window"
                    || a === "-P" || a === "--ProfileManager" || a === "-ProfileManager") {
                return ""
            }
        }
    }
    return kind
}

// True when a DesktopEntry, LauncherBar item, WM class, or binary name represents a
// Chromium-family browser that supports Chrome's Profile Picker.
function supportsProfilePicker(subject) {
    if (!subject)
        return false
    if (typeof subject === "string")
        return idKind(subject) === "chromium" || binKind(subject) === "chromium"
    var argv = cleanCommand(subject)
    if (argv.length > 0)
        return managedBrowserKind(argv) === "chromium"
    if (subject.exec) {
        var parsed = splitExecString(subject.exec)
        if (parsed.length > 0)
            return managedBrowserKind(parsed) === "chromium"
    }
    var candidates = [subject.id, subject.startupClass, subject.wmClass, subject["class"]]
    for (var i = 0; i < candidates.length; i++) {
        if (candidates[i] && idKind(candidates[i]) === "chromium")
            return true
    }
    return false
}

// Extracts the Chromium executable to pass to `launch-browser.sh --profile-picker`, or ""
// to let the script pick the default installed Chromium browser.
function profilePickerCommand(subject) {
    if (!subject)
        return ""
    if (typeof subject === "string")
        return binKind(subject) === "chromium" ? subject.trim() : ""
    var argv = cleanCommand(subject)
    if (argv.length > 0 && managedBrowserKind(argv) === "chromium")
        return argv[0]
    if (subject.exec) {
        var parsed = splitExecString(subject.exec)
        if (parsed.length > 0 && managedBrowserKind(parsed) === "chromium")
            return parsed[0]
    }
    return ""
}
