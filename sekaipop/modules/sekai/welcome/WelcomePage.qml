import QtQuick
import QtQuick.Effects
import qs.modules.common
import "../../common/functions/WelcomeMath.js" as WM
import "../../common/functions/WelcomeSlides.js" as WS
import "../../common/functions/WelcomeTypewriter.js" as WT
import "../../common/functions/WallpaperFireColors.js" as WFC

// The welcome screen's page: one screen's worth of the reference video's
// layout. A pale page with tiny labels in three corners (what this is, the
// "1/5" counter, the brand), the hero in the middle, a bold title with a grey
// line under it, and on the first and last slide a giant faint copy of the
// logo behind it all.
//
// It knows nothing about windows or Quickshell: WelcomeScreen.qml puts it in a
// layer window and WelcomeService.qml decides when it is there. This file only
// draws, animates and answers keys, and tells its owner two things:
//
//   leaveRequested(skipped)   the person is done (clicked past the last slide,
//                             or pressed Esc: skipped is true)
//   exited()                  the leaving animation has finished; the window
//                             can go away now
//
// How it moves: a few numbers run 0..1 and everything is drawn from them (the
// same shape as Serpantinum's Start.qml, whose single intro animation drives
// scalar progress properties):
//
//   pageIn    the page itself fading in / out over the desktop
//   chromeIn  the corner labels
//   ghostIn   the giant faint logo
//   heroIn    the slide's hero (it spreads its own parts across this number)
//   textIn    the caption (words blur in one by one across this number)
//
// Changing slide plays heroIn and textIn out fast, swaps the slide while both
// are at 0, then plays them in again, like the reference's blur-out / blur-in.
Item {
    id: root

    // Only the screen with the keyboard focus shows the slides; any other screen
    // just gets the page and the ghost, so the desktop is covered everywhere.
    property bool showContent: true
    // Set by the service when the screen should go away (from here or from IPC).
    property bool closing: false
    // When true on closing, burn away the full Welcome scene with a palette-colored
    // wide firefront (revealing the real desktop transparently underneath).
    property bool closingWithFire: false
    // When true, WelcomeScreen drives the opening firefront globally across all
    // monitors so it expands from the active/main Welcome monitor across seams.
    property bool externalOpenFire: false
    property vector2d openFireCenter: Qt.vector2d(width * 0.5, height * 0.5)
    property real openFireRadius: 0
    property real openFireRippleTime: 0
    property bool openFireActive: false
    property bool openFireDone: false
    // When true, WelcomeScreen drives exitFireRadius/RippleTime/Active/Done globally
    // across all monitors so the firefront sweeps continuously across seams.
    property bool externalExitFire: false
    property vector2d exitFireCenter: Qt.vector2d(width * 0.5, height * 0.5)
    property real exitFireRadius: 0
    property real exitFireRippleTime: 0
    property bool exitFireActive: false
    property bool exitFireDone: false
    property color exitFireDeep: "#152b3d"
    property color exitFireCool: "#9d176d"
    property color exitFireMid: "#00f0ff"
    property color exitFireHot: "#d8fcff"
    property real localExitFireTarget: 2400
    readonly property bool exitingWithFire: root.closing && root.closingWithFire
    // Path of the current wallpaper picture, for the framed-picture slide.
    property string wallpaper: ""
    // Optional external slide sync for secondary monitors (showContent === false).
    property int externalIndex: 0
    // Deterministic per-monitor seed for fire-ring & ember sparks.
    property real screenSeed: 1.73
    // Monitor name, first-run flag, and injected Defaults cyberpad component (from WelcomeScreen.qml).
    property string screenName: ""
    property bool isFirstRun: false
    property Component defaultsOverlayComponent: null

    signal leaveRequested(bool skipped)
    signal exited()
    signal fakeXRootEntered(real centerX, real centerY)

    // ---- Page 1 cinematic fire-ring transition state ----
    // ringMode: 0 = inactive, 1 = opening black-screen reveal, 2 = Page 1 -> Page 2 incineration
    property int ringMode: 1
    property bool incineratingPageOne: false
    property real ringRadius: 0
    property real ringTargetRadius: 2400
    property real ringRippleTime: 0
    property real ringFlameScale: 1.0
    property real ringRippleStrength: 1.0
    property real ringHasSource: 0.0
    readonly property real uiScale: Math.max(0.75, root.height / 1080)
    readonly property bool isPageOneActive: root.showContent
        ? (root.index === 0 || root.incineratingPageOne)
        : (root.externalIndex <= 1)
    readonly property bool isPageTwoActive: root.showContent && root.index === 1
    // Hide legacy base slides/chrome on redesigned Pages 1 & 2 (index 0 and 1);
    // Pages 3-5 continue using the base slide layer seamlessly.
    readonly property bool hideBaseSlide: root.showContent
        ? (root.index === 0 || root.index === 1)
        : (root.externalIndex <= 1)

    // ---- the page's own sizes ----
    readonly property real u: WM.unitFor(root.width, root.height)
    readonly property real margin: 32 * root.u
    // Theme.pal holds plain strings, so the typed accent colour is the one to
    // take channels from.
    readonly property color paper: Qt.tint("#090c12", Qt.rgba(Theme.accentMint.r, Theme.accentMint.g, Theme.accentMint.b, 0.08))
    readonly property color ink: Qt.color(Theme.pal.divider)

    // ---- where we are ----
    property int index: 0
    property int pending: 0
    // What the swap animation needs to know about the slide it is going to.
    // They are set in go(), before the animation starts, on purpose: a
    // NumberAnimation reads its `to` and `duration` when the whole sequence
    // starts, not when its own turn comes, so a binding on `root.slide` there
    // would still describe the slide we are leaving.
    property real ghostDuring: 0
    property real ghostAfter: 0
    property int heroMsAfter: 700
    // How long the hero on screen takes to go out, and whether its going is
    // linear (the logo works its own easing out, letter by letter).
    property int leaveMs: 180
    property bool leaveLinear: false
    property int textMsAfter: 600
    // True while the slide (or the whole page) is on its way out: the hero then
    // just blurs and fades as one piece, the caption goes as one block, and
    // nothing unbuilds itself backwards.
    property bool leaving: false
    readonly property int textMs: WM.captionMs(WM.wordCount(WM.splitLines(root.slide.title)),
                                               WM.wordCount(WM.splitLines(WS.subOf(root.slide))))
    readonly property var slide: WS.SLIDES[root.index]
    readonly property int count: WS.SLIDES.length

    // ---- the progress numbers ----
    property real pageIn: 0
    property real chromeIn: 0
    property real ghostIn: 0
    property real heroIn: 0
    property real textIn: 0
    property real idle: 0

    readonly property bool busy: introAnim.running || swapAnim.running || exitAnim.running
                                 || openRingAnim.running || incinerateRingAnim.running
                                 || localExitFireAnim.running
                                 || (root.externalOpenFire && root.ringMode === 1)
    // The hero moves a little for as long as nothing else does; a slide with
    // nothing that moves (the picture, the credits) lets the screen go still.
    readonly property bool idleWanted: root.showContent && !root.closing && !root.hideBaseSlide && root.heroIn >= 1
                                       && (root.slide.kind === "logo" || root.slide.kind === "glyph" || root.slide.kind === "units")

    readonly property var keys: ({
        Escape: Qt.Key_Escape, Right: Qt.Key_Right, Down: Qt.Key_Down, Space: Qt.Key_Space,
        Return: Qt.Key_Return, Enter: Qt.Key_Enter, PageDown: Qt.Key_PageDown,
        Left: Qt.Key_Left, Up: Qt.Key_Up, Backspace: Qt.Key_Backspace, PageUp: Qt.Key_PageUp
    })

    // Launch the slower, larger-flame-front expanding incinerating circle from Page 1 -> Page 2.
    function beginPageOneIncineration() {
        if (!root.showContent || root.closing || root.incineratingPageOne || root.index !== 0)
            return;
        pageOne.stopTypingAndAudio();
        root.incineratingPageOne = true;
        // Prepare Page 2 (WelcomePageTwo: black + charcoal ghost + dark FullHD
        // cyberpunk display bezel) live underneath the incinerating Page 1 layer
        // so the expanding fire portal reveals it cleanly with zero blank gap.
        root.leaving = false;
        pageTwo.stopAll();
        root.index = 1;
        root.pageIn = 1;
        root.chromeIn = 0;
        root.ghostIn = 0;
        root.heroIn = 0;
        root.textIn = 0;
        // Start Page 2's standby countdown now so the CRT powers on right as
        // the fire ring finishes clearing the centered 1920x1080 bezel instead
        // of waiting another full 2.2s for the ring to exit ultrawide corners.
        pageTwo.startSequence();

        root.ringMode = 2;
        root.ringHasSource = 1.0;
        root.ringFlameScale = WT.EXIT_FLAME_SCALE;
        root.ringRippleStrength = 0.60;
        root.ringRadius = 0;
        root.ringRippleTime = 0;
        root.ringTargetRadius = WT.maxRadiusFor(
            root.width, root.height,
            root.width * 0.5, root.height * 0.5,
            130 * root.uiScale * WT.EXIT_FLAME_SCALE
        );
        incinerateRingAnim.restart();
    }

    // Next (+1) / back (-1). Ignored while something is moving, so a double
    // click can't skip a slide half way through.
    function go(dir) {
        if (!root.showContent || root.busy || root.closing)
            return;
        // Forward from Page 1 always uses the larger-flame-front incinerating circle.
        if (root.index === 0 && dir > 0) {
            root.beginPageOneIncineration();
            return;
        }
        // On Page 2 during the Tyrell boot video (before wallpaper), clicking or
        // advancing skips cleanly to the default wallpaper so Defaults can open.
        if (root.index === 1 && dir > 0 && !pageTwo.interactiveActive) {
            pageTwo.skipToWallpaper();
            return;
        }
        const s = WM.step(root.index, root.count, dir);
        if (s.finish) {
            root.leaveRequested(false);
            return;
        }
        if (s.stay)
            return;
        // Going back to Page 1 from Page 2 restarts Page 1's theatrical sequence cleanly.
        if (s.index === 0) {
            pageTwo.stopAll();
            root.leaving = false;
            root.index = 0;
            root.heroIn = 0;
            root.textIn = 0;
            root.chromeIn = 0;
            pageOne.startSequence();
            return;
        }
        // Navigating directly to Page 2 (e.g. Back from Page 3) starts Page 2 cleanly.
        if (s.index === 1) {
            root.leaving = false;
            root.index = 1;
            root.heroIn = 0;
            root.textIn = 0;
            root.chromeIn = 0;
            pageTwo.startSequence();
            return;
        }
        // Leaving Page 2 forward to Page 3 stops video/audio immediately and brings HUD chrome in.
        if (root.index === 1) {
            pageTwo.stopAll();
            root.leaveMs = 120;
            root.leaveLinear = false;
            root.chromeIn = 1;
        }
        root.pending = s.index;
        const from = root.slide;
        const to = WS.SLIDES[s.index];
        root.ghostDuring = (from.ghost && to.ghost) ? 1 : 0;
        root.ghostAfter = to.ghost ? 1 : 0;
        root.heroMsAfter = WS.heroMs(to.kind);
        root.textMsAfter = WM.captionMs(WM.wordCount(WM.splitLines(to.title)),
                                        WM.wordCount(WM.splitLines(WS.subOf(to))));
        swapAnim.restart();
    }

    function skip() {
        if (!root.closing)
            root.leaveRequested(true);
    }

    focus: root.showContent
    Keys.onPressed: event => {
        // Yield keyboard events to Page 2's Defaults cyberpad / confirm popup / Baseline terminal first.
        if (root.isPageTwoActive && pageTwo.handleKey(event)) {
            event.accepted = true;
            return;
        }
        const d = WM.keyDirection(event.key, root.keys);
        if (d === null)
            return;
        event.accepted = true;
        if (d === 0)
            root.skip();
        else
            root.go(d);
    }

    onClosingChanged: {
        if (!root.closing)
            return;
        introAnim.stop();
        swapAnim.stop();
        openRingAnim.stop();
        incinerateRingAnim.stop();
        if (root.closingWithFire) {
            // Preserve the visible scene (e.g. Page 2 Baseline terminal & wallpaper) so
            // exitSceneSource burns away the live final view into the real desktop.
            if (!root.externalExitFire) {
                const cols = WFC.fromThemePalette(Theme.pal);
                root.exitFireDeep = cols.colDeep;
                root.exitFireCool = cols.colCool;
                root.exitFireMid = cols.colMid;
                root.exitFireHot = cols.colHot;
                root.exitFireDone = false;
                root.exitFireActive = false;
                root.exitFireRadius = 0;
                root.exitFireRippleTime = 0;
                root.localExitFireTarget = WT.maxRadiusFor(
                    root.width, root.height,
                    root.width * 0.5, root.height * 0.5,
                    130 * root.uiScale * WFC.FIRE_FLAME_SCALE
                );
                localExitFireAnim.restart();
            }
            return;
        }
        pageOne.stopAll();
        pageTwo.stopAll();
        if (root.isPageOneActive || root.isPageTwoActive) {
            root.ringMode = 0;
            root.incineratingPageOne = false;
            root.leaveMs = 180;
            root.leaveLinear = false;
            exitAnim.restart();
            return;
        }
        root.leaveMs = WS.leaveMs(root.slide.kind);
        root.leaveLinear = root.slide.kind === "logo";
        exitAnim.restart();
    }

    onOpenFireDoneChanged: {
        if (!root.externalOpenFire || !root.openFireDone || root.ringMode !== 1)
            return;
        root.ringMode = 0;
        if (root.showContent && root.index === 0 && !root.closing)
            pageOne.startSequence();
    }

    Component.onCompleted: {
        if (root.showContent)
            root.forceActiveFocus();
        // Start from a pure black screen and open Page 1 via the modified
        // ripple / expanding fire-ring shader.
        root.pageIn = 1;
        root.ringMode = 1;
        root.ringHasSource = 0.0;
        root.ringFlameScale = 1.0;
        root.ringRippleStrength = 1.0;
        root.ringRadius = 0;
        root.ringRippleTime = 0;
        if (!root.externalOpenFire) {
            root.ringTargetRadius = WT.maxRadiusFor(
                root.width, root.height,
                root.width * 0.5, root.height * 0.5,
                110 * root.uiScale
            );
            openRingAnim.start();
        }
    }

    // ================= the animations =================

    // The pace of all of this is the reference video's, counted frame by frame
    // at 30 fps (WelcomeMath.js and WelcomeSlides.js have the numbers):
    //   in    the page and the corner labels fade at once; the hero starts a
    //         couple of frames later and lands on a spring; the caption starts
    //         a couple of frames after the hero and runs at its own word pace
    //   out   4 to 5 frames: the hero and the caption blur away together
    //   swap  a short empty beat, then the next slide comes in the same way
    // The hero's and the caption's numbers run linearly; the spring, the blur
    // and the rest of the look are made from them (see heroBox below).

    SequentialAnimation {
        id: openRingAnim

        PauseAnimation { duration: 120 }
        ScriptAction {
            script: {
                root.ringTargetRadius = WT.maxRadiusFor(
                    root.width, root.height,
                    root.width * 0.5, root.height * 0.5,
                    110 * root.uiScale
                );
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "ringRadius"
                from: 0
                to: root.ringTargetRadius
                duration: WT.OPEN_RING_MS
                easing.type: Easing.InOutCubic
            }
            NumberAnimation {
                target: root
                property: "ringRippleTime"
                from: 0
                to: 1.5
                duration: WT.OPEN_RING_MS
                easing.type: Easing.Linear
            }
        }
        ScriptAction {
            script: {
                root.ringMode = 0;
                if (root.showContent && root.index === 0 && !root.closing)
                    pageOne.startSequence();
            }
        }
    }

    SequentialAnimation {
        id: incinerateRingAnim

        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "ringRadius"
                from: 0
                to: root.ringTargetRadius
                duration: WT.EXIT_RING_MS
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: root
                property: "ringRippleTime"
                from: 0
                to: 2.2
                duration: WT.EXIT_RING_MS
                easing.type: Easing.Linear
            }
        }
        ScriptAction {
            script: {
                root.ringMode = 0;
                root.incineratingPageOne = false;
                pageOne.stopAll();
                if (root.showContent && root.index === 1 && !root.closing && pageTwo.phase === 0)
                    pageTwo.startSequence();
            }
        }
    }

    SequentialAnimation {
        id: introAnim

        ParallelAnimation {
            NumberAnimation { target: root; property: "pageIn"; to: 1; duration: 220; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "chromeIn"; to: 1; duration: 320; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "ghostIn"; to: root.slide.ghost ? 1 : 0; duration: 420; easing.type: Easing.OutCubic }
            SequentialAnimation {
                PauseAnimation { duration: 80 }
                NumberAnimation { target: root; property: "heroIn"; to: 1; duration: WS.heroMs(root.slide.kind) }
            }
            SequentialAnimation {
                PauseAnimation { duration: 140 }
                NumberAnimation { target: root; property: "textIn"; to: 1; duration: root.textMs }
            }
        }
    }

    SequentialAnimation {
        id: swapAnim

        // out: the hero, the caption and the ghost blur away together
        ScriptAction { script: root.leaving = true }
        ParallelAnimation {
            NumberAnimation { target: root; property: "heroIn"; to: 0; duration: root.leaveMs; easing.type: root.leaveLinear ? Easing.Linear : Easing.InQuad }
            NumberAnimation { target: root; property: "textIn"; to: 0; duration: 140; easing.type: Easing.InQuad }
            NumberAnimation {
                target: root; property: "ghostIn"
                to: root.ghostDuring
                duration: Math.max(180, root.leaveMs * 0.6); easing.type: Easing.InOutQuad
            }
        }
        // swap: nothing is showing now, so nothing shows the change (and the
        // corner counter ticks over, as it does in the video)
        ScriptAction { script: { root.leaving = false; root.index = root.pending } }
        PauseAnimation { duration: 50 }
        // in
        ParallelAnimation {
            NumberAnimation { target: root; property: "ghostIn"; to: root.ghostAfter; duration: 420; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "heroIn"; to: 1; duration: root.heroMsAfter }
            SequentialAnimation {
                PauseAnimation { duration: 100 }
                NumberAnimation { target: root; property: "textIn"; to: 1; duration: root.textMsAfter }
            }
        }
    }

    SequentialAnimation {
        id: exitAnim

        ScriptAction { script: root.leaving = true }
        ParallelAnimation {
            NumberAnimation { target: root; property: "heroIn"; to: 0; duration: root.leaveMs; easing.type: root.leaveLinear ? Easing.Linear : Easing.InQuad }
            NumberAnimation { target: root; property: "textIn"; to: 0; duration: 150; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "chromeIn"; to: 0; duration: Math.max(220, root.leaveMs * 0.7) }
            NumberAnimation { target: root; property: "ghostIn"; to: 0; duration: Math.max(220, root.leaveMs * 0.7) }
        }
        NumberAnimation { target: root; property: "pageIn"; to: 0; duration: 280; easing.type: Easing.InOutQuad }
        ScriptAction { script: root.exited() }
    }

    // Standalone fallback animation when WelcomePage is run without WelcomeScreen.
    SequentialAnimation {
        id: localExitFireAnim

        PauseAnimation { duration: 16 }
        ScriptAction { script: { root.exitFireActive = true; } }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "exitFireRadius"
                from: 0
                to: root.localExitFireTarget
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
                Qt.callLater(() => root.exited());
            }
        }
    }

    // A slow turn of one full circle: the hero's floating and twinkling read it.
    NumberAnimation on idle {
        from: 0
        to: Math.PI * 2
        duration: 5200
        loops: Animation.Infinite
        running: root.idleWanted
    }

    // ---- corner labels (hidden on Page 1 for unobstructed cinematic presentation) ----
    component Label: Text {
        color: root.ink
        font.family: Theme.monoFontFamily
        font.pixelSize: 12 * root.u
        font.weight: Font.Bold
        font.letterSpacing: 0.8 * root.u
        lineHeight: 1.15
        opacity: root.chromeIn
    }

    // The hint comes in once a slide has been still for a while, and goes as
    // soon as anything moves again. (`settled` is its own property, and the
    // timer only ever turns the hint on: a single-shot timer sets running back
    // to false the moment it fires, so tying the flag to the timer's own
    // `running` would switch the hint off again right after switching it on.)
    readonly property bool settled: root.showContent && !root.busy && !root.closing
                                    && root.heroIn >= 1 && root.textIn >= 1
    property bool hintShown: false

    onSettledChanged: {
        if (!root.settled)
            root.hintShown = false;
    }

    Timer {
        interval: 2600
        running: root.settled
        onTriggered: root.hintShown = true
    }

    Component {
        id: logoHero

        WelcomeLogo {
            unit: root.u
            reveal: root.leaving ? 1 : root.heroIn
            leave: root.leaving ? 1 - root.heroIn : 0
            idle: root.idle
            idling: root.idleWanted
        }
    }

    Component {
        id: glyphHero

        WelcomeGlyphHero {
            unit: root.u
            reveal: root.leaving ? 1 : root.heroIn
            idle: root.idle
            idling: root.idleWanted
            glyph: root.slide.glyph || "phone_iphone"
            glyphFill: root.slide.glyphFill || 0
        }
    }

    Component {
        id: unitsHero

        WelcomeUnitsHero {
            unit: root.u
            reveal: root.leaving ? 1 : root.heroIn
            idle: root.idle
            idling: root.idleWanted
            pageWidth: root.width
        }
    }

    Component {
        id: frameHero

        WelcomeFrameHero {
            unit: root.u
            reveal: root.leaving ? 1 : root.heroIn
            wallpaper: root.wallpaper
        }
    }

    // ================= the page =================
    // Wrapped in `sceneRoot` so `exitSceneSource` can burn away the entire
    // final Welcome scene via `wallpaper_fire_ring.frag.qsb` on desktop entry.
    Item {
        id: sceneRoot
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            color: root.paper
            opacity: root.pageIn
        }

        WelcomeGhost {
            anchors.fill: parent
            page: root.paper
            shown: root.ghostIn * root.pageIn
        }

        // Anything that takes clicks sits above non-interactive slides, yielding
        // pointer events completely while Page 2's fake X root window or interactive Defaults / Terminal is active.
        MouseArea {
            anchors.fill: parent
            z: 40
            enabled: root.showContent && !root.closing && !(root.isPageTwoActive && (pageTwo.interactiveActive || pageTwo.inFakeXRoot))
            visible: enabled
            onClicked: root.go(1)
        }

        Label {
            visible: root.showContent && !root.hideBaseSlide
            x: root.margin
            y: root.margin
            color: Theme.accentCyan
            text: "DECKARD'S DECK // HUD.OS\nLAPD // VK-2019"
        }

        Label {
            visible: root.showContent && !root.hideBaseSlide
            x: root.margin
            y: root.height - root.margin - height
            color: Theme.accentCyan
            text: "[ " + WM.pageLabel(root.index, root.count) + " ]"
        }

        Label {
            visible: root.showContent && !root.hideBaseSlide
            x: root.width - root.margin - width
            y: root.height - root.margin - height
            text: "BLADE RUNNER NOIR // QUICKSHELL"
        }

        // ---- the hint at the bottom: how to move on, after a pause ----
        Label {
            id: hint

            visible: root.showContent && !root.hideBaseSlide
            anchors.horizontalCenter: parent.horizontalCenter
            // a line above the corner row, so on a narrow screen it can't run into
            // the counter or the brand
            y: root.height - root.margin - height - 22 * root.u
            text: WM.hintFor(root.index, root.count)
            color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.55)
            font.pixelSize: 11 * root.u
            opacity: root.hintShown ? root.chromeIn : 0

            Behavior on opacity { NumberAnimation { duration: 400 } }
        }

        // ---- the hero ----
        //
        // How a hero lands (measured on the video): it starts small, low, tilted
        // and blurred, reaches nearly full size in about 6 frames while it sharpens
        // and fades in, hops about 8% past its size and settles on a spring. The
        // band and the picture open up from a thin line instead (WS.heroPose).
        // Leaving is simpler: it stays where it is and blurs and fades as one piece
        // (the logo is the exception: its own letters collapse into its middle).
        Item {
            id: heroBox

            visible: root.showContent && !root.hideBaseSlide
            anchors.fill: parent

            readonly property var pose: WS.heroPose(root.slide.kind)
            // 0 -> about 1.08 -> 1; while leaving it is not used
            readonly property real k: root.leaving ? 1 : WM.spring(root.heroIn, heroBox.pose.rate)
            readonly property real cx: root.width / 2
            readonly property real cy: root.height * WS.heroCenter(root.slide.kind)
            // The logo's letters pop in one by one, each on its own (WelcomeLogo),
            // so the logo as a whole is not blurred, faded or scaled on the way in;
            // every other hero comes in as one piece.
            readonly property bool ownMotion: root.slide.kind === "logo"
            // Sharp by a third of the way in; no layer at all once it has landed.
            readonly property real blurAmount: heroBox.ownMotion ? 0
                                             : (root.leaving ? WM.clamp01(1 - root.heroIn)
                                                             : WM.clamp01(1 - root.heroIn * 3))

            opacity: heroBox.ownMotion ? (root.heroIn > 0 ? 1 : 0)
                                       : (root.leaving ? root.heroIn : Math.min(1, root.heroIn * 4))
            layer.enabled: heroBox.blurAmount > 0.001
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: 40
                blur: heroBox.blurAmount
            }

            transform: [
                Scale {
                    origin.x: heroBox.cx
                    origin.y: heroBox.cy
                    xScale: (root.leaving && !heroBox.ownMotion) ? 0.97 + 0.03 * root.heroIn
                                         : heroBox.pose.scale + (1 - heroBox.pose.scale) * heroBox.k
                    yScale: (root.leaving && !heroBox.ownMotion) ? 0.97 + 0.03 * root.heroIn
                                         : heroBox.pose.openY + (1 - heroBox.pose.openY) * heroBox.k
                },
                Rotation {
                    origin.x: heroBox.cx
                    origin.y: heroBox.cy
                    angle: 0
                },
                Translate {
                    y: root.leaving ? 0 : heroBox.pose.rise * root.u * (1 - heroBox.k)
                }
            ]

            Loader {
                id: heroLoader

                // No width or height of its own on purpose: a Loader that has them
                // resizes the item it loads, and the hero sizes itself.
                x: (root.width - (item ? item.width : 0)) / 2
                y: root.height * WS.heroCenter(root.slide.kind) - (item ? item.height : 0) / 2
                sourceComponent: {
                    switch (root.slide.kind) {
                    case "logo": return logoHero;
                    case "glyph": return glyphHero;
                    case "units": return unitsHero;
                    case "frame": return frameHero;
                    default: return null;
                    }
                }
            }
        }

        // ---- the caption ----
        WelcomeCaption {
            id: caption

            readonly property bool isCredits: root.slide.kind === "credits"
            readonly property real captionWidth: Math.min(root.width - 2 * root.margin, 440 * root.u)

            visible: root.showContent && !root.hideBaseSlide
            width: isCredits ? implicitWidth : captionWidth
            x: (root.width - width) / 2
            y: root.slide.top ? root.height * 0.2 - height / 2
               : (isCredits ? root.height * 0.47 - height / 2 : root.height * 0.745)
            unit: root.u
            title: root.slide.title
            sub: WS.subOf(root.slide)
            reveal: root.textIn
            together: root.leaving
            ink: root.ink
            align: isCredits ? Text.AlignLeft : Text.AlignHCenter
        }

        // ================= Page 2 Cyberpunk Display Layer =================
        WelcomePageTwo {
            id: pageTwo
            anchors.fill: parent
            z: 15
            visible: root.isPageTwoActive
            opacity: root.pageIn
            showContent: root.showContent
            screenName: root.screenName
            isFirstRun: root.isFirstRun
            defaultsOverlayComponent: root.defaultsOverlayComponent
            onFakeXRootEntered: (cx, cy) => root.fakeXRootEntered(cx, cy)
            onFinishRequested: root.leaveRequested(false)
        }

        // ================= Page 1 Cinematic Layer & Fire-Ring Transitions =================
        WelcomePageOne {
            id: pageOne
            anchors.fill: parent
            z: 20
            visible: root.isPageOneActive
            opacity: root.pageIn
            showContent: root.showContent
            uiScale: root.uiScale
            screenSeed: root.screenSeed
            onReadyForNextPage: root.beginPageOneIncineration()
        }

        // Live capture of Page 1 while the larger-flame-front incinerating circle burns it away.
        // Kept hooked to `pageOne` at all times; `hideSource` toggles only during incineration.
        ShaderEffectSource {
            id: pageOneSource
            sourceItem: pageOne
            hideSource: root.incineratingPageOne
            live: root.incineratingPageOne
            smooth: true
        }

        // Unified GPU fire-ring & ripple overlay:
        //   ringMode === 1: pure black opening veil -> expanding fire ring revealing Page 1
        //   ringMode === 2: live Page 1 capture -> slower larger-flame-front incineration revealing Page 2
        ShaderEffect {
            id: fireRingOverlay
            anchors.fill: parent
            z: 30
            visible: root.ringMode !== 0 && root.width > 0 && root.height > 0
            opacity: root.pageIn

            property variant source: pageOneSource
            property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property vector2d center: (root.externalOpenFire && root.ringMode === 1)
                ? root.openFireCenter
                : Qt.vector2d(width * 0.5, height * 0.5)
            property real uiScale: root.uiScale
            property real screenSeed: root.screenSeed
            property real hasSource: root.ringHasSource
            property real radius: (root.externalOpenFire && root.ringMode === 1)
                ? root.openFireRadius
                : root.ringRadius
            property real ringActive: (root.externalOpenFire && root.ringMode === 1)
                ? (root.openFireActive ? 1.0 : 0.0)
                : (root.ringMode !== 0 ? 1.0 : 0.0)
            property real flameScale: root.ringFlameScale
            property real rippleTime: (root.externalOpenFire && root.ringMode === 1)
                ? root.openFireRippleTime
                : root.ringRippleTime
            property real rippleStrength: root.ringRippleStrength

            vertexShader: Directories.shader("welcome_fire_ring.vert.qsb")
            fragmentShader: Directories.shader("welcome_fire_ring.frag.qsb")
        }
    }

    // Live capture of the full Welcome scene while the palette-colored firefront
    // burns away the finished tour to transparently reveal the live desktop.
    ShaderEffectSource {
        id: exitSceneSource
        sourceItem: sceneRoot
        hideSource: root.exitingWithFire
        live: root.exitingWithFire
        smooth: true
    }

    // Palette-colored wide fire-front exit overlay (reuses wallpaper_fire_ring.frag.qsb).
    ShaderEffect {
        id: exitFireOverlay
        anchors.fill: parent
        z: 50
        visible: root.exitingWithFire && !root.exitFireDone && root.width > 0 && root.height > 0

        property variant source: exitSceneSource
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d center: root.exitFireCenter
        property real uiScale: root.uiScale
        property real screenSeed: root.screenSeed
        property real radius: root.exitFireRadius
        property real ringActive: root.exitFireActive ? 1.0 : 0.0
        property real flameScale: WFC.FIRE_FLAME_SCALE
        property real rippleTime: root.exitFireRippleTime
        property real rippleStrength: WFC.FIRE_RIPPLE_STRENGTH
        property color colDeep: root.exitFireDeep
        property color colCool: root.exitFireCool
        property color colMid: root.exitFireMid
        property color colHot: root.exitFireHot

        vertexShader: Directories.shader("wallpaper_fire_ring.vert.qsb")
        fragmentShader: Directories.shader("wallpaper_fire_ring.frag.qsb")
    }
}
