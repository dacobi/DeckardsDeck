import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import "../../common/functions/PaletteMath.js" as PM
import "../../common/functions/WallpaperFireColors.js" as WFC

// Fullscreen WlrLayer.Overlay wide fire-front wallpaper transition:
//   1. Overlay PanelWindows are built on demand ONLY while
//      WallpaperService.fireTransitionActive is true (zero idle windows, zero
//      GPU/VRAM overhead when not switching).
//   2. Silently captures a single frozen GPU frame of each target monitor via
//      ScreencopyView (live: false, paintCursor: false) while fully transparent.
//   3. Extracts the incoming wallpaper's palette via Quickshell's ColorQuantizer
//      + PaletteMath (the exact pipeline used by PaletteExtractor).
//   4. Holds the frozen screen capture while WallpaperLayer swaps the real
//      wallpaper (and matugen theme, if active) underneath immediately.
//   5. Expands a wide turbulent fire front (derived from Welcome Page 1 -> 2,
//      flameScale = 2.35, duration = 2200ms) from the active monitor's center
//      across every target monitor in global desktop coordinates, colored with
//      the new wallpaper's extracted palette and revealing the real live desktop
//      transparently inside the ring.
Scope {
    id: root

    readonly property bool active: WallpaperService.fireTransitionActive
    readonly property int gen: WallpaperService.fireGeneration
    readonly property bool revealing: WallpaperService.firePhase === "revealing"

    readonly property var targetScreens: {
        if (!root.active)
            return [];
        const names = WallpaperService.fireTargetScreens || [];
        const out = [];
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i];
            if (s && names.indexOf(s.name) >= 0)
                out.push(s);
        }
        return out;
    }

    readonly property real maxUiScale: {
        let m = 1.0;
        for (let i = 0; i < root.targetScreens.length; i++) {
            const sc = ShellScale.forScreen(root.targetScreens[i]);
            if (sc > m)
                m = sc;
        }
        return m;
    }

    readonly property var blast: {
        const rects = [];
        for (let i = 0; i < root.targetScreens.length; i++) {
            const s = root.targetScreens[i];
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
            WallpaperService.fireOriginScreen,
            130 * root.maxUiScale * WFC.FIRE_FLAME_SCALE
        );
    }

    readonly property string incomingUrl: {
        if (!root.active)
            return "";
        const p = WallpaperService.fireImagePath;
        return p ? ("file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F")) : "";
    }

    property real ringRadius: 0
    property real ringRippleTime: 0

    function pushQuantized() {
        if (!root.active)
            return;
        const cs = Array.from(quantizer.colors || []);
        if (cs.length === 0)
            return;
        const hexList = [];
        for (let i = 0; i < cs.length; i++)
            hexList.push(PM.fromRgb(cs[i].r * 255, cs[i].g * 255, cs[i].b * 255));
        WallpaperService.setFireColors(
            WFC.fromQuantized(hexList, ThemeService.palette),
            root.gen
        );
    }

    onActiveChanged: {
        if (!root.active) {
            revealAnim.stop();
            root.ringRadius = 0;
            root.ringRippleTime = 0;
        } else if (root.incomingUrl === "") {
            WallpaperService.setFireColors(
                WFC.fromThemePalette(ThemeService.palette),
                root.gen
            );
        }
    }

    onGenChanged: {
        if (root.active && root.incomingUrl === "") {
            WallpaperService.setFireColors(
                WFC.fromThemePalette(ThemeService.palette),
                root.gen
            );
        }
    }

    onRevealingChanged: {
        if (root.revealing) {
            root.ringRadius = 0;
            root.ringRippleTime = 0;
            revealAnim.restart();
        } else {
            revealAnim.stop();
        }
    }

    ColorQuantizer {
        id: quantizer
        source: root.incomingUrl
        depth: 3
        rescaleSize: 64
        onColorsChanged: root.pushQuantized()
    }

    SequentialAnimation {
        id: revealAnim

        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "ringRadius"
                from: 0
                to: root.blast.maxRadius
                duration: WFC.FIRE_DURATION_MS
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: root
                property: "ringRippleTime"
                from: 0
                to: WFC.FIRE_RIPPLE_TIME_TO
                duration: WFC.FIRE_DURATION_MS
                easing.type: Easing.Linear
            }
        }
        ScriptAction {
            script: WallpaperService.finishFireTransition(root.gen)
        }
    }

    Loader {
        id: overlayLoader
        active: root.active

        sourceComponent: Variants {
            model: root.targetScreens

            delegate: PanelWindow {
                id: win

                required property var modelData
                screen: modelData

                readonly property string screenName: win.modelData ? win.modelData.name : ""
                readonly property real screenX: win.modelData ? (Number(win.modelData.x) || 0) : 0
                readonly property real screenY: win.modelData ? (Number(win.modelData.y) || 0) : 0
                readonly property real uiScale: ShellScale.forScreen(win.modelData)
                readonly property real screenSeed: 1.73 + (win.screenName.length * 0.61)

                property bool shotReady: false
                property int capturedGen: -1

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore

                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "sekaipop-wallpaper-fire"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                // Click-through: never blocks pointer interaction while capturing or burning.
                mask: Region {}

                function requestFreshCapture() {
                    win.shotReady = false;
                    win.capturedGen = root.gen;
                    Qt.callLater(() => {
                        if (!captureView || win.capturedGen !== root.gen)
                            return;
                        if (captureView.hasContent) {
                            shotSource.scheduleUpdate();
                            Qt.callLater(() => {
                                if (!win.shotReady && win.capturedGen === root.gen) {
                                    win.shotReady = true;
                                    WallpaperService.markFireCaptureReady(win.screenName, root.gen);
                                }
                            });
                        } else {
                            captureView.captureFrame();
                        }
                    });
                }

                Component.onCompleted: win.requestFreshCapture()

                Connections {
                    target: root
                    function onGenChanged() {
                        if (WallpaperService.firePhase === "capturing")
                            win.requestFreshCapture();
                    }
                }

                // Silent single-frame GPU capture of this monitor (no disk I/O, no cursor baked in).
                ScreencopyView {
                    id: captureView
                    anchors.fill: parent
                    captureSource: win.screen
                    live: false
                    paintCursor: false

                    onHasContentChanged: {
                        if (hasContent && !win.shotReady && win.capturedGen === root.gen) {
                            shotSource.scheduleUpdate();
                            Qt.callLater(() => {
                                if (!win.shotReady && win.capturedGen === root.gen) {
                                    win.shotReady = true;
                                    WallpaperService.markFireCaptureReady(win.screenName, root.gen);
                                }
                            });
                        }
                    }
                }

                // Freezes the captured frame into an FBO once ready while keeping the raw
                // ScreencopyView hidden so the Overlay window is 100% transparent during capture.
                ShaderEffectSource {
                    id: shotSource
                    anchors.fill: parent
                    sourceItem: captureView
                    hideSource: true
                    live: !win.shotReady
                    smooth: true
                }

                // Palette-tinted wide fire-front shader burning away the frozen capture
                // to reveal the real live desktop underneath.
                ShaderEffect {
                    id: fireEffect
                    anchors.fill: parent
                    visible: win.shotReady && width > 0 && height > 0

                    property variant source: shotSource
                    property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
                    property vector2d center: Qt.vector2d(
                        root.blast.originX - win.screenX,
                        root.blast.originY - win.screenY
                    )
                    property real uiScale: win.uiScale
                    property real screenSeed: win.screenSeed
                    property real radius: root.ringRadius
                    property real ringActive: root.revealing ? 1.0 : 0.0
                    property real flameScale: WFC.FIRE_FLAME_SCALE
                    property real rippleTime: root.ringRippleTime
                    property real rippleStrength: WFC.FIRE_RIPPLE_STRENGTH
                    property color colDeep: WallpaperService.fireColors.colDeep
                    property color colCool: WallpaperService.fireColors.colCool
                    property color colMid:  WallpaperService.fireColors.colMid
                    property color colHot:  WallpaperService.fireColors.colHot

                    vertexShader: Directories.shader("wallpaper_fire_ring.vert.qsb")
                    fragmentShader: Directories.shader("wallpaper_fire_ring.frag.qsb")
                }
            }
        }
    }
}
