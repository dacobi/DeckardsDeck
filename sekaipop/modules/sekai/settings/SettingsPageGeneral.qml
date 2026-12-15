import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// General: how the shell behaves, apart from how it looks. Time and units,
// what the Quick Panel and notifications do, the launcher, the lockscreen,
// and the shell itself.
SettingsPage {
    id: page

    onVisibleChanged: {
        if (visible)
            DefaultAppsService.refresh()
    }

    readonly property string lockTextureName: {
        const p = WallpaperService.lockTexturePathFor(page.host ? page.host.screenName : "")
        if (!p)
            return ""
        const base = p.split("/").pop() || ""
        const dot = base.lastIndexOf(".")
        return dot > 0 ? base.slice(0, dot) : base
    }

    SectionCard {
        title: "Time & alerts"

        SettingToggle {
            icon: "schedule"
            label: "24-hour time"
            checked: SettingsService.flag("time.use24h")
            onToggled: {
                const on = !SettingsService.flag("time.use24h")
                SettingsService.set("time.use24h", on)
                // The desktop clock card keeps its own copy of this.
                ClockService.setUse24h(on)
            }
        }

        SettingChoice {
            label: "Temperature units"
            current: SettingsService.flag("weather.fahrenheit") ? "fahrenheit" : "celsius"
            options: [
                { id: "celsius", label: "Celsius (°C)" },
                { id: "fahrenheit", label: "Fahrenheit (°F)" }
            ]
            onPicked: id => SettingsService.set("weather.fahrenheit", id === "fahrenheit")
        }

        SettingChoice {
            label: "Notification alert"
            sublabel: "Phone: the Quick Panel's phone rises. Popups: a stack of cards in the corner"
            current: SettingsService.get("notify.style")
            options: [
                { id: "phone", label: "Phone", icon: "smartphone" },
                { id: "popups", label: "Popups", icon: "notifications_active" }
            ]
            onPicked: id => SettingsService.set("notify.style", id)
        }

        SettingToggle {
            icon: "do_not_disturb_on"
            label: "Quiet while fullscreen"
            detail: "No popups or buzz while a window is fullscreen. They still wait in the list; urgent ones break through"
            checked: SettingsService.flag("notify.quietFullscreen")
            onToggled: SettingsService.toggle("notify.quietFullscreen")
        }

        SettingToggle {
            icon: "battery_alert"
            label: "Low battery warnings"
            detail: "A notification at 20, 15, 10 and 5 % on battery. The last two are urgent and break through do-not-disturb"
            checked: SettingsService.flag("battery.alerts")
            onToggled: SettingsService.toggle("battery.alerts")
        }

        SettingToggle {
            icon: "vibration"
            label: "Buzz on arrival"
            detail: SettingsService.get("notify.style") === "phone" ? "" : "Phone alert only"
            checked: SettingsService.flag("notify.buzz")
            onToggled: SettingsService.toggle("notify.buzz")
        }

        SettingAction {
            icon: "clear_all"
            label: "Clear all"
            detail: page.host && page.host.notificationSource
                ? (page.host.notificationSource.count === 0 ? "Nothing waiting" : page.host.notificationSource.count + " waiting") : ""
            onActivated: if (page.host && page.host.notificationSource) page.host.notificationSource.clearAll()
        }
    }

    SectionCard {
        title: "Default apps"
        icon: "apps"

        SettingChoice {
            label: "Terminal"
            sublabel: "Super+Enter, Updates badge, $ cmd & terminal custom actions"
            current: DefaultAppsService.terminal
            options: DefaultAppsService.optionsFor("terminal")
            onPicked: id => DefaultAppsService.setApp("terminal", id)
        }

        SettingChoice {
            label: "Web browser"
            sublabel: "Super+W & system web links (xdg-settings)"
            current: DefaultAppsService.browser
            options: DefaultAppsService.optionsFor("browser")
            onPicked: id => DefaultAppsService.setApp("browser", id)
        }

        SettingChoice {
            label: "File manager"
            sublabel: "Super+E & folder links (xdg-mime)"
            current: DefaultAppsService.fileManager
            options: DefaultAppsService.optionsFor("fileManager")
            onPicked: id => DefaultAppsService.setApp("fileManager", id)
        }

        SettingChoice {
            label: "Code editor"
            sublabel: "Super+C"
            current: DefaultAppsService.codeEditor
            options: DefaultAppsService.optionsFor("codeEditor")
            onPicked: id => DefaultAppsService.setApp("codeEditor", id)
        }

        SettingChoice {
            label: "Text editor"
            sublabel: "Super+X"
            current: DefaultAppsService.textEditor
            options: DefaultAppsService.optionsFor("textEditor")
            onPicked: id => DefaultAppsService.setApp("textEditor", id)
        }

        SettingAction {
            icon: "refresh"
            label: "Rescan installed apps"
            detail: "Checks PATH for newly installed apps"
            onActivated: DefaultAppsService.refresh()
        }
    }

    SectionCard {
        title: "Weather"

        SettingText {
            label: "Location"
            sublabel: "Type your city, like Majayjay or Paris, France. Empty: a guess from your IP"
            value: SettingsService.get("weather.location")
            placeholder: "automatic (from your IP)"
            onSubmitted: text => SettingsService.set("weather.location", text)
            onCleared: SettingsService.set("weather.location", "")
        }

        SettingChoice {
            label: "Popup shows"
            sublabel: "The row under the details"
            current: SettingsService.get("weather.view")
            options: [
                { id: "days", label: "Next days", icon: "calendar_view_week" },
                { id: "hourly", label: "Hourly", icon: "schedule" }
            ]
            onPicked: id => SettingsService.set("weather.view", id)
        }

    }

    SectionCard {
        title: "Screen region"

        SettingToggle {
            icon: "screenshot_region"
            label: "Own region picker"
            detail: "For the Screenshot and Record keys"
            checked: SettingsService.flag("region.own")
            onToggled: SettingsService.toggle("region.own")
        }

        SettingToggle {
            icon: "preview"
            label: "Preview after a screenshot"
            detail: "A card to annotate, copy or save"
            checked: SettingsService.flag("region.preview")
            onToggled: SettingsService.toggle("region.preview")
        }

        SettingStepper {
            icon: "timer"
            label: "Preview stays"
            from: 2
            to: 20
            step: 1
            suffix: " s"
            value: SettingsService.get("region.previewSeconds")
            onMoved: v => SettingsService.set("region.previewSeconds", v)
        }

        SettingChoice {
            label: "Record with sound"
            sublabel: "Which sound goes in the video"
            current: SettingsService.get("region.audio")
            options: [
                { id: "system", label: "What you hear", icon: "volume_up" },
                { id: "mic", label: "Microphone", icon: "mic" }
            ]
            onPicked: id => SettingsService.set("region.audio", id)
        }

        SettingAction {
            icon: "crop_free"
            label: "Pick a region"
            detail: "Copy, save, text, search, record"
            onActivated: {
                if (page.host) page.host.closeRequested()
                RegionService.showLater("copy")
            }
        }
    }

    SectionCard {
        title: "Quick Panel"

        SettingChoice {
            label: "Cyberdeck style"
            sublabel: "Auto follows the main Look style, or override the popup Cyberdeck to Cyberpunk or SekaiPop"
            current: {
                const s = SettingsService.get("quick.style")
                return (s === "cyberpunk" || s === "sekaipop") ? s : "auto"
            }
            options: [
                { id: "auto", label: "Auto", icon: "hdr_auto" },
                { id: "cyberpunk", label: "Cyberpunk", icon: "terminal" },
                { id: "sekaipop", label: "SekaiPop", icon: "auto_awesome" }
            ]
            onPicked: id => SettingsService.set("quick.style", id)
        }

        SettingChoice {
            label: "Cyberdeck pose"
            sublabel: "2D flat front-on view or 2.5D tilted deck chassis"
            current: SettingsService.flag("quick.flat") ? "flat" : "tilt"
            options: [
                { id: "flat", label: "2D Flat", icon: "crop_portrait" },
                { id: "tilt", label: "2.5D Deck", icon: "view_in_ar" }
            ]
            onPicked: id => SettingsService.set("quick.flat", id === "flat")
        }

        SettingChoice {
            label: "Settings Panel style"
            sublabel: "Auto follows the main Look style, or override the rotate-out Settings panel to Cyberpunk or SekaiPop"
            current: {
                const s = SettingsService.get("settings.style")
                return (s === "cyberpunk" || s === "sekaipop") ? s : "auto"
            }
            options: [
                { id: "auto", label: "Auto", icon: "hdr_auto" },
                { id: "cyberpunk", label: "Cyberpunk", icon: "terminal" },
                { id: "sekaipop", label: "SekaiPop", icon: "auto_awesome" }
            ]
            onPicked: id => SettingsService.set("settings.style", id)
        }

        SettingChoice {
            label: "Settings Panel pose"
            sublabel: "2D flat front-on view or 2.5D tilted landscape deck chassis"
            current: SettingsService.flag("settings.flat") ? "flat" : "tilt"
            options: [
                { id: "flat", label: "2D Flat", icon: "crop_landscape" },
                { id: "tilt", label: "2.5D Deck", icon: "view_in_ar" }
            ]
            onPicked: id => SettingsService.set("settings.flat", id === "flat")
        }

        SettingToggle {
            icon: "blur_on"
            label: "Phone shadow"
            detail: SettingsService.flag("quick.phoneShadow") ? "Soft drop shadow" : "OFF"
            checked: SettingsService.flag("quick.phoneShadow")
            onToggled: SettingsService.toggle("quick.phoneShadow")
        }

        SettingToggle {
            icon: "swipe_up"
            label: "Hot edge"
            detail: SettingsService.flag("panel.hotEdge") ? "Bottom centre" : "OFF"
            checked: SettingsService.flag("panel.hotEdge")
            onToggled: SettingsService.toggle("panel.hotEdge")
        }

        SettingStepper {
            icon: "timer"
            label: "Edge delay"
            from: 40
            to: 800
            step: 20
            suffix: " ms"
            value: SettingsService.get("panel.hotDwell")
            onMoved: v => SettingsService.set("panel.hotDwell", v)
        }

        SettingToggle {
            icon: "ads_click"
            label: "Peek first"
            detail: SettingsService.flag("panel.hotPeek") ? "Edge shows the tip, click to open" : "OFF"
            checked: SettingsService.flag("panel.hotPeek")
            onToggled: SettingsService.toggle("panel.hotPeek")
        }

        SettingSlider {
            width: page.halfWidth
            icon: "vertical_align_top"
            label: "How much of the phone shows"
            from: 40
            to: 100
            step: 2
            suffix: "%"
            value: SettingsService.get("panel.peek")
            onMoved: v => SettingsService.set("panel.peek", v)
        }

        SettingToggle {
            icon: "keyboard"
            label: "Type to search apps"
            detail: SettingsService.flag("panel.typeToSearch") ? "A letter opens Apps" : "OFF"
            checked: SettingsService.flag("panel.typeToSearch")
            onToggled: SettingsService.toggle("panel.typeToSearch")
        }

        // Behind the Quick and Apps screens alike (PanelImages.phoneWallpaperFor). "A
        // picture" with none picked yet opens the chooser first, and only a picked
        // picture turns it on (PanelImages' picker), so cancelling changes nothing.
        SettingChoice {
            label: "Phone wallpaper"
            sublabel: "Behind the Quick and Apps screens, seen as an LCD. Desktop: the wallpaper of the monitor the phone is on"
            current: PanelImages.phoneMode
            options: [
                { id: "off", label: "Off", icon: "hide_image" },
                { id: "desktop", label: "Desktop", icon: "wallpaper" },
                { id: "picture", label: "A picture", icon: "image" }
            ]
            onPicked: id => {
                if (id === "picture" && PanelImages.phonePath === "")
                    PanelImages.pick("phone")
                else
                    SettingsService.set("phone.wallpaper", id)
            }
        }

        SettingAction {
            visible: PanelImages.phoneMode === "picture"
            icon: "add_photo_alternate"
            label: "Change the phone's picture"
            detail: PanelImages.busy ? "Choosing…" : "Opens a file chooser"
            busy: PanelImages.busy
            onActivated: PanelImages.pick("phone")
        }

        SettingAction {
            visible: PanelImages.phoneMode === "picture" && PanelImages.phone !== ""
            icon: "crop"
            label: "Frame the phone's picture"
            detail: "Choose which part of it shows"
            onActivated: {
                // The framer opens over the desktop; Settings (the phone) steps aside.
                if (page.host)
                    page.host.closeRequested()
                PanelImages.frame("phone", false, "")
            }
        }

        SettingChoice {
            label: "Picture picker"
            sublabel: "The window that opens when you pick a picture (avatar, banner, phone wallpaper). Auto: KDE's if installed. GTK / system goes through the desktop portal and can be slow"
            current: SettingsService.get("files.chooser")
            options: [
                { id: "auto", label: "Auto", icon: "auto_awesome" },
                { id: "kdialog", label: "KDE", icon: "folder_open" },
                { id: "zenity", label: "GTK / system", icon: "desktop_windows" },
                { id: "yad", label: "yad", icon: "folder" }
            ]
            onPicked: id => SettingsService.set("files.chooser", id)
        }
    }

    SectionCard {
        title: "Launcher"

        SettingToggle {
            icon: "search"
            label: "Web suggestions"
            detail: SettingsService.flag("launcher.webSuggestions") ? "Sent to DuckDuckGo" : "OFF"
            checked: SettingsService.flag("launcher.webSuggestions")
            onToggled: SettingsService.toggle("launcher.webSuggestions")
        }

        SettingToggle {
            icon: "content_paste"
            label: "Clipboard history"
            detail: SettingsService.flag("launcher.clipboard") ? "Recording" : "OFF"
            checked: SettingsService.flag("launcher.clipboard")
            onToggled: SettingsService.toggle("launcher.clipboard")
        }

        SettingChoice {
            label: "Apps order"
            sublabel: "Most used puts the apps you open most lately first, then the rest A to Z. It counts apps opened from the Apps screen, and moves when the screen next opens"
            current: SettingsService.get("launcher.order")
            options: [
                { id: "az", label: "A to Z", icon: "sort_by_alpha" },
                { id: "used", label: "Most used", icon: "history" }
            ]
            onPicked: id => SettingsService.set("launcher.order", id)
        }
    }

    SectionCard {
        title: "Lockscreen"

        SettingChoice {
            label: "Lockscreen background"
            sublabel: "Matrix Rain runs 3D parallax digital rain; Texture displays your lockscreen wallpaper (or a pure black screen if cleared) with a water-ripple shockwave when the login window opens"
            current: SettingsService.get("lock.background") === "texture" ? "texture" : "matrix"
            options: [
                { id: "matrix", label: "Matrix Rain", icon: "terminal" },
                { id: "texture", label: "Texture", icon: "image" }
            ]
            onPicked: id => SettingsService.set("lock.background", id)
        }

        SettingAction {
            icon: "wallpaper"
            label: "Select texture"
            detail: WallpaperService.lockTextureCleared
                ? "None (black screen)"
                : (page.lockTextureName !== "" ? page.lockTextureName : "default-wallpaper")
            onActivated: {
                if (!WallpaperService.separateLock)
                    WallpaperService.setSeparateLock(true)
                if (page.host)
                    page.host.lockWallpapersRequested()
            }
        }

        SettingAction {
            icon: "hide_image"
            label: "Clear texture"
            detail: WallpaperService.lockTextureCleared
                ? "Cleared · black screen in Texture mode"
                : "Use a pure black screen instead of an image"
            onActivated: WallpaperService.clearLockTexture()
        }

        SettingToggle {
            icon: "power_settings_new"
            label: "Restart / Shut down keys"
            detail: SettingsService.flag("lock.powerButtons") ? "Sleep, Restart & Shut down keys on the unlock window" : "OFF (Ctrl + Enter still sleeps)"
            checked: SettingsService.flag("lock.powerButtons")
            onToggled: SettingsService.toggle("lock.powerButtons")
        }

        SettingToggle {
            icon: "bedtime"
            label: "Sleep the desktop while locked"
            detail: SettingsService.flag("lock.sleepDesktop") ? "Widgets are unloaded and the audio tap stops; unlocking brings them back" : "OFF (everything keeps running while locked)"
            checked: SettingsService.flag("lock.sleepDesktop")
            onToggled: SettingsService.toggle("lock.sleepDesktop")
        }

        SettingToggle {
            icon: "fingerprint"
            label: "Fingerprint unlock"
            detail: SettingsService.flag("lock.fingerprint") ? "Scans alongside the password field (needs fprintd and enrolled prints)" : "OFF"
            checked: SettingsService.flag("lock.fingerprint")
            onToggled: SettingsService.toggle("lock.fingerprint")
        }

        SettingAction {
            icon: "lock"
            label: "Lock now"
            detail: "Lock the screen"
            onActivated: LockState.lock()
        }
    }

    SectionCard {
        title: "Screensaver"

        SettingToggle {
            icon: "terminal"
            label: "Matrix screensaver"
            detail: SettingsService.flag("screensaver.enabled")
                ? "Digital rain across every monitor when idle, transitioning seamlessly into the lock screen"
                : "OFF"
            checked: SettingsService.flag("screensaver.enabled")
            onToggled: SettingsService.toggle("screensaver.enabled")
        }

        SettingChoice {
            label: "Rain colour"
            sublabel: "Classic Matrix phosphor green, or follow your active Deckard's Deck theme accent"
            current: SettingsService.get("screensaver.color") === "theme" ? "theme" : "green"
            options: [
                { id: "green", label: "Classic Green", icon: "code" },
                { id: "theme", label: "Theme Accent", icon: "palette" }
            ]
            onPicked: id => SettingsService.set("screensaver.color", id)
        }

        SettingChoice {
            label: "Rain speed"
            sublabel: "How fast the 3D parallax Matrix streams cascade"
            current: {
                const sp = SettingsService.get("screensaver.speed")
                return (sp === "slow" || sp === "fast") ? sp : "normal"
            }
            options: [
                { id: "slow", label: "Slow", icon: "slow_motion_video" },
                { id: "normal", label: "Normal", icon: "speed" },
                { id: "fast", label: "Fast", icon: "bolt" }
            ]
            onPicked: id => SettingsService.set("screensaver.speed", id)
        }

        SettingChoice {
            label: "Unlock blast"
            sublabel: "Pacing curve for the expanding incineration shockwave on unlock"
            current: {
                const m = SettingsService.get("screensaver.unlockEasing")
                return (m === "inOutCubic" || m === "linear") ? m : "outCubic"
            }
            options: [
                { id: "outCubic", label: "Burst", icon: "flare" },
                { id: "inOutCubic", label: "Smooth", icon: "waves" },
                { id: "linear", label: "Steady", icon: "linear_scale" }
            ]
            onPicked: id => SettingsService.set("screensaver.unlockEasing", id)
        }

        SettingStepper {
            icon: "timer"
            label: "Unlock blast duration"
            from: 400
            to: 2500
            step: 100
            suffix: " ms"
            value: SettingsService.get("screensaver.unlockDuration")
            onMoved: v => SettingsService.set("screensaver.unlockDuration", v)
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
            value: SettingsService.get("idle.screensaver")
            onMoved: v => SettingsService.set("idle.screensaver", v)
        }

        SettingAction {
            icon: "play_arrow"
            label: "Preview screensaver"
            detail: "Run Matrix rain across all monitors (move mouse or press any key to dismiss)"
            onActivated: LockState.startScreensaver(true)
        }
    }

    // hypridle waits for these (IdleService.qml). A hypridle.conf that doesn't read
    // SekaiPop's file keeps its own times, so the switch comes first then.
    SectionCard {
        title: "Idle & sleep"

        Text {
            width: page.fullWidth
            text: "After how long without input. Keep Awake, and a video playing, hold all three off."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingAction {
            visible: IdleService.linked === "no" || IdleService.linked === "missing"
            icon: "link"
            label: "Use these times"
            detail: IdleService.linking ? "Switching…"
                : IdleService.linkError !== "" ? IdleService.linkError
                : IdleService.linked === "missing"
                    ? "There is no ~/.config/hypr/hypridle.conf, so nothing locks or sleeps on its own. This makes one that uses these times"
                    : "Your hypridle.conf has times of its own, so these do nothing yet. This switches it to them (its listeners are commented out; a copy is kept as hypridle.conf.sekaipop-bak)"
            busy: IdleService.linking
            onActivated: IdleService.link()
        }

        Text {
            visible: IdleService.linked === "yes" && !IdleService.running
            width: page.fullWidth
            text: "hypridle isn't running, so none of these happen. It is started with Hyprland (execs.lua); start it with: hypridle &"
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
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
            value: SettingsService.get("idle.lock")
            onMoved: v => SettingsService.set("idle.lock", v)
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
            value: SettingsService.get("idle.screenOff")
            onMoved: v => SettingsService.set("idle.screenOff", v)
        }

        SettingStepper {
            icon: "bedtime"
            label: SettingsService.get("idle.sleepAction") === "hibernate" ? "Hibernate after" : "Sleep after"
            from: 0
            to: 240
            step: 5
            suffix: " min"
            specialValue: 0
            specialText: "Never"
            value: SettingsService.get("idle.sleep")
            onMoved: v => SettingsService.set("idle.sleep", v)
        }

        SettingChoice {
            label: "Sleep by"
            sublabel: IdleService.canHibernate === "no"
                ? "This machine can't hibernate as it is set up (it needs a swap at least as big as your memory, and resume from it): Hibernate would do nothing"
                : "Suspend keeps your session in memory and wakes in a moment. Hibernate writes it to disk and powers off (needs a big enough swap)"
            current: SettingsService.get("idle.sleepAction")
            options: [
                { id: "suspend", label: "Suspend", icon: "bedtime" },
                { id: "hibernate", label: "Hibernate", icon: "save" }
            ]
            onPicked: id => SettingsService.set("idle.sleepAction", id)
        }
    }

    SectionCard {
        title: "Shell"

        SettingAction {
            icon: "refresh"
            label: "Reload shell"
            detail: "Rebuild every window"
            onActivated: Quickshell.reload(true)
        }

        SettingAction {
            icon: "restart_alt"
            label: "Reset settings"
            detail: SettingsService.changedCount === 0 ? "Nothing changed"
                : SettingsService.changedCount + (SettingsService.changedCount === 1 ? " change" : " changes")
            onActivated: SettingsService.reset()
        }
    }

    SectionCard {
        title: "Hooks"

        Text {
            width: page.fullWidth
            text: "Run custom scripts when system events occur. Each value is passed as a separate argument. The input placeholders show the argument order."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: HookService.definitions
            delegate: Column {
                required property var modelData
                width: page.fullWidth
                spacing: 4

                Text {
                    width: parent.width
                    text: modelData.label
                    color: Theme.pInk
                    font.family: Theme.fontFamily
                    font.pixelSize: 18
                    font.weight: Font.ExtraBold
                    font.styleName: Theme.fontStyleBold
                    wrapMode: Text.WordWrap
                }

                Text {
                    width: parent.width
                    text: modelData.args
                    color: Theme.pInkSub
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    wrapMode: Text.WordWrap
                }

                SettingText {
                    width: parent.width
                    label: ""
                    labelWidth: 0
                    value: SettingsService.get(modelData.key)
                    placeholder: modelData.example
                    onSubmitted: text => SettingsService.set(modelData.key, text);
                    onCleared: SettingsService.set(modelData.key, "");
                }
            }
        }
    }
}
