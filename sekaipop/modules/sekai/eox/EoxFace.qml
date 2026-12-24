import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Main Echoes Of XMMS (EOX) player face, inspired by classic XMMS layout
// (clutterbar + LCD clock/viz + scrolling track/codec LCD + vol/bal/EQ/PL +
// full-width seek + 5 transport keys + eject + RAND/REP + emblem) styled in
// DeckardsDeck's live cyberpunk HUD theme.
Item {
    id: face

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")
    readonly property bool shade: EoxService.shadeMode
    readonly property real designW: 460
    readonly property real designH: face.shade ? 36 : 196

    property bool showInfoBanner: false
    property string statusFlash: ""

    signal dragRequested()
    signal minimizeRequested()
    signal closeRequested()

    width: face.designW
    height: face.designH

    function flashStatus(msg) {
        face.statusFlash = msg
        statusFlashTimer.restart()
    }

    Timer {
        id: statusFlashTimer
        interval: 1500
        onTriggered: face.statusFlash = ""
    }

    // Helper: chamfered micro transport / control button
    component DeckKey: Item {
        id: dk
        property string icon: ""
        property string label: ""
        property bool active: false
        property bool accent: false
        property real iconSize: 16
        signal clicked()

        CyberBox {
            anchors.fill: parent
            cutTR: 5
            cutBL: 4
            fillColor: dkArea.pressed
                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
                : (dk.active
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22)
                    : (dkArea.containsMouse
                        ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14)
                        : Qt.darker(mt.hudSurface, 1.35)))
            borderWidth: (dk.active || dkArea.containsMouse) ? 1.5 : 1.0
            borderColor: dk.active ? mt.accentCyan
                : (dkArea.containsMouse ? Qt.alpha(mt.accentCyan, 0.85) : Qt.alpha(mt.hudBorder, 0.78))
        }

        MaterialIcon {
            visible: dk.icon !== ""
            anchors.centerIn: parent
            name: dk.icon
            size: dk.iconSize
            color: (dk.active || dk.accent || dkArea.containsMouse) ? mt.accentCyan : mt.ink
        }

        Text {
            visible: dk.icon === "" && dk.label !== ""
            anchors.centerIn: parent
            text: dk.label
            color: (dk.active || dkArea.containsMouse) ? mt.accentCyan : mt.ink
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Black
            font.letterSpacing: 0.6
        }

        MouseArea {
            id: dkArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: dk.clicked()
        }
    }

    // Outer chamfered cyberpunk chassis
    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 10
        fillColor: Qt.alpha(mt.hudSurface, 0.94)
        borderWidth: 1.8
        borderColor: mt.hudBorder

        // Shared GPU micro-dot mesh inset strictly inside chamfer cuts
        Image {
            anchors.fill: parent
            anchors.margins: 6
            source: face.hudDotTile
            fillMode: Image.Tile
            mipmap: true
            opacity: 0.22
        }

        // Top-left cyan & bottom-right yellow cyberdeck corner ticks
        Rectangle { x: 0; y: 0; width: 22; height: 2.5; color: mt.accentCyan }
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 24
            height: 2.5
            color: mt.accentYellow
        }
    }

    // Background drag surface (below interactive widgets).
    // Defers startSystemMove() by 4px so Qt receives double-clicks cleanly (e.g. expanding shade bar).
    MouseArea {
        id: bgDragArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        property real pressX: 0
        property real pressY: 0
        property bool dragStarted: false

        onPressed: mouse => {
            pressX = mouse.x
            pressY = mouse.y
            dragStarted = false
        }
        onPositionChanged: mouse => {
            if (!pressed || dragStarted)
                return
            if (Math.hypot(mouse.x - pressX, mouse.y - pressY) >= 4) {
                dragStarted = true
                face.dragRequested()
            }
        }
        onDoubleClicked: {
            if (face.shade)
                EoxService.toggleShade()
        }
    }

    // ===== TOP TITLEBAR (normal mode) =====
    Item {
        id: titleBar
        visible: !face.shade
        x: 6
        y: 3
        width: face.width - 12
        height: 20

        // Classic XMMS titlebar: drag (>=4px) to move, double-click to toggle shade mode
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            hoverEnabled: true
            property real pressX: 0
            property real pressY: 0
            property bool dragStarted: false

            onPressed: mouse => {
                pressX = mouse.x
                pressY = mouse.y
                dragStarted = false
            }
            onPositionChanged: mouse => {
                if (!pressed || dragStarted)
                    return
                if (Math.hypot(mouse.x - pressX, mouse.y - pressY) >= 4) {
                    dragStarted = true
                    face.dragRequested()
                }
            }
            onDoubleClicked: EoxService.toggleShade()
        }

        // Mini EOX emblem on far left
        Rectangle {
            x: 2
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 13
            radius: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
            border.width: 1
            border.color: mt.accentCyan

            Text {
                anchors.centerIn: parent
                text: "EOX"
                color: mt.accentCyan
                font.family: mt.monoFontFamily
                font.pixelSize: 8
                font.weight: Font.Black
                font.letterSpacing: 0.6
            }
        }

        CyberStripe {
            x: 32
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(10, titleText.x - 40)
            height: 6
            barWidth: 2
            gap: 3
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
        }

        Text {
            id: titleText
            anchors.centerIn: parent
            text: "ECHOES OF XMMS"
            color: mt.ink
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Black
            font.letterSpacing: 1.8
        }

        CyberStripe {
            x: titleText.x + titleText.width + 8
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(10, winControls.x - x - 8)
            height: 6
            barWidth: 2
            gap: 3
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
        }

        // Right window controls: Shade toggle (▲ -> ▼ in shade bar) + Close
        Row {
            id: winControls
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            DeckKey { width: 16; height: 15; icon: "keyboard_arrow_up"; iconSize: 13; onClicked: EoxService.toggleShade() }
            DeckKey { width: 16; height: 15; icon: "close"; iconSize: 12; accent: true; onClicked: face.closeRequested() }
        }
    }

    // ===== SHADE MODE MINI BAR =====
    Row {
        visible: face.shade
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 14
        spacing: 6

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 18
            radius: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.18)
            border.width: 1
            border.color: mt.accentCyan
            Text {
                anchors.centerIn: parent
                text: "EOX"
                color: mt.accentCyan
                font.family: mt.monoFontFamily
                font.pixelSize: 9
                font.weight: Font.Black
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 178
            elide: Text.ElideRight
            text: EoxService.lastError !== ""
                ? ("ERR: " + EoxService.lastError.toUpperCase())
                : (EoxService.ytdlpStatus !== "" ? EoxService.ytdlpStatus : EoxService.marqueeTitle)
            color: EoxService.lastError !== ""
                ? "#ff5c7a"
                : (EoxService.ytdlpRetrying ? "#ff9f43" : mt.accentCyan)
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Bold
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            horizontalAlignment: Text.AlignRight
            text: EoxService.formattedClock
            color: mt.accentMint
            font.family: mt.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Black
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            DeckKey { width: 20; height: 20; icon: "skip_previous"; iconSize: 13; onClicked: EoxService.prev() }
            DeckKey { width: 20; height: 20; icon: EoxService.playbackState === "playing" ? "pause" : "play_arrow"; iconSize: 14; active: EoxService.playbackState === "playing"; onClicked: EoxService.playPause() }
            DeckKey { width: 20; height: 20; icon: "stop"; iconSize: 13; onClicked: EoxService.stop() }
            DeckKey { width: 20; height: 20; icon: "skip_next"; iconSize: 13; onClicked: EoxService.next() }
            DeckKey { width: 24; height: 20; label: "PL"; active: EoxService.playlistOpen; onClicked: EoxService.togglePlaylist() }
            DeckKey { width: 18; height: 20; icon: "keyboard_arrow_down"; iconSize: 13; onClicked: EoxService.toggleShade() }
            DeckKey { width: 18; height: 20; icon: "close"; iconSize: 12; accent: true; onClicked: face.closeRequested() }
        }
    }

    // ===== FULL PLAYER BODY =====
    Item {
        visible: !face.shade
        anchors.fill: parent

        // --- 1. Left Clutterbar (A I D V) ---
        CyberBox {
            x: 8
            y: 27
            width: 15
            height: 76
            cutTR: 3
            cutBL: 3
            fillColor: Qt.darker(mt.hudSurface, 1.7)
            borderWidth: 1
            borderColor: Qt.alpha(mt.hudBorder, 0.75)

            Column {
                anchors.fill: parent
                anchors.topMargin: 2
                anchors.bottomMargin: 2

                Repeater {
                    model: [
                        { id: "a", ch: "A", active: EoxService.alwaysOnTop, tip: "Always on top" },
                        { id: "i", ch: "I", active: face.showInfoBanner, tip: "Track info" },
                        { id: "d", ch: "D", active: EoxService.doubleSize, tip: "Scale 1.35x" },
                        { id: "v", ch: "V", active: EoxService.vizMode !== "off", tip: "Visualizer mode" }
                    ]
                    delegate: Item {
                        required property var modelData
                        width: parent.width
                        height: 18

                        Text {
                            anchors.centerIn: parent
                            text: modelData.ch
                            color: modelData.active ? mt.accentCyan : (cbArea.containsMouse ? mt.ink : mt.inkSub)
                            font.family: mt.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Black
                        }

                        MouseArea {
                            id: cbArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.id === "a") {
                                    EoxService.toggleAlwaysOnTop()
                                    face.flashStatus(EoxService.alwaysOnTop ? "PINNED ON TOP" : "UNPINNED")
                                } else if (modelData.id === "i") {
                                    face.showInfoBanner = !face.showInfoBanner
                                } else if (modelData.id === "d") {
                                    EoxService.toggleDoubleSize()
                                    face.flashStatus(EoxService.doubleSize ? "SCALE 1.35X" : "SCALE 1.0X")
                                } else if (modelData.id === "v") {
                                    EoxService.cycleVizMode()
                                    face.flashStatus("VIZ: " + EoxService.vizMode.toUpperCase())
                                }
                            }
                        }
                    }
                }
            }
        }

        // --- 2. Left LCD Bay: Play/Pause Glyph + Digital Clock + Real FFT Viz Display ---
        CyberBox {
            id: vizBay
            x: 27
            y: 27
            width: 152
            height: 76
            cutTR: 6
            cutBL: 6
            fillColor: Qt.rgba(0.02, 0.04, 0.07, 0.96)
            borderWidth: 1.4
            borderColor: Qt.alpha(mt.accentCyan, 0.58)

            // Play / Pause / Stop indicator + Large LCD Time
            Row {
                x: 8
                y: 4
                width: parent.width - 16
                height: 26
                spacing: 6

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: EoxService.playbackState === "playing" ? "play_arrow"
                        : (EoxService.playbackState === "paused" ? "pause" : "stop")
                    size: 16
                    color: EoxService.playbackState === "playing" ? mt.accentCyan
                        : (EoxService.playbackState === "paused" ? mt.accentAmber : mt.inkSub)
                }

                Text {
                    id: clockLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 24
                    horizontalAlignment: Text.AlignRight
                    text: EoxService.formattedClock
                    color: mt.accentCyan
                    font.family: mt.monoFontFamily
                    font.pixelSize: 22
                    font.weight: Font.Black
                    font.letterSpacing: 1.5

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: EoxService.toggleTimeRemaining()
                    }
                }
            }

            // Live 16-band FFT Spectrum / Oscilloscope Canvas
            Canvas {
                id: vizCanvas
                x: 7
                y: 31
                width: parent.width - 14
                height: 34

                property var barsData: EoxService.bars
                property var waveData: EoxService.wave
                property string mode: EoxService.vizMode
                property var peaks: [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]

                onBarsDataChanged: {
                    const b = barsData || []
                    const nextP = peaks.slice()
                    for (let i = 0; i < 16; i++) {
                        const v = Number(b[i] || 0)
                        nextP[i] = v >= nextP[i] ? v : Math.max(0, nextP[i] - 0.035)
                    }
                    peaks = nextP
                    requestPaint()
                }
                onWaveDataChanged: if (mode === "wave") requestPaint()
                onModeChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    const w = width
                    const h = height
                    ctx.clearRect(0, 0, w, h)

                    // Faint LCD dot-grid lines
                    ctx.strokeStyle = Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.12)
                    ctx.lineWidth = 1
                    for (let gy = 6; gy < h; gy += 7) {
                        ctx.beginPath()
                        ctx.moveTo(0, gy)
                        ctx.lineTo(w, gy)
                        ctx.stroke()
                    }

                    if (mode === "off")
                        return

                    if (mode === "wave") {
                        const wd = waveData || []
                        if (wd.length < 2) return
                        ctx.strokeStyle = mt.accentCyan
                        ctx.lineWidth = 1.6
                        ctx.beginPath()
                        for (let i = 0; i < wd.length; i++) {
                            const px = (i / (wd.length - 1)) * w
                            const py = (h * 0.5) - Number(wd[i] || 0) * (h * 0.44)
                            if (i === 0) ctx.moveTo(px, py)
                            else ctx.lineTo(px, py)
                        }
                        ctx.stroke()
                        return
                    }

                    // 16-band cyberpunk spectrum with segmented bars + falling peak caps
                    const b = barsData || []
                    const n = 16
                    const gap = 2
                    const bw = Math.max(3, (w - gap * (n - 1)) / n)
                    for (let i = 0; i < n; i++) {
                        const v = Math.max(0, Math.min(1, Number(b[i] || 0)))
                        const bh = Math.round(v * (h - 2))
                        const bx = i * (bw + gap)
                        if (bh > 0) {
                            const grad = ctx.createLinearGradient(0, h, 0, 0)
                            grad.addColorStop(0.0, mt.accentCyan)
                            grad.addColorStop(0.68, mt.accentMint)
                            grad.addColorStop(1.0, mt.accentAmber)
                            ctx.fillStyle = grad
                            ctx.fillRect(bx, h - bh, bw, bh)
                        }
                        const pk = Math.max(0, Math.min(1, Number(peaks[i] || 0)))
                        if (pk > 0.03) {
                            const py = Math.max(0, h - Math.round(pk * (h - 2)) - 2)
                            ctx.fillStyle = "#e8f8ff"
                            ctx.fillRect(bx, py, bw, 1.5)
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        EoxService.cycleVizMode()
                        face.flashStatus("VIZ: " + EoxService.vizMode.toUpperCase())
                    }
                }
            }

            Text {
                x: 8
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2
                text: EoxService.vizMode === "wave" ? "OSCILLOSCOPE" : "VIZ DISPLAY"
                color: Qt.alpha(mt.inkSub, 0.72)
                font.family: mt.monoFontFamily
                font.pixelSize: 7
                font.weight: Font.Bold
                font.letterSpacing: 1.0
            }
        }

        // --- 3. Right LCD Track & Codec Bay ---
        CyberBox {
            id: trackBay
            x: 185
            y: 27
            width: 266
            height: 49
            cutTR: 6
            cutBL: 6
            fillColor: Qt.rgba(0.02, 0.04, 0.07, 0.96)
            borderWidth: 1.4
            borderColor: Qt.alpha(mt.accentCyan, 0.52)

            // Scrolling Marquee Track Title (or transient status / error)
            Item {
                id: marqueeClip
                x: 8
                y: 5
                width: parent.width - 16
                height: 17
                clip: true

                readonly property string shownText: EoxService.lastError !== ""
                    ? ("ERR: " + EoxService.lastError.toUpperCase())
                    : (EoxService.ytdlpStatus !== ""
                        ? EoxService.ytdlpStatus
                        : (face.statusFlash !== ""
                            ? face.statusFlash
                            : (face.showInfoBanner && EoxService.currentTrack
                                ? EoxService.currentTrack.path
                                : EoxService.marqueeTitle)))

                property real scrollOffset: 0
                readonly property real overflow: Math.max(0, marqueeText.implicitWidth - marqueeClip.width)

                onShownTextChanged: scrollOffset = 0

                Timer {
                    interval: 40
                    repeat: true
                    running: marqueeClip.overflow > 4 && face.visible && !face.shade
                    onTriggered: {
                        const maxSpan = marqueeText.implicitWidth + 36
                        marqueeClip.scrollOffset = (marqueeClip.scrollOffset + 0.9) % maxSpan
                    }
                }

                Text {
                    id: marqueeText
                    x: marqueeClip.overflow > 4 ? -marqueeClip.scrollOffset : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: marqueeClip.shownText
                    color: EoxService.lastError !== ""
                        ? "#ff5c7a"
                        : (EoxService.ytdlpRetrying ? "#ff9f43" : mt.accentCyan)
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 0.5
                }

                Text {
                    visible: marqueeClip.overflow > 4
                    x: marqueeText.x + marqueeText.implicitWidth + 36
                    anchors.verticalCenter: parent.verticalCenter
                    text: marqueeClip.shownText
                    color: marqueeText.color
                    font: marqueeText.font
                }
            }

            // Bitrate, Sample Rate, MONO / STEREO badges (matches xmms.jpg)
            Row {
                x: 8
                y: 26
                width: parent.width - 16
                height: 18
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (EoxService.bitrate > 0 ? String(EoxService.bitrate) : "---") + " kbps"
                    color: mt.accentMint
                    font.family: mt.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (EoxService.sampleRate > 0 ? String(Math.round(EoxService.sampleRate / 1000)) : "--") + " kHz"
                    color: mt.accentMint
                    font.family: mt.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }

                Item { width: Math.max(4, parent.width - 196); height: 1 }

                // MONO badge
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    height: 15
                    radius: 2
                    readonly property bool isMono: EoxService.channels === 1 && EoxService.currentTrack !== null
                    color: isMono ? mt.accentCyan : Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, 0.5)
                    border.width: 1
                    border.color: isMono ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.45)

                    Text {
                        anchors.centerIn: parent
                        text: "MONO"
                        color: parent.isMono ? "#060b12" : Qt.alpha(mt.inkSub, 0.45)
                        font.family: mt.monoFontFamily
                        font.pixelSize: 8
                        font.weight: Font.Black
                    }
                }

                // STEREO badge
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 15
                    radius: 2
                    readonly property bool isStereo: EoxService.channels >= 2 && EoxService.currentTrack !== null
                    color: isStereo ? mt.accentCyan : Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, 0.5)
                    border.width: 1
                    border.color: isStereo ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.45)

                    Text {
                        anchors.centerIn: parent
                        text: "STEREO"
                        color: parent.isStereo ? "#060b12" : Qt.alpha(mt.inkSub, 0.45)
                        font.family: mt.monoFontFamily
                        font.pixelSize: 8
                        font.weight: Font.Black
                    }
                }
            }
        }

        // --- 4. Middle Controls Row: Volume, Balance, EQ, PL ---
        Item {
            x: 185
            y: 81
            width: 266
            height: 24

            // Volume slider (0..100%)
            Item {
                id: volSlider
                x: 0
                y: 2
                width: 108
                height: 20

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 2
                    color: Qt.darker(mt.hudSurface, 1.8)
                    border.width: 1
                    border.color: Qt.alpha(mt.hudBorder, 0.7)

                    Rectangle {
                        height: parent.height - 2
                        y: 1
                        x: 1
                        width: Math.max(0, (parent.width - 2) * EoxService.volume)
                        radius: 1
                        color: EoxService.volume > 0.85 ? mt.accentAmber : mt.accentCyan
                    }
                }

                CyberBox {
                    x: Math.round((volSlider.width - width) * EoxService.volume)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 12
                    cutTR: 3
                    cutBL: 3
                    fillColor: volArea.containsMouse || volArea.pressed ? mt.accentCyan : mt.chipFill
                    borderWidth: 1.2
                    borderColor: mt.accentCyan
                }

                MouseArea {
                    id: volArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    function apply(mx) {
                        const v = Math.max(0, Math.min(1, mx / Math.max(1, width)))
                        EoxService.setVolume(v)
                        face.flashStatus("VOLUME: " + Math.round(v * 100) + "%")
                    }
                    onPressed: mouse => apply(mouse.x)
                    onPositionChanged: mouse => { if (pressed) apply(mouse.x) }
                    onWheel: wheel => {
                        const d = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                        EoxService.setVolume(EoxService.volume + d)
                        face.flashStatus("VOLUME: " + Math.round(EoxService.volume * 100) + "%")
                    }
                }
            }

            // Balance slider (-1..+1)
            Item {
                id: balSlider
                x: 116
                y: 2
                width: 66
                height: 20

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 2
                    color: Qt.darker(mt.hudSurface, 1.8)
                    border.width: 1
                    border.color: Qt.alpha(mt.hudBorder, 0.7)

                    // Center notch
                    Rectangle {
                        anchors.centerIn: parent
                        width: 2
                        height: 8
                        color: Qt.alpha(mt.accentMint, 0.6)
                    }
                }

                CyberBox {
                    readonly property real norm: (EoxService.balance + 1.0) * 0.5
                    x: Math.round((balSlider.width - width) * norm)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    cutTR: 3
                    cutBL: 3
                    fillColor: balArea.containsMouse || balArea.pressed ? mt.accentCyan : mt.chipFill
                    borderWidth: 1.2
                    borderColor: mt.accentCyan
                }

                MouseArea {
                    id: balArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    function apply(mx) {
                        const b = Math.max(-1, Math.min(1, (mx / Math.max(1, width)) * 2.0 - 1.0))
                        EoxService.setBalance(b)
                        const pct = Math.round(Math.abs(EoxService.balance) * 100)
                        face.flashStatus(pct === 0 ? "BALANCE: CENTER" : ("BALANCE: " + pct + "% " + (EoxService.balance < 0 ? "LEFT" : "RIGHT")))
                    }
                    onPressed: mouse => apply(mouse.x)
                    onPositionChanged: mouse => { if (pressed) apply(mouse.x) }
                    onDoubleClicked: {
                        EoxService.setBalance(0)
                        face.flashStatus("BALANCE: CENTER")
                    }
                }
            }

            // EQ Button -> opens Settings -> Equalizer
            DeckKey {
                id: eqBtn
                x: 190
                y: 1
                width: 35
                height: 22
                label: "EQ"
                active: EqualizerService.enabled
                onClicked: EoxService.openEqualizer()

                Rectangle {
                    x: 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 4
                    height: 4
                    radius: 2
                    color: EqualizerService.enabled ? mt.accentMint : Qt.alpha(mt.inkSub, 0.4)
                }
            }

            // PL Button -> toggles EOX Playlist window
            DeckKey {
                id: plBtn
                x: 230
                y: 1
                width: 36
                height: 22
                label: "PL"
                active: EoxService.playlistOpen
                onClicked: EoxService.togglePlaylist()

                Rectangle {
                    x: 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 4
                    height: 4
                    radius: 2
                    color: EoxService.playlistOpen ? mt.accentCyan : Qt.alpha(mt.inkSub, 0.4)
                }
            }
        }

        // --- 5. Full-Width Seek / Scrubber Bar ---
        Item {
            id: seekBar
            x: 10
            y: 112
            width: face.width - 20
            height: 20

            property bool scrubbing: false
            property real scrubRatio: 0
            readonly property real progress: seekBar.scrubbing
                ? seekBar.scrubRatio
                : (EoxService.duration > 0 ? Math.max(0, Math.min(1, EoxService.position / EoxService.duration)) : 0)

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 7
                radius: 2
                color: Qt.rgba(0.02, 0.04, 0.07, 0.92)
                border.width: 1
                border.color: Qt.alpha(mt.hudBorder, 0.85)

                Rectangle {
                    x: 1
                    y: 1
                    height: parent.height - 2
                    width: Math.max(0, (parent.width - 2) * seekBar.progress)
                    radius: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: mt.accentCyan }
                        GradientStop { position: 1.0; color: mt.accentMint }
                    }
                }
            }

            CyberBox {
                x: Math.round((seekBar.width - width) * seekBar.progress)
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 12
                cutTR: 3
                cutBL: 3
                fillColor: seekArea.containsMouse || seekBar.scrubbing ? mt.accentCyan : mt.chipFill
                borderWidth: 1.4
                borderColor: mt.accentCyan
            }

            MouseArea {
                id: seekArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: EoxService.duration > 0
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                function ratioAt(mx) { return Math.max(0, Math.min(1, mx / Math.max(1, width))) }
                onPressed: mouse => {
                    seekBar.scrubbing = true
                    seekBar.scrubRatio = ratioAt(mouse.x)
                    face.flashStatus("SEEK: " + EM.formatTime(seekBar.scrubRatio * EoxService.duration, false, 0))
                }
                onPositionChanged: mouse => {
                    if (!seekBar.scrubbing) return
                    seekBar.scrubRatio = ratioAt(mouse.x)
                    face.flashStatus("SEEK: " + EM.formatTime(seekBar.scrubRatio * EoxService.duration, false, 0))
                }
                onReleased: {
                    if (!seekBar.scrubbing) return
                    const target = seekBar.scrubRatio * EoxService.duration
                    seekBar.scrubbing = false
                    EoxService.seek(target)
                }
                onCanceled: seekBar.scrubbing = false
            }
        }

        // --- 6. Bottom Transport Deck + Eject + Shuffle/Repeat + EOX Emblem ---
        Item {
            x: 10
            y: 140
            width: face.width - 20
            height: 44

            // 5 Classic Transport Keys
            Row {
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                DeckKey { width: 34; height: 32; icon: "skip_previous"; iconSize: 18; onClicked: EoxService.prev() }
                DeckKey { width: 36; height: 32; icon: "play_arrow"; iconSize: 20; active: EoxService.playbackState === "playing"; onClicked: EoxService.play() }
                DeckKey { width: 34; height: 32; icon: "pause"; iconSize: 18; active: EoxService.playbackState === "paused"; onClicked: EoxService.pause() }
                DeckKey { width: 34; height: 32; icon: "stop"; iconSize: 18; onClicked: EoxService.stop() }
                DeckKey { width: 34; height: 32; icon: "skip_next"; iconSize: 18; onClicked: EoxService.next() }
            }

            // Eject / Open Audio Files button
            DeckKey {
                x: 198
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 32
                icon: "eject"
                iconSize: 18
                accent: true
                onClicked: EoxService.pickFiles(true)
            }

            // RAND (Shuffle) & REP (Repeat) toggle switches
            Row {
                x: 246
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                DeckKey {
                    width: 58
                    height: 28
                    label: "RAND."
                    active: EoxService.shuffle
                    onClicked: {
                        EoxService.toggleShuffle()
                        face.flashStatus(EoxService.shuffle ? "SHUFFLE: ON" : "SHUFFLE: OFF")
                    }
                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 4
                        anchors.rightMargin: 6
                        width: 6
                        height: 3
                        radius: 1
                        color: EoxService.shuffle ? mt.accentCyan : Qt.alpha(mt.inkSub, 0.3)
                    }
                }

                DeckKey {
                    width: 56
                    height: 28
                    label: EoxService.repeatMode === "one" ? "REP 1" : "REP"
                    active: EoxService.repeatMode !== "off"
                    onClicked: {
                        EoxService.cycleRepeat()
                        face.flashStatus("REPEAT: " + EoxService.repeatMode.toUpperCase())
                    }
                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 4
                        anchors.rightMargin: 6
                        width: 6
                        height: 3
                        radius: 1
                        color: EoxService.repeatMode === "one" ? mt.accentAmber
                            : (EoxService.repeatMode === "all" ? mt.accentCyan : Qt.alpha(mt.inkSub, 0.3))
                    }
                }
            }

            // Stylized glowing EOX watermark (nod to XMMS's bottom-right X)
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "EOX"
                color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.36)
                font.family: mt.monoFontFamily
                font.pixelSize: 22
                font.weight: Font.Black
                font.letterSpacing: 1.4
            }
        }
    }
}
