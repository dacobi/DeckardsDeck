import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// Single-page first-boot & replay-safe Defaults setup for Welcome Tour Page 2.
// Single source of truth:
//   - `initFromCurrent(firstRun)` reads live values from SettingsService,
//     KeyboardLayoutService, ThemeService, and HyprlandSettings so replaying
//     the tour never conflicts with or overwrites already-customized settings.
//   - Only fields the user actually touches (`touched` map) are persisted by
//     `applyAll()`.
//   - `restoreRecommendedDefaults()` pulls every recommended value straight
//     from `SettingsService.defaults` (zero duplicated default constants).
//   - `revertUnapplied()` rolls back live color-scheme previews if aborted
//     without clicking Apply.
SettingsPage {
    id: page

    property string screenName: QsWindow.window && QsWindow.window.screen
        ? String(QsWindow.window.screen.name) : ""
    property bool isFirstRun: false

    // ---- Draft values (initialized from live services in initFromCurrent) ----
    property bool use24h: true
    property string secondLayout: ""
    property string secondLayoutDraft: ""
    property bool use25D: true
    property string colorScheme: "vs"
    property string lastSectorScheme: "vs"
    property string initialColorScheme: ""
    property bool useClip: true
    property string windowCorners: "cyberpunk"
    property bool matrixScreensaver: true
    property string lockBackground: "matrix"
    property string screensaverColor: "green"
    property int idleScreensaver: 3
    property int idleLock: 5
    property int idleScreenOff: 10
    property int idleSleep: 15
    property string sleepAction: "suspend"

    // Dirty-field tracking so untouched settings are never overwritten on Apply
    property var touched: ({})
    property bool applied: false

    readonly property var secondLanguageOptions: {
        const primary = KeyboardLayoutService.primaryLayout
        const second = page.secondLayout
        const out = [{ id: "", label: "None", icon: "block" }]
        for (const l of KeyboardLayoutService.commonLayouts) {
            if (l.id !== primary)
                out.push({ id: l.id, label: l.label + " (" + l.id.toUpperCase() + ")", icon: "language" })
        }
        if (second !== "" && !out.some(o => o.id === second))
            out.push({ id: second, label: second.toUpperCase(), icon: "language" })
        return out
    }

    readonly property string selectedThemeName: {
        for (const g of ThemeService.groups) {
            if (g.id === page.colorScheme)
                return g.name
        }
        return page.colorScheme === "matugen" ? "Wallpaper (matugen)" : "LAPD 2019"
    }

    function markTouched(key) {
        const next = Object.assign({}, page.touched)
        next[key] = true
        page.touched = next
    }

    function initFromCurrent(firstRun) {
        const autoFirst = !!firstRun
        page.isFirstRun = autoFirst
        page.applied = false
        page.touched = ({})

        page.use24h = SettingsService.flag("time.use24h")
        page.secondLayout = KeyboardLayoutService.secondLayout || ""
        page.secondLayoutDraft = ""
        page.use25D = !SettingsService.flag("settings.flat")

        const curTheme = ThemeService.themeFor(page.screenName) || "vs"
        page.colorScheme = curTheme
        page.initialColorScheme = curTheme
        page.lastSectorScheme = (curTheme !== "matugen") ? curTheme : "vs"

        page.useClip = SettingsService.flag("clip.visible")

        const defaultCorners = SettingsService.defaults["window.corners"] || "cyberpunk"
        const liveCorners = HyprlandSettings.windowCornerStyle
        page.windowCorners = autoFirst ? defaultCorners : liveCorners
        if (autoFirst && liveCorners !== defaultCorners)
            page.markTouched("windowCorners")

        page.matrixScreensaver = SettingsService.flag("screensaver.enabled")
        page.lockBackground = SettingsService.get("lock.background") === "texture" ? "texture" : "matrix"
        page.screensaverColor = SettingsService.get("screensaver.color") === "theme" ? "theme" : "green"
        page.idleScreensaver = SettingsService.get("idle.screensaver")
        page.idleLock = SettingsService.get("idle.lock")
        page.idleScreenOff = SettingsService.get("idle.screenOff")
        page.idleSleep = SettingsService.get("idle.sleep")
        page.sleepAction = SettingsService.get("idle.sleepAction") === "hibernate" ? "hibernate" : "suspend"

        page.scrollToTop()
    }

    function restoreRecommendedDefaults() {
        const d = SettingsService.defaults
        page.use24h = !!d["time.use24h"]
        page.secondLayout = ""
        page.secondLayoutDraft = ""
        page.use25D = !d["settings.flat"] && !d["quick.flat"]
        page.pickColorScheme("vs")
        page.useClip = !!d["clip.visible"]
        page.windowCorners = d["window.corners"] || "cyberpunk"
        page.matrixScreensaver = !!d["screensaver.enabled"]
        page.lockBackground = d["lock.background"] || "matrix"
        page.screensaverColor = d["screensaver.color"] || "green"
        page.idleScreensaver = d["idle.screensaver"]
        page.idleLock = d["idle.lock"]
        page.idleScreenOff = d["idle.screenOff"]
        page.idleSleep = d["idle.sleep"]
        page.sleepAction = d["idle.sleepAction"] || "suspend"

        page.touched = {
            use24h: true,
            secondLayout: true,
            use25D: true,
            colorScheme: true,
            useClip: true,
            windowCorners: true,
            matrixScreensaver: true,
            lockBackground: true,
            screensaverColor: true,
            idleScreensaver: true,
            idleLock: true,
            idleScreenOff: true,
            idleSleep: true,
            sleepAction: true
        }
    }

    function pickColorScheme(id) {
        page.colorScheme = id
        if (id !== "matugen")
            page.lastSectorScheme = id
        page.markTouched("colorScheme")
        ThemeService.pickTheme(page.screenName, id)
    }

    function applyAll() {
        const t = page.touched
        if (t.use24h) {
            SettingsService.set("time.use24h", page.use24h)
            ClockService.setUse24h(page.use24h)
        }
        if (t.secondLayout) {
            KeyboardLayoutService.setSecondLayout(page.secondLayout)
            if (page.secondLayout !== "")
                SettingsService.set("bar.keyboardLayout", true)
        }
        if (t.use25D) {
            SettingsService.set("quick.flat", !page.use25D)
            SettingsService.set("settings.flat", !page.use25D)
        }
        if (t.colorScheme) {
            ThemeService.pickTheme(page.screenName, page.colorScheme)
        }
        if (t.windowCorners && !NiriWorkspaces.running) {
            HyprlandSettings.setWindowCornerStyle(page.windowCorners)
        }
        if (t.useClip) {
            SettingsService.set("clip.visible", page.useClip)
        }
        if (t.matrixScreensaver) {
            SettingsService.set("screensaver.enabled", page.matrixScreensaver)
        }
        if (t.lockBackground) {
            SettingsService.set("lock.background", page.lockBackground)
        }
        if (t.screensaverColor) {
            SettingsService.set("screensaver.color", page.screensaverColor)
        }
        if (t.idleScreensaver) {
            SettingsService.set("idle.screensaver", page.idleScreensaver)
        }
        if (t.idleLock) {
            SettingsService.set("idle.lock", page.idleLock)
        }
        if (t.idleScreenOff) {
            SettingsService.set("idle.screenOff", page.idleScreenOff)
        }
        if (t.idleSleep) {
            SettingsService.set("idle.sleep", page.idleSleep)
        }
        if (t.sleepAction) {
            SettingsService.set("idle.sleepAction", page.sleepAction)
        }
        page.applied = true
    }

    function revertUnapplied() {
        if (!page.applied && page.touched.colorScheme && page.initialColorScheme !== "") {
            ThemeService.pickTheme(page.screenName, page.initialColorScheme)
        }
        page.touched = ({})
    }

    function summaryConfig() {
        return {
            use24h: page.use24h,
            secondLayout: page.secondLayout,
            use25D: page.use25D,
            themeName: page.selectedThemeName,
            useClip: page.useClip,
            windowCorners: page.windowCorners,
            matrixScreensaver: page.matrixScreensaver,
            idleScreensaver: page.idleScreensaver,
            idleLock: page.idleLock,
            idleScreenOff: page.idleScreenOff,
            idleSleep: page.idleSleep,
            sleepAction: page.sleepAction
        }
    }

    // ===== 1. Time & Language =====
    SectionCard {
        title: "Time & language"
        icon: "schedule"

        SettingToggle {
            icon: "schedule"
            label: "24-hour time"
            detail: page.use24h ? "24H format (e.g. 21:45)" : "12H format (e.g. 9:45 PM)"
            checked: page.use24h
            onToggled: {
                page.use24h = !page.use24h
                page.markTouched("use24h")
            }
        }

        SettingChoice {
            label: "Secondary language (optional)"
            sublabel: "Add an optional second keyboard layout to switch from the bar"
            current: page.secondLayout
            options: page.secondLanguageOptions
            onPicked: id => {
                page.secondLayout = id
                page.markTouched("secondLayout")
            }
        }

        SettingText {
            label: "Custom second language code"
            sublabel: "Enter any XKB layout code (e.g. dk, se, de, fr, jp) and press Enter"
            value: page.secondLayoutDraft
            placeholder: "optional XKB code, press Enter"
            clearable: false
            onSubmitted: text => {
                const code = text.trim().toLowerCase()
                if (/^[a-z0-9_-]{2,12}$/.test(code)) {
                    page.secondLayout = code
                    page.secondLayoutDraft = ""
                    page.markTouched("secondLayout")
                }
            }
        }
    }

    // ===== 2. Display, Pose & Color Scheme =====
    SectionCard {
        title: "Look & 2.5D pose"
        icon: "palette"

        SettingToggle {
            icon: "view_in_ar"
            label: "Use 2.5D pose"
            detail: page.use25D
                ? "ON · 2.5D tilted chassis for both Cyberdeck & Settings panel"
                : "OFF · 2D flat front-on view for both Cyberdeck & Settings panel"
            checked: page.use25D
            onToggled: {
                page.use25D = !page.use25D
                page.markTouched("use25D")
            }
        }

        SettingToggle {
            icon: "wallpaper"
            label: "Use wallpaper colors"
            detail: page.colorScheme === "matugen"
                ? "ON · extracting live palette from your wallpaper via matugen"
                : "OFF · using a fixed Noir sector color scheme"
            checked: page.colorScheme === "matugen"
            onToggled: {
                if (page.colorScheme === "matugen")
                    page.pickColorScheme(page.lastSectorScheme || "vs")
                else
                    page.pickColorScheme("matugen")
            }
        }

        SettingChoice {
            label: "Color scheme"
            sublabel: "Previews live across this panel (includes Wallpaper / matugen)"
            current: page.colorScheme
            options: ThemeService.groups.map(g => ({
                id: g.id,
                label: g.name,
                swatch: [g.c.border, g.c.A, g.c.B]
            }))
            onPicked: id => page.pickColorScheme(id)
        }

        SettingChoice {
            visible: !NiriWorkspaces.running
            label: "Window corners"
            sublabel: "Round, 45° cut on all corners, or Cyberpunk Cut (top-right & bottom-left)"
            current: page.windowCorners
            options: [
                { id: "round", label: "Round", icon: "rounded_corner" },
                { id: "cut", label: "Cut", icon: "hexagon" },
                { id: "cyberpunk", label: "Cyberpunk Cut", icon: "crop_square" }
            ]
            onPicked: id => {
                page.windowCorners = id
                page.markTouched("windowCorners")
            }
        }
    }

    // ===== 3. Workspace Clip =====
    SectionCard {
        title: "Workspace Clip"
        icon: "layers"

        SettingToggle {
            icon: "layers"
            label: "Use Workspace Clip"
            detail: page.useClip ? "ON · one per-monitor Clip showing workspace apps" : "OFF"
            checked: page.useClip
            onToggled: {
                page.useClip = !page.useClip
                page.markTouched("useClip")
            }
        }

        Text {
            width: page.fullWidth
            text: "Inspired by WindowMaker's Clip: a compact per-monitor corner hub that holds icons for every open app on the current workspace (instead of crowding the Dock). Click its top-left / bottom-right triangles to cycle workspaces, right-click to save or restore workspace layouts with hyprflow, or drag it to another corner in Edit Desktop."
            color: page.mt.pInkSub
            font.family: page.mt.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }
    }

    // ===== 4. Screensaver, Lock & Idle =====
    SectionCard {
        title: "Screensaver, lock & sleep"
        icon: "terminal"

        SettingToggle {
            icon: "terminal"
            label: "Matrix rain screensaver"
            detail: page.matrixScreensaver
                ? "ON · 3D parallax digital rain across every monitor when idle"
                : "OFF"
            checked: page.matrixScreensaver
            onToggled: {
                page.matrixScreensaver = !page.matrixScreensaver
                page.markTouched("matrixScreensaver")
            }
        }

        SettingChoice {
            label: "Lockscreen background"
            sublabel: "Matrix Rain runs 3D parallax digital rain; Texture shows your wallpaper with a ripple wake"
            current: page.lockBackground
            options: [
                { id: "matrix", label: "Matrix Rain", icon: "terminal" },
                { id: "texture", label: "Texture", icon: "image" }
            ]
            onPicked: id => {
                page.lockBackground = id
                page.markTouched("lockBackground")
            }
        }

        SettingChoice {
            visible: page.matrixScreensaver || page.lockBackground === "matrix"
            label: "Matrix rain colour"
            sublabel: "Classic Matrix phosphor green, or follow your selected color scheme"
            current: page.screensaverColor
            options: [
                { id: "green", label: "Classic Green", icon: "code" },
                { id: "theme", label: "Theme Accent", icon: "palette" }
            ]
            onPicked: id => {
                page.screensaverColor = id
                page.markTouched("screensaverColor")
            }
        }

        SettingStepper {
            icon: "hourglass_top"
            label: "Screensaver after"
            from: 0
            to: 120
            step: 1
            suffix: " min"
            specialValue: 0
            specialText: "Never"
            value: page.idleScreensaver
            onMoved: v => {
                page.idleScreensaver = v
                page.markTouched("idleScreensaver")
            }
        }

        SettingStepper {
            icon: "lock_clock"
            label: "Lock after"
            from: 0
            to: 120
            step: 1
            suffix: " min"
            specialValue: 0
            specialText: "Never"
            value: page.idleLock
            onMoved: v => {
                page.idleLock = v
                page.markTouched("idleLock")
            }
        }

        SettingStepper {
            icon: "desktop_access_disabled"
            label: "Screen off after"
            from: 0
            to: 120
            step: 1
            suffix: " min"
            specialValue: 0
            specialText: "Never"
            value: page.idleScreenOff
            onMoved: v => {
                page.idleScreenOff = v
                page.markTouched("idleScreenOff")
            }
        }

        SettingStepper {
            icon: "bedtime"
            label: page.sleepAction === "hibernate" ? "Hibernate after" : "Sleep after"
            from: 0
            to: 240
            step: 5
            suffix: " min"
            specialValue: 0
            specialText: "Never"
            value: page.idleSleep
            onMoved: v => {
                page.idleSleep = v
                page.markTouched("idleSleep")
            }
        }

        SettingChoice {
            label: "Sleep by"
            sublabel: "Suspend keeps your session in RAM for instant wake; Hibernate writes to swap"
            current: page.sleepAction
            options: [
                { id: "suspend", label: "Suspend", icon: "bedtime" },
                { id: "hibernate", label: "Hibernate", icon: "save" }
            ]
            onPicked: id => {
                page.sleepAction = id
                page.markTouched("sleepAction")
            }
        }
    }

    // ===== 5. Reset =====
    SectionCard {
        title: "Recommended defaults"
        icon: "restart_alt"

        SettingAction {
            tileWidth: 360
            icon: "restart_alt"
            label: "Restore recommended defaults"
            detail: "24H · None · 2.5D · LAPD 2019 · Clip ON · Cyberpunk Cut · Matrix Rain"
            onActivated: page.restoreRecommendedDefaults()
        }
    }
}
