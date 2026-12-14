import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Cyberpunk HUD unlock / password window centered on the monitor holding the mouse
// cursor while the Matrix lockscreen is active. Reports its exact geometry back to
// LockMatrixSurface so incoming Matrix rain characters incinerate upon touching its
// top edge and never pass over or under this window.
Item {
    id: root

    required property var context
    required property Item overlay
    property real uiScale: 1
    property string screenName: ""
    property bool shown: false
    signal focusRequested()

    readonly property real s: Math.max(0.75, root.uiScale)
    function px(v) { return Math.round(v * root.s) }

    // Adopt matugen colours extracted from the active lockscreen texture whenever
    // Lockscreen background is "texture" and not cleared to pure black.
    // Matrix Rain and cleared pure-black lockscreens keep the existing colour scheme.
    readonly property var texColors: (LockState.useTextureBackground && !WallpaperService.lockTextureCleared)
        ? ThemeService.lockHudColorsFor(root.screenName)
        : null

    readonly property bool isGreen: (SettingsService.get("screensaver.color") || "green") !== "theme"
    readonly property color accent: root.texColors ? root.texColors.accent : (root.isGreen ? Qt.color("#00ff41") : Theme.accentCyan)
    readonly property color danger: Qt.color("#ff2a55")
    readonly property color warn: Qt.color("#ffb000")
    readonly property color borderCol: root.context.failureText !== "" ? root.danger : root.accent
    readonly property color hudBg: root.texColors ? root.texColors.hudBg : Qt.rgba(0.035, 0.05, 0.06, 0.94)
    readonly property color fieldBg: root.texColors ? root.texColors.fieldBg : Qt.rgba(0.015, 0.025, 0.03, 0.95)
    readonly property color panelBg: root.texColors ? root.texColors.panelBg : Qt.color("#0a0f14")
    readonly property color inkMain: root.texColors ? root.texColors.inkMain : Qt.color("#e8fff0")
    readonly property color inkDim: root.texColors ? root.texColors.inkDim : Qt.rgba(0.75, 0.92, 0.82, 0.68)
    readonly property string userName: Quickshell.env("USER") || "OPERATOR"
    readonly property bool showPower: SettingsService.flag("lock.powerButtons")

    width: root.px(440)
    height: cardCol.implicitHeight + root.px(44)

    // Smooth cyberpunk pop-in / vanish
    opacity: root.shown ? 1.0 : 0.0
    scale: root.shown ? 1.0 : 0.94
    visible: opacity > 0.01
    transformOrigin: Item.Center

    Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

    // Wrong-password horizontal shake
    property real shakeX: 0
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeX"; to: -12; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "shakeX"; to: 12; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "shakeX"; to: -8; duration: 50; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "shakeX"; to: 8; duration: 45; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 45; easing.type: Easing.OutQuad }
    }

    Connections {
        target: root.context
        function onFailureCountChanged() {
            if (root.shown && root.context.failureCount > 0)
                shakeAnim.restart()
        }
    }

    // Live clock text updated every second while shown
    property string clockText: ""
    property string dateText: ""
    function updateClock() {
        const now = new Date()
        const use24 = SettingsService.flag("time.use24h")
        let h = now.getHours()
        const m = String(now.getMinutes()).padStart(2, "0")
        if (use24) {
            root.clockText = String(h).padStart(2, "0") + ":" + m
        } else {
            const ap = h >= 12 ? "PM" : "AM"
            h = h % 12
            if (h === 0) h = 12
            root.clockText = h + ":" + m + " " + ap
        }
        root.dateText = Qt.formatDate(now, "ddd dd MMM").toUpperCase()
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && !LockState.renderPaused
        triggeredOnStart: true
        onTriggered: root.updateClock()
    }

    // Main HUD frame (shifted by shakeX on auth error)
    Item {
        x: root.shakeX
        width: root.width
        height: root.height

        // Subtle outer glow
        Rectangle {
            anchors.fill: parent
            anchors.margins: -root.px(3)
            radius: root.px(6)
            color: "transparent"
            border.width: root.px(3)
            border.color: Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.28)
            antialiasing: true
        }

        // Solid dark cyberpunk HUD body (blocks all clicks through to backdrop)
        Rectangle {
            id: chassis
            anchors.fill: parent
            radius: root.px(4)
            color: root.hudBg
            border.width: root.px(2)
            border.color: root.borderCol
            antialiasing: true

            Behavior on border.color { ColorAnimation { duration: 150 } }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPressed: root.focusRequested()
            }

            // Top glowing thermal rail (where Matrix rain incinerates!)
            Rectangle {
                x: root.px(2)
                y: root.px(2)
                width: parent.width - root.px(4)
                height: root.px(3)
                color: root.borderCol
                opacity: 0.9
            }

            // Bottom accent rail
            Rectangle {
                x: root.px(2)
                y: parent.height - root.px(4)
                width: parent.width - root.px(4)
                height: root.px(2)
                color: root.borderCol
                opacity: 0.45
            }

            // Four cyberpunk corner L-brackets
            Repeater {
                model: 4
                Item {
                    required property int index
                    readonly property bool isR: index === 1 || index === 3
                    readonly property bool isB: index === 2 || index === 3
                    readonly property real len: root.px(16)
                    readonly property real thk: root.px(3)
                    x: isR ? chassis.width - len + root.px(4) : -root.px(4)
                    y: isB ? chassis.height - len + root.px(4) : -root.px(4)
                    width: len
                    height: len

                    Rectangle {
                        x: 0
                        y: isB ? parent.height - thk : 0
                        width: parent.width
                        height: thk
                        color: root.borderCol
                    }
                    Rectangle {
                        x: isR ? parent.width - thk : 0
                        y: 0
                        width: thk
                        height: parent.height
                        color: root.borderCol
                    }
                }
            }

            Column {
                id: cardCol
                x: root.px(22)
                y: root.px(20)
                width: parent.width - root.px(44)
                spacing: root.px(14)

                // ===== Header: Telemetry + Clock + Keyboard Layout =====
                Item {
                    width: parent.width
                    height: root.px(28)

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.px(8)

                        CyberStripe {
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.px(36)
                            height: root.px(10)
                            barWidth: 3
                            gap: 2
                            color: root.borderCol
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "DECKARD'S DECK // AUTH"
                            color: root.borderCol
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(11)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: root.px(1.2)
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.px(8)

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.dateText + " · " + root.clockText
                            color: root.inkDim
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(11)
                            font.weight: Font.Bold
                        }

                        LockLayoutTag {
                            anchors.verticalCenter: parent.verticalCenter
                            overlay: root.overlay
                            fillColor: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                            textColor: root.accent
                            panelColor: root.panelBg
                            inkColor: root.inkMain
                            accentColor: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.3)
                            shadowColor: Qt.rgba(0, 0, 0, 0.65)
                            fontPixelSize: root.px(11)
                            tagHeight: root.px(22)
                            sidePadding: root.px(14)
                            panelRadius: root.px(6)
                            onActivated: root.focusRequested()
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.28)
                }

                // ===== Identity row =====
                Row {
                    width: parent.width
                    spacing: root.px(14)

                    Rectangle {
                        width: root.px(46)
                        height: root.px(46)
                        radius: root.px(4)
                        color: Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.14)
                        border.width: root.px(1.5)
                        border.color: root.borderCol
                        antialiasing: true

                        MaterialIcon {
                            anchors.centerIn: parent
                            name: root.context.unlockInProgress ? "hourglass_top"
                                : (root.context.failureText !== "" ? "gpp_bad" : "shield_lock")
                            size: root.px(24)
                            color: root.borderCol
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - root.px(60)
                        spacing: root.px(2)

                        Text {
                            text: root.userName.toUpperCase()
                            color: root.inkMain
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(18)
                            font.weight: Font.Black
                            font.letterSpacing: root.px(1.4)
                            elide: Text.ElideRight
                            width: parent.width
                        }

                        Text {
                            text: root.context.unlockInProgress
                                ? "VERIFYING CREDENTIALS..."
                                : (root.context.failureText !== ""
                                    ? root.context.failureText.toUpperCase()
                                    : "SESSION LOCKED · ENTER PASSCODE")
                            color: root.context.failureText !== "" ? root.danger : root.inkDim
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(11)
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }
                }

                // ===== Password field =====
                Rectangle {
                    id: passBox
                    width: parent.width
                    height: root.px(48)
                    radius: root.px(4)
                    color: root.fieldBg
                    border.width: root.px(2)
                    border.color: root.context.allSelected
                        ? root.warn
                        : (root.context.currentText.length > 0 ? root.borderCol : Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.55))
                    antialiasing: true

                    // Prompt prefix ">_"
                    Text {
                        id: prefix
                        x: root.px(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">_"
                        color: root.borderCol
                        font.family: Theme.monoFontFamily
                        font.pixelSize: root.px(15)
                        font.weight: Font.ExtraBold
                    }

                    // Placeholder when empty
                    Text {
                        x: root.px(44)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.context.currentText.length === 0
                        text: "PASSCODE"
                        color: Qt.rgba(root.inkDim.r, root.inkDim.g, root.inkDim.b, 0.42)
                        font.family: Theme.monoFontFamily
                        font.pixelSize: root.px(14)
                        font.letterSpacing: root.px(2.0)
                    }

                    // Typed password dots
                    Item {
                        x: root.px(44)
                        y: 0
                        width: parent.width - root.px(96)
                        height: parent.height
                        clip: true

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: width > parent.width ? parent.width - width : 0
                            spacing: root.px(7)

                            Repeater {
                                model: root.context.currentText.length
                                Rectangle {
                                    width: root.px(9)
                                    height: root.px(9)
                                    radius: root.px(2)
                                    rotation: 45
                                    color: root.context.allSelected ? root.warn : root.borderCol
                                    antialiasing: true
                                }
                            }

                            // Blinking terminal caret
                            Rectangle {
                                id: caret
                                visible: !root.context.unlockInProgress
                                width: root.px(8)
                                height: root.px(16)
                                anchors.verticalCenter: parent.verticalCenter
                                color: root.borderCol
                                opacity: 0.9

                                SequentialAnimation on opacity {
                                    running: root.shown && !root.context.unlockInProgress && !LockState.renderPaused
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.9; duration: 480 }
                                    NumberAnimation { to: 0.15; duration: 480 }
                                }
                            }
                        }
                    }

                    // Submit / Unlock button
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: root.px(6)
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.px(36)
                        height: root.px(36)
                        radius: root.px(3)
                        color: submitArea.containsMouse
                            ? Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.28)
                            : Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.14)
                        border.width: 1
                        border.color: root.borderCol
                        opacity: root.context.currentText.length > 0 && !root.context.unlockInProgress ? 1.0 : 0.45

                        MaterialIcon {
                            anchors.centerIn: parent
                            name: root.context.unlockInProgress ? "sync" : "arrow_forward"
                            size: root.px(19)
                            color: root.borderCol
                        }

                        MouseArea {
                            id: submitArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.focusRequested()
                                root.context.tryUnlock()
                            }
                        }
                    }
                }

                // ===== Fingerprint prompt status (when enabled) =====
                Row {
                    visible: root.context.fprintListening || root.context.fprintMessage !== ""
                    width: parent.width
                    spacing: root.px(8)

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "fingerprint"
                        size: root.px(16)
                        color: root.context.fprintMessageIsError ? root.danger : root.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.context.fprintMessage !== "" ? root.context.fprintMessage : "Fingerprint sensor active"
                        color: root.context.fprintMessageIsError ? root.danger : root.inkDim
                        font.family: Theme.monoFontFamily
                        font.pixelSize: root.px(11)
                        elide: Text.ElideRight
                        width: parent.width - root.px(24)
                    }
                }

                // ===== Power controls rail (optional via lock.powerButtons) =====
                Row {
                    visible: root.showPower
                    width: parent.width
                    spacing: root.px(6)
                    readonly property real btnW: Math.floor((width - spacing * 3) / 4)

                    component PowerBtn: Rectangle {
                        id: pbtn
                        property string icon: ""
                        property string label: ""
                        property bool armed: false
                        signal triggered()

                        width: parent.btnW
                        height: root.px(30)
                        radius: root.px(3)
                        color: pbtn.armed
                            ? Qt.rgba(root.danger.r, root.danger.g, root.danger.b, 0.28)
                            : (pArea.containsMouse ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : Qt.rgba(1, 1, 1, 0.04))
                        border.width: 1
                        border.color: pbtn.armed ? root.danger : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.35)

                        Row {
                            anchors.centerIn: parent
                            spacing: root.px(5)

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: pbtn.icon
                                size: root.px(14)
                                color: pbtn.armed ? root.danger : root.inkDim
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: pbtn.armed ? "CONFIRM" : pbtn.label
                                color: pbtn.armed ? root.danger : root.inkDim
                                font.family: Theme.monoFontFamily
                                font.pixelSize: root.px(10)
                                font.weight: Font.ExtraBold
                            }
                        }

                        MouseArea {
                            id: pArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.focusRequested()
                                pbtn.triggered()
                            }
                        }
                    }

                    PowerBtn {
                        icon: "bedtime"
                        label: "SLEEP"
                        onTriggered: root.context.sleep()
                    }
                    PowerBtn {
                        icon: "account_circle"
                        label: "SWITCH"
                        onTriggered: root.context.switchUser()
                    }
                    PowerBtn {
                        icon: "restart_alt"
                        label: "RESTART"
                        armed: root.context.armed === "reboot"
                        onTriggered: root.context.powerPress("reboot")
                    }
                    PowerBtn {
                        icon: "power_settings_new"
                        label: "SHUTDOWN"
                        armed: root.context.armed === "poweroff"
                        onTriggered: root.context.powerPress("poweroff")
                    }
                }
            }
        }
    }
}
