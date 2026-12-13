import QtQuick
import Quickshell
import qs.modules.common

// Custom Cyberpunk vertical band slider (-12..+12 dB) used by SoundEqPanel.qml.
// Matches SettingSlider.qml's visual vocabulary (hudSurface, accentFrame,
// accentCyan, accentMint, accentYellow, monoFontFamily) with bidirectional fill
// from the 0 dB center line, wheel stepping, and double/right-click reset.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property bool edgy: mt.settingsEdgy

    property string label: "32"
    property real value: 0
    property real range: 12

    signal moved(real value)
    signal resetRequested()

    implicitWidth: 54
    implicitHeight: 210

    property bool dragging: false
    property real dragValue: 0
    readonly property real shownValue: dragging ? dragValue : value
    readonly property real norm: range > 0
        ? Math.max(-1, Math.min(1, shownValue / range))
        : 0

    readonly property string dbText: {
        const v = Math.round(shownValue)
        if (v > 0)
            return "+" + v
        return String(v)
    }

    function snap(v) {
        return Math.max(-root.range, Math.min(root.range, Math.round(v)))
    }

    // Top dB readout
    Text {
        id: readout
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.dbText
        color: root.dragging
            ? mt.accentYellow
            : (root.shownValue > 0 ? mt.accentCyan
                : (root.shownValue < 0 ? mt.accentMint : mt.pInkSub))
        font.family: mt.monoFontFamily
        font.pixelSize: 12
        font.weight: Font.Bold
    }

    // Vertical track area
    Item {
        id: trackWrap
        anchors.top: readout.bottom
        anchors.topMargin: 8
        anchors.bottom: freqLabel.top
        anchors.bottomMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width

        readonly property real trackTop: 8
        readonly property real trackBottom: height - 8
        readonly property real trackH: Math.max(20, trackBottom - trackTop)
        readonly property real centerY: trackTop + trackH / 2
        readonly property real knobY: centerY - root.norm * (trackH / 2)

        // Subtle horizontal ticks (+12, +6, 0, -6, -12)
        Repeater {
            model: 5
            delegate: Rectangle {
                required property int index
                readonly property real frac: index / 4
                anchors.horizontalCenter: parent.horizontalCenter
                y: trackWrap.trackTop + frac * trackWrap.trackH - height / 2
                width: index === 2 ? 26 : 18
                height: index === 2 ? 2 : 1
                color: index === 2
                    ? (root.edgy ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55) : mt.pLine)
                    : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.35)
            }
        }

        // Main channel groove
        Rectangle {
            id: groove
            anchors.horizontalCenter: parent.horizontalCenter
            y: trackWrap.trackTop
            width: 10
            height: trackWrap.trackH
            radius: root.edgy ? 2 : 5
            color: root.edgy ? mt.hudSurface : mt.pSurfaceDivider
            border.width: 1
            border.color: root.edgy
                ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.7)
                : mt.pLine

            // Bidirectional fill from 0 dB center
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 4
                y: root.norm >= 0
                    ? Math.max(2, (trackWrap.knobY - groove.y))
                    : (trackWrap.centerY - groove.y)
                height: Math.max(0, Math.abs(trackWrap.knobY - trackWrap.centerY))
                radius: root.edgy ? 1 : 3
                color: root.dragging
                    ? mt.accentYellow
                    : (root.norm >= 0 ? mt.accentCyan : mt.accentMint)

                Behavior on y {
                    enabled: !root.dragging
                    NumberAnimation { duration: 100 }
                }
                Behavior on height {
                    enabled: !root.dragging
                    NumberAnimation { duration: 100 }
                }
            }
        }

        // Angular Cyberpunk thumb handle
        Rectangle {
            id: thumb
            anchors.horizontalCenter: parent.horizontalCenter
            y: trackWrap.knobY - height / 2
            width: 24
            height: 11
            radius: root.edgy ? mt.settingsRadiusInner : 5
            color: root.dragging
                ? mt.accentCyan
                : (dragArea.containsMouse
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.28)
                    : (root.edgy ? mt.hudSurface : mt.pSurface))
            border.width: 2
            border.color: root.dragging
                ? mt.accentYellow
                : (dragArea.containsMouse || root.shownValue !== 0
                    ? mt.accentCyan
                    : (root.edgy ? mt.accentFrame : mt.pLine))
            scale: root.dragging ? 1.12 : (dragArea.containsMouse ? 1.05 : 1.0)

            Behavior on y {
                enabled: !root.dragging
                NumberAnimation { duration: 100 }
            }
            Behavior on scale {
                NumberAnimation { duration: 80 }
            }

            // Center hairline notch on thumb
            Rectangle {
                anchors.centerIn: parent
                width: 10
                height: 2
                radius: 1
                color: root.dragging ? mt.hudSurface : mt.accentCyan
            }
        }

        MouseArea {
            id: dragArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton

            function setFromY(my) {
                const clamped = Math.max(trackWrap.trackTop, Math.min(trackWrap.trackBottom, my))
                const normVal = 1 - 2 * ((clamped - trackWrap.trackTop) / trackWrap.trackH)
                const v = root.snap(normVal * root.range)
                root.dragValue = v
                root.moved(v)
                PanelActivity.touch()
            }

            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    root.dragging = false
                    root.dragValue = 0
                    root.resetRequested()
                    PanelActivity.touch()
                    return
                }
                root.dragValue = root.value
                root.dragging = true
                setFromY(mouse.y)
            }
            onPositionChanged: mouse => {
                if (pressed && (mouse.buttons & Qt.LeftButton))
                    setFromY(mouse.y)
            }
            onReleased: root.dragging = false
            onCanceled: root.dragging = false
            onDoubleClicked: {
                root.dragging = false
                root.dragValue = 0
                root.resetRequested()
                PanelActivity.touch()
            }
            onWheel: wheel => {
                const delta = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0)
                if (delta !== 0) {
                    const next = root.snap(root.value + delta)
                    root.moved(next)
                    PanelActivity.touch()
                }
                wheel.accepted = true
            }
        }
    }

    // Bottom frequency label
    Text {
        id: freqLabel
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.label
        color: root.dragging ? mt.accentYellow : mt.pInkSub
        font.family: mt.monoFontFamily
        font.pixelSize: 11
        font.weight: Font.Bold
    }
}
