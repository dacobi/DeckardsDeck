import QtQuick
import Quickshell
import QtQuick.Effects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.phone
import "../../common/functions/WelcomeTypewriter.js" as WT

// Single-page "Defaults" version of the rotated landscape Settings cyberpad
// embedded inside Page 2's 1920x1080 FullHD display viewport:
//   - No Search pill and no Menu button (single "Defaults" page only)
//   - Uses the selected Theme color scheme live (re-colors in realtime!)
//   - Starts in 2.5D tilted cyberdeck pose and toggles 2.5D <-> 2D live
//   - Esc or Close (X) pops up an Apply (default) / Cancel confirmation dialog
//   - Apply / Enter commits all defaults, rotates the cyberpad out of existence,
//     and opens the black/green CRT Baseline Complete terminal with `qs` IPC
//     examples and an "Enter Desktop" button (any click or key closes the tour).
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    property string screenName: QsWindow.window && QsWindow.window.screen
        ? String(QsWindow.window.screen.name) : ""
    property bool isFirstRun: false

    // "hidden" | "defaults" | "confirm" | "rotatingOut" | "terminal"
    property string stage: "hidden"
    property bool terminalReady: false
    property var appliedSummaryLines: []

    signal tourFinished()

    Keys.onPressed: event => {
        if (root.handleKey(event))
            event.accepted = true
    }

    // ---- 2.5D rotated cyberpad pose & animation state (mirrors SettingsStage.qml) ----
    readonly property bool flatLook: !defaultsPage.use25D
    property real faceWidth: 1440
    property real faceHeight: 760
    property real cornerRadius: mt.settingsCornerRadius
    property real thickness: 135
    property real yaw: 24
    property real pitch: 12
    property real roll: 0
    property real perspective: 6000

    property real popFrom: 0.55
    property real tiltYaw: -22
    property real tiltPitch: 14
    property real tiltRoll: 7
    readonly property real tiltK: root.flatLook ? 0 : 1

    // Fit cleanly inside the 1920x1080 FullHD interior with comfortable bezel breathing room
    readonly property real fit: Math.min(width / 1680, height / 940)
    readonly property real centerX: width * 0.5
    readonly property real centerY: height * 0.5

    property real pop: 0
    property real alpha: 0
    property real tilt: 1
    property real wob: 0

    property real straightK: root.flatLook ? 1 : 0
    Behavior on straightK {
        enabled: root.stage === "defaults" && !enterAnim.running && !exitAnim.running
        NumberAnimation {
            duration: 300
            easing.type: Easing.OutCubic
        }
    }
    readonly property bool straightMoving: Math.abs(root.straightK - (root.flatLook ? 1 : 0)) > 0.005

    readonly property real anchorX: phone.screenCenterX + (phone.frontCenter.x - phone.screenCenterX) * root.straightK
    readonly property real anchorY: phone.screenCenterY + (phone.frontCenter.y - phone.screenCenterY) * root.straightK

    // Live clock chip strings reacting immediately to the 24-hour toggle
    property string clockText: ""
    property string dateText: ""

    function updateClock() {
        const now = new Date()
        root.clockText = Qt.formatTime(now, defaultsPage.use24h ? "HH:mm" : "h:mm AP")
        root.dateText = Qt.formatDate(now, "ddd, dd MMM")
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.stage === "defaults" || root.stage === "confirm"
        onTriggered: root.updateClock()
    }

    Timer {
        id: terminalGuardTimer
        interval: WT.PAGE2_TERMINAL_GUARD_MS
        repeat: false
        onTriggered: root.terminalReady = true
    }

    // ---- Public lifecycle API ----
    function open() {
        exitAnim.stop()
        terminalGuardTimer.stop()
        root.terminalReady = false
        defaultsPage.initFromCurrent(root.isFirstRun)
        root.updateClock()
        root.pop = 0
        root.alpha = 0
        root.tilt = 1
        root.wob = 0
        root.stage = "defaults"
        root.forceActiveFocus()
        enterAnim.restart()
    }

    function reset() {
        enterAnim.stop()
        exitAnim.stop()
        terminalGuardTimer.stop()
        defaultsPage.revertUnapplied()
        root.terminalReady = false
        root.stage = "hidden"
        root.pop = 0
        root.alpha = 0
        root.tilt = 1
        root.wob = 0
    }

    Component.onDestruction: defaultsPage.revertUnapplied()

    function requestCloseConfirm() {
        if (root.stage !== "defaults" || enterAnim.running)
            return
        root.stage = "confirm"
        root.forceActiveFocus()
    }

    function cancelConfirm() {
        if (root.stage !== "confirm")
            return
        root.stage = "defaults"
    }

    function confirmApply() {
        if (root.stage !== "confirm")
            return
        defaultsPage.applyAll()
        root.appliedSummaryLines = WT.buildDefaultsSummaryLines(defaultsPage.summaryConfig())
        root.stage = "rotatingOut"
        exitAnim.restart()
    }

    function finishFromTerminal() {
        if (root.stage !== "terminal" || !root.terminalReady)
            return
        root.terminalReady = false
        root.tourFinished()
    }

    // Returns true if the event was handled/consumed by the Page 2 interactive overlay.
    function handleKey(event) {
        if (root.stage === "hidden")
            return false

        if (root.stage === "defaults") {
            if (event.key === Qt.Key_Escape) {
                root.requestCloseConfirm()
                return true
            }
            return false
        }

        if (root.stage === "confirm") {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.confirmApply()
            } else if (event.key === Qt.Key_Escape) {
                root.cancelConfirm()
            }
            return true
        }

        if (root.stage === "rotatingOut")
            return true

        if (root.stage === "terminal") {
            if (root.terminalReady)
                root.finishFromTerminal()
            return true
        }

        return false
    }

    // ---- 2.5D Rotate-In / Rotate-Out Animations ----
    ParallelAnimation {
        id: enterAnim

        NumberAnimation {
            target: root; property: "alpha"
            from: 0; to: 1; duration: 220; easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root; property: "pop"
            from: 0; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.15
        }
        NumberAnimation {
            target: root; property: "tilt"
            from: 1; to: 0; duration: 480; easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            PauseAnimation { duration: 160 }
            NumberAnimation { target: root; property: "wob"; from: 0; to: -2.2; duration: 130; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "wob"; to: 0.9; duration: 130; easing.type: Easing.InOutQuad }
            NumberAnimation { target: root; property: "wob"; to: 0; duration: 140; easing.type: Easing.OutQuad }
        }
    }

    SequentialAnimation {
        id: exitAnim

        ParallelAnimation {
            NumberAnimation {
                target: root; property: "alpha"
                to: 0; duration: 260; easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: root; property: "pop"
                to: 0; duration: 320; easing.type: Easing.InBack; easing.overshoot: 0.9
            }
            NumberAnimation {
                target: root; property: "tilt"
                to: 1; duration: 320; easing.type: Easing.InCubic
            }
        }
        ScriptAction {
            script: {
                root.stage = "terminal"
                root.terminalReady = false
                root.forceActiveFocus()
                terminalGuardTimer.restart()
            }
        }
    }

    // ---- Layer 1: Rotated Single-Page "Defaults" Settings Cyberpad ----
    Item {
        id: pivot

        x: root.centerX
        y: root.centerY
        scale: root.popFrom + (1 - root.popFrom) * root.pop
        opacity: root.alpha
        visible: (root.stage === "defaults" || root.stage === "confirm" || root.stage === "rotatingOut") && opacity > 0.001

        PhoneBody {
            id: phone

            landscape: true
            edgy: true
            faceWidth: root.faceWidth
            faceHeight: root.faceHeight
            cornerRadius: root.cornerRadius
            thickness: root.thickness
            perspective: root.perspective
            yaw: root.yaw
            pitch: root.pitch
            roll: root.roll

            windowShown: pivot.visible
            transformOrigin: Item.TopLeft
            scale: root.fit
            x: -root.anchorX * root.fit
            y: -root.anchorY * root.fit

            moving: enterAnim.running || exitAnim.running || root.straightMoving
            flat: root.flatLook && root.straightK >= 0.99 && !enterAnim.running && !exitAnim.running
            faceDirect: false
            plain: false
            directCenterX: phone.frontCenter.x
            directCenterY: phone.frontCenter.y

            rollOffset: root.tilt * root.tiltK * root.tiltRoll + root.wob
            pitchOffset: root.tilt * root.tiltK * root.tiltPitch - root.pitch * root.straightK
            yawOffset: root.tilt * root.tiltK * root.tiltYaw - root.yaw * root.straightK

            swingRoll: root.tiltRoll
            swingPitch: root.tiltPitch
            swingYaw: root.tiltYaw
            renderScale: root.fit

            // ---- Single-page Defaults Face (no Search pill, no Menu button) ----
            Item {
                id: defaultsFace

                readonly property var mt: root.mt
                readonly property bool edgy: true
                readonly property real safeLeft: 96
                readonly property real safeRight: 50
                readonly property real pageX: safeLeft
                readonly property real pageTop: 114
                readonly property real pageWidth: width - safeLeft - safeRight
                readonly property real pageHeight: 594
                readonly property real screenInset: phone.screenInset
                readonly property real cornerRadius: root.cornerRadius
                readonly property color backdropColor: backdrop.color

                width: root.faceWidth
                height: root.faceHeight
                enabled: root.stage === "defaults"

                // Masked theme-colored SekaiBackdrop inside the phone glass
                Item {
                    id: screenArea
                    x: defaultsFace.screenInset
                    y: defaultsFace.screenInset
                    width: defaultsFace.width - 2 * defaultsFace.screenInset
                    height: defaultsFace.height - 2 * defaultsFace.screenInset
                    z: -10

                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: screenMask
                    }

                    SekaiBackdrop {
                        id: backdrop
                        edgy: true
                        x: -defaultsFace.screenInset
                        y: -defaultsFace.screenInset
                        width: defaultsFace.width
                        height: defaultsFace.height
                    }
                }

                Item {
                    id: screenMask
                    width: screenArea.width
                    height: screenArea.height
                    visible: false
                    layer.enabled: true
                    layer.smooth: true

                    Rectangle {
                        anchors.fill: parent
                        color: "black"
                        radius: Math.max(0, defaultsFace.cornerRadius - defaultsFace.screenInset)
                        antialiasing: true
                    }
                }

                // Header Banner: "DEFAULTS" (no Search bar, no Menu button)
                Item {
                    x: defaultsFace.safeLeft - 8
                    y: 28
                    height: 70
                    width: bannerKey.capW + 8

                    SekaiKey {
                        id: bannerKey
                        capW: Math.max(440, 92 + Math.max(titleText.implicitWidth, subText.implicitWidth) + 120)
                        capH: 66
                        edgy: true
                        skew: 0.26 * root.mt.settingsLean
                        radius: 26
                        lit: true
                        litP: 1
                        borderBase: 4
                        borderLit: 4
                        ringExtra: 5
                        shadowBaseX: 5
                        shadowBaseY: 4
                        flatShadow: root.flatLook

                        Rectangle {
                            x: 40 - width / 2
                            y: (bannerKey.capH - height) / 2
                            width: 34
                            height: 34
                            radius: root.mt.settingsRadiusInner
                            color: root.mt.hudSurface
                            border.width: 1.5
                            border.color: root.mt.accentCyan
                            antialiasing: true
                        }

                        MaterialIcon {
                            x: 40 - width / 2
                            y: (bannerKey.capH - height) / 2
                            size: 24
                            name: "tune"
                            weight: root.mt.settingsIconWeight
                            color: root.mt.accentCyan
                        }

                        Column {
                            x: 74
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                id: titleText
                                text: "DEFAULTS"
                                color: root.mt.accentCyan
                                font.family: root.mt.fontFamily
                                font.pixelSize: 22
                                font.weight: Font.ExtraBold
                                font.styleName: root.mt.fontStyleBold
                                font.letterSpacing: 1.0
                                lineHeight: 26
                                lineHeightMode: Text.FixedHeight
                            }

                            Text {
                                id: subText
                                text: "Configure your Deckard's Deck baseline · Esc or X when done"
                                color: root.mt.accentYellow
                                font.family: root.mt.monoFontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                lineHeight: 15
                                lineHeightMode: Text.FixedHeight
                            }
                        }

                        CyberStripe {
                            x: bannerKey.capW - 64
                            anchors.verticalCenter: parent.verticalCenter
                            width: 48
                            height: 12
                            mode: "chevrons"
                            color: root.mt.accentYellow
                            altColor: root.mt.accentCyan
                            stripeWidth: 3
                            gap: 6
                        }
                    }
                }

                // Live Clock + Date chip (reflects 24-hour toggle in realtime!)
                SekaiKey {
                    id: clockChip
                    x: closeButton.x - 16 - capW - 6
                    y: 34
                    capW: Math.max(clockLabel.implicitWidth, dateLabel.implicitWidth) + 46
                    capH: 56
                    edgy: true
                    skew: 0.26 * root.mt.settingsLean
                    radius: 20
                    flatShadow: root.flatLook

                    Column {
                        anchors.centerIn: parent

                        Text {
                            id: clockLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.clockText
                            color: root.mt.accentCyan
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 18
                            font.weight: Font.ExtraBold
                            font.styleName: root.mt.fontStyleBold
                            lineHeight: 24
                            lineHeightMode: Text.FixedHeight
                        }

                        Text {
                            id: dateLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.dateText.toUpperCase()
                            color: root.mt.accentYellow
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            lineHeight: 16
                            lineHeightMode: Text.FixedHeight
                        }
                    }
                }

                // Quit / Done button (opens Apply / Cancel confirmation popup)
                SettingRoundButton {
                    id: closeButton
                    x: defaultsFace.width - defaultsFace.safeRight - width
                    y: 33
                    size: 58
                    icon: "close"
                    onClicked: root.requestCloseConfirm()
                }

                // Single scrollable "Defaults" page
                SettingsPageDefaults {
                    id: defaultsPage
                    x: defaultsFace.pageX
                    y: defaultsFace.pageTop
                    width: defaultsFace.pageWidth
                    height: defaultsFace.pageHeight
                    host: defaultsFace
                    screenName: root.screenName
                    isFirstRun: root.isFirstRun
                    onUse24hChanged: root.updateClock()
                }
            }
        }
    }

    // ---- Layer 2: Confirmation Popup (Apply default / Cancel) ----
    Item {
        id: confirmOverlay
        anchors.fill: parent
        z: 20
        visible: root.stage === "confirm"

        // Scrim blocks clicks to cyberpad underneath
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.56)
            MouseArea { anchors.fill: parent }
        }

        Rectangle {
            id: confirmBox
            anchors.centerIn: parent
            width: 520
            height: confirmCol.implicitHeight + 56
            color: root.mt.hudSurface || "#0b121c"
            border.width: 2
            border.color: root.mt.accentCyan || "#00f0ff"
            radius: 4

            // Top accent trim
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 4
                color: root.mt.accentCyan || "#00f0ff"
            }

            Column {
                id: confirmCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 32
                spacing: 18

                Text {
                    text: "DONE CONFIGURING DEFAULTS?"
                    color: root.mt.accentCyan || "#00f0ff"
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 18
                    font.weight: Font.Black
                    font.letterSpacing: 1.4
                }

                Text {
                    width: parent.width
                    text: "Apply your selected defaults and initialize your Deckard's Deck desktop baseline, or cancel to keep adjusting settings."
                    color: root.mt.pInk || "#e2f1f8"
                    font.family: root.mt.fontFamily
                    font.pixelSize: 15
                    wrapMode: Text.WordWrap
                    lineHeight: 1.35
                }

                Row {
                    anchors.right: parent.right
                    spacing: 14
                    topPadding: 8

                    // Cancel button (returns to Defaults panel)
                    Rectangle {
                        id: cancelBtn
                        width: 132
                        height: 44
                        radius: 2
                        color: cancelMa.containsMouse
                            ? Qt.rgba(1, 1, 1, 0.12)
                            : Qt.rgba(1, 1, 1, 0.04)
                        border.width: 1.5
                        border.color: root.mt.pInkSub || "#64748b"

                        Text {
                            anchors.centerIn: parent
                            text: "CANCEL"
                            color: root.mt.pInk || "#cbd5e1"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.letterSpacing: 1.2
                        }

                        MouseArea {
                            id: cancelMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.cancelConfirm()
                        }
                    }

                    // Apply button (default, triggered by Enter/Return or click)
                    Rectangle {
                        id: applyBtn
                        width: 168
                        height: 44
                        radius: 2
                        color: applyMa.containsMouse
                            ? Qt.lighter(root.mt.accentCyan || "#00f0ff", 1.15)
                            : (root.mt.accentCyan || "#00f0ff")
                        border.width: 2
                        border.color: "#ffffff"

                        Text {
                            anchors.centerIn: parent
                            text: "APPLY  [ENTER]"
                            color: "#050a10"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 14
                            font.weight: Font.Black
                            font.letterSpacing: 1.1
                        }

                        MouseArea {
                            id: applyMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.confirmApply()
                        }
                    }
                }
            }
        }
    }

    // ---- Layer 3: Retro Black/Green Baseline Complete Terminal ----
    Item {
        id: baselineTerminalLayer
        anchors.fill: parent
        z: 30
        visible: root.stage === "terminal"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 240; easing.type: Easing.OutQuad }
        }

        // Clicking anywhere on the display closes the Welcome Tour (after 400ms guard)
        MouseArea {
            anchors.fill: parent
            enabled: root.stage === "terminal"
            onClicked: root.finishFromTerminal()
        }

        Rectangle {
            id: termWindow
            anchors.centerIn: parent
            width: 820
            height: termContent.implicitHeight + 60
            color: "#040a05"
            border.width: 2
            border.color: "#00ff66"
            radius: 3

            // Subtle phosphor glow frame
            Rectangle {
                anchors.fill: parent
                anchors.margins: -6
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(0.0, 1.0, 0.4, 0.24)
                radius: 5
            }

            // Terminal title bar
            Rectangle {
                id: termBar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 32
                color: Qt.rgba(0.0, 1.0, 0.4, 0.14)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "TYRELL-TERM // BASELINE CALIBRATION COMPLETE"
                    color: "#00ff66"
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "[ READY ]"
                    color: "#66ffaa"
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }

            Column {
                id: termContent
                anchors.top: termBar.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 24
                spacing: 14

                Text {
                    text: "> DECKARD'S DECK BASELINE COMPLETE. ALL SUBSYSTEMS NOMINAL."
                    color: "#33ff88"
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 15
                    font.weight: Font.Black
                }

                // Applied defaults readout
                Column {
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: root.appliedSummaryLines
                        delegate: Text {
                            required property string modelData
                            text: modelData
                            color: "#00e65c"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 13
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(0.0, 1.0, 0.4, 0.28)
                }

                // Useful qs IPC examples
                Column {
                    width: parent.width
                    spacing: 5

                    Text {
                        text: "> QUICKSHELL IPC QUICK REFERENCE:"
                        color: "#33ff88"
                        font.family: root.mt.monoFontFamily
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }

                    Repeater {
                        model: [
                            "  qs -c sekaipop ipc call phone toggle        # Open Cyberdeck",
                            "  qs -c sekaipop ipc call settings toggle     # Open Settings panel",
                            "  qs -c sekaipop ipc call desktopedit toggle  # Arrange Bar, Dock & Clip",
                            "  qs -c sekaipop ipc call welcome open        # Replay Welcome Tour"
                        ]
                        delegate: Text {
                            required property string modelData
                            text: modelData
                            color: "#7dffb3"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 13
                        }
                    }
                }

                // Bottom row: Enter Desktop button + prompt hint
                Item {
                    width: parent.width
                    height: 52

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Text {
                            text: "$ ready _ Press any key or click anywhere"
                            color: Qt.rgba(0.2, 1.0, 0.53, 0.72)
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 12
                        }

                        Rectangle {
                            width: 8
                            height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: "#00ff66"
                            SequentialAnimation on opacity {
                                running: root.stage === "terminal"
                                loops: Animation.Infinite
                                NumberAnimation { from: 1; to: 0.1; duration: 480 }
                                NumberAnimation { from: 0.1; to: 1; duration: 480 }
                            }
                        }
                    }

                    Rectangle {
                        id: enterDesktopBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 210
                        height: 44
                        radius: 2
                        color: enterMa.containsMouse ? "#33ff88" : "#00e65c"
                        border.width: 2
                        border.color: "#b8ffd4"

                        Text {
                            anchors.centerIn: parent
                            text: "[ ENTER DESKTOP ]"
                            color: "#020804"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 14
                            font.weight: Font.Black
                            font.letterSpacing: 1.2
                        }

                        MouseArea {
                            id: enterMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.finishFromTerminal()
                        }
                    }
                }
            }
        }
    }
}
