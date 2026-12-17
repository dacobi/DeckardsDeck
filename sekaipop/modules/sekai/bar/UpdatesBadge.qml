import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Pending package updates bar pill. Pure UI: Bar.qml feeds PackageUpdatesService's numbers.
//
//   count        how many updates are waiting
//   left click   run the update in a terminal   right click   look again
//
// Idle (0 updates while `showZero` or `loading`): compact 36px square matching
// the utility pill's colors. When updates are waiting: switches to active-workspace
// cyan, grows cleanly in layout space (42px tall, wide enough for icon + count
// centered inline like ResourceIndicator's CPU/RAM pills) with zero bouncing.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property int count: 0
    property bool nudging: false
    property bool showZero: false
    property bool busy: false
    // A look is under way that should be seen even with nothing to update:
    // the first one after start, one asked for, or an update being run.
    property bool loading: false
    // False when the module is switched off in Settings.
    property bool allowed: true
    property bool vertical: false
    property string tipText: ""
    property string barPosition: "top"

    signal clicked()
    signal refreshRequested()

    readonly property bool shown: allowed && (count > 0 || showZero || loading)

    // 0 -> 1: grows in and shrinks away smoothly instead of popping.
    property real reveal: shown ? 1 : 0
    Behavior on reveal {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    visible: reveal > 0.001
    opacity: Math.min(1, reveal * 1.5)
    scale: 0.55 + 0.45 * reveal

    // The count as last seen above zero, so the number does not turn into a
    // "0" while the badge is still shrinking away.
    property int shownCount: count
    onCountChanged: if (count > 0) shownCount = count

    readonly property bool hasUpdates: root.count > 0
    readonly property real activeSize: 42
    readonly property color activeInk: Qt.color("#07080e")
    readonly property string countText: root.shownCount > 99 ? "99+" : String(root.shownCount)

    readonly property real targetWidth: root.vertical
        ? pill.barVWidth
        : (root.hasUpdates
            ? Math.max(root.activeSize, row.implicitWidth + (pill.capsule ? 20 : 24))
            : mt.pillHeight)
    readonly property real targetHeight: root.vertical
        ? (root.hasUpdates
            ? Math.max(root.activeSize, vcol.implicitHeight + (pill.capsule ? 4 : 2 * pill.ringWidth) + 12) + mt.shadowOffset
            : mt.pillHeight + mt.shadowOffset)
        : ((root.hasUpdates && !pill.capsule ? root.activeSize : mt.pillHeight) + mt.shadowOffset)

    implicitWidth: root.targetWidth
    implicitHeight: root.targetHeight

    Behavior on implicitWidth {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on implicitHeight {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        ringWidth: 6
        capKeepsFill: root.hasUpdates   // Capsule bar: coloured only while there is news
        ringColorTop: root.hasUpdates ? mt.accentCyan : mt.hudBorder
        ringColorBottom: ringColorTop
        fillColor: root.hasUpdates ? mt.accentCyan : mt.chipFill
        pressed: area.pressed

        Behavior on fillColor {
            ColorAnimation { duration: 220 }
        }

        // Standing bar layout: icon centered above count (matches ResourceIndicator).
        Column {
            id: vcol
            visible: root.vertical
            anchors.centerIn: parent
            spacing: 1

            MaterialIcon {
                id: glyphV
                anchors.horizontalCenter: parent.horizontalCenter
                size: 18
                color: pill.capsule ? mt.capInk : (root.hasUpdates ? root.activeInk : mt.chipInk)
                name: root.busy ? "sync" : "system_update_alt"
                transformOrigin: Item.Center

                RotationAnimator on rotation {
                    running: root.busy && root.vertical
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 1000
                    onRunningChanged: if (!running) glyphV.rotation = 0
                }
            }

            Text {
                visible: root.hasUpdates
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.countText
                color: pill.capsule ? mt.capInk : root.activeInk
                font.family: mt.fontFamily
                font.pixelSize: mt.fontSizeInfo
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }

        // Flat bar layout: icon + count centered inline (matches ResourceIndicator CPU/RAM pills).
        RowLayout {
            id: row
            visible: !root.vertical
            anchors.centerIn: parent
            spacing: 5

            MaterialIcon {
                id: glyph
                Layout.alignment: Qt.AlignVCenter
                size: 18
                color: pill.capsule ? mt.capInk : (root.hasUpdates ? root.activeInk : mt.chipInk)
                name: root.busy ? "sync" : "system_update_alt"
                transformOrigin: Item.Center

                RotationAnimator on rotation {
                    running: root.busy && !root.vertical
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 1000
                    onRunningChanged: if (!running) glyph.rotation = 0
                }
            }

            Text {
                visible: root.hasUpdates
                Layout.alignment: Qt.AlignVCenter
                text: root.countText
                color: pill.capsule ? mt.capInk : root.activeInk
                font.family: mt.fontFamily
                font.pixelSize: mt.fontSizeInfo
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                root.refreshRequested()
            else
                root.clicked()
        }
    }

    BarTip {
        shown: area.containsMouse
        pressed: area.pressed
        text: root.tipText
        barPosition: root.barPosition
    }
}
