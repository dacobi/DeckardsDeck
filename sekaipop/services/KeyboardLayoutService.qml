pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Which keyboard layout is active ("us", "ru", ...), read from Hyprland. State only,
// no window: the bar's layout pill (Bar.qml) and both lockscreen looks (LockSurface.qml,
// LockCalendar.qml) read it, so they always agree and Hyprland is asked once, not once
// per bar.
//
//   import qs.services
//   ...
//   text: KeyboardLayoutService.code      // "EN", or "" when there is nothing to switch between
//
// Only worth showing when more than one layout is configured: on a one-layout system a
// pill would permanently say "EN". So `code` is empty then, and every pill hides itself.
Singleton {
    id: root

    // Hyprland's name for the active keymap, "English (US)", "Russian", ...
    property string layoutName: ""
    // How many layouts kb_layout lists ("us,ru" is two).
    property int layoutCount: 0

    // Which of them is on, as its place in the list ("us,ru": us is 0).
    property int activeIndex: 0
    // kb_layout as the codes it lists, in order.
    property var layoutIds: []

    // The layouts people reach for, by their xkb code, in the order the Hyprland page lists
    // them. Names for the rows of a layout list; a code that is not here (a layout of your
    // own) is shown as the code. Not the keymap name Hyprland gives: it only names the
    // active one, so a row would change its writing as you pick.
    readonly property var commonLayouts: [
        { id: "us", label: "English (US)" }, { id: "gb", label: "English (UK)" },
        { id: "dk", label: "Danish" }, { id: "se", label: "Swedish" },
        { id: "no", label: "Norwegian" }, { id: "fi", label: "Finnish" },
        { id: "de", label: "German" }, { id: "fr", label: "French" },
        { id: "es", label: "Spanish" }, { id: "it", label: "Italian" },
        { id: "pt", label: "Portuguese" }, { id: "br", label: "Brazilian" },
        { id: "nl", label: "Dutch" }, { id: "pl", label: "Polish" },
        { id: "cz", label: "Czech" }, { id: "ph", label: "Filipino" },
        { id: "ru", label: "Russian" }, { id: "ua", label: "Ukrainian" },
        { id: "tr", label: "Turkish" }, { id: "jp", label: "Japanese" },
        { id: "kr", label: "Korean" }, { id: "ara", label: "Arabic" }
    ]

    // Configured layouts persisted in SettingsService ("kb.layouts", "kb.active") and mirrored
    // to HyprlandSettings ("input.kb_layout"), with helpers for Settings > Bar and Settings > Hyprland.
    readonly property string savedLayouts: SettingsService.get("kb.layouts")
    readonly property string savedActive: SettingsService.get("kb.active")
    readonly property var configuredLayouts: {
        const raw = root.savedLayouts !== ""
            ? root.savedLayouts
            : (HyprlandSettings.str("input.kb_layout", "") || root.layoutIds.join(",") || "us")
        return raw.split(",").map(c => c.trim()).filter(c => c.length > 0)
    }
    readonly property string primaryLayout: root.configuredLayouts.length > 0 ? root.configuredLayouts[0] : "us"
    readonly property string secondLayout: root.configuredLayouts.length > 1 ? root.configuredLayouts[1] : ""

    property bool restored: false
    property bool needsActiveRestore: true
    property bool pendingWrite: false
    property string lastAppliedLayouts: ""
    property string pendingActiveTarget: ""
    property int restoreRetries: 0
    // Protects kb.active from being overwritten by Hyprland's index-0 reset when USB
    // keyboards re-enumerate across sleep/wake, VT switch, or unlock.
    property bool wakeGuardActive: false
    readonly property bool sessionAway: LockState.systemSleeping || LockState.sessionInactive || LockState.renderPaused
    readonly property bool protectActive: root.sessionAway || root.wakeGuardActive

    function clearWakeGuard() {
        root.wakeGuardActive = false
        wakePulseTimer.stop()
        wakeGuardTimer.stop()
    }

    function armActiveRestore() {
        if (!SettingsService.loaded || root.savedActive === "")
            return
        root.needsActiveRestore = true
        root.pendingActiveTarget = root.savedActive
        root.restoreRetries = 0
        if (!root.sessionAway)
            root.refresh()
    }

    function beginWakeRestore() {
        if (!SettingsService.loaded || root.savedActive === "")
            return
        root.wakeGuardActive = true
        wakePulseTimer.restart()
        wakeGuardTimer.restart()
        root.armActiveRestore()
    }

    function applyLayoutsLive(layouts) {
        if (!layouts || layouts === "")
            return
        Quickshell.execDetached([
            "sh", "-c",
            'out=$(hyprctl eval "hl.config({ [\\"input\\"] = { [\\"kb_layout\\"] = [==[$1]==] } })" 2>&1); '
            + 'case "$out" in ok*|"") ;; *) hyprctl keyword input:kb_layout "$1" >/dev/null 2>&1 ;; esac',
            "_", layouts
        ])
    }

    function setConfiguredLayouts(list) {
        if (!list || list.length === 0)
            return
        const clean = list.map(c => String(c).trim()).filter(c => c.length > 0)
        if (clean.length === 0)
            return
        const joined = clean.join(",")
        SettingsService.set("kb.layouts", joined)
        const targetActive = (root.savedActive === "" || clean.indexOf(root.savedActive) < 0)
            ? clean[0] : root.savedActive
        if (root.savedActive !== targetActive)
            SettingsService.set("kb.active", targetActive)
        root.needsActiveRestore = true
        root.pendingActiveTarget = targetActive
        root.restoreRetries = 0
        root.lastAppliedLayouts = joined
        if (HyprlandSettings.str("input.kb_variant") !== "")
            HyprlandSettings.set("input.kb_variant", "str", "")
        if (HyprlandSettings.str("input.kb_layout", "") !== joined || root.layoutIds.join(",") !== joined) {
            root.pendingWrite = true
            HyprlandSettings.set("input.kb_layout", "str", joined)
        }
    }

    function restoreSaved() {
        if (!SettingsService.loaded || root.restored)
            return
        root.restored = true
        root.needsActiveRestore = true
        root.pendingActiveTarget = root.savedActive
        root.restoreRetries = 0
        root.lastAppliedLayouts = ""
        refetch.restart()
    }

    Component.onCompleted: {
        if (SettingsService.loaded)
            root.restoreSaved()
    }

    Connections {
        target: SettingsService
        function onLoadedChanged() {
            if (SettingsService.loaded)
                root.restoreSaved()
        }
    }

    function setPrimaryLayout(id) {
        if (!id)
            return
        const rest = root.configuredLayouts.slice(1).filter(c => c !== id)
        root.setConfiguredLayouts([id].concat(rest))
    }

    function setSecondLayout(id) {
        const first = root.primaryLayout || "us"
        if (!id || id === "" || id === first) {
            root.setConfiguredLayouts([first])
            return
        }
        const extra = root.configuredLayouts.slice(2).filter(c => c !== first && c !== id)
        root.setConfiguredLayouts([first, id].concat(extra))
    }

    // What a list of layouts shows: [{ index, id, label }].
    readonly property var layouts: root.layoutIds.map((id, i) => {
        const known = root.commonLayouts.find(c => c.id === id)
        return {
            index: i,
            id: id,
            label: known ? known.label : id
        }
    })

    readonly property string code: root.layoutName !== ""
        ? root.layoutName.slice(0, 2).toUpperCase() : "EN"

    // `hyprctl switchxkblayout` is its own hyprctl command, not a dispatcher, so it is the
    // same on a Lua-mode and a hyprlang config. "all" moves every keyboard together, so the
    // code shown is always the one you are typing with.
    function cycle() {
        root.clearWakeGuard()
        const ids = root.layoutIds.length > 0 ? root.layoutIds : root.configuredLayouts
        if (ids.length > 1) {
            const nextIdx = (root.activeIndex + 1) % ids.length
            root.activeIndex = nextIdx
            root.pendingActiveTarget = ids[nextIdx]
            root.restoreRetries = 0
            SettingsService.set("kb.active", ids[nextIdx])
        }
        root.needsActiveRestore = false
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"])
        refetch.restart()
    }

    // Straight to one layout, on every keyboard.
    function select(index) {
        root.clearWakeGuard()
        root.activeIndex = index
        const ids = root.layoutIds.length > 0 ? root.layoutIds : root.configuredLayouts
        if (index >= 0 && index < ids.length) {
            root.pendingActiveTarget = ids[index]
            root.restoreRetries = 0
            SettingsService.set("kb.active", ids[index])
        }
        root.needsActiveRestore = false
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(index)])
        refetch.restart()
    }

    // Ask again. A read already under way is let finish and then run once more, not killed:
    // a killed read ends with nothing in it, and an event, a reload and a lock can arrive
    // within the same moment.
    property bool again: false
    function refresh() {
        if (fetch.running)
            root.again = true
        else
            fetch.running = true
    }

    // A read can still fail (a shell reloading under it, no Hyprland at all), and nothing
    // else would ask again until Hyprland sent an event. So a failed read is tried again a
    // few times, not for ever: with no Hyprland (niri) it never works.
    property int failures: 0

    Process {
        id: fetch
        running: true
        command: ["hyprctl", "-j", "devices"]
        onExited: {
            if (root.again) {
                root.again = false
                fetch.running = true
            }
        }
        stdout: StdioCollector {
            id: collector
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(collector.text)
                    const kbs = (parsed.keyboards || []).filter(k => (k.layout || "").trim() !== "")
                    const kb = (parsed.keyboards || []).find(k => k.main === true) || kbs[0] || (parsed.keyboards || [])[0]
                    if (kb) {
                        const ids = (kb.layout || "").split(",").map(s => s.trim()).filter(s => s.length > 0)
                        root.layoutIds = ids
                        root.layoutCount = ids.length
                        root.activeIndex = kb.active_layout_index || 0
                        const expectedCode = root.pendingActiveTarget !== "" ? root.pendingActiveTarget : root.savedActive
                        const expectedIdx = expectedCode !== "" ? ids.indexOf(expectedCode) : -1
                        const keepSavedDisplay = root.protectActive && expectedIdx >= 0 && expectedIdx !== root.activeIndex
                        if (!keepSavedDisplay)
                            root.layoutName = kb.active_keymap || ""
                        if (SettingsService.loaded && !root.pendingWrite && !root.sessionAway) {
                            const currentJoined = ids.join(",")
                            const anyMismatch = expectedIdx >= 0 && kbs.some(k => (k.active_layout_index || 0) !== expectedIdx)
                            if (root.savedLayouts !== "" && currentJoined !== root.savedLayouts && root.restoreRetries < 6) {
                                root.restoreRetries++
                                root.lastAppliedLayouts = root.savedLayouts
                                root.needsActiveRestore = true
                                root.applyLayoutsLive(root.savedLayouts)
                                refetch.restart()
                            } else if (root.needsActiveRestore || root.wakeGuardActive) {
                                if (root.savedLayouts === "" && ids.length > 1)
                                    SettingsService.set("kb.layouts", currentJoined)
                                if (expectedIdx >= 0 && (expectedIdx !== root.activeIndex || anyMismatch)) {
                                    if (root.restoreRetries < 6) {
                                        root.restoreRetries++
                                        root.pendingActiveTarget = expectedCode
                                        root.activeIndex = expectedIdx
                                        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(expectedIdx)])
                                        refetch.restart()
                                    } else {
                                        root.needsActiveRestore = false
                                        root.pendingActiveTarget = ""
                                        root.restoreRetries = 0
                                    }
                                } else {
                                    root.needsActiveRestore = false
                                    root.pendingActiveTarget = ""
                                    root.restoreRetries = 0
                                    if (!root.wakeGuardActive && root.savedActive === "" && ids.length > 0 && root.activeIndex >= 0 && root.activeIndex < ids.length)
                                        SettingsService.set("kb.active", ids[root.activeIndex])
                                }
                            } else if (root.pendingActiveTarget !== "") {
                                const targetIdx = ids.indexOf(root.pendingActiveTarget)
                                if (targetIdx < 0 || targetIdx === root.activeIndex || root.restoreRetries >= 4) {
                                    root.pendingActiveTarget = ""
                                    root.restoreRetries = 0
                                } else {
                                    root.restoreRetries++
                                    Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(targetIdx)])
                                    refetch.restart()
                                }
                            } else if (!root.protectActive && ids.length > 0 && root.activeIndex >= 0 && root.activeIndex < ids.length) {
                                if (root.savedLayouts === "" && ids.length > 1)
                                    SettingsService.set("kb.layouts", currentJoined)
                                if (root.savedActive !== ids[root.activeIndex])
                                    SettingsService.set("kb.active", ids[root.activeIndex])
                            }
                        }
                    }
                    root.failures = 0
                } catch (e) {
                    // A reload in the middle of a read ends it with nothing in it, which is
                    // not worth a line each time: only the last try says so.
                    if (++root.failures < 4)
                        refetch.restart()
                    else
                        console.warn("KeyboardLayoutService: couldn't parse `hyprctl -j devices` for keyboard layout: " + e + " (got " + collector.text.length + " bytes)")
                }
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            // Hyprland sends "activelayout" as "<device>,<layout name>"
            if (event.name === "activelayout") {
                if (root.protectActive && root.savedActive !== "") {
                    // During sleep, inactive VT, or the post-wake USB re-enumeration window,
                    // ignore Hyprland's reset to layout 0 and re-apply kb.active once awake.
                    if (!root.sessionAway) {
                        root.needsActiveRestore = true
                        root.pendingActiveTarget = root.savedActive
                        root.restoreRetries = 0
                        refetch.restart()
                    }
                    return
                }
                root.layoutName = event.data.substring(event.data.indexOf(",") + 1)
                // The event gives the name, not the place in the list; debounce across sub-devices.
                refetch.restart()
            }
            // A reload can add or drop layouts (kb_layout = "us,ru"), so ask again.
            else if (event.name === "configreloaded") {
                root.lastAppliedLayouts = ""
                root.needsActiveRestore = true
                root.pendingActiveTarget = root.savedActive
                root.restoreRetries = 0
                refetch.restart()
            }
        }
    }

    // The Hyprland page's keyboard card changes kb_layout live: read the list again
    // a moment after, once Hyprland has rebuilt the keymaps.
    Connections {
        target: HyprlandSettings
        function onApplied(path) {
            if (path.indexOf("input.kb_") === 0) {
                root.pendingWrite = false
                root.needsActiveRestore = true
                root.pendingActiveTarget = root.savedActive
                root.restoreRetries = 0
                refetch.restart()
            }
        }
    }

    // Locking is when the code matters most and when a missed event would hurt: nobody can
    // fix it from the lockscreen, so start from what Hyprland says right now.
    // Across sleep/wake, VT switches, and unlock, USB keyboards can re-enumerate at index 0;
    // protect kb.active and actively restore it across all keyboards.
    Connections {
        target: LockState
        function onLockedChanged() {
            if (LockState.locked)
                root.refresh()
            else
                root.beginWakeRestore()
        }
        function onRenderPausedChanged() {
            if (LockState.renderPaused) {
                refetch.stop()
                root.wakeGuardActive = true
                wakePulseTimer.stop()
                wakeGuardTimer.stop()
            } else {
                root.beginWakeRestore()
            }
        }
        function onSystemSleepingChanged() {
            if (!LockState.systemSleeping && !LockState.renderPaused)
                root.beginWakeRestore()
        }
        function onSessionInactiveChanged() {
            if (!LockState.sessionInactive && !LockState.renderPaused)
                root.beginWakeRestore()
        }
    }

    // Mid-window check catches slow USB HID keyboards finishing re-enumeration after S3 wake.
    Timer {
        id: wakePulseTimer
        interval: 1500
        onTriggered: {
            if (root.wakeGuardActive && !root.sessionAway)
                root.armActiveRestore()
        }
    }

    // End of post-wake settle window: release guard after one final restore verification.
    Timer {
        id: wakeGuardTimer
        interval: 5000
        onTriggered: {
            root.wakeGuardActive = false
            if (!root.sessionAway)
                root.armActiveRestore()
        }
    }

    Timer {
        id: refetch
        interval: root.failures > 0 ? 2000 : 400
        onTriggered: root.refresh()
    }

    IpcHandler {
        target: "kb"

        function cycle(): void {
            root.cycle()
        }
    }
}
