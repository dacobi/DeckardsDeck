pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import "../modules/common/functions/PaletteMath.js" as PM
import "../modules/common/functions/ScreenThemes.js" as ST
import "../modules/common/functions/MatugenMath.js" as MG

// Which Project Sekai group's colours the shell wears. One value for the
// whole shell (every monitor follows it), remembered across restarts.
// Theme.qml (and ScrapbookTheme.qml's wallpaper board) read the active
// palette from here, so everything that already says Theme.colBorder /
// Theme.accentCyan / Theme.accentMint re-colours live when it changes.
//
//   vs         Virtual Singer      navy / cyan / mint   (the original look)
//   leoneed    Leo/need            indigo / periwinkle / sky
//   mmj        MORE MORE JUMP!     forest / lime / mint
//   vbs        Vivid BAD SQUAD     wine / hot pink / rose
//   wxs        Wonderlands x Showtime   brown / orange / gold
//   nightcord  Nightcord at 25:00  plum / lavender / orchid
//   mono       Monochrome          black / white / greys (no hue anywhere)
//   matugen    Wallpaper (matugen)  colours pulled from the current wallpaper
//              by matugen (needs `matugen` installed; see README)
//
// The chosen theme (a group's accent, or the wallpaper for matugen) is also put on
// GTK, Qt and KDE apps through matugen, see "System-wide GTK / Qt / KDE colours" below.
//
// The picker is the THEME tab of Edit Desktop (EditThemeBoard.qml, on the
// shelf of EditTray.qml): each group is a little preview of the shell in its
// colours. It opens from a keybind:
//   qs -c sekaipop ipc call theme toggle
// and the rest of the IPC:
//   qs -c sekaipop ipc call theme set nightcord
//   qs -c sekaipop ipc call theme cycle
//   qs -c sekaipop ipc call theme get
//
// Each palette is the same set of roles:
//   border      outlines, shadows, dark text (Theme.colBorder)
//   A, B        the two accent stops of the cyan -> mint gradients
//               (Theme.accentCyan, Theme.accentMint)
//   deep        the dark dialog / scrim colour
//   hoverTint   the pale hover wash on white buttons
//   divider     menu separator lines
//   boardBg, boardDot   the wallpaper board's tray and its dot grid
//   rimHi, bezel, wallLight, wallMid, wallDark, hardware, lens, glint
//   lockMint, lockPink   optional: pin the lockscreen's two accents (otherwise B and A)
//               the phone mock-up's plastics (PhoneBody.qml)
// The unit colours are picked by eye from each group's colour in the game
// (blue, green, pink, orange, purple); tweak any of them right here.
Singleton {
    id: root

    readonly property var baseGroups: [
        { id: "vs", name: "LAPD 2019 // Night City HUD", c: { border: "#1e3448", A: "#00f0ff", B: "#38bdf8", C: "#ff2a55", D: "#7dd3fc", E: "#00d2ff", F: "#ff5c7c", hudTint: "#0b1622", deep: "#070b12", rimHi: "#4a7491", bezel: "#111924", wallLight: "#34546e", wallMid: "#1e3346", wallDark: "#101b26", hardware: "#06090e", divider: "#d6eef8", lens: "#0091ea", glint: "#84ffff", hoverTint: "#162b3b", boardBg: "#0b1018", boardDot: "#1d3142", lockMint: "#00f0ff", lockPink: "#ff2a55" } },
        { id: "leoneed", name: "2049 Vegas // Wallace Corp", c: { border: "#3d2616", A: "#ff9e2c", B: "#ffcc4d", C: "#e0532c", D: "#ffe082", E: "#ffb74d", F: "#ff7043", hudTint: "#1a0f08", deep: "#0c0805", rimHi: "#8c5e38", bezel: "#1c130c", wallLight: "#6b472a", wallMid: "#422b19", wallDark: "#24170d", hardware: "#0a0604", divider: "#f7e6d4", lens: "#ff6d00", glint: "#ffd180", hoverTint: "#2c1e13", boardBg: "#110c08", boardDot: "#362417", lockMint: "#ff9e2c", lockPink: "#ffcc4d" } },
        { id: "mmj", name: "Voight-Kampff // Bio Matrix", c: { border: "#183829", A: "#00ff7f", B: "#00e5c3", C: "#14b886", D: "#80ffdb", E: "#00e676", F: "#26c6da", hudTint: "#071912", deep: "#060e0a", rimHi: "#3f8261", bezel: "#0d1c15", wallLight: "#2e6349", wallMid: "#1c3f2e", wallDark: "#10241a", hardware: "#050a07", divider: "#d4f5e4", lens: "#00c853", glint: "#b9f6ca", hoverTint: "#142b20", boardBg: "#09110d", boardDot: "#1b3829", lockMint: "#00ff7f", lockPink: "#00e5c3" } },
        { id: "vbs", name: "Joi // Holo Magenta", c: { border: "#3b1932", A: "#ff2a85", B: "#c04cff", C: "#9d28d9", D: "#ff80bf", E: "#e040fb", F: "#00e5ff", hudTint: "#1b0918", deep: "#0c060b", rimHi: "#8f3d78", bezel: "#1e0d1a", wallLight: "#6e2b5c", wallMid: "#451a3a", wallDark: "#260f20", hardware: "#0b0409", divider: "#f7d8ec", lens: "#c51162", glint: "#ff80ab", hoverTint: "#2e1427", boardBg: "#120910", boardDot: "#3b1a32", lockMint: "#c04cff", lockPink: "#ff2a85" } },
        { id: "wxs", name: "Tyrell // Acid Yellow", c: { border: "#383118", A: "#fcee0a", B: "#ffb300", C: "#d99b00", D: "#fff576", E: "#ffd54f", F: "#ff8f00", hudTint: "#191507", deep: "#0c0a05", rimHi: "#8a7740", bezel: "#1c180d", wallLight: "#66582f", wallMid: "#40371d", wallDark: "#241f10", hardware: "#0a0804", divider: "#f7efd6", lens: "#ffab00", glint: "#ffff8d", hoverTint: "#2b2514", boardBg: "#110f09", boardDot: "#362f1b", lockMint: "#fcee0a", lockPink: "#ffb300" } },
        { id: "nightcord", name: "Off-World // Arasaka Net", c: { border: "#261e4a", A: "#a855f7", B: "#38bdf8", C: "#7c3aed", D: "#c084fc", E: "#818cf8", F: "#60a5fa", hudTint: "#120c24", deep: "#080612", rimHi: "#5c4ba6", bezel: "#120f24", wallLight: "#44377d", wallMid: "#2a224f", wallDark: "#17122e", hardware: "#06050d", divider: "#e2dcf7", lens: "#651fff", glint: "#b388ff", hoverTint: "#1c1736", boardBg: "#0a0914", boardDot: "#241e42", lockMint: "#38bdf8", lockPink: "#a855f7" } }
    ]

    // Themes that are not one of the six base sectors. They show up in the
    // picker (and in IPC / cycle) after the units, but stay OUT of `baseGroups`, so the
    // welcome screen's six-unit row and the transition colours' reference palette
    // (LAPD 2019 Spinner = baseGroups[0]) are untouched.
    //
    // Esper Monochrome: every colour is a neutral grey (r = g = b), so nothing in the shell
    // can pick up a tint. `mono: true` tells the few places that work out colours from
    // a hue (the lockscreen, the attribute icons, the system scheme, Discord)
    // to stay grey as well.
    readonly property var extraGroups: [
        { id: "mono", name: "Esper Monochrome", c: { mono: true, border: "#383838", A: "#e6e6e6", B: "#a8a8a8", C: "#c8c8c8", D: "#f2f2f2", E: "#b8b8b8", F: "#969696", hudTint: "#141414", deep: "#0c0c0c", rimHi: "#787878", bezel: "#1c1c1c", wallLight: "#545454", wallMid: "#343434", wallDark: "#1e1e1e", hardware: "#080808", divider: "#e8e8e8", lens: "#5a5a5a", glint: "#d4d4d4", hoverTint: "#222222", boardBg: "#0e0e0e", boardDot: "#292929", lockMint: "#d8d8d8", lockPink: "#888888" } }
    ]

    // The base groups plus the wallpaper theme. The matugen row carries the
    // live palette once matugen has produced one (so the picker's swatch
    // shows the real colours), and Virtual Singer's until then.
    readonly property var groups: root.baseGroups.concat(root.extraGroups, [
        { id: "matugen", name: "Wallpaper (matugen)", c: root.matugenPalette || root.baseGroups[0].c }
    ], root.customPalette ? [
        { id: "custom", name: "Custom palette", c: root.customPalette }
    ] : [])

    // ===== custom palette (the Palette tool's Apply) =====
    // Five colours the user applied from the Palette tool (modules/sekai/palette), seeded
    // with a default 5-colour strip so "Custom palette" is always available in `groups`.
    // Its colours are PaletteMath.toShell of them (plus any custom.pin* role overrides).
    property var customColors: ["#1e3448", "#070b12", "#00f0ff", "#38bdf8", "#ff2a55"]
    property bool customTouched: false
    readonly property string customPinA: MG.cleanHex(SettingsService.get("custom.pinA"))
    readonly property string customPinB: MG.cleanHex(SettingsService.get("custom.pinB"))
    readonly property string customPinC: MG.cleanHex(SettingsService.get("custom.pinC"))
    readonly property string customPinD: MG.cleanHex(SettingsService.get("custom.pinD"))
    readonly property string customPinE: MG.cleanHex(SettingsService.get("custom.pinE"))
    readonly property string customPinBorder: MG.cleanHex(SettingsService.get("custom.pinBorder"))
    readonly property string customPinDeep: MG.cleanHex(SettingsService.get("custom.pinDeep"))
    readonly property string customPinHudTint: MG.cleanHex(SettingsService.get("custom.pinHudTint"))
    readonly property var customBasePalette: root.customColors ? PM.toShell(root.customColors) : null
    readonly property var customPalette: root.customBasePalette ? root.applyCustomPins(root.customBasePalette) : null

    function applyCustomPins(pal) {
        if (!pal)
            return pal
        if (root.customPinA === "" && root.customPinB === "" && root.customPinC === "" && root.customPinD === ""
                && root.customPinE === "" && root.customPinBorder === "" && root.customPinDeep === "" && root.customPinHudTint === "")
            return pal
        const out = ({})
        for (const k in pal)
            out[k] = pal[k]
        if (root.customPinA !== "") out.A = root.customPinA
        if (root.customPinB !== "") out.B = root.customPinB
        if (root.customPinC !== "") out.C = root.customPinC
        if (root.customPinD !== "") out.D = root.customPinD
        if (root.customPinE !== "") out.E = root.customPinE
        if (root.customPinBorder !== "") out.border = root.customPinBorder
        if (root.customPinDeep !== "") out.deep = root.customPinDeep
        if (root.customPinHudTint !== "") out.hudTint = root.customPinHudTint
        return out
    }

    FileView {
        id: customBoot
        path: root.stateDir + "/custom-palette"
        blockLoading: true
        printErrors: false
    }

    // Read at startup with the other state files, BEFORE the saved theme id comes back
    // (that is asynchronous), so a saved "custom" id finds its row and is accepted.
    function bootCustom() {
        try {
            const c = PM.parse(String(customBoot.text()).trim())
            if (c && !root.customTouched)
                root.customColors = c
        } catch (e) {
        }
    }

    // Wear `colors` (five #rrggbb) as the "custom" theme and remember them. Returns
    // false if they are not five colours. This is the ONLY way the tool changes the
    // theme, and it is only called by PaletteService.apply().
    function applyPalette(colors) {
        const c = PM.parse(colors)
        if (!c)
            return false
        root.customTouched = true
        root.customColors = c
        SettingsService.set("custom.pinA", "")
        SettingsService.set("custom.pinB", "")
        SettingsService.set("custom.pinC", "")
        SettingsService.set("custom.pinD", "")
        SettingsService.set("custom.pinE", "")
        SettingsService.set("custom.pinBorder", "")
        SettingsService.set("custom.pinDeep", "")
        SettingsService.set("custom.pinHudTint", "")
        customSaver.save(c.join(","))
        root.setTheme("custom")
        return true
    }

    Process {
        id: customSaver

        property string pending: ""

        function save(csv) {
            if (customSaver.running) {
                customSaver.pending = csv
                return
            }
            customSaver.pending = ""
            customSaver.exec(["sh", root.script, "save-custom", csv])
        }

        onExited: {
            if (customSaver.pending !== "") {
                const csv = customSaver.pending
                customSaver.pending = ""
                customSaver.exec(["sh", root.script, "save-custom", csv])
            }
        }
    }

    property string current: "vs"

    // Three modes (see Theme.qml): light, dark (white outline) and darker
    // (near-black, dark outline). `dark` follows the system colour scheme
    // and is true for both dark looks; `darkerPref` picks which dark look.
    // Both are kept across restarts.
    //   cycle:  qs -c sekaipop ipc call theme modeCycle
    //   set:    qs -c sekaipop ipc call theme modeSet light|dark|darker
    //
    // Both are set from the saved value when this singleton finishes loading
    // (bootSaved(), from Component.onCompleted), by reading the state files
    // synchronously. Before, they sat on the default (light) until the async
    // `load-dark` below answered a moment later, and that gap was the light
    // flash on every launch / reload. If nothing is saved yet (a first run)
    // the shell starts DARK (see bootSaved()).
    property bool dark: true
    property bool darkTouched: false
    property bool darkerPref: true
    property bool darkerTouched: false

    readonly property string stateDir: {
        const xdg = Quickshell.env("XDG_STATE_HOME")
        return ((xdg && xdg.length > 0) ? xdg : (Quickshell.env("HOME") + "/.local/state")) + "/sekaipop"
    }

    // Same files theme-state.sh writes (`dark`, `darker`: "on" / "off").
    FileView {
        id: darkBoot
        path: root.stateDir + "/dark"
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: darkerBoot
        path: root.stateDir + "/darker"
        blockLoading: true
        printErrors: false
    }

    // "on" / "off" from one of the state files, or null if it can't be read.
    function bootFlag(view) {
        try {
            const v = String(view.text()).trim()
            if (v === "on")
                return true
            if (v === "off")
                return false
        } catch (e) {
        }
        return null
    }

    // Takes the saved dark / darker values, unless one was already changed.
    // Nothing has been drawn yet when this runs, so the first frame is already
    // in the right mode. It does not save anything or count as a click.
    function bootSaved() {
        const d = root.bootFlag(darkBoot)
        if (d !== null && !root.darkTouched)
            root.dark = d
        // A first run: nothing saved yet, so the shell stays on its dark default.
        // Remember it, and put the system colour scheme in step once, so the bar
        // (which follows the system scheme) does not pull the shell back to light.
        if (d === null && !root.darkTouched)
            root.firstRunDark()
        const k = root.bootFlag(darkerBoot)
        if (k !== null && !root.darkerTouched)
            root.darkerPref = k
    }

    // True from a first run until the system colour scheme has become dark (or
    // 8 s have passed). While it is true the bar ignores a light scheme instead
    // of following it, because the scheme has not been changed yet.
    property bool firstDarkPending: false

    function firstRunDark() {
        root.darkTouched = true
        root.dark = true
        root.firstDarkPending = true
        darkSaver.save(true)
        root.syncSystemScheme(false)
        firstDarkTimer.restart()
    }

    function firstDarkDone() {
        root.firstDarkPending = false
        firstDarkTimer.stop()
    }

    Timer {
        id: firstDarkTimer
        interval: 8000
        onTriggered: root.firstDarkPending = false
    }

    readonly property bool darker: root.dark && root.darkerPref
    readonly property string mode: !root.dark ? "light" : (root.darkerPref ? "darker" : "dark")

    // Dark or light, from the system colour scheme; keeps whichever dark
    // look was chosen last.
    function setDark(on) {
        root.darkTouched = true
        if (root.dark === on)
            return
        root.dark = on
        darkSaver.save(on)
    }

    function setDarker(on) {
        root.darkerTouched = true
        if (root.darkerPref === on)
            return
        root.darkerPref = on
        darkerSaver.save(on)
    }

    function setMode(m) {
        if (m === "light") {
            root.setDark(false)
        } else if (m === "dark" || m === "darker") {
            root.setDarker(m === "darker")
            root.setDark(true)
        }
    }

    function nextMode() {
        return root.mode === "light" ? "dark" : (root.mode === "dark" ? "darker" : "light")
    }

    function cycleMode() {
        root.setMode(root.nextMode())
    }

    function toggleDark() {
        root.setDark(!root.dark)
    }

    // The bar's Dark / light button and the Quick Panel's Dark Mode tile both
    // call this: cycles light -> dark -> darker and, when that crosses light <->
    // dark, changes the system colour scheme too. (Moved here from
    // UtilButtons.qml unchanged, so the two can't drift apart.)
    function cycleModeAndSystem() {
        const wasDark = root.dark
        root.cycleMode()
        root.syncSystemScheme(wasDark)
    }

    // Same, for picking a mode by name (the Settings Panel's Light / Dark /
    // Darker chips): the system colour scheme only changes when the pick
    // crosses light <-> dark.
    function setModeAndSystem(m) {
        const wasDark = root.dark
        root.setMode(m)
        root.syncSystemScheme(wasDark)
    }

    // Puts the system colour scheme (GTK / libadwaita / KDE) in step with the
    // shell after a mode change that started from `wasDark`.
    function syncSystemScheme(wasDark) {
        // Light -> Dark (white outline) -> Darker (dark outline) -> Light.
        // The system scheme only changes when the shell crosses light <-> dark,
        // so Dark -> Darker doesn't touch it.
        const goDark = root.dark
        if (goDark === wasDark)
            return
        // switchwall.sh runs illogical-impulse's "wallpaper is lower resolution
        // than your monitor, upscale it?" check (Upscayl) from switch(), as a
        // BACKGROUND job (`check_and_prompt_upscale ... &`), and it does so
        // even with --noswitch. Flipping light/dark doesn't change the
        // wallpaper, so that notice is noise here. The script runs with a
        // small notify-send stub first on PATH that drops only messages
        // mentioning Upscayl / resolution and hands every other notification
        // to the real notify-send. The stub lives in a fixed cache folder and
        // is never deleted: the background job can outlive switchwall.sh
        // itself, and a temp folder removed on exit would let the notice
        // through. Picking a wallpaper doesn't come through here, so its
        // notice is unchanged.
        const script = "s=\"$HOME/.config/quickshell/ii/scripts/colors/switchwall.sh\"\n"
            + "if [ -f \"$s\" ]; then\n"
            + "d=\"${XDG_CACHE_HOME:-$HOME/.cache}/sekaipop/nonotify\"\n"
            + "mkdir -p \"$d\" || exit 1\n"
            + "real=$(PATH=\"${PATH//$d:/}\" command -v notify-send) || real=true\n"
            + "printf '%s\\n' '#!/bin/sh' 'case \"$*\" in *[Uu]psc*|*[Rr]esolution*) exit 0;; esac' \"exec \\\"$real\\\" \\\"\\$@\\\"\" > \"$d/notify-send.tmp\" && chmod +x \"$d/notify-send.tmp\" && mv \"$d/notify-send.tmp\" \"$d/notify-send\"\n"
            + "PATH=\"$d:$PATH\" bash \"$s\" --mode \"$1\" --noswitch\n"
            + "else gsettings set org.gnome.desktop.interface color-scheme \"prefer-$1\"; fi\n"
        Quickshell.execDetached(["bash", "-c", script, "bash", goDark ? "dark" : "light"])
    }

    readonly property int index: {
        for (let i = 0; i < root.groups.length; i++)
            if (root.groups[i].id === root.current)
                return i
        return 0
    }
    readonly property var palette: root.groups[root.index].c
    readonly property string currentName: root.groups[root.index].name

    // Set once the user (or IPC) has picked something this session, so the
    // startup load below can't land late and undo it.
    property bool touched: false

    // True once the saved theme has been read from disk (or the user picked one first).
    // Until then `current` is just the built-in default, and anything that copies the
    // palette out to other apps (AppThemeService) must wait, or it would paint them in
    // the default colours for a moment on every start.
    property bool themeLoaded: false

    function has(id) {
        return root.groups.some(g => g.id === id)
    }

    function setTheme(id) {
        if (!root.has(id))
            return
        root.touched = true
        if (root.current === id)
            return
        const oldTheme = root.current;
        root.current = id
        saver.save(id)
        HookService.emit("theme", [oldTheme, id]);
    }

    // ===== one theme per monitor (Theme.of(), setting theme.perMonitor) =====
    // With it on, a monitor can wear a theme of its own on what sits on it (the bar, the dock,
    // the desktop widgets, the Quick Panel when it opens there). The main monitor (the first,
    // WallpaperService.themeScreen) wears the shell's theme, `current`, which is also what apps,
    // Settings and the popups wear; the others follow it until they pick their own. The rules
    // are ScreenThemes.js; the choices are the setting theme.screens.
    readonly property bool perMonitor: SettingsService.flag("theme.perMonitor")
    readonly property string mainScreen: WallpaperService.themeScreen
    readonly property var screenGroups: ST.parse(SettingsService.get("theme.screens"))
    readonly property var groupIds: root.groups.map(g => g.id)

    // The theme monitor `name` wears.
    function themeFor(name) {
        return ST.themeFor(root.screenGroups, root.perMonitor, name, root.mainScreen, root.current, root.groupIds)
    }

    // Does monitor `name` wear anything but the shell's own palette? (Theme.of() makes it a
    // ThemeSet of its own only then.) A monitor on Matugen counts once its own wallpaper's
    // colours are in, as long as that wallpaper isn't the main monitor's.
    function hasScreenTheme(name) {
        const id = root.themeFor(name)
        if (id === "matugen")
            return root.screenMatugen[name] !== undefined
        return id !== root.current
    }

    function paletteFor(name) {
        const id = root.themeFor(name)
        // A monitor's own matugen colours wear the pinned accents too (matugen.pinA / pinB),
        // put on here so a pin change reaches every monitor at once.
        if (id === "matugen")
            return root.screenMatugen[name] ? MG.applyPins(root.screenMatugen[name], root.matugenPinA, root.matugenPinB) : root.palette
        if (id === root.current)
            return root.palette
        const g = root.groups.find(x => x.id === id)
        return g ? g.c : root.palette
    }

    // A theme picker on monitor `name` (Edit Desktop's THEME tab, Settings > Quick > Colours):
    // the shell's theme from the main monitor (or with the setting off), that monitor's own
    // from any other.
    function pickTheme(name, id) {
        if (ST.target(root.perMonitor, name, root.mainScreen) === "screen")
            root.setScreenTheme(name, id)
        else
            root.setTheme(id)
    }

    // Monitor `name` wears `id` from now on; the main monitor's theme (or "") makes it follow
    // the main monitor again.
    function setScreenTheme(name, id) {
        const next = ST.pick(root.screenGroups, name, id, root.mainScreen, root.current, root.groupIds)
        SettingsService.set("theme.screens", Object.keys(next).length > 0 ? JSON.stringify(next) : "")
    }

    // ===== matugen, per monitor =====
    // Each monitor other than the main one that wears Matugen gets matugen run on ITS
    // wallpaper (written to screen-<name>.json); one showing the main monitor's picture just
    // wears the main colours. { monitor name: shell palette }, filled as the runs finish.
    property var screenMatugen: ({})
    // { monitor name: the image it was last run for }
    property var screenMatugenFor: ({})
    property var screenMatugenQueue: []

    function refreshScreenMatugen() {
        const names = Quickshell.screens.map(sc => sc.name)
        const want = ST.matugenScreens(root.screenGroups, root.perMonitor, names, root.mainScreen, root.current, root.groupIds)
        const mainImg = WallpaperService.imageFor(WallpaperService.pathFor(root.mainScreen))
        const keep = {}
        const queue = []
        for (const n of want) {
            const img = WallpaperService.imageFor(WallpaperService.pathFor(n))
            if (img === "" || img === mainImg)
                continue
            if (root.screenMatugen[n] !== undefined && root.screenMatugenFor[n] === img + "|" + root.matugenType + "|" + root.matugenContrast)
                keep[n] = root.screenMatugen[n]
            else
                queue.push({ name: n, img: img })
        }
        root.screenMatugen = keep
        root.screenMatugenQueue = queue
        root.pumpScreenMatugen()
    }

    function pumpScreenMatugen() {
        if (screenMatugenProc.running || root.screenMatugenQueue.length === 0)
            return
        const job = root.screenMatugenQueue[0]
        root.screenMatugenQueue = root.screenMatugenQueue.slice(1)
        screenMatugenProc.job = job
        const out = root.matugenPath.replace(/colors\.json$/, "screen-" + job.name + ".json")
        // The same scheme and contrast as the main monitor (Edit Desktop > THEME > Matugen), but
        // its own first colour: the seed is an index into the MAIN wallpaper's colours.
        const extra = MG.applyArgs(-1, root.matugenContrast)
        screenMatugenProc.exec(["sh", "-c", 'sh "$0" apply "$1" "$2" "$3" "$5" "$6" && cat "$4"',
            root.matugenScript, job.img, root.matugenType, "screen-" + job.name, out, extra[0], extra[1]])
    }

    Process {
        id: screenMatugenProc
        property var job: null

        stdout: StdioCollector {
            onStreamFinished: {
                const job = screenMatugenProc.job
                if (!job)
                    return
                try {
                    const pal = root.buildMatugenPalette(JSON.parse(text))
                    if (pal) {
                        const next = Object.assign({}, root.screenMatugen)
                        next[job.name] = pal
                        root.screenMatugen = next
                        const done = Object.assign({}, root.screenMatugenFor)
                        done[job.name] = job.img + "|" + root.matugenType + "|" + root.matugenContrast
                        root.screenMatugenFor = done
                    }
                } catch (e) {
                    console.log("[ThemeService] matugen (" + job.name + "): couldn't read its colours", e)
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] matugen (" + (screenMatugenProc.job ? screenMatugenProc.job.name : "?") + "):", text.trim())
            }
        }
        onExited: Qt.callLater(root.pumpScreenMatugen)
    }

    // Anything that changes who needs a run, or on what picture.
    Timer {
        id: screenMatugenDebounce
        interval: 250
        onTriggered: root.refreshScreenMatugen()
    }
    readonly property string screenMatugenKey: [root.perMonitor, root.current, JSON.stringify(root.screenGroups),
        JSON.stringify(WallpaperService.screenPaths), WallpaperService.defaultPath, root.matugenType, root.matugenContrast,
        Quickshell.screens.map(sc => sc.name).join(",")].join("|")
    onScreenMatugenKeyChanged: screenMatugenDebounce.restart()

    // ===== matugen =====
    // The knobs (Edit Desktop > THEME > Matugen's controls, EditMatugenControls.qml), each a
    // setting, cleaned by MatugenMath.js. Changing one re-runs matugen (onMatugenTuningChanged).
    readonly property string matugenType: MG.cleanScheme(SettingsService.get("matugen.scheme"))
    // -1 = Auto. An index the current wallpaper has no colour for counts as Auto
    // (matugenSources is that list; until it has been read, the index is trusted and
    // matugen-state.sh falls back to the first colour if it is out of range).
    readonly property int matugenSeed: root.matugenSources.length > 0
        ? MG.cleanSeed(SettingsService.get("matugen.seed"), root.matugenSources.length)
        : Math.max(-1, Math.floor(Number(SettingsService.get("matugen.seed")) || 0))
    readonly property real matugenContrast: MG.cleanContrast(SettingsService.get("matugen.contrast"))
    readonly property string matugenPinA: MG.cleanHex(SettingsService.get("matugen.pinA"))
    readonly property string matugenPinB: MG.cleanHex(SettingsService.get("matugen.pinB"))
    // One string for "any knob that changes what matugen makes" (the pins don't: they are
    // put on afterwards, in matugenPalette).
    readonly property string matugenTuning: root.matugenType + "|" + root.matugenSeed + "|" + root.matugenContrast
    onMatugenTuningChanged: {
        if (!SettingsService.loaded)
            return
        root.regenerate("", true)
        root.regenerateLock(true)
        if (root.current === "matugen")
            systemDebounce.restart()
    }

    // A run is going on (the controls show "Working").
    readonly property bool matugenBusy: matugenProc.running

    // The current wallpaper's candidate seed colours (matugen-state.sh sources), read
    // while the matugen theme is on; [] until then. The Seed swatches.
    property var matugenSources: []
    property string matugenSourcesFor: ""

    function readSources() {
        if (root.current !== "matugen" || !root.matugenInstalled)
            return
        const img = WallpaperService.imagePath
        if (img === "" || img === root.matugenSourcesFor)
            return
        root.matugenSourcesFor = img
        sourcesProc.exec(["sh", root.matugenScript, "sources", img])
    }

    Process {
        id: sourcesProc

        stdout: StdioCollector {
            onStreamFinished: root.matugenSources = MG.parseSources(text)
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.matugenSourcesFor = ""
        }
    }

    // Whether matugen is on the PATH at all: the Matugen tile says what is missing, and has
    // no controls, when it isn't. Asked once at startup (installing it means a restart).
    property bool matugenInstalled: true

    Process {
        running: true
        command: ["sh", root.matugenScript, "installed"]
        onExited: (exitCode, exitStatus) => {
            root.matugenInstalled = exitCode === 0
            root.readSources()
        }
    }

    // What matugen last wrote (scripts/theming/matugen-template.json), parsed, and
    // the shell palette derived from it. null until there is a valid one.
    property var matugenColors: null
    property string matugenRaw: ""
    // ...with the pinned accents (matugen.pinA / pinB) in place of matugen's own.
    readonly property var matugenPalette: root.matugenColors ? MG.applyPins(root.buildMatugenPalette(root.matugenColors), root.matugenPinA, root.matugenPinB) : null

    // The shell is a white-pill UI with dark ink on light accents whatever
    // the wallpaper, so the palette always takes the dark scheme's light
    // accents (primary, tertiary) and its dark tones (containers) plus the
    // light scheme's pale tones, rather than following matugen's dark/light
    // mode. The roles are mapped by tone, the way the hand-picked group
    // palettes are laid out; retune any line to taste.
    function buildMatugenPalette(d) {
        const dk = d && d.dark
        const lt = d && d.light
        if (!dk || !lt)
            return null
        const need = [
            [dk, ["primary", "on_primary", "primary_container", "secondary", "secondary_container", "tertiary", "inverse_primary", "outline"]],
            [lt, ["primary", "primary_container", "secondary_container", "surface", "surface_variant"]]
        ]
        for (let i = 0; i < need.length; i++)
            for (let j = 0; j < need[i][1].length; j++)
                if (!/^#[0-9a-fA-F]{6}$/.test(String(need[i][0][need[i][1][j]])))
                    return null
        return {
            border: dk.primary_container,                          // outlines, shadows, dark text
            A: dk.primary,
            B: dk.tertiary,
            C: dk.secondary,
            D: lt.primary_container,
            E: dk.primary,
            F: dk.tertiary,
            hudTint: Qt.darker(Qt.color(dk.secondary_container), 2.1),
            deep: Qt.darker(Qt.color(dk.on_primary), 1.45),
            hoverTint: Qt.darker(Qt.color(dk.primary_container), 1.35),
            divider: lt.surface_variant,
            boardBg: Qt.darker(Qt.color(dk.on_primary), 1.6),
            boardDot: dk.secondary_container,
            rimHi: dk.outline,
            bezel: Qt.darker(Qt.color(dk.primary_container), 1.55),
            wallLight: dk.secondary,
            wallMid: dk.primary_container,
            wallDark: Qt.darker(Qt.color(dk.secondary_container), 1.3),
            hardware: Qt.darker(Qt.color(dk.on_primary), 1.9),
            lens: dk.inverse_primary,
            glint: dk.primary
        }
    }

    // Runs matugen for the wallpaper on screen, if the matugen theme is the
    // active one (or the Discord theme needs its colours, see discordMatugen).
    // `force` re-runs even for a wallpaper it already did.
    property string matugenFor: ""

    function regenerate(path, force) {
        if (root.current !== "matugen" && !(root.discordSync && root.discordMatugen))
            return
        const img = path ? WallpaperService.imageFor(path) : WallpaperService.imagePath
        if (img === "" || (!force && img === root.matugenFor))
            return
        root.matugenFor = img
        matugenProc.run(img)
    }

    onCurrentChanged: {
        root.regenerate("", false)
        root.readSources()
    }

    // The wallpaper changed: start matugen straight away, so the colours are
    // ready around when the transition ends.
    Connections {
        target: WallpaperService
        function onTransitionStarted(from, to) {
            root.regenerate(to, false)
            Qt.callLater(root.readSources)
            if (root.current === "matugen")
                systemDebounce.restart()
        }
    }

    readonly property string matugenScript: Directories.script("theming/matugen-state.sh")

    readonly property string matugenPath: {
        const xdgCache = Quickshell.env("XDG_CACHE_HOME")
        const base = (xdgCache && xdgCache.length > 0) ? xdgCache : (Quickshell.env("HOME") + "/.cache")
        return base + "/sekaipop/matugen/colors.json"
    }

    // Same queue-one-behind convention as the savers: a switch mid-run isn't
    // dropped, the latest wallpaper is run once the current run ends.
    Process {
        id: matugenProc

        property string pending: ""

        function run(path) {
            if (matugenProc.running) {
                matugenProc.pending = path
                return
            }
            matugenProc.pending = ""
            matugenProc.exec(["sh", root.matugenScript, "apply", path, root.matugenType, "colors"].concat(MG.applyArgs(root.matugenSeed, root.matugenContrast)))
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] matugen:", text.trim())
            }
        }

        onExited: (exitCode, exitStatus) => {
            console.log("[ThemeService] matugen finished, exit code", exitCode)
            if (exitCode === 0)
                colorsFile.reload()
            else
                root.matugenFor = ""   // let the next switch (or `theme refresh`) try again
            if (matugenProc.pending !== "") {
                const path = matugenProc.pending
                matugenProc.pending = ""
                matugenProc.exec(["sh", root.matugenScript, "apply", path, root.matugenType, "colors"].concat(MG.applyArgs(root.matugenSeed, root.matugenContrast)))
            }
        }
    }

    // Read whatever is there at startup (instant colours, before matugen has
    // re-run), and again whenever matugen rewrites it.
    FileView {
        id: colorsFile
        path: root.matugenPath
        watchChanges: true
        onFileChanged: colorsFile.reload()
        onLoaded: {
            const raw = colorsFile.text()
            if (raw === root.matugenRaw)
                return
            try {
                const d = JSON.parse(raw)
                if (root.buildMatugenPalette(d) === null) {
                    console.log("[ThemeService] matugen colours incomplete in", root.matugenPath)
                    return
                }
                root.matugenRaw = raw
                root.matugenColors = d
                console.log("[ThemeService] matugen palette applied, primary", d.dark.primary)
            } catch (e) {
                console.log("[ThemeService] couldn't parse", root.matugenPath, e)
            }
        }
    }

    // ===== matugen, for the lockscreen's own wallpaper =====
    // With the matugen theme and Settings -> Desktop -> Wallpaper -> Separate
    // Lockscreen Wallpaper both on, the lockscreen shows a different picture
    // from the desktop, so it wears THAT picture's colours (matugen run on it,
    // written to its own lock-colors.json) instead of the desktop wallpaper's.
    // Independently, whenever Settings -> General -> Lockscreen -> Lockscreen
    // background is "texture" (and not cleared to pure black), matugen also
    // extracts dark HUD colours from the active lockscreen texture(s) for
    // LockUnlockCard regardless of which desktop theme is active.
    readonly property bool lockOwnColours: root.current === "matugen" && WallpaperService.separateLock
    readonly property bool lockTextureNeedsMatugen: SettingsService.get("lock.background") === "texture" && !WallpaperService.lockTextureCleared
    readonly property bool lockMatugenWanted: root.lockOwnColours || root.lockTextureNeedsMatugen
    property var lockMatugenColors: null
    property string lockMatugenRaw: ""
    property string lockMatugenFor: ""
    readonly property var lockMatugenPalette: root.lockMatugenColors ? MG.applyPins(root.buildMatugenPalette(root.lockMatugenColors), root.matugenPinA, root.matugenPinB) : null

    // Per-monitor matugen results for lockscreen textures that differ from the main monitor's.
    property var lockScreenMatugenColors: ({})
    property var lockScreenMatugenFor: ({})
    property var lockScreenMatugenQueue: []

    // What LockPalette.qml reads. Until matugen has produced the lockscreen's
    // colours (or if it fails) it keeps the shell palette, so it is never blank.
    readonly property var lockPalette: (root.lockOwnColours && root.lockMatugenPalette) ? root.lockMatugenPalette : root.palette

    function lockMatugenImageFor(screenName) {
        if (root.lockTextureNeedsMatugen)
            return WallpaperService.lockTexturePathFor(screenName)
        return WallpaperService.imageFor(WallpaperService.lockCurrentPath)
    }

    // Maps matugen-template.json (dark + light roles) into high-contrast cyberpunk
    // HUD colours for LockUnlockCard. Returns null if the JSON is incomplete.
    function buildLockHudColors(d) {
        const dk = d && d.dark
        const lt = d && d.light
        if (!dk || !lt)
            return null
        const need = [
            [dk, ["primary", "secondary", "tertiary", "surface", "surface_container_lowest", "surface_container"]],
            [lt, ["surface"]]
        ]
        for (let i = 0; i < need.length; i++)
            for (let j = 0; j < need[i][1].length; j++)
                if (!/^#[0-9a-fA-F]{6}$/.test(String(need[i][0][need[i][1][j]])))
                    return null
        const s = Qt.color(dk.surface)
        const f = Qt.color(dk.surface_container_lowest)
        const sec = Qt.color(dk.secondary)
        return {
            accent: Qt.color(dk.primary),
            accent2: Qt.color(dk.tertiary),
            hudBg: Qt.rgba(s.r, s.g, s.b, 0.94),
            fieldBg: Qt.rgba(f.r, f.g, f.b, 0.95),
            panelBg: Qt.color(dk.surface_container),
            inkMain: Qt.color(lt.surface),
            inkDim: Qt.rgba(sec.r, sec.g, sec.b, 0.78)
        }
    }

    // Extracted dark HUD colours for the textured lockscreen on `screenName`.
    // Returns null in Matrix Rain mode, when cleared to pure black, or before
    // matugen has produced a valid scheme (callers fall back to their default scheme).
    function lockHudColorsFor(screenName) {
        if (!root.lockTextureNeedsMatugen)
            return null
        const img = WallpaperService.lockTexturePathFor(screenName)
        if (img === "")
            return null
        const mainImg = WallpaperService.lockTexturePathFor(root.mainScreen)
        const raw = (screenName && img !== mainImg && root.lockScreenMatugenColors[screenName])
            ? root.lockScreenMatugenColors[screenName]
            : root.lockMatugenColors
        return root.buildLockHudColors(raw)
    }

    function regenerateLock(force) {
        if (!root.lockMatugenWanted || !root.matugenInstalled)
            return
        const img = root.lockMatugenImageFor(root.mainScreen)
        const sig = img + "|" + root.matugenType + "|" + root.matugenContrast
        if (img === "" || (!force && sig === root.lockMatugenFor))
            return
        root.lockMatugenFor = sig
        lockMatugenProc.run(img)
    }

    function refreshLockScreenMatugen() {
        if (!root.lockTextureNeedsMatugen || !root.matugenInstalled) {
            if (Object.keys(root.lockScreenMatugenColors).length > 0)
                root.lockScreenMatugenColors = ({})
            root.lockScreenMatugenQueue = []
            return
        }
        const mainImg = WallpaperService.lockTexturePathFor(root.mainScreen)
        const keep = {}
        const queue = []
        const names = Quickshell.screens.map(sc => sc.name)
        for (const n of names) {
            const img = WallpaperService.lockTexturePathFor(n)
            if (img === "" || img === mainImg)
                continue
            const sig = img + "|" + root.matugenType + "|" + root.matugenContrast
            if (root.lockScreenMatugenColors[n] !== undefined && root.lockScreenMatugenFor[n] === sig)
                keep[n] = root.lockScreenMatugenColors[n]
            else
                queue.push({ name: n, img: img })
        }
        root.lockScreenMatugenColors = keep
        root.lockScreenMatugenQueue = queue
        root.pumpLockScreenMatugen()
    }

    function pumpLockScreenMatugen() {
        if (lockScreenMatugenProc.running || root.lockScreenMatugenQueue.length === 0)
            return
        const job = root.lockScreenMatugenQueue[0]
        root.lockScreenMatugenQueue = root.lockScreenMatugenQueue.slice(1)
        lockScreenMatugenProc.job = job
        const out = root.matugenPath.replace(/colors\.json$/, "lock-screen-" + job.name + ".json")
        const extra = MG.applyArgs(-1, root.matugenContrast)
        lockScreenMatugenProc.exec(["sh", "-c", 'sh "$0" apply "$1" "$2" "$3" "$5" "$6" && cat "$4"',
            root.matugenScript, job.img, root.matugenType, "lock-screen-" + job.name, out, extra[0], extra[1]])
    }

    Process {
        id: lockScreenMatugenProc
        property var job: null

        stdout: StdioCollector {
            onStreamFinished: {
                const job = lockScreenMatugenProc.job
                if (!job)
                    return
                try {
                    const d = JSON.parse(text)
                    if (root.buildLockHudColors(d)) {
                        const next = Object.assign({}, root.lockScreenMatugenColors)
                        next[job.name] = d
                        root.lockScreenMatugenColors = next
                        const done = Object.assign({}, root.lockScreenMatugenFor)
                        done[job.name] = job.img + "|" + root.matugenType + "|" + root.matugenContrast
                        root.lockScreenMatugenFor = done
                    }
                } catch (e) {
                    console.log("[ThemeService] matugen (lockscreen " + job.name + "): couldn't read its colours", e)
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] matugen (lockscreen " + (lockScreenMatugenProc.job ? lockScreenMatugenProc.job.name : "?") + "):", text.trim())
            }
        }
        onExited: Qt.callLater(root.pumpLockScreenMatugen)
    }

    Timer {
        id: lockMatugenDebounce
        interval: 120
        onTriggered: {
            root.regenerateLock(false)
            root.refreshLockScreenMatugen()
        }
    }

    readonly property string lockMatugenKey: [
        root.lockMatugenWanted,
        root.matugenInstalled,
        SettingsService.loaded,
        WallpaperService.ready,
        WallpaperService.lockTextureCleared,
        WallpaperService.separateLock,
        WallpaperService.perMonitor,
        WallpaperService.lockDefaultPath,
        JSON.stringify(WallpaperService.lockScreenPaths),
        WallpaperService.defaultPath,
        JSON.stringify(WallpaperService.screenPaths),
        JSON.stringify(WallpaperService.stills),
        root.matugenType,
        root.matugenContrast,
        Quickshell.screens.map(sc => sc.name).join(",")
    ].join("|")
    onLockMatugenKeyChanged: lockMatugenDebounce.restart()

    readonly property string lockMatugenPath: {
        const xdgCache = Quickshell.env("XDG_CACHE_HOME")
        const base = (xdgCache && xdgCache.length > 0) ? xdgCache : (Quickshell.env("HOME") + "/.cache")
        return base + "/sekaipop/matugen/lock-colors.json"
    }

    // The lockscreen's own picture: the same scheme and contrast as the desktop, but its own
    // first colour (the seed is an index into the DESKTOP wallpaper's colours).
    Process {
        id: lockMatugenProc

        property string pending: ""

        function run(path) {
            if (lockMatugenProc.running) {
                lockMatugenProc.pending = path
                return
            }
            lockMatugenProc.pending = ""
            lockMatugenProc.exec(["sh", root.matugenScript, "apply", path, root.matugenType, "lock-colors"].concat(MG.applyArgs(-1, root.matugenContrast)))
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] matugen (lockscreen):", text.trim())
            }
        }

        onExited: (exitCode, exitStatus) => {
            console.log("[ThemeService] matugen (lockscreen) finished, exit code", exitCode)
            if (exitCode === 0)
                lockColorsFile.reload()
            else
                root.lockMatugenFor = ""
            if (lockMatugenProc.pending !== "") {
                const path = lockMatugenProc.pending
                lockMatugenProc.pending = ""
                lockMatugenProc.exec(["sh", root.matugenScript, "apply", path, root.matugenType, "lock-colors"].concat(MG.applyArgs(-1, root.matugenContrast)))
            }
        }
    }

    // Whatever is there at startup (instant lockscreen colours), and again
    // whenever matugen rewrites it.
    FileView {
        id: lockColorsFile
        path: root.lockMatugenPath
        watchChanges: true
        onFileChanged: lockColorsFile.reload()
        onLoaded: {
            const raw = lockColorsFile.text()
            if (raw === root.lockMatugenRaw)
                return
            try {
                const d = JSON.parse(raw)
                if (root.buildMatugenPalette(d) === null)
                    return
                root.lockMatugenRaw = raw
                root.lockMatugenColors = d
            } catch (e) {
                console.log("[ThemeService] couldn't parse", root.lockMatugenPath, e)
            }
        }
    }

    function cycle() {
        root.setTheme(root.groups[(root.index + 1) % root.groups.length].id)
    }

    // ===== the picker =====
    function togglePicker() {
        if (EditMode.active) {
            if (EditMode.currentTab === "theme")
                EditMode.close()
            else
                EditMode.showTab("theme")
            return
        }
        EditMode.open("", "theme")
    }

    function openPicker() {
        if (!EditMode.active)
            EditMode.open("", "theme")
        else if (EditMode.currentTab !== "theme")
            EditMode.showTab("theme")
    }

    function closePicker() {
        if (EditMode.active && EditMode.currentTab === "theme")
            EditMode.close()
    }

    // ===== Discord theme =====
    property bool discordSync: true

    // Which colours the Discord theme (look=material) wears:
    //   false (default)  it follows the active shell theme: a group theme gives
    //                    Discord that group's colours, "Wallpaper (matugen)" gives
    //                    it matugen's colours.
    //   true             Discord always uses matugen's colours from the wallpaper,
    //                    whichever shell theme is active (matugen then runs on every
    //                    wallpaper change; the shell's own colours don't change).
    property bool discordMatugen: false

    // auto: follow Discord's own light/dark setting (dark = the theme's deep
    // colour). "dark" or "light" force one whatever Discord is set to.
    property string discordMode: "auto"

    readonly property string discordScript: Directories.script("theming/discord-theme.sh")

    function discordArgs() {
        const p = root.palette
        const keys = ["border", "A", "B", "deep", "hoverTint", "divider", "boardBg", "boardDot", "rimHi"]
        const useMatugen = root.current === "matugen" || root.discordMatugen
        const out = ["mode=" + root.discordMode, "source=" + (useMatugen ? "matugen" : "theme")]
        for (let i = 0; i < keys.length; i++) {
            const v = p[keys[i]]
            if (v !== undefined && v !== null)
                out.push(keys[i] + "=" + Qt.color(v).toString())
        }
        return out
    }

    // The palette changes in bursts at startup (default -> saved theme ->
    // matugen colours read from disk), so wait for it to settle first.
    Timer {
        id: discordDebounce
        interval: 700
        onTriggered: {
            if (root.discordSync) {
                root.regenerate("", false)
                discordProc.run(root.discordArgs())
            }
        }
    }

    onPaletteChanged: { discordDebounce.restart(); systemDebounce.restart() }
    onMatugenColorsChanged: discordDebounce.restart()
    onDarkChanged: systemDebounce.restart()
    onDarkTouchedChanged: systemDebounce.restart()
    Component.onCompleted: { root.bootCustom(); root.bootSaved(); discordDebounce.restart(); systemDebounce.restart(); root.checkSystem(); root.regenerateLock(false) }

    // Same queue-one-behind convention as the other Processes here.
    Process {
        id: discordProc

        property var pending: null

        function run(args) {
            if (discordProc.running) {
                discordProc.pending = args
                return
            }
            discordProc.pending = null
            discordProc.exec(["sh", root.discordScript, "write"].concat(args))
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] discord:", text.trim())
            }
        }

        onExited: {
            if (discordProc.pending !== null) {
                const args = discordProc.pending
                discordProc.pending = null
                discordProc.exec(["sh", root.discordScript, "write"].concat(args))
            }
        }
    }

    // ===== System-wide GTK / Qt / KDE colours =====
    // All of these follow Settings > Desktop > System colours.
    readonly property bool systemSync: SettingsService.flag("systemTheme.sync")

    readonly property string systemTargets: {
        const t = []
        if (SettingsService.flag("systemTheme.gtk"))
            t.push("gtk")
        if (SettingsService.flag("systemTheme.qt"))
            t.push("qt")
        if (SettingsService.flag("systemTheme.kde"))
            t.push("kde")
        return t.join(",")
    }

    // Which palette role seeds the scheme for the group themes (A = the main accent;
    // try "B" or "border" for another hue). Not used for the matugen theme.
    property string systemSeedKey: "A"

    // Switch GNOME's gtk-theme to adw-gtk3 / adw-gtk3-dark when adw-gtk3 is installed.
    property bool systemSetGtkTheme: true

    // "Update open apps live": which apps are nudged to repaint after every apply
    readonly property string systemReload: SettingsService.flag("systemTheme.live") ? "gtk3,gtk4,qt,kde" : ""

    // GTK4/libadwaita apps in dark mode only repaint through a quick light/dark switch (a short flash)
    readonly property bool systemBounceDark: SettingsService.flag("systemTheme.bounceDark")

    // What stops apps following (from `system-theme.sh hints`): [{short, long}]
    property var systemHints: []

    // True while system-theme.sh is running, plus a short settle after it. Its
    // GTK4 live reload briefly flips GNOME's color-scheme to the opposite value
    // and back (a ~0.25s bounce), so anything following that setting (the
    // gsettings monitor in UtilButtons.qml) must ignore it meanwhile, or the
    // whole shell flashes light for a moment on every theme / colour change.
    readonly property bool systemBusy: systemProc.running || systemSettle.running

    Timer {
        id: systemSettle
        interval: 700
    }

    function checkSystem() {
        if (hintsProc.running)
            return
        hintsProc.exec(["sh", root.systemScript, "hints"])
    }

    function setSystemSync(on) {
        SettingsService.set("systemTheme.sync", on)
    }

    readonly property string systemScript: Directories.script("theming/system-theme.sh")

    // The arguments for system-theme.sh, or null if there is nothing to run yet
    // (the matugen theme before the wallpaper has been restored).
    function systemArgs(force) {
        const out = []
        if (root.current === "matugen") {
            const img = WallpaperService.imagePath
            if (img === "")
                return null
            out.push("source=image", "value=" + img)
        } else {
            const seed = root.palette[root.systemSeedKey] || root.palette.A
            if (seed === undefined || seed === null)
                return null
            out.push("source=color", "value=" + Qt.color(seed).toString())
        }
        out.push("mode=" + (root.dark ? "dark" : "light"),
                 // A grey seed under the normal tonal-spot scheme still comes out
                 // faintly coloured; matugen's own monochrome scheme is truly grey.
                 "type=" + ((root.current !== "matugen" && root.palette.mono === true) ? "scheme-monochrome" : root.matugenType),
                 "targets=" + root.systemTargets,
                 "gtktheme=" + (root.systemSetGtkTheme ? "on" : "off"),
                 "reload=" + (root.systemReload === "" ? "off" : root.systemReload),
                 "bouncedark=" + (root.systemBounceDark ? "on" : "off"),
                 // Until the mode has come from the real system setting or a click,
                 // `dark` is only the default: don't write GNOME's color-scheme from it.
                 "scheme=" + (root.darkTouched ? "on" : "off"))
        if (force)
            out.push("force=1")
        return out
    }

    function runSystem(force) {
        if (!root.systemSync || !SettingsService.loaded || root.systemTargets === "")
            return
        const args = root.systemArgs(force)
        if (args !== null)
            systemProc.run(args)
    }

    // Colours change in bursts at startup (default -> saved theme -> restored
    // wallpaper -> matugen's colours), so wait for them to settle. The script itself
    // skips a run when nothing changed since the last one.
    Timer {
        id: systemDebounce
        interval: 900
        onTriggered: root.runSystem(false)
    }

    // Settings were loaded from disk: apply once with what the person chose
    Connections {
        target: SettingsService
        function onLoadedChanged() {
            if (SettingsService.loaded) {
                systemDebounce.restart()
                root.checkSystem()
            }
        }
    }

    // A switch in Settings: on = apply now, off = take our colours off again
    onSystemSyncChanged: {
        if (!SettingsService.loaded)
            return
        if (root.systemSync) {
            systemDebounce.restart()
        } else {
            systemDebounce.stop()
            systemRevertProc.running = true
        }
    }
    // Targets or the live switch changed: apply again (the stamp includes the targets)
    onSystemTargetsChanged: if (SettingsService.loaded) systemDebounce.restart()
    onSystemReloadChanged: if (SettingsService.loaded) systemDebounce.restart()

    Process {
        id: hintsProc

        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const raw of text.split("\n")) {
                    const line = raw.trim()
                    if (line === "")
                        continue
                    const i = line.indexOf(" :: ")
                    out.push(i < 0 ? { short: line, long: line }
                                   : { short: line.slice(0, i), long: line.slice(i + 4) })
                }
                root.systemHints = out
                for (const h of out)
                    console.log("[ThemeService] system hint:", h.short, "-", h.long)
            }
        }
    }

    // Same queue-one-behind convention as the other Processes here.
    Process {
        id: systemProc

        property var pending: null

        function run(args) {
            if (systemProc.running) {
                systemProc.pending = args
                return
            }
            systemProc.pending = null
            systemProc.exec(["sh", root.systemScript, "apply"].concat(args))
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] system:", text.trim())
            }
        }

        onExited: (exitCode, exitStatus) => {
            systemSettle.restart()
            if (exitCode === 127)
                console.log("[ThemeService] system: matugen is not installed, GTK/Qt/KDE colours not applied")
            else if (exitCode !== 0)
                console.log("[ThemeService] system: system-theme.sh exited with", exitCode)
            if (systemProc.pending !== null) {
                const args = systemProc.pending
                systemProc.pending = null
                systemProc.exec(["sh", root.systemScript, "apply"].concat(args))
            }
        }
    }

    Process {
        id: systemRevertProc
        command: ["sh", root.systemScript, "revert"]
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    console.log("[ThemeService] system:", text.trim())
            }
        }
    }

    // ===== persistence =====
    readonly property string script: Directories.script("state/theme-state.sh")

    // Runs once, at startup.
    Process {
        running: true
        command: ["sh", root.script, "load"]
        stdout: StdioCollector {
            onStreamFinished: {
                const id = text.trim()
                if (!root.touched && root.has(id))
                    root.current = id
                root.themeLoaded = true
            }
        }
    }

    // Dark mode, restored at startup (unless it was already changed).
    Process {
        running: true
        command: ["sh", root.script, "load-dark"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim()
                if (!root.darkTouched && (v === "on" || v === "off"))
                    root.dark = (v === "on")
            }
        }
    }

    // The dark look (dark / darker), restored at startup.
    Process {
        running: true
        command: ["sh", root.script, "load-darker"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim()
                if (!root.darkerTouched && (v === "on" || v === "off"))
                    root.darkerPref = (v === "on")
            }
        }
    }

    Process {
        id: darkerSaver

        property string pending: ""

        function save(on) {
            const v = on ? "on" : "off"
            if (darkerSaver.running) {
                darkerSaver.pending = v
                return
            }
            darkerSaver.pending = ""
            darkerSaver.exec(["sh", root.script, "save-darker", v])
        }

        onExited: {
            if (darkerSaver.pending !== "") {
                const v = darkerSaver.pending
                darkerSaver.pending = ""
                darkerSaver.exec(["sh", root.script, "save-darker", v])
            }
        }
    }

    Process {
        id: darkSaver

        property string pending: ""

        function save(on) {
            const v = on ? "on" : "off"
            if (darkSaver.running) {
                darkSaver.pending = v
                return
            }
            darkSaver.pending = ""
            darkSaver.exec(["sh", root.script, "save-dark", v])
        }

        onExited: {
            if (darkSaver.pending !== "") {
                const v = darkSaver.pending
                darkSaver.pending = ""
                darkSaver.exec(["sh", root.script, "save-dark", v])
            }
        }
    }

    Process {
        id: saver

        property string pending: ""

        function save(id) {
            if (saver.running) {
                saver.pending = id
                return
            }
            saver.pending = ""
            saver.exec(["sh", root.script, "save", id])
        }

        onExited: {
            if (saver.pending !== "") {
                const id = saver.pending
                saver.pending = ""
                saver.exec(["sh", root.script, "save", id])
            }
        }
    }

    IpcHandler {
        target: "theme"

        function toggle(): void {
            root.togglePicker()
        }

        function open(): void {
            root.openPicker()
        }

        function close(): void {
            root.closePicker()
        }

        function set(id: string): void {
            root.setTheme(id)
        }

        // Modes: `modeCycle`, `modeSet light|dark|darker`, `modeGet`.
        function modeCycle(): void {
            root.cycleMode()
        }

        function modeSet(id: string): void {
            root.setMode(id)
        }

        function modeGet(): string {
            return root.mode
        }

        // Dark mode: `darkToggle`, `darkOn`, `darkOff`, `darkGet`.
        function darkToggle(): void {
            root.toggleDark()
        }

        function darkOn(): void {
            root.setDark(true)
        }

        function darkOff(): void {
            root.setDark(false)
        }

        function darkGet(): string {
            return root.dark ? "on" : "off"
        }

        function cycle(): void {
            root.cycle()
        }

        // Re-run matugen on the current wallpaper (after changing
        // matugenType, or if it failed the first time).
        function refresh(): void {
            root.regenerate("", true)
            root.regenerateLock(true)
        }

        // Rewrite the Discord theme file with the current palette.
        function discord(): void {
            discordProc.run(root.discordArgs())
        }

        // GTK / Qt / KDE colours (see "System-wide GTK / Qt / KDE colours").
        function system(): void {
            root.setSystemSync(true)
            systemDebounce.stop()
            root.runSystem(true)
        }

        function systemOn(): void {
            root.setSystemSync(true)
        }

        function systemOff(): void {
            root.setSystemSync(false)
        }

        function systemCheck(): void {
            root.checkSystem()
        }

        function get(): string {
            return root.current
        }

        function list(): string {
            return root.groups.map(g => g.id).join(" ")
        }

        // A monitor's own theme (needs theme.perMonitor on); "" (or the main monitor's) to
        // follow the main monitor again.
        function screen(name: string, id: string): void {
            root.setScreenTheme(name, id)
        }

        // What each monitor wears: "DP-2=vs remote=mmj".
        function screens(): string {
            return Quickshell.screens.map(sc => sc.name + "=" + root.themeFor(sc.name)).join(" ")
        }
    }
}
