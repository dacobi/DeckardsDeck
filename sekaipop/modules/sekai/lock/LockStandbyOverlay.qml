import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// 100% static cyberpunk standby/resume HUD shown on every monitor while the system
// is entering sleep/hibernate ("sleep"), waking from sleep ("wake"), or returning
// from a plain GDM/user VT switch ("resume").
// Deliberately contains ZERO timers, ZERO animations, and ZERO Behaviors so Qt
// commits a single crisp frame and submits zero GPU/DRM flips while nvidia_drm
// suspends or completes modesetting on resume.
Item {
    id: root

    property real uiScale: 1
    property string screenName: ""
    // "sleep" (Entering Standby) | "switch" (Switching User) | "wake" (Returning From Standby) | "resume" (Resuming Session)
    property string mode: "sleep"
    // Bumped once on ACTIVE=true / discrete wake nudges to force a fresh wl_surface.commit
    // after Hyprland regains DRM master (zero timers or continuous animation).
    property int commitTick: 0
    readonly property bool isWake: root.mode === "wake"
    readonly property bool isResume: root.mode === "resume"
    readonly property bool isSwitch: root.mode === "switch"

    readonly property real s: Math.max(0.75, root.uiScale)
    function px(v) { return Math.round(v * root.s) }

    readonly property bool isGreen: (SettingsService.get("screensaver.color") || "green") !== "theme"
    readonly property color bgCol: root.isGreen ? Qt.color("#030604") : Qt.color("#04060a")
    readonly property color accent: root.isGreen ? Qt.color("#00ff41") : Theme.accentCyan
    readonly property color panelBg: Qt.rgba(0.035, 0.05, 0.06, 0.96)
    readonly property color inkMain: Qt.color("#e8fff0")
    readonly property color inkDim: Qt.rgba(0.75, 0.92, 0.82, 0.65)

    // Full-screen opaque dark CRT void
    Rectangle {
        anchors.fill: parent
        color: root.bgCol
    }

    // Subtle outer viewport corner ticks
    readonly property int edgeMargin: root.px(28)
    readonly property int cornerLen: root.px(22)
    readonly property int cornerThick: Math.max(2, root.px(2))

    // Top-left viewport bracket
    Rectangle { x: root.edgeMargin; y: root.edgeMargin; width: root.cornerLen; height: root.cornerThick; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    Rectangle { x: root.edgeMargin; y: root.edgeMargin; width: root.cornerThick; height: root.cornerLen; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    // Top-right viewport bracket
    Rectangle { x: root.width - root.edgeMargin - root.cornerLen; y: root.edgeMargin; width: root.cornerLen; height: root.cornerThick; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    Rectangle { x: root.width - root.edgeMargin - root.cornerThick; y: root.edgeMargin; width: root.cornerThick; height: root.cornerLen; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    // Bottom-left viewport bracket
    Rectangle { x: root.edgeMargin; y: root.height - root.edgeMargin - root.cornerThick; width: root.cornerLen; height: root.cornerThick; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    Rectangle { x: root.edgeMargin; y: root.height - root.edgeMargin - root.cornerLen; width: root.cornerThick; height: root.cornerLen; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    // Bottom-right viewport bracket
    Rectangle { x: root.width - root.edgeMargin - root.cornerLen; y: root.height - root.edgeMargin - root.cornerThick; width: root.cornerLen; height: root.cornerThick; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }
    Rectangle { x: root.width - root.edgeMargin - root.cornerThick; y: root.height - root.edgeMargin - root.cornerLen; width: root.cornerThick; height: root.cornerLen; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45) }

    // Corner micro-telemetry labels
    Text {
        x: root.edgeMargin + root.px(10)
        y: root.edgeMargin + root.px(6)
        text: root.isWake
            ? "SYS.PWR // S3_RESUME"
            : (root.isResume
                ? "SYS.VT // SESSION_SYNC"
                : (root.isSwitch ? "SYS.VT // SEAT_HANDOFF" : "SYS.PWR // S3_STANDBY"))
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.55)
        font.family: Theme.monoFontFamily
        font.pixelSize: root.px(11)
        font.weight: Font.Bold
        font.letterSpacing: 1.4
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: root.edgeMargin + root.px(10)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.edgeMargin + root.px(6)
        visible: root.screenName !== ""
        text: "DISP // " + root.screenName.toUpperCase()
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
        font.family: Theme.monoFontFamily
        font.pixelSize: root.px(11)
        font.weight: Font.Bold
        font.letterSpacing: 1.4
    }

    // Centered Deckard's Deck Standby / Resume HUD chassis
    Item {
        id: hudCard
        anchors.centerIn: parent
        width: root.px(480)
        height: contentCol.implicitHeight + root.px(52)

        // Subtle outer glow
        Rectangle {
            anchors.fill: parent
            anchors.margins: -root.px(6)
            radius: root.px(10)
            color: "transparent"
            border.width: root.px(5)
            border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
        }

        // Main dark glass body
        Rectangle {
            anchors.fill: parent
            radius: root.px(6)
            color: root.panelBg
            border.width: Math.max(1, root.px(1.5))
            border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.72)

            // Top glowing accent rail
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: root.px(3)
                color: root.accent
            }

            // Inner 4 corner brackets
            readonly property int bl: root.px(14)
            readonly property int bt: Math.max(2, root.px(2))
            Rectangle { anchors.top: parent.top; anchors.left: parent.left; width: parent.bl; height: parent.bt; color: root.accent }
            Rectangle { anchors.top: parent.top; anchors.left: parent.left; width: parent.bt; height: parent.bl; color: root.accent }
            Rectangle { anchors.top: parent.top; anchors.right: parent.right; width: parent.bl; height: parent.bt; color: root.accent }
            Rectangle { anchors.top: parent.top; anchors.right: parent.right; width: parent.bt; height: parent.bl; color: root.accent }
            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; width: parent.bl; height: parent.bt; color: root.accent }
            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; width: parent.bt; height: parent.bl; color: root.accent }
            Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; width: parent.bl; height: parent.bt; color: root.accent }
            Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; width: parent.bt; height: parent.bl; color: root.accent }

            Column {
                id: contentCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: root.px(26)
                anchors.rightMargin: root.px(26)
                spacing: root.px(14)

                // Top CyberStripe header bar
                Row {
                    width: parent.width
                    spacing: root.px(10)

                    CyberStripe {
                        width: root.px(36)
                        height: root.px(10)
                        anchors.verticalCenter: parent.verticalCenter
                        barWidth: 3
                        gap: 2
                        color: root.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "DECKARD'S DECK // POWER MGMT"
                        color: root.accent
                        font.family: Theme.monoFontFamily
                        font.pixelSize: root.px(11)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: 1.6
                    }
                }

                // Thin hairline divider (micro-alpha toggle on commitTick guarantees SGNode dirty on VT return)
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.28 + (root.commitTick & 1) * 0.004)
                }

                // Standby emblem + primary label
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.px(18)

                    Rectangle {
                        width: root.px(54)
                        height: root.px(54)
                        radius: root.px(27)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.12)
                        border.width: Math.max(1, root.px(1.5))
                        border.color: root.accent

                        MaterialIcon {
                            anchors.centerIn: parent
                            name: root.isWake
                                ? "bolt"
                                : (root.isResume
                                    ? "radar"
                                    : (root.isSwitch ? "account_circle" : "bedtime"))
                            size: root.px(28)
                            color: root.accent
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.px(4)

                        Text {
                            text: root.isWake
                                ? "RETURNING FROM STANDBY"
                                : (root.isResume
                                    ? "RESUMING SESSION"
                                    : (root.isSwitch ? "SWITCHING USER" : "ENTERING STANDBY"))
                            color: root.inkMain
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(21)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: 2.0
                        }

                        Text {
                            text: root.isWake
                                ? "RESTORING DISPLAYS  ·  SYNCING LINK"
                                : (root.isResume
                                    ? "RESTORING DISPLAYS  ·  LINK ACTIVE"
                                    : (root.isSwitch
                                        ? "SESSION LOCKED  ·  HANDING OFF SEAT"
                                        : "SUSPENDING SESSION  ·  LINK PAUSED"))
                            color: root.inkDim
                            font.family: Theme.monoFontFamily
                            font.pixelSize: root.px(11)
                            font.weight: Font.Bold
                            font.letterSpacing: 1.1
                        }
                    }
                }

                // Bottom accent bar
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isWake
                        ? "RE-INITIALIZING GPU PIPELINE  //  HOLD"
                        : (root.isResume
                            ? "SYNCING COMPOSITOR OUTPUTS  //  HOLD"
                            : (root.isSwitch
                                ? "GPU PIPELINE HALTED  //  TRANSFERRING TO GREETER"
                                : "GPU PIPELINE HALTED  //  AWAITING WAKE SIGNAL"))
                    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.58)
                    font.family: Theme.monoFontFamily
                    font.pixelSize: root.px(10)
                    font.weight: Font.Bold
                    font.letterSpacing: 1.3
                }
            }
        }
    }
}
