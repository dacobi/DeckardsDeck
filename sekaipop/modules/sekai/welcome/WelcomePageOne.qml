import QtQuick
import QtQuick.Window
import QtMultimedia
import qs.modules.common
import "../../common/functions/WelcomeMath.js" as WM
import "../../common/functions/WelcomeTypewriter.js" as WT

// Page 1 of the Deckard's Deck Welcome Tour:
//   - Independent of the active desktop color scheme (pure black + semi-transparent
//     charcoal DECKARDS DECK ghost + centered Tyrell Corporation letterhead with
//     ~1 cm top & bottom background margin).
//   - After ~1s, "DECKARDS" / "DECK" is typed directly into an offscreen mask
//     texture at medium human mechanical typewriter speed with polyphonic SFX.
//   - Immediately on title completion, two concurrent sequences begin:
//       1) Glowing ember-shaded 3-layer Matrix rain starts falling, accumulating
//          glowing embers along the top contours of "DECKARDS DECK" and
//          progressively igniting the charcoal letters via welcome_ember_rain.frag.
//       2) "WELCOME TO YOUR BLADE/NOIR CYBERPUNK DESKTOP SHELL" is typed at medium
//          human speed from a pre-measured left start X so the finished line lands
//          perfectly centered on the letterhead.
//   - ~1.5s after the subtitle finishes, emits readyForNextPage() so WelcomePage
//     triggers the slower, larger-flame-front expanding incinerating circle.
//
// Knows nothing about Quickshell or qs.services (stays standalone-testable).
Item {
    id: root

    property bool showContent: true
    property real uiScale: Math.max(0.75, root.height / 1080)
    property real screenSeed: 1.73

    signal readyForNextPage()

    readonly property real u: WM.unitFor(root.width, root.height)
    readonly property real pxPerCm: (typeof Screen !== "undefined" && Screen.pixelDensity > 0)
        ? Screen.pixelDensity * 10
        : 0
    readonly property var letterGeom: WT.letterGeometry(root.width, root.height, root.pxPerCm)

    // ---- Typing state ----
    property string titleLine1: ""
    property string titleLine2: ""
    property string subtitleVisible: ""
    property int phase: 0 // 0=idle, 1=waitTitle, 2=typingTitle, 3=typingSubtitle, 4=holdExit, 5=done

    property var activeSchedule: []
    property int scheduleCursor: 0
    property int runCounter: 0

    // ---- Shader animation uniforms ----
    property real rainTime: 0
    property real rainMix: 0
    property real accumProgress: 0
    property real igniteProgress: 0
    property bool rainRunning: false
    // Brief hold after title typing finishes so Pass 1 bakes the final glyph cleanly
    // before freezing titleMaskSource & titleFieldSource to 0 ms/frame.
    property bool fieldBakeHold: false

    function startSequence() {
        stopAll();
        if (!root.showContent)
            return;
        root.runCounter += 1;
        root.titleLine1 = "";
        root.titleLine2 = "";
        root.subtitleVisible = "";
        root.rainTime = 0;
        root.rainMix = 0;
        root.accumProgress = 0;
        root.igniteProgress = 0;
        root.rainRunning = false;
        root.fieldBakeHold = false;
        fieldBakeTimer.stop();
        root.phase = 1;
        titleStartTimer.restart();
    }

    function stopTypingAndAudio() {
        titleStartTimer.stop();
        typeStepTimer.stop();
        holdNextTimer.stop();
        stopAllSounds();
    }

    function stopAll() {
        stopTypingAndAudio();
        rainRampAnim.stop();
        fieldBakeTimer.stop();
        root.fieldBakeHold = false;
        root.rainRunning = false;
        root.phase = 0;
    }

    function playTypeSound(soundKind, variant) {
        if (!root.showContent)
            return;
        if (soundKind === "return") {
            returnSfx.play();
            return;
        }
        if (soundKind === "space") {
            spaceCursor = (spaceCursor + 1) % 2;
            const sp = spaceCursor === 0 ? spaceSfx0 : spaceSfx1;
            sp.play();
            return;
        }
        const idx = ((variant % 4) + 4) % 4;
        voiceToggle[idx] = !voiceToggle[idx];
        const poolIdx = idx * 2 + (voiceToggle[idx] ? 1 : 0);
        const sfx = keyPool[poolIdx];
        if (sfx)
            sfx.play();
    }

    function stopAllSounds() {
        returnSfx.stop();
        spaceSfx0.stop();
        spaceSfx1.stop();
        for (let i = 0; i < keyPool.length; i++) {
            const sfx = keyPool[i];
            if (sfx)
                sfx.stop();
        }
    }

    property int spaceCursor: 0
    property var voiceToggle: [false, false, false, false]

    function beginTitleTyping() {
        root.phase = 2;
        const seed = (201911 + root.runCounter * 7919) >>> 0;
        root.activeSchedule = WT.buildSchedule(WT.TITLE_TEXT, { baseMs: WT.TITLE_BASE_MS, leadMs: 0, seed: seed });
        root.scheduleCursor = 0;
        scheduleNextChar();
    }

    function beginRainAndSubtitle() {
        // Keep Pass 1 field texture live briefly so the final "K" is guaranteed baked,
        // then freeze it to 0 ms/frame for the rest of the sequence.
        root.fieldBakeHold = true;
        fieldBakeTimer.restart();

        // 1. Launch ember-shaded Matrix rain + letter accumulation & ignition
        root.rainRunning = true;
        rainRampAnim.restart();

        // 2. Concurrently start pre-centered subtitle typing
        root.phase = 3;
        const seed = (492107 + root.runCounter * 6151) >>> 0;
        root.activeSchedule = WT.buildSchedule(WT.SUBTITLE_TEXT, {
            baseMs: WT.SUBTITLE_BASE_MS,
            leadMs: WT.SUBTITLE_LEAD_MS,
            seed: seed
        });
        root.scheduleCursor = 0;
        scheduleNextChar();
    }

    function scheduleNextChar() {
        if (root.scheduleCursor >= root.activeSchedule.length) {
            if (root.phase === 2) {
                beginRainAndSubtitle();
            } else if (root.phase === 3) {
                root.phase = 4;
                holdNextTimer.restart();
            }
            return;
        }
        const step = root.activeSchedule[root.scheduleCursor];
        if (step.delayMs <= 0) {
            commitCurrentChar();
        } else {
            typeStepTimer.interval = step.delayMs;
            typeStepTimer.restart();
        }
    }

    function commitCurrentChar() {
        if (root.scheduleCursor >= root.activeSchedule.length)
            return;
        const step = root.activeSchedule[root.scheduleCursor];
        root.scheduleCursor += 1;

        if (root.phase === 2) {
            const fullPrefix = WT.TITLE_TEXT.slice(0, step.index + 1);
            const parts = fullPrefix.split("\n");
            root.titleLine1 = parts[0] || "";
            root.titleLine2 = parts.length > 1 ? parts[1] : "";
        } else if (root.phase === 3) {
            root.subtitleVisible = WT.SUBTITLE_TEXT.slice(0, step.index + 1);
        }

        playTypeSound(step.soundKind, step.variant);
        scheduleNextChar();
    }

    Component.onDestruction: stopAll()

    // ---- Timers & Animations ----
    Timer {
        id: titleStartTimer
        interval: WT.TITLE_START_DELAY_MS
        repeat: false
        onTriggered: root.beginTitleTyping()
    }

    Timer {
        id: typeStepTimer
        repeat: false
        onTriggered: root.commitCurrentChar()
    }

    Timer {
        id: holdNextTimer
        interval: WT.POST_SUBTITLE_HOLD_MS
        repeat: false
        onTriggered: {
            root.phase = 5;
            root.readyForNextPage();
        }
    }

    Timer {
        id: fieldBakeTimer
        interval: 220
        repeat: false
        onTriggered: root.fieldBakeHold = false
    }

    FrameAnimation {
        id: rainClock
        running: root.rainRunning && root.visible
        onTriggered: root.rainTime += Math.min(frameTime, 0.05)
    }

    ParallelAnimation {
        id: rainRampAnim

        NumberAnimation {
            target: root
            property: "rainMix"
            from: 0
            to: 1
            duration: 1100
            easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            PauseAnimation { duration: 520 }
            NumberAnimation {
                target: root
                property: "accumProgress"
                from: 0
                to: 1
                duration: 3600
                easing.type: Easing.InOutQuad
            }
        }
        SequentialAnimation {
            PauseAnimation { duration: 1150 }
            NumberAnimation {
                target: root
                property: "igniteProgress"
                from: 0
                to: 1
                duration: 6200
                easing.type: Easing.InOutSine
            }
        }
    }

    // ---- Polyphonic Mechanical Typewriter Audio Pool ----
    // 2 overlapping voices per keystrike variant (8 total) + 2 spacebars + 1 carriage return
    readonly property var keyPool: [
        keySfx1a, keySfx1b,
        keySfx2a, keySfx2b,
        keySfx3a, keySfx3b,
        keySfx4a, keySfx4b
    ]

    SoundEffect { id: keySfx1a; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-1.wav")); volume: 0.72 }
    SoundEffect { id: keySfx1b; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-1.wav")); volume: 0.72 }
    SoundEffect { id: keySfx2a; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-2.wav")); volume: 0.72 }
    SoundEffect { id: keySfx2b; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-2.wav")); volume: 0.72 }
    SoundEffect { id: keySfx3a; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-3.wav")); volume: 0.72 }
    SoundEffect { id: keySfx3b; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-3.wav")); volume: 0.72 }
    SoundEffect { id: keySfx4a; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-4.wav")); volume: 0.72 }
    SoundEffect { id: keySfx4b; source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-key-4.wav")); volume: 0.72 }

    SoundEffect {
        id: spaceSfx0
        source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-space.wav"))
        volume: 0.68
    }

    SoundEffect {
        id: spaceSfx1
        source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-space.wav"))
        volume: 0.68
    }

    SoundEffect {
        id: returnSfx
        source: Qt.resolvedUrl(Directories.asset("sounds/typewriter-return.wav"))
        volume: 0.75
    }

    // ---- Layer 0: Pure Black Background + Semi-Transparent Charcoal Ghost ----
    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    WelcomeGhost {
        anchors.fill: parent
        page: "#000000"
        rim: Qt.rgba(0.24, 0.24, 0.27, 0.34)
        inside: Qt.rgba(0.14, 0.14, 0.16, 0.22)
        shown: 1
    }

    // ---- Layer 1: Centered Tyrell Letterhead (~1 cm top & bottom margin) ----
    Item {
        id: letterFrame

        visible: root.showContent
        x: root.letterGeom.x
        y: root.letterGeom.y
        width: root.letterGeom.width
        height: root.letterGeom.height

        // Subtle noir depth shadow separating parchment from black + charcoal ghost
        Rectangle {
            anchors.fill: parent
            anchors.margins: -10
            color: Qt.rgba(0, 0, 0, 0.42)
            radius: 2
        }

        // Unified underlying letterhead + typed subtitle surface captured into
        // `letterBaseSource` so fragment shaders have direct pixel access to
        // both the Tyrell parchment and the typed text.
        Item {
            id: letterBaseItem
            anchors.fill: parent

            Image {
                id: letterImage
                anchors.fill: parent
                source: Qt.resolvedUrl(Directories.asset("images/welcome-letter.jpeg"))
                fillMode: Image.Stretch
                smooth: true
                mipmap: true
                asynchronous: false
            }

            // Starts typing at the exact left X where the completed line lands centered.
            Text {
                id: subtitleText
                x: Math.round((letterFrame.width - subFullMetrics.width) * 0.5)
                y: Math.round(letterFrame.height * 0.68)
                text: root.subtitleVisible
                color: "#141317"
                font.family: subFullMetrics.font.family
                font.pixelSize: subFullMetrics.font.pixelSize
                font.weight: Font.Bold
                font.letterSpacing: 0.4
                horizontalAlignment: Text.AlignLeft
                opacity: 0.96
            }
        }

        // ---- Pre-measured display typography for DECKARDS / DECK ----
        // Fitted cleanly inside ~80% of the letterhead width, roughly matching
        // WelcomeLogo's bold scale, with zero drawn lines or borders.
        TextMetrics {
            id: l1RefMetrics
            font.family: Theme.displayFontFamily
            font.pixelSize: 100
            font.weight: Font.Black
            font.letterSpacing: 4
            text: "DECKARDS"
        }

        TextMetrics {
            id: l2RefMetrics
            font.family: Theme.displayFontFamily
            font.pixelSize: 100
            font.weight: Font.Black
            font.letterSpacing: 4
            text: "DECK"
        }

        readonly property real targetTitleWidth: letterFrame.width * 0.80
        readonly property real l1ScalePx: (l1RefMetrics.width > 1)
            ? Math.min(118 * root.u, targetTitleWidth * (100 / l1RefMetrics.width))
            : Math.min(82 * root.u, letterFrame.width * 0.11)
        readonly property real l2ScalePx: (l2RefMetrics.width > 1)
            ? Math.min(l1ScalePx * 1.24, letterFrame.width * 0.72 * (100 / l2RefMetrics.width))
            : l1ScalePx * 1.24

        TextMetrics {
            id: l1FullMetrics
            font.family: Theme.displayFontFamily
            font.pixelSize: Math.max(16, Math.round(letterFrame.l1ScalePx))
            font.weight: Font.Black
            font.letterSpacing: Math.round(4 * root.u)
            text: "DECKARDS"
        }

        TextMetrics {
            id: l2FullMetrics
            font.family: Theme.displayFontFamily
            font.pixelSize: Math.max(16, Math.round(letterFrame.l2ScalePx))
            font.weight: Font.Black
            font.letterSpacing: Math.round(4 * root.u)
            text: "DECK"
        }

        // Direct offscreen mask buffer for "DECKARDS" / "DECK" fed into Pass 0.5/1
        // to close Cyberpunk.otf's internal diagonal hatch gaps and bake exact
        // top-surface exposure & depth.
        Item {
            id: titleMaskItem
            anchors.fill: parent

            readonly property real line1X: Math.round((width - l1FullMetrics.width) * 0.5)
            readonly property real line2X: Math.round((width - l2FullMetrics.width) * 0.5)
            readonly property real line1Y: Math.round(height * 0.32)
            // Leave clear parchment breathing room between DECKARDS and DECK so
            // top-accumulating embers on DECK sit cleanly in the open gap.
            readonly property real line2Y: Math.round(line1Y + l1FullMetrics.height * 1.02)
            readonly property real lineSplitUv: Math.min(
                0.92,
                Math.max(0.08, (line1Y + l1FullMetrics.height * 0.88) / Math.max(1, height))
            )

            Text {
                x: titleMaskItem.line1X
                y: titleMaskItem.line1Y
                text: root.titleLine1
                color: "#ffffff"
                font.family: Theme.displayFontFamily
                font.pixelSize: l1FullMetrics.font.pixelSize
                font.weight: Font.Black
                font.letterSpacing: l1FullMetrics.font.letterSpacing
                horizontalAlignment: Text.AlignLeft
                renderType: Text.QtRendering
            }

            Text {
                x: titleMaskItem.line2X
                y: titleMaskItem.line2Y
                text: root.titleLine2
                color: "#ffffff"
                font.family: Theme.displayFontFamily
                font.pixelSize: l2FullMetrics.font.pixelSize
                font.weight: Font.Black
                font.letterSpacing: l2FullMetrics.font.letterSpacing
                horizontalAlignment: Text.AlignLeft
                renderType: Text.QtRendering
            }
        }

        // ---- Pre-measured single-line centered typewriter subtitle ----
        TextMetrics {
            id: subRefMetrics
            font.family: "Nimbus Mono PS"
            font.pixelSize: 20
            font.weight: Font.Bold
            font.letterSpacing: 0.4
            text: WT.SUBTITLE_TEXT
        }

        readonly property real subtitleFitPx: (subRefMetrics.width > 1)
            ? Math.max(11, Math.min(22 * root.u, (letterFrame.width * 0.86) * (20 / subRefMetrics.width)))
            : Math.max(11, Math.min(18 * root.u, letterFrame.width * 0.022))

        TextMetrics {
            id: subFullMetrics
            font.family: "Nimbus Mono PS"
            font.pixelSize: Math.round(letterFrame.subtitleFitPx)
            font.weight: Font.Bold
            font.letterSpacing: 0.4
            text: WT.SUBTITLE_TEXT
        }
    }

    // Unified underlying letterhead + subtitle GPU texture
    ShaderEffectSource {
        id: letterBaseSource
        sourceItem: letterBaseItem
        hideSource: true
        live: root.showContent && root.visible
        smooth: true
        textureSize: Qt.size(Math.max(64, Math.round(letterFrame.width)),
                             Math.max(64, Math.round(letterFrame.height)))
    }

    // Offscreen GPU mask of typed "DECKARDS" / "DECK" glyphs aligned to letterFrame
    ShaderEffectSource {
        id: titleMaskSource
        sourceItem: titleMaskItem
        hideSource: true
        live: root.showContent && root.visible && (root.phase <= 2 || root.fieldBakeHold)
        smooth: true
        textureSize: Qt.size(Math.max(64, Math.round(letterFrame.width)),
                             Math.max(64, Math.round(letterFrame.height)))
    }

    // Pass 0.5 GPU shader: circular disk dilation closing Cyberpunk.otf's internal
    // diagonal hatch gaps (~4px at 110px font size, scaled proportionally with font size).
    readonly property real closeRadiusPx: Math.max(2.5, Math.min(8.5, l1FullMetrics.font.pixelSize * (4.2 / 110.0)))

    ShaderEffect {
        id: titleDilateEffect
        x: letterFrame.x
        y: letterFrame.y
        width: letterFrame.width
        height: letterFrame.height
        blending: false

        property variant titleMaskTex: titleMaskSource
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real closeRadiusPx: root.closeRadiusPx

        vertexShader: Directories.shader("welcome_title_dilate.vert.qsb")
        fragmentShader: Directories.shader("welcome_title_dilate.frag.qsb")
    }

    ShaderEffectSource {
        id: titleDilateSource
        sourceItem: titleDilateEffect
        hideSource: true
        live: root.showContent && root.visible && (root.phase <= 2 || root.fieldBakeHold)
        smooth: false
        textureSize: Qt.size(Math.max(64, Math.round(letterFrame.width)),
                             Math.max(64, Math.round(letterFrame.height)))
    }

    // Pass 1 GPU shader: completes morphological closing (disk erosion) and bakes
    // raw 4-channel (depthFromTop, topLedgeProx, rawInk/skyOpen, closedAlpha).
    // `blending: false` preserves un-premultiplied R/G/B data channels where alpha == 0.
    ShaderEffect {
        id: titleFieldEffect
        x: letterFrame.x
        y: letterFrame.y
        width: letterFrame.width
        height: letterFrame.height
        blending: false

        property variant titleDilateTex: titleDilateSource
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real lineSplitUv: titleMaskItem.lineSplitUv
        property real maxStrokePx: Math.max(36, l1FullMetrics.height * 0.82)
        property real ledgeHeightPx: 22.0 * root.uiScale
        property real closeRadiusPx: root.closeRadiusPx

        vertexShader: Directories.shader("welcome_title_field.vert.qsb")
        fragmentShader: Directories.shader("welcome_title_field.frag.qsb")
    }

    // Baked 4-channel charcoal field texture (0 ms/frame once typing finishes!)
    ShaderEffectSource {
        id: titleFieldSource
        sourceItem: titleFieldEffect
        hideSource: true
        live: root.showContent && root.visible && (root.phase <= 2 || root.fieldBakeHold)
        smooth: false
        textureSize: Qt.size(Math.max(64, Math.round(letterFrame.width)),
                             Math.max(64, Math.round(letterFrame.height)))
    }

    // Pre-baked 8x8 Katakana/alphanumeric Matrix glyph atlas
    Image {
        id: glyphAtlasImg
        source: Qt.resolvedUrl(Directories.asset("images/matrix-glyphs.png"))
        visible: false
        smooth: true
        mipmap: false
        cache: true
    }

    // ---- Pass 2: Unified GPU Letterhead + Deep Charcoal + Top-Only Ember Rain & Coal Ignition ----
    ShaderEffect {
        id: emberRainEffect
        anchors.fill: parent
        visible: root.showContent && root.width > 0 && root.height > 0

        property variant glyphAtlas: glyphAtlasImg
        property variant titleFieldTex: titleFieldSource
        property variant letterBaseTex: letterBaseSource
        property vector4d letterRect: Qt.vector4d(
            root.letterGeom.x,
            root.letterGeom.y,
            root.letterGeom.width,
            root.letterGeom.height
        )
        property vector2d resolution: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real time: root.rainTime
        property real uiScale: root.uiScale
        property real screenSeed: root.screenSeed
        property real rainMix: root.rainMix
        property real accumProgress: root.accumProgress
        property real igniteProgress: root.igniteProgress
        property real lineSplitUv: titleMaskItem.lineSplitUv

        vertexShader: Directories.shader("welcome_ember_rain.vert.qsb")
        fragmentShader: Directories.shader("welcome_ember_rain.frag.qsb")
    }
}
