pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// Whether the screen is locked — state only, same role as
// WallpaperService.qml: no window, no PAM, no UI. Lockscreen.qml turns
// this into an actual session lock, and LockRing.qml plays the wallpaper
// transition (the style picked in Settings -> Desktop -> Wallpaper) over the
// real desktop on the way in and out.
//
// Anything that wants to lock the screen (the Quick Panel's Power menu,
// an IPC call, an idle timer) does:
//
//   import qs.services
//   ...
//   LockState.lock()
//
// There is deliberately no public "unlock" — only Lockscreen.qml calls
// beginUnlock(), and only after PAM has accepted the password.
//
// The phases, in order:
//
//   idle       nothing on screen
//   locking    the transition plays over the live desktop (the session is NOT
//              locked yet, so bar and windows are still really there)
//   locked     transition finished -> the compositor's session lock is engaged
//              and shows the lockscreen
//   unlocking  password accepted -> the session lock is released at once,
//              and the transition plays the other way over the live desktop
//   idle       transition finished, overlay gone
Singleton {
    id: root

    // The compositor's session lock (WlSessionLock.locked). Only true in
    // the "locked" phase.
    property bool locked: false

    // "idle" | "screensaver" | "screensaver_exiting" | "locking" | "locked" | "unlocking"
    property string phase: "idle"

    // True when the screensaver was started manually via Settings "Preview screensaver"
    // so the auto-lock delay does not lock the user out during a preview.
    property bool screensaverPreview: false

    // True while the system is preparing for or inside suspend/hibernate so all
    // Matrix rain GPU shaders and lockscreen animations pause cleanly (preventing
    // active DRM atomic flips from colliding with nvidia_drm suspend).
    property bool systemSleeping: false

    // True while this logind session does NOT own the active VT (e.g. switched to
    // GDM or another user). Prevents GPU shaders and DPMS nudges from running
    // without DRM master, especially when PrepareForSleep(false) wakes another VT.
    property bool sessionInactive: false

    // True briefly while preparing to hand off the seat to GDM/greeter via Switch User
    // so LockStandbyOverlay commits a clean static HUD into Hyprland's DRM framebuffer
    // before the VT switch occurs.
    property bool switchingUser: false

    // True when a system suspend/hibernate occurred while this session was on an
    // inactive VT (e.g. suspended from GDM or GNOME), so returning to Hyprland
    // displays "RETURNING FROM STANDBY" instead of "RESUMING SESSION".
    property bool sleptWhileAway: false

    // Briefly true right after waking or returning to this VT while locked so
    // NVIDIA DRM / DisplayPort monitors (including slower QD-OLED panels) finish
    // modesetting before 3-monitor GPU Matrix rain shaders resume.
    property bool wakeSettling: false
    // True until every connected monitor has swapped a real compositor frame after
    // ACTIVE=true / SLEEP_END (prevents the hold timer from expiring while modeset stalls).
    property bool wakeAwaitingFrame: false
    // "wake" (Returning From Standby after sleep) | "resume" (Resuming Session on plain VT switch)
    property string wakeKind: "wake"
    readonly property int wakeHoldSleepMs: 900
    readonly property int wakeHoldResumeMs: 700
    readonly property int wakeSafetyCapMs: 3500
    property var _wakeSwappedScreens: ({})

    // Unified GPU-pause gate across suspend, user-switch handoff, inactive VT, and wake settle.
    readonly property bool renderPaused: root.systemSleeping || root.switchingUser || root.sessionInactive || root.wakeSettling

    // Static HUD mode while renderPaused is true: "sleep" (Entering Standby),
    // "switch" (Switching User), "wake" (Returning From Standby),
    // "resume" (Resuming Session), or "" when live rain runs.
    readonly property string standbyMode: root.systemSleeping
        ? "sleep"
        : (root.switchingUser
            ? "switch"
            : (root.wakeSettling
                ? root.wakeKind
                : (root.sessionInactive ? (root.sleptWhileAway ? "wake" : "resume") : "")))

    // Briefly true right after screensaver -> locked handoff so ScreensaverOverlay
    // stays mapped until WlSessionLockSurface covers the screen (zero flicker).
    property bool screensaverHolding: false

    // Monitor name currently holding the mouse cursor while the screensaver is active.
    property string screensaverCursorScreen: ""

    // True when manually locking from idle so LockMatrixSurface smoothly fades
    // the Matrix rain in from #030604 inside the real lock surface (zero window swap).
    property bool fadeInOnLock: false

    // When the current lock began.
    property date lockedAt: new Date()

    // True for exactly as long as the compositor's session lock is engaged (phase "locked"):
    // from then on nothing but the lock surface is drawn, so whatever the rest of the shell
    // is doing is invisible and can be stopped. It turns true when the lock ring has finished
    // and false the moment the password is accepted (phase "unlocking"), so everything that
    // listens to it is already coming back while the unlock ring opens up the desktop.
    // Never true during "locking" (the desktop is still on screen under the ring) or
    // "unlocking". Settings -> General -> Launcher & lock -> "Sleep the desktop while locked"
    // (`lock.sleepDesktop`) turns it off: this then stays false and nothing is stopped.
    readonly property bool desktopAsleep: root.phase === "locked" && SettingsService.flag("lock.sleepDesktop")

    // Which transition locking and unlocking play: the wallpaper switcher's
    // style (Settings -> Desktop -> Wallpaper), so the lock feels like a
    // wallpaper change. To pin one, replace the binding of `wantedStyle`
    // with a style name ("sekaiRing", "star", "diagonalBlocks", "sekaiIris",
    // "sekaiFlash" or "fade"). If that style's lock shader could not be loaded
    // (its .qsb was never built), LockRing.qml sets styleFallback and the
    // lock plays the ring instead, which always has a shader.
    readonly property string wantedStyle: WallpaperService.transitionStyle
    readonly property string transitionStyle: root.styleFallback ? "sekaiRing" : root.wantedStyle
    property bool styleFallback: false
    // Picking another style in Settings gets a fresh try.
    onWantedStyleChanged: root.styleFallback = false

    // How long it takes, both ways. Follows the style's own timing (the
    // same as a wallpaper change in that style); put a number here instead
    // (e.g. 900) to make locking / unlocking quicker.
    readonly property int ringMs: WallpaperService.transitionMsFor(root.transitionStyle)

    // Matrix lock-in fade & radial incineration unlock timings (ms).
    readonly property int lockFadeMs: 350
    readonly property int unlockBlastMs: Math.max(400, Math.min(2500, Math.round(Number(SettingsService.get("screensaver.unlockDuration")) || 1200)))
    readonly property string unlockEasingMode: {
        const m = SettingsService.get("screensaver.unlockEasing")
        return (m === "inOutCubic" || m === "linear") ? m : "outCubic"
    }

    // True when Settings > General > Lockscreen > Lockscreen background is "texture"
    // (selected wallpaper texture or cleared pure-black screen) instead of "matrix".
    readonly property bool useTextureBackground: SettingsService.get("lock.background") === "texture"

    // Shared global desktop coordinates and pulse counter for the pond-ripple
    // shockwave when user input opens the login window on a textured lockscreen.
    property real rippleOriginX: 960
    property real rippleOriginY: 540
    property int rippleTrigger: 0

    // Shared global desktop coordinates for the expanding incineration circle on unlock,
    // so the shockwave erupts from the unlock window's monitor and sweeps continuously
    // across adjacent monitors.
    property real unlockOriginX: 960
    property real unlockOriginY: 540
    property real unlockStartRadius: 115
    property real unlockMaxRadius: 2400

    // Someone asked to lock while the unlock ring was still playing.
    property bool relockPending: false

    // Holds the screensaver overlay mapped for ~150ms during screensaver -> locked
    // so the compositor paints WlSessionLockSurface before the overlay unmaps.
    Timer {
        id: handoffHoldTimer
        interval: 150
        onTriggered: root.screensaverHolding = false
    }

    // Safety net: if a suspend request is cancelled/inhibited and PrepareForSleep(false)
    // never arrives after 30s of awake time, clear systemSleeping automatically.
    Timer {
        id: sleepGuardTimer
        interval: 30000
        onTriggered: root.systemSleeping = false
    }

    // Safety net: if GDM / greeter fails to take the seat after Switch User,
    // unpause the lockscreen automatically after 8s.
    Timer {
        id: switchGuardTimer
        interval: 8000
        onTriggered: root.switchingUser = false
    }

    // Post-modeset hold timer: started ONLY once every monitor has swapped a real
    // compositor frame of the static wake/resume HUD (notifyWakeFrameSwapped).
    Timer {
        id: wakeHoldTimer
        interval: root.wakeHoldSleepMs
        onTriggered: {
            wakeSafetyTimer.stop()
            root.wakeAwaitingFrame = false
            root.wakeSettling = false
        }
    }

    // Hard upper bound so wakeSettling can never hang if a monitor is powered off
    // or never emits frameSwapped.
    Timer {
        id: wakeSafetyTimer
        interval: root.wakeSafetyCapMs
        onTriggered: {
            wakeHoldTimer.stop()
            root.wakeAwaitingFrame = false
            root.wakeSettling = false
        }
    }

    function startScreensaver(preview) {
        if (root.phase !== "idle")
            return
        const isPreview = preview === true
        if (!isPreview && !SettingsService.flag("screensaver.enabled"))
            return
        root.screensaverPreview = isPreview
        root.screensaverHolding = false
        root.screensaverCursorScreen = ""
        handoffHoldTimer.stop()
        root.phase = "screensaver"
    }

    // Computes global center of the monitor holding the newly opened login window
    // and bumps rippleTrigger so every monitor's LockTextureCanvas radiates one
    // continuous stone-in-a-pond shockwave across the desktop.
    function triggerPromptRipple(originScreenName) {
        const screens = Quickshell.screens
        let preferred = originScreenName || ""
        if (preferred === "" && Hyprland.focusedMonitor)
            preferred = Hyprland.focusedMonitor.name || ""

        let originScreen = screens.length > 0 ? screens[0] : null
        if (preferred !== "") {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i].name === preferred) {
                    originScreen = screens[i]
                    break
                }
            }
        }
        if (originScreen) {
            root.rippleOriginX = (Number(originScreen.x) || 0) + (Number(originScreen.width) || 1920) * 0.5
            root.rippleOriginY = (Number(originScreen.y) || 0) + (Number(originScreen.height) || 1080) * 0.5
        }
        root.rippleTrigger++
    }

    // Computes global origin (center of the monitor holding the cursor / unlock card)
    // and max radius covering every corner of every monitor for the continuous radial
    // incineration shockwave used by both unlock and screensaver exit.
    function configureBlast(originScreenName, startRadiusDesignPx) {
        const screens = Quickshell.screens
        let preferred = originScreenName || ""
        if (preferred === "")
            preferred = root.screensaverCursorScreen || ""
        if (preferred === "" && Hyprland.focusedMonitor)
            preferred = Hyprland.focusedMonitor.name || ""

        let originScreen = screens.length > 0 ? screens[0] : null
        if (preferred !== "") {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i].name === preferred) {
                    originScreen = screens[i]
                    break
                }
            }
        }
        if (originScreen) {
            const ox = (Number(originScreen.x) || 0) + (Number(originScreen.width) || 1920) * 0.5
            const oy = (Number(originScreen.y) || 0) + (Number(originScreen.height) || 1080) * 0.5
            root.unlockOriginX = ox
            root.unlockOriginY = oy
            root.unlockStartRadius = Math.round(startRadiusDesignPx * ShellScale.forScreen(originScreen))
            let maxR = 0
            for (let i = 0; i < screens.length; i++) {
                const s = screens[i]
                const sx = Number(s.x) || 0
                const sy = Number(s.y) || 0
                const sw = Number(s.width) || 1920
                const sh = Number(s.height) || 1080
                const corners = [
                    [sx, sy], [sx + sw, sy],
                    [sx, sy + sh], [sx + sw, sy + sh]
                ]
                for (let c = 0; c < corners.length; c++) {
                    const d = Math.hypot(corners[c][0] - ox, corners[c][1] - oy)
                    if (d > maxR)
                        maxR = d
                }
            }
            root.unlockMaxRadius = Math.max(800, Math.ceil(maxR + 120))
        }
    }

    function stopScreensaver(originScreenName) {
        if (root.phase !== "screensaver")
            return
        root.configureBlast(originScreenName, 20)
        root.screensaverPreview = false
        root.screensaverHolding = false
        root.phase = "screensaver_exiting"
    }

    function finishScreensaverExit() {
        if (root.phase !== "screensaver_exiting")
            return
        root.screensaverCursorScreen = ""
        root.phase = "idle"
        if (root.relockPending) {
            root.relockPending = false
            root.lock()
        }
    }

    // Seamless screensaver -> lock screen handoff: skips the fade-in so the
    // running Matrix rain continues uninterrupted while WlSessionLock engages.
    function lockFromScreensaver() {
        root.screensaverPreview = false
        root.fadeInOnLock = false
        root.lockedAt = new Date()
        root.screensaverHolding = true
        root.locked = true
        root.phase = "locked"
        handoffHoldTimer.restart()
    }

    // Engages WlSessionLock immediately with zero animation delay (used by logind
    // Lock, PrepareForSleep, and session deactivation signals so user/VT switches
    // and suspend lock before the compositor pauses the inactive VT).
    function lockImmediate() {
        root.relockPending = false
        root.screensaverPreview = false
        root.fadeInOnLock = false
        if (root.phase === "locked" && root.locked)
            return
        const fromSaver = root.phase === "screensaver"
        root.lockedAt = new Date()
        if (fromSaver) {
            root.screensaverHolding = true
            handoffHoldTimer.restart()
        } else {
            root.screensaverHolding = false
            handoffHoldTimer.stop()
        }
        root.locked = true
        root.phase = "locked"
    }

    // Starts the frame-gated post-wake / post-VT-return settle window.
    // The short hold countdown does not begin until all monitors have actually
    // swapped a frame through Hyprland (adapting automatically to slow QD-OLED modesets).
    function beginWakeSettle(kind) {
        wakeHoldTimer.stop()
        root._wakeSwappedScreens = ({})
        root.wakeKind = kind === "wake" ? "wake" : "resume"
        root.wakeSettling = true
        root.wakeAwaitingFrame = true
        wakeSafetyTimer.restart()
    }

    // Called from LockMatrixSurface on Window.window.frameSwapped while wakeAwaitingFrame is true.
    function notifyWakeFrameSwapped(screenName) {
        if (!root.wakeSettling || !root.wakeAwaitingFrame || root.systemSleeping || root.sessionInactive || root.switchingUser)
            return
        const key = (screenName && screenName !== "") ? screenName : "__default__"
        const seen = Object.assign({}, root._wakeSwappedScreens)
        seen[key] = true
        root._wakeSwappedScreens = seen
        const expected = Math.max(1, Quickshell.screens.length)
        if (Object.keys(seen).length < expected)
            return
        root.wakeAwaitingFrame = false
        wakeHoldTimer.interval = root.wakeKind === "wake" ? root.wakeHoldSleepMs : root.wakeHoldResumeMs
        wakeHoldTimer.restart()
    }

    // Engages WlSessionLock and paints the static SWITCHING USER HUD across all
    // monitors before handing off the seat to GDM/greeter so Hyprland's saved DRM
    // framebuffer never holds a frozen Matrix rain frame.
    function beginSwitchUser() {
        wakeHoldTimer.stop()
        wakeSafetyTimer.stop()
        root.wakeAwaitingFrame = false
        root.wakeSettling = false
        root.sleptWhileAway = false
        root.switchingUser = true
        switchGuardTimer.restart()
        root.lockImmediate()
    }

    // Tracks logind Session.Active transitions (GDM / multi-user VT switches).
    // Pauses GPU rendering while inactive and starts a frame-gated settle window
    // ("wake" if the machine suspended while away, "resume" otherwise).
    function setSessionActive(active, initial) {
        const inactive = !active
        if (inactive) {
            wakeHoldTimer.stop()
            wakeSafetyTimer.stop()
            switchGuardTimer.stop()
            root.wakeAwaitingFrame = false
            root.wakeSettling = false
            root.switchingUser = false
            root.sessionInactive = true
            return
        }
        switchGuardTimer.stop()
        root.switchingUser = false
        const wasInactive = root.sessionInactive
        const hadSleep = root.sleptWhileAway
        root.sessionInactive = false
        root.sleptWhileAway = false
        if (!initial && wasInactive && root.locked && !root.systemSleeping)
            root.beginWakeSettle(hadSleep ? "wake" : "resume")
    }

    // Engages WlSessionLock immediately and pauses all GPU Matrix rain rendering
    // right before suspend/hibernate so zero DRM atomic flips are in flight while
    // the display driver enters S3/S4.
    function beginSleep() {
        wakeHoldTimer.stop()
        wakeSafetyTimer.stop()
        switchGuardTimer.stop()
        root.wakeAwaitingFrame = false
        root.wakeSettling = false
        root.switchingUser = false
        root.systemSleeping = true
        if (root.sessionInactive)
            root.sleptWhileAway = true
        sleepGuardTimer.restart()
        root.lockImmediate()
    }

    function endSleep() {
        sleepGuardTimer.stop()
        root.systemSleeping = false
        if (root.sessionInactive) {
            root.sleptWhileAway = true
        } else if (root.locked) {
            root.sleptWhileAway = false
            root.beginWakeSettle("wake")
        }
    }

    // Manual lock (SUPER+L / Lock now): engages WlSessionLock immediately so there
    // is never a mid-rain 3-monitor window swap, and signals LockMatrixSurface to
    // fade the live Matrix rain smoothly in from #030604 over lockFadeMs (350ms).
    function lock() {
        if (root.phase === "unlocking" || root.phase === "screensaver_exiting") {
            root.relockPending = true
            return
        }
        if (root.phase === "screensaver") {
            root.lockFromScreensaver()
            return
        }
        if (root.phase !== "idle")
            return
        root.lockedAt = new Date()
        root.fadeInOnLock = true
        WallpaperService.rollLockStyle()
        root.locked = true
        root.phase = "locked"
    }

    // Lockscreen.qml only: the lock fade has finished (or timed out).
    function engage() {
        if (root.phase !== "locking")
            return
        root.locked = true
        root.phase = "locked"
    }

    // Lockscreen.qml only, right after a successful PAM check. Computes the global
    // origin (center of the monitor that held the unlock window) and the max radius
    // covering every monitor corner, releases the session lock immediately, and starts
    // the single-pass expanding incineration circle across all monitors.
    function beginUnlock(originScreenName) {
        if (root.phase !== "locked")
            return
        sleepGuardTimer.stop()
        switchGuardTimer.stop()
        wakeHoldTimer.stop()
        wakeSafetyTimer.stop()
        root.systemSleeping = false
        root.switchingUser = false
        root.sleptWhileAway = false
        root.wakeAwaitingFrame = false
        root.wakeSettling = false
        root.configureBlast(originScreenName, 115)
        root.locked = false
        WallpaperService.rollLockStyle()
        root.phase = "unlocking"
    }

    // Lockscreen.qml only: the unlock ring has finished (or timed out).
    function finishUnlock() {
        if (root.phase !== "unlocking")
            return
        root.fadeInOnLock = false
        root.phase = "idle"
        if (root.relockPending) {
            root.relockPending = false
            root.lock()
        }
    }
}
