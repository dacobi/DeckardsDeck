import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Horizontal cyberpunk Power & Session action strip for ControlCenterPopup.
// Runs along the BOTTOM of the Control Center when the Bar is at Top, and
// along the TOP of the Control Center in all other Bar positions (Bottom,
// Left, Right). Displays all 9 session actions with staggered pop-in,
// PowerBusyService warnings on Shut down & Reboot, and keyboard navigation.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property bool open: false
    property int currentIndex: -1
    property int hoveredIndex: -1
    property bool keyNav: false
    readonly property int labelIndex: hoveredIndex >= 0 ? hoveredIndex : (keyNav ? currentIndex : -1)

    signal powerOffRequested()
    signal rebootRequested()
    signal logoutRequested()
    signal switchUserRequested()
    signal lockRequested()
    signal sleepRequested()
    signal hibernateRequested()
    signal firmwareRequested()
    signal systemMonitorRequested()
    signal dismissRequested()

    readonly property var rows: [
        "power_settings_circle",
        "restart_alt",
        "exit_to_app",
        "account_circle",
        "lock",
        "moon_stars",
        "hotel",
        "settings_b_roll",
        "monitor_heart"
    ]

    readonly property var labels: [
        "Shut down",
        "Reboot",
        "Log out",
        "Switch user",
        "Lock",
        "Sleep",
        "Hibernate",
        "Reboot to firmware",
        "System monitor"
    ]

    function move(delta) {
        const n = rows.length
        if (n === 0)
            return
        keyNav = true
        currentIndex = currentIndex < 0
            ? (delta > 0 ? 0 : n - 1)
            : (currentIndex + delta + n) % n
    }

    function trigger(i) {
        switch (i) {
        case 0: root.powerOffRequested(); break
        case 1: root.rebootRequested(); break
        case 2: root.logoutRequested(); break
        case 3: root.switchUserRequested(); break
        case 4: root.lockRequested(); break
        case 5: root.sleepRequested(); break
        case 6: root.hibernateRequested(); break
        case 7: root.firmwareRequested(); break
        case 8: root.systemMonitorRequested(); break
        }
        root.dismissRequested()
    }

    onOpenChanged: {
        PowerBusyService.watching = root.open
        if (root.open) {
            root.currentIndex = -1
            root.hoveredIndex = -1
            root.keyNav = false
        }
    }
    Component.onDestruction: PowerBusyService.watching = false

    readonly property real targetHeight: 82
    implicitHeight: root.open ? root.targetHeight : 0
    height: implicitHeight
    opacity: root.open ? 1 : 0
    visible: height > 0.5
    clip: true

    Behavior on implicitHeight {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
        NumberAnimation { duration: 160; easing.type: Easing.OutQuad }
    }

    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 10
        fillColor: Qt.rgba(0.03, 0.05, 0.09, 0.92)
        borderColor: root.mt.accentFrame
        borderWidth: 1.5
    }

    // Subtle cyberpunk grid tint
    CyberStripe {
        anchors.fill: parent
        anchors.margins: 4
        mode: "grid"
        color: Qt.rgba(root.mt.accentFrame.r, root.mt.accentFrame.g, root.mt.accentFrame.b, 0.14)
        gap: 14
    }

    // Active action readout on left + 9 horizontal session buttons centered/right
    Item {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 6
        anchors.bottomMargin: 6

        // Status / hovered label column on the left
        Column {
            id: labelCol
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 220
            spacing: 2

            readonly property bool warnActive: PowerBusyService.busy && (root.labelIndex === 0 || root.labelIndex === 1)

            Text {
                width: parent.width
                text: root.labelIndex >= 0
                    ? ("// " + root.labels[root.labelIndex].toUpperCase())
                    : "// POWER & SESSION"
                color: labelCol.warnActive ? root.mt.accentAmber : root.mt.accentCyan
                font.family: root.mt.monoFontFamily
                font.pixelSize: 12
                font.weight: Font.Black
                font.letterSpacing: 1.0
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: labelCol.warnActive
                    ? ("! " + (PowerBusyService.reason || "System busy"))
                    : (root.labelIndex >= 0 ? "Click or press Enter to execute" : "Select an action · Esc to close")
                color: labelCol.warnActive ? root.mt.accentYellow : root.mt.pInkSub
                font.family: root.mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
        }

        // 9 horizontal power/session action buttons
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Repeater {
                model: root.rows.length

                delegate: Item {
                    id: btn
                    required property int index

                    readonly property bool isSelected: (root.keyNav && root.currentIndex === index) || btnMa.containsMouse
                    readonly property bool isDanger: index === 0 || index === 1
                    readonly property bool showBusyDot: PowerBusyService.busy && isDanger

                    width: 56
                    height: 56
                    scale: root.open ? (btnMa.pressed ? 0.94 : (isSelected ? 1.06 : 1.0)) : 0.72
                    Behavior on scale {
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }

                    CyberBox {
                        anchors.fill: parent
                        cutTR: 10
                        cutBL: 8
                        fillColor: btn.isSelected
                            ? (btn.isDanger ? root.mt.accentFrame : root.mt.accentCyan)
                            : Qt.rgba(1, 1, 1, 0.05)
                        borderColor: btn.isSelected
                            ? root.mt.accentYellow
                            : (btn.isDanger
                                ? Qt.rgba(root.mt.accentFrame.r, root.mt.accentFrame.g, root.mt.accentFrame.b, 0.85)
                                : root.mt.hudBorder)
                        borderWidth: btn.isSelected ? 2 : 1.5
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        name: root.rows[btn.index]
                        size: 24
                        color: btn.isSelected
                            ? (btn.isDanger ? "#ffffff" : "#050a10")
                            : (btn.isDanger ? root.mt.accentYellow : root.mt.pInk)
                    }

                    // PowerBusyService warning badge on Shut down / Reboot
                    Rectangle {
                        visible: btn.showBusyDot
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 3
                        width: 14
                        height: 14
                        radius: 2
                        color: root.mt.accentAmber

                        Text {
                            anchors.centerIn: parent
                            text: "!"
                            color: "#050a10"
                            font.family: root.mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Black
                        }
                    }

                    MouseArea {
                        id: btnMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.hoveredIndex = btn.index
                        onExited: if (root.hoveredIndex === btn.index) root.hoveredIndex = -1
                        onClicked: root.trigger(btn.index)
                    }
                }
            }
        }
    }
}
