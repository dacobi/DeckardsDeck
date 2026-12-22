import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.sekai.settings
import "../../common/functions/WallpaperFireColors.js" as WFC
import "../../common/functions/WelcomeTypewriter.js" as WT

// The welcome screen's windows (the page itself is WelcomePage.qml; when it
// shows up is WelcomeService.qml).
//
// Same shape as the polkit prompt (PolkitPrompt.qml): every screen gets a
// full-screen window on the Overlay layer so the desktop is covered
// everywhere, but only ONE screen shows the slides and takes the keyboard
// exclusively: whichever monitor Hyprland had focused when the screen opened,
// decided once, so moving the mouse to another monitor can't make the show
// jump. The others show just the page and the faint logo.
//
// The Loader is the whole "avoid unnecessary work" story, as in Serpantinum's
// first-launch Loader: until the service says `active`, none of this exists.
// When it ends the windows, the animations and the textures are all freed.
Scope {
    id: root

    readonly property string focusedName: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    property string targetScreenName: ""
    property int sharedSlideIndex: 0

    // Unified multi-monitor opening firefront state (sweeps from active Welcome monitor across all screens).
    property real openFireRadius: 0
    property real openFireRippleTime: 0
    property real openFireTargetRadius: 2400
    property bool openFireActive: false
    property bool openFireDone: false

    // Unified multi-monitor palette-colored firefront exit state (normal completion only).
    property real exitFireRadius: 0
    property real exitFireRippleTime: 0
    property real exitFireTargetRadius: 2400
    property bool exitFireActive: false
    property bool exitFireDone: false
    property var exitFireColors: WFC.defaultColors()

    readonly property real maxUiScale: {
        let m = 1.0;
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            const sc = ShellScale.forScreen(screens[i]);
            if (sc > m)
                m = sc;
        }
        return m;
    }

    readonly property var openBlast: {
        const rects = [];
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            if (!s)
                continue;
            rects.push({
                name: s.name,
                x: Number(s.x) || 0,
                y: Number(s.y) || 0,
                width: Math.max(1, Number(s.width) || 1920),
                height: Math.max(1, Number(s.height) || 1080)
            });
        }
        return WFC.globalBlastGeometry(
            rects,
            root.targetScreenName,
            110 * root.maxUiScale
        );
    }

    readonly property var exitBlast: {
        const rects = [];
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            if (!s)
                continue;
            rects.push({
                name: s.name,
                x: Number(s.x) || 0,
                y: Number(s.y) || 0,
                width: Math.max(1, Number(s.width) || 1920),
                height: Math.max(1, Number(s.height) || 1080)
            });
        }
        return WFC.globalBlastGeometry(
            rects,
            root.targetScreenName,
            130 * root.maxUiScale * WFC.FIRE_FLAME_SCALE
        );
    }

    function warpCursorToScreenLocal(scr, localX, localY) {
        if (!scr)
            return;
        const mons = Hyprland.monitors?.values ?? [];
        let originX = Number(scr.x || 0);
        let originY = Number(scr.y || 0);
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i];
            if (m && m.name === scr.name) {
                originX = Number(m.x || 0);
                originY = Number(m.y || 0);
                break;
            }
        }
        const gx = Math.round(originX + Number(localX || 0));
        const gy = Math.round(originY + Number(localY || 0));
        const usingLua = Hyprland.usingLua !== false;
        Hyprland.dispatch(usingLua
            ? ("hl.dsp.cursor.move({ x = " + gx + ", y = " + gy + " })")
            : ("movecursor " + gx + " " + gy));
    }

    Component {
        id: defaultsStageComp
        SettingsDefaultsStage {}
    }

    Connections {
        target: WelcomeService
        function onClosingChanged() {
            if (WelcomeService.closing) {
                openFireAnim.stop();
                root.openFireActive = false;
            }
            if (WelcomeService.closing && WelcomeService.closingWithFire) {
                root.exitFireColors = WFC.fromThemePalette(Theme.pal);
                root.exitFireTargetRadius = root.exitBlast.maxRadius;
                root.exitFireDone = false;
                root.exitFireActive = false;
                root.exitFireRadius = 0;
                root.exitFireRippleTime = 0;
                exitFireAnim.restart();
            } else if (!WelcomeService.closing) {
                exitFireAnim.stop();
                root.exitFireActive = false;
                root.exitFireDone = false;
            }
        }
    }

    SequentialAnimation {
        id: openFireAnim

        // Hold solid pure black on all monitors briefly while windows map, then
        // sweep one continuous opening firefront outward from the active monitor.
        PauseAnimation { duration: 120 }
        ScriptAction {
            script: {
                root.openFireActive = true;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "openFireRadius"
                from: 0
                to: root.openFireTargetRadius
                duration: WT.OPEN_RING_MS
                easing.type: Easing.InOutCubic
            }
            NumberAnimation {
                target: root
                property: "openFireRippleTime"
                from: 0
                to: 1.5
                duration: WT.OPEN_RING_MS
                easing.type: Easing.Linear
            }
        }
        ScriptAction {
            script: {
                root.openFireActive = false;
                root.openFireDone = true;
            }
        }
    }

    SequentialAnimation {
        id: exitFireAnim

        // 1-frame settle with ringActive === 0 so every monitor's ShaderEffectSource
        // captures its live Welcome scene cleanly before the fire portal opens.
        PauseAnimation { duration: 16 }
        ScriptAction {
            script: {
                root.exitFireActive = true;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "exitFireRadius"
                from: 0
                to: root.exitFireTargetRadius
                duration: WFC.FIRE_DURATION_MS
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: root
                property: "exitFireRippleTime"
                from: 0
                to: WFC.FIRE_RIPPLE_TIME_TO
                duration: WFC.FIRE_DURATION_MS
                easing.type: Easing.Linear
            }
        }
        ScriptAction {
            script: {
                root.exitFireDone = true;
                Qt.callLater(() => WelcomeService.finish());
            }
        }
    }

    Loader {
        active: WelcomeService.active
        onActiveChanged: {
            if (active) {
                root.sharedSlideIndex = 0;
                const names = Quickshell.screens.map(s => s.name);
                const f = root.focusedName;
                root.targetScreenName = (f !== "" && names.includes(f))
                    ? f
                    : (Quickshell.screens.length > 0 && Quickshell.screens[0] ? Quickshell.screens[0].name : "");
                root.openFireTargetRadius = root.openBlast.maxRadius;
                root.openFireActive = false;
                root.openFireDone = false;
                root.openFireRadius = 0;
                root.openFireRippleTime = 0;
                root.exitFireActive = false;
                root.exitFireDone = false;
                root.exitFireRadius = 0;
                root.exitFireRippleTime = 0;
                openFireAnim.restart();
            } else {
                openFireAnim.stop();
                exitFireAnim.stop();
                root.openFireActive = false;
                root.openFireDone = false;
                root.exitFireActive = false;
                root.exitFireDone = false;
            }
        }

        sourceComponent: Variants {
            model: Quickshell.screens

            PanelWindow {
                id: win

                required property var modelData
                screen: modelData

                readonly property real screenX: win.modelData ? (Number(win.modelData.x) || 0) : 0
                readonly property real screenY: win.modelData ? (Number(win.modelData.y) || 0) : 0

                // Latched once, when this showing's windows are created. Falls
                // back to the first screen if Hyprland's focused monitor can't
                // be matched to one.
                property bool isTarget: false
                Component.onCompleted: {
                    const names = Quickshell.screens.map(s => s.name)
                    const f = root.focusedName
                    isTarget = (f !== "" && names.includes(f))
                        ? modelData.name === f
                        : modelData === Quickshell.screens[0]
                }

                anchors {
                    top: true
                    left: true
                    right: true
                    bottom: true
                }
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore

                WlrLayershell.namespace: "sekaipop-welcome"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: (win.isTarget && !WelcomeService.closing)
                    ? WlrKeyboardFocus.Exclusive
                    : WlrKeyboardFocus.None

                // Click-through once the palette firefront starts burning into the desktop.
                mask: Region {
                    item: WelcomeService.closingWithFire ? null : welcomePage
                }

                WelcomePage {
                    id: welcomePage
                    anchors.fill: parent
                    showContent: win.isTarget
                    externalIndex: root.sharedSlideIndex
                    screenName: win.modelData ? win.modelData.name : ""
                    isFirstRun: WelcomeService.automatic
                    defaultsOverlayComponent: win.isTarget ? defaultsStageComp : null
                    screenSeed: 1.73 + (modelData ? modelData.name.length * 0.61 : 0)
                    closing: WelcomeService.closing
                    closingWithFire: WelcomeService.closingWithFire
                    externalOpenFire: true
                    openFireCenter: Qt.vector2d(
                        root.openBlast.originX - win.screenX,
                        root.openBlast.originY - win.screenY
                    )
                    openFireRadius: root.openFireRadius
                    openFireRippleTime: root.openFireRippleTime
                    openFireActive: root.openFireActive
                    openFireDone: root.openFireDone
                    externalExitFire: true
                    exitFireCenter: Qt.vector2d(
                        root.exitBlast.originX - win.screenX,
                        root.exitBlast.originY - win.screenY
                    )
                    exitFireRadius: root.exitFireRadius
                    exitFireRippleTime: root.exitFireRippleTime
                    exitFireActive: root.exitFireActive
                    exitFireDone: root.exitFireDone
                    exitFireDeep: root.exitFireColors.colDeep
                    exitFireCool: root.exitFireColors.colCool
                    exitFireMid: root.exitFireColors.colMid
                    exitFireHot: root.exitFireColors.colHot
                    wallpaper: WallpaperService.imagePath
                    onIndexChanged: if (win.isTarget) root.sharedSlideIndex = index
                    onFakeXRootEntered: (cx, cy) => {
                        if (win.isTarget)
                            root.warpCursorToScreenLocal(win.modelData, cx, cy)
                    }
                    onLeaveRequested: skipped => {
                        // a skip or a finish both count as "seen"; normal completion burns into desktop
                        WelcomeService.beginClose(!skipped)
                    }
                    // Only the screen with the slides decides when it is over,
                    // so the other windows can't pull the rug from under it.
                    onExited: if (win.isTarget && !WelcomeService.closingWithFire) WelcomeService.finish()
                }
            }
        }
    }
}
