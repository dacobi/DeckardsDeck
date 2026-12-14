import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.services
import qs.modules.common

// The screen lock: one WlSessionLock (the ext-session-lock protocol —
// the compositor itself hides everything else and only shows what this
// draws, so nothing can be clicked or typed into behind it), with one
// LockSurface per monitor. State lives in LockState.qml; the password
// check in LockContext.qml; the look in LockSurface.qml (gacha) or LockCalendar.qml,
// whichever LockHost.qml picks from Settings.
//
// Lock it any of these ways:
//   - the Quick Panel's Power menu (Lock)
//   - qs -c sekaipop ipc call lock lock      (bind it, or use it from hypridle)
//
// There is no IPC call to *unlock* on purpose — the password is the only
// way out.
//
// Locking and unlocking both play the wallpaper transition (the style picked
// in Settings -> Desktop -> Wallpaper) over your REAL desktop (bar, windows
// and all). The compositor hides everything except the lock surface once a
// session lock is engaged, so the effect can't be drawn by the lock surface
// itself. Instead LockRing.qml (one transparent overlay per screen) plays it
// while the session is still unlocked:
//
//   lock:    transition plays over the desktop  ->  session lock engages
//   unlock:  session lock releases              ->  transition plays over the desktop
//
// The lock surface and the overlay show the identical picture, so the
// hand-off in the middle is invisible. LockState.qml has the phases.
//
// If this process dies while locked, the compositor keeps the screen
// locked (a plain "oopsie" screen) rather than exposing the session —
// that's the protocol working as intended. See README.md ("Lockscreen")
// for the recovery steps.
Scope {
    id: root

    LockContext {
        id: lockContext

        onUnlocked: {
            // Release the session lock immediately and erupt the expanding
            // incineration circle from the monitor holding the unlock window.
            LockState.beginUnlock(lockContext.promptScreen)
        }
    }

    // One Matrix rain screensaver overlay per screen (mapped during the
    // "screensaver" phase and briefly held across the seamless lock hand-off).
    Variants {
        model: Quickshell.screens
        ScreensaverOverlay {}
    }

    // One transparent overlay per screen that plays the ring over the
    // live desktop (see LockRing.qml).
    Variants {
        model: Quickshell.screens
        LockRing {
            context: lockContext
        }
    }

    // Safety nets: the phases normally end when the fade / incineration blast
    // finishes, but if that ever can't happen the lock must still engage and
    // the session must still release.
    Timer {
        running: LockState.phase === "locking"
        interval: LockState.lockFadeMs + 1000
        onTriggered: LockState.engage()
    }
    Timer {
        running: LockState.phase === "unlocking"
        interval: LockState.unlockBlastMs + 1000
        onTriggered: LockState.finishUnlock()
    }
    Timer {
        running: LockState.phase === "screensaver_exiting"
        interval: LockState.unlockBlastMs + 1000
        onTriggered: LockState.finishScreensaverExit()
    }

    // A fresh lock starts with an empty field.
    Connections {
        target: LockState
        function onLockedChanged() {
            if (LockState.locked)
                lockContext.reset()
        }
    }

    WlSessionLock {
        locked: LockState.locked

        WlSessionLockSurface {
            id: lockWindow

            // Opaque dark base from the first frame: the compositor may show this
            // the instant it's mapped, and the desktop must never peek through.
            color: LockState.useTextureBackground ? "#000000" : "#030604"

            LockHost {
                anchors.fill: parent
                context: lockContext
                uiScale: ShellScale.forScreen(lockWindow.screen)
                screenName: lockWindow.screen ? lockWindow.screen.name : ""
            }
        }
    }
    Process {
        id: logindWatcher
        property bool wasInactive: false
        property bool deferredSleepResume: false
        running: true
        // scripts/system/logind-watch.sh handles systemd-logind's EMITS_INVALIDATION
        // Active property properly by querying `busctl get-property ... Session Active`
        // whenever Active or Seat.ActiveSession invalidates, emitting clean events.
        command: [
            "setpriv", "--pdeathsig", "TERM",
            "sh", Directories.script("system/logind-watch.sh")
        ]
        stdout: SplitParser {
            onRead: line => {
                const ev = line.trim()
                const lockOnSwitch = Number(SettingsService.get("idle.lock")) > 0
                if (ev === "INIT_ACTIVE=false") {
                    logindWatcher.wasInactive = true
                    LockState.setSessionActive(false, true)
                } else if (ev === "INIT_ACTIVE=true") {
                    logindWatcher.wasInactive = false
                    LockState.setSessionActive(true, true)
                } else if (ev === "LOCK") {
                    LockState.lockImmediate()
                } else if (ev === "SLEEP_START") {
                    vtWakeTimer.stop()
                    LockState.beginSleep()
                } else if (ev === "SLEEP_END") {
                    LockState.endSleep()
                    // PrepareForSleep(false) is system-wide: if another user / GDM owns
                    // the active VT right now, defer resume & DPMS nudges until ACTIVE=true.
                    if (LockState.sessionInactive) {
                        logindWatcher.deferredSleepResume = true
                    } else {
                        logindWatcher.deferredSleepResume = false
                        lockContext.resumeFromSleep()
                        if (LockState.locked) {
                            lockContext.focusRequested()
                            vtWakeTimer.begin()
                        }
                    }
                } else if (ev === "ACTIVE=false") {
                    logindWatcher.wasInactive = true
                    vtWakeTimer.stop()
                    LockState.setSessionActive(false, false)
                    if (lockOnSwitch)
                        LockState.lockImmediate()
                } else if (ev === "ACTIVE=true") {
                    const returnedFromAway = logindWatcher.wasInactive
                    const hadDeferredSleep = logindWatcher.deferredSleepResume
                    logindWatcher.wasInactive = false
                    logindWatcher.deferredSleepResume = false
                    if (returnedFromAway && lockOnSwitch && !LockState.locked)
                        LockState.lockImmediate()
                    LockState.setSessionActive(true, false)
                    if (LockState.locked) {
                        if (hadDeferredSleep)
                            lockContext.resumeFromSleep()
                        else
                            lockContext.resumed()
                        lockContext.focusRequested()
                        vtWakeTimer.begin()
                    }
                }
            }
        }
        onExited: {
            if (restartTimer.attempts < 5)
                restartTimer.start()
        }
    }

    // After returning from GDM / another VT or waking from sleep, Hyprland
    // asynchronously re-modesets multi-monitor DRM outputs and can leave stale
    // pre-switch frames on screen until a fresh surface commit + damage occurs.
    // Fire lock-wake.sh at 60ms, 310ms, 960ms, and 2160ms ONLY while this session
    // is active and locked so every monitor immediately paints the static wake/resume
    // HUD and then transitions cleanly into live Matrix rain.
    Timer {
        id: vtWakeTimer
        property int step: 0
        readonly property var delays: [60, 250, 650, 1200]

        function begin() {
            if (LockState.sessionInactive || LockState.systemSleeping || LockState.switchingUser)
                return
            step = 0
            interval = delays[0]
            restart()
        }

        onTriggered: {
            if (!LockState.locked || LockState.sessionInactive || LockState.systemSleeping || LockState.switchingUser || lockContext.promptVisible)
                return
            lockContext.resumed()
            lockContext.focusRequested()
            if (!vtWakeProc.running)
                vtWakeProc.running = true
            step++
            if (step < delays.length) {
                interval = delays[step]
                restart()
            }
        }
    }

    Process {
        id: vtWakeProc
        command: ["sh", Directories.script("system/lock-wake.sh")]
    }

    Timer {
        id: restartTimer
        property int attempts: 0
        interval: 3000
        onTriggered: {
            attempts++
            logindWatcher.running = true
        }
    }
    IpcHandler {
        target: "screensaver"

        function start(): void {
            LockState.startScreensaver(false)
        }

        function stop(): void {
            LockState.stopScreensaver()
        }

        function preview(): void {
            LockState.startScreensaver(true)
        }
    }

    IpcHandler {
        target: "lock"

        function lock(): void {
            LockState.lock()
        }

        function lockImmediate(): void {
            LockState.lockImmediate()
        }

        function switchUser(): void {
            lockContext.switchUser()
        }

        // Hyprland sometimes drops keyboard focus from the lock surface
        // after a wake from sleep; hypridle's after_sleep_cmd (or a
        // keybind) can call this to hand it back.
        function focus(): void {
            if (!LockState.sessionInactive && !LockState.systemSleeping && !LockState.switchingUser)
                lockContext.focusRequested()
        }
    }
}
