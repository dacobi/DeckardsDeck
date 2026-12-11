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

            // Opaque dark Matrix base from the first frame: the compositor may
            // show this the instant it's mapped, and the desktop must never peek
            // through.
            color: "#030604"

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
        property bool awaitingSleepState: false
        property bool awaitingActiveValue: false
        property bool wasInactive: false
        running: true
        // Resolve THIS login session's D-Bus object path robustly (works whether qs
        // was started inside the session scope or via systemd --user):
        //   1) $XDG_SESSION_ID -> GetSession
        //   2) GetSessionByPID u $$
        //   3) loginctl list-sessions for $USER on wayland/graphical seat -> GetSession
        command: [
            "sh", "-c",
            "SID=''; "
            + "if [ -n \"$XDG_SESSION_ID\" ]; then "
            + "  SID=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager GetSession s \"$XDG_SESSION_ID\" 2>/dev/null | sed -n 's/^o \"\\(.*\\)\"$/\\1/p'); "
            + "fi; "
            + "if [ -z \"$SID\" ]; then "
            + "  SID=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager GetSessionByPID u $$ 2>/dev/null | sed -n 's/^o \"\\(.*\\)\"$/\\1/p'); "
            + "fi; "
            + "if [ -z \"$SID\" ]; then "
            + "  ID=$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u=\"$USER\" '$3==u && $4!=\"\" {print $1; exit}'); "
            + "  if [ -n \"$ID\" ]; then "
            + "    SID=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager GetSession s \"$ID\" 2>/dev/null | sed -n 's/^o \"\\(.*\\)\"$/\\1/p'); "
            + "  fi; "
            + "fi; "
            + "if [ -n \"$SID\" ]; then "
            + "  exec setpriv --pdeathsig TERM dbus-monitor --system "
            + "    \"type='signal',sender='org.freedesktop.login1',path='$SID',interface='org.freedesktop.login1.Session',member='Lock'\" "
            + "    \"type='signal',sender='org.freedesktop.login1',path='$SID',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'\" "
            + "    \"type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'\"; "
            + "else "
            + "  exec setpriv --pdeathsig TERM dbus-monitor --system "
            + "    \"type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Session',member='Lock'\" "
            + "    \"type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'\"; "
            + "fi"
        ]
        stdout: SplitParser {
            onRead: line => {
                const trimmed = line.trim()
                const lockOnSwitch = Number(SettingsService.get("idle.lock")) > 0
                // Engage WlSessionLock immediately (skipping animation) so user/VT
                // switches and sleep lock cleanly before the compositor pauses the VT.
                if (line.startsWith("signal ") && line.includes("member=Lock")) {
                    LockState.lockImmediate()
                    return
                }
                // PrepareForSleep carries its boolean on the next output line.
                if (line.startsWith("signal ") && line.includes("member=PrepareForSleep")) {
                    logindWatcher.awaitingSleepState = true
                    return
                }
                if (logindWatcher.awaitingSleepState && trimmed !== "") {
                    logindWatcher.awaitingSleepState = false
                    if (trimmed === "boolean true")
                        LockState.lockImmediate()
                    else if (trimmed === "boolean false")
                        lockContext.resumeFromSleep()
                    return
                }
                // Track this session's Active property across GDM / user / VT switches:
                //   - Active=false while idle.lock > 0: lock immediately before leaving
                //     so returning from GDM always greets you with the lock screen in place.
                //   - Active=true: safety-net lock if leaving raced with VT pause, and
                //     refresh keyboard focus on the lock surface.
                if (trimmed === 'string "Active"') {
                    logindWatcher.awaitingActiveValue = true
                    return
                }
                if (logindWatcher.awaitingActiveValue && trimmed !== "") {
                    if (trimmed.includes("boolean false")) {
                        logindWatcher.awaitingActiveValue = false
                        logindWatcher.wasInactive = true
                        if (lockOnSwitch)
                            LockState.lockImmediate()
                    } else if (trimmed.includes("boolean true")) {
                        logindWatcher.awaitingActiveValue = false
                        const returnedFromAway = logindWatcher.wasInactive
                        logindWatcher.wasInactive = false
                        if (returnedFromAway && lockOnSwitch && !LockState.locked)
                            LockState.lockImmediate()
                        if (LockState.locked)
                            lockContext.focusRequested()
                    } else if (trimmed.startsWith("signal ")) {
                        logindWatcher.awaitingActiveValue = false
                    }
                }
            }
        }
        onExited: {
            if (restartTimer.attempts < 5)
                restartTimer.start()
        }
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

        // Hyprland sometimes drops keyboard focus from the lock surface
        // after a wake from sleep; hypridle's after_sleep_cmd (or a
        // keybind) can call this to hand it back.
        function focus(): void {
            lockContext.focusRequested()
        }
    }
}
