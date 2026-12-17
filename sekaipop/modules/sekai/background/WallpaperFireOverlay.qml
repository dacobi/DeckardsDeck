import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import "../../common/functions/PaletteMath.js" as PM
import "../../common/functions/WallpaperFireColors.js" as WFC

// Fullscreen WlrLayer.Overlay wide fire-front wallpaper transition:
//   1. Overlay PanelWindows stay unmapped while WallpaperService captures all
//      target monitors in parallel via `grim -t ppm` (0% self-capture risk,
//      no cursor baked in, ~15-25ms in RAM-backed /tmp).
//   2. Meanwhile, Quickshell's ColorQuantizer + PaletteMath extracts the
//      incoming wallpaper's palette colors in parallel.
//   3. Once captured, maps click-through Overlay windows displaying each
//      monitor's frozen PPM screenshot (`ringActive: 0`) and settles 50ms so
//      Wayland presents the frozen cover cleanly.
//   4. WallpaperService commits the real wallpaper underneath (`WallpaperLayer`
//      swaps directly and settles 60ms so the new real desktop is presented).
//   5. Expands a wide turbulent fire front (derived from Welcome Page 1 -> 2,
//      flameScale = 2.35, duration = 2200ms) from the active monitor's center
//      across every target monitor in global desktop coordinates, colored with
//      the new wallpaper's extracted palette and opening a 100% transparent
//      portal (`vec4(0.0)`) revealing the real live desktop underneath.
Scope {
    id: root

    readonly property bool active: WallpaperService.fireTransitionActive
    readonly property bool overlayMapped: WallpaperService.fireOverlayMapped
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
    property bool revealDone: false

    Component.onCompleted: RegionService.ensureNoAnim()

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
            // Do NOT reset ringRadius/revealDone here: keep the closing frame
            // 100% transparent until the PanelWindow finishes unmapping.
            return;
        }
        root.revealDone = false;
        root.ringRadius = 0;
        root.ringRippleTime = 0;
        if (root.incomingUrl === "") {
            WallpaperService.setFireColors(
                WFC.fromThemePalette(ThemeService.palette),
                root.gen
            );
        }
    }

    onGenChanged: {
        if (!root.active)
            return;
        root.revealDone = false;
        root.ringRadius = 0;
        root.ringRippleTime = 0;
        if (root.incomingUrl === "") {
            WallpaperService.setFireColors(
                WFC.fromThemePalette(ThemeService.palette),
                root.gen
            );
        }
    }

    onRevealingChanged: {
        if (root.revealing) {
            root.revealDone = false;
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
            script: {
                const doneGen = root.gen;
                root.revealDone = true;
                Qt.callLater(() => WallpaperService.finishFireTransition(doneGen));
            }
        }
    }

    Loader {
        id: overlayLoader
        active: root.overlayMapped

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
                readonly property string shotPath: WallpaperService.fireShotPathFor(win.screenName)
                readonly property string shotUrl: win.shotPath !== "" ? ("file://" + win.shotPath) : ""

                property bool coverReported: false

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

                // Click-through: never blocks pointer interaction while burning.
                mask: Region {}

                function maybeSchedulePresent() {
                    if (win.coverReported)
                        return;
                    if (shotImage.status === Image.Ready)
                        presentSettle.restart();
                }

                Component.onCompleted: win.maybeSchedulePresent()

                // 50ms settle guarantees Wayland has composited the frozen cover on screen
                // before WallpaperService swaps the real wallpaper underneath.
                Timer {
                    id: presentSettle
                    interval: 50
                    repeat: false
                    onTriggered: {
                        if (!win.coverReported) {
                            win.coverReported = true;
                            WallpaperService.markFireCoverPresented(win.screenName, root.gen);
                        }
                    }
                }

                // Frozen pre-switch screenshot (uncompressed PPM written by grim in /tmp).
                Image {
                    id: shotImage
                    anchors.fill: parent
                    source: win.shotUrl
                    cache: false
                    asynchronous: false
                    fillMode: Image.Stretch
                    smooth: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                    onStatusChanged: win.maybeSchedulePresent()
                }

                // Palette-tinted wide fire-front shader burning away the frozen screenshot
                // to transparently reveal the real live desktop underneath.
                ShaderEffect {
                    id: fireEffect
                    anchors.fill: parent
                    visible: !root.revealDone && shotImage.status === Image.Ready && width > 0 && height > 0

                    property variant source: shotImage
                    property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
                    property vector2d center: Qt.vector2d(
                        root.blast.originX - win.screenX,
                        root.blast.originY - win.screenY
                    )
                    property real uiScale: win.uiScale
                    property real screenSeed: win.screenSeed
                    property real radius: root.ringRadius
                    property real ringActive: (root.revealing || root.revealDone) ? 1.0 : 0.0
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
