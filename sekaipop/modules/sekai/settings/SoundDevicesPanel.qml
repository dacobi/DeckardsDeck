import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Detailed PipeWire/PulseAudio input & output device manager hosted inside
// Settings -> Hyprland -> Sound.
//
// - Lists all available hardware outputs & inputs (GNOME-style card ports with
//   friendly names and monitor/product tags, plus standalone/virtual sinks).
// - Active default devices bind straight to live PipeWire audio (60 FPS
//   lockstep with OSDPopup and keyboard volume keys, zero Repeater teardown).
// - Inactive-profile ports activate in 1 click (switching card profile + port
//   + default).
// - Live microphone VU meter uses a 28-segment GPU-native bar with peak hold.
Column {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property bool edgy: mt.settingsEdgy

    property bool active: false

    spacing: 16

    Binding {
        target: AudioService
        property: "active"
        value: root.active
    }

    function stateColor(stateStr) {
        const s = String(stateStr || "").toUpperCase()
        if (s === "RUNNING")
            return mt.accentMint
        if (s === "IDLE")
            return mt.accentCyan
        return mt.pInkSub
    }

    function channelLabel(ch, surround) {
        switch (String(ch || "").toLowerCase()) {
            case "front-left":   return surround ? "Front L" : "Test L"
            case "front-right":  return surround ? "Front R" : "Test R"
            case "front-center": return "Center"
            case "side-left":    return "Side L"
            case "side-right":   return "Side R"
            case "rear-left":    return "Rear L"
            case "rear-right":   return "Rear R"
            case "rear-center":  return "Rear C"
            case "lfe":          return "Sub (LFE)"
            case "mono":         return "Mono"
            default:             return String(ch || "Test")
        }
    }

    function channelIcon(ch) {
        return String(ch || "").toLowerCase() === "lfe" ? "speaker" : "hearing"
    }

    // ===== header bar =====
    Item {
        width: parent.width
        height: 40

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                size: 20
                name: "speaker_group"
                weight: mt.settingsIconWeight
                color: root.edgy ? mt.accentCyan : mt.pInk
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.edgy ? "AUDIO DEVICES" : "Audio devices"
                color: mt.pInk
                font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                font.pixelSize: root.edgy ? 15 : 17
                font.weight: Font.ExtraBold
                font.letterSpacing: root.edgy ? 1.5 : 0
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 22
                width: countsText.implicitWidth + 14
                radius: root.edgy ? 2 : 11
                color: root.edgy
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.12)
                    : mt.pSurfaceDivider
                border.width: 1
                border.color: root.edgy
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.45)
                    : mt.pLine

                Text {
                    id: countsText
                    anchors.centerIn: parent
                    text: AudioService.sinksModel.count + " OUT · " + AudioService.sourcesModel.count + " IN"
                    color: root.edgy ? mt.accentCyan : mt.pInkSub
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            SettingChip {
                icon: AudioService.showUnplugged ? "visibility" : "visibility_off"
                label: "Unplugged"
                capH: 34
                fontSize: 13
                selected: AudioService.showUnplugged
                onClicked: AudioService.toggleShowUnplugged()
            }

            SettingChip {
                icon: "refresh"
                label: AudioService.loading ? "Scanning" : "Refresh"
                capH: 34
                fontSize: 13
                selected: AudioService.loading
                onClicked: AudioService.refresh()
            }
        }
    }

    // ===== output devices =====
    Text {
        width: parent.width
        text: root.edgy ? "OUTPUT DEVICES" : "Output devices"
        color: root.edgy ? mt.accentCyan : mt.pInkSub
        font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
        font.pixelSize: root.edgy ? 12 : 14
        font.weight: Font.Bold
        font.letterSpacing: root.edgy ? 1.6 : 0
    }

    Rectangle {
        visible: AudioService.sinksModel.count === 0
        width: parent.width
        height: 54
        radius: root.edgy ? mt.settingsRadiusInner : 12
        color: root.edgy ? mt.hudSurface : mt.pSurfaceDivider
        border.width: 1
        border.color: root.edgy ? mt.accentFrame : mt.pLine

        Text {
            anchors.centerIn: parent
            text: AudioService.loading
                ? "Scanning PipeWire audio outputs..."
                : "No audio output devices detected"
            color: mt.pInkSub
            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
            font.pixelSize: 13
        }
    }

    Repeater {
        model: AudioService.sinksModel

        delegate: Rectangle {
            id: sinkCard

            required property string key
            required property string deviceId
            required property string label
            required property string icon
            required property bool online
            required property bool active
            required property bool unplugged
            required property int volume
            required property bool muted
            required property string nodeState
            required property string spec
            required property string cardId
            required property string portName
            required property string activePort
            required property string activeProfile
            required property string switchProfile
            required property bool isEasyEffects

            readonly property bool isLiveDefault: sinkCard.online
                && sinkCard.deviceId !== ""
                && AudioService.liveSinkReady
                && sinkCard.deviceId === AudioService.liveSinkName
            readonly property bool isDefault: sinkCard.isLiveDefault || sinkCard.active
            readonly property int shownVolume: sinkCard.isLiveDefault ? AudioService.liveSinkVolume : sinkCard.volume
            readonly property bool shownMuted: sinkCard.isLiveDefault ? AudioService.liveSinkMuted : sinkCard.muted
            readonly property bool isTestingThis: sinkCard.deviceId !== "" && AudioService.testingSinkId === sinkCard.deviceId
            readonly property var profilesList: AudioService.profilesByKey[sinkCard.key] || []
            readonly property var channelsList: {
                const c = AudioService.channelsByKey[sinkCard.key]
                return (Array.isArray(c) && c.length > 0) ? c : ["front-left", "front-right"]
            }
            readonly property bool isSurround: sinkCard.channelsList.length > 2

            width: root.width
            height: sinkBody.implicitHeight + (sinkCard.online ? 28 : 22)
            radius: root.edgy ? mt.settingsRadiusInner : 14
            opacity: sinkCard.unplugged ? 0.68 : 1.0
            color: root.edgy
                ? Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, sinkCard.online ? 0.92 : 0.72)
                : mt.pSurface
            border.width: sinkCard.isDefault ? 2 : 1
            border.color: sinkCard.isDefault
                ? (root.edgy ? mt.accentCyan : mt.pLine)
                : (root.edgy
                    ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, sinkCard.online ? 0.65 : 0.42)
                    : mt.pSurfaceDivider)

            // Left accent rail
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 2
                width: 4
                radius: root.edgy ? 1 : 2
                color: sinkCard.isDefault
                    ? mt.accentCyan
                    : (sinkCard.online
                        ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.5)
                        : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.25))
            }

            Column {
                id: sinkBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 18
                anchors.rightMargin: 14
                anchors.topMargin: sinkCard.online ? 14 : 11
                spacing: 12

                // Row 1: Default/Use button, icon + friendly name, tags, state badge
                Item {
                    width: parent.width
                    height: Math.max(defaultSinkChip.height, sinkMetaCol.implicitHeight)

                    SettingChip {
                        id: defaultSinkChip
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        icon: sinkCard.isDefault ? "check_circle" : "radio_button_unchecked"
                        label: sinkCard.isDefault ? "Default" : "Use"
                        capH: 34
                        fontSize: 13
                        selected: sinkCard.isDefault
                        onClicked: AudioService.activateDevice(
                            "sink", sinkCard.cardId, sinkCard.switchProfile, sinkCard.portName, sinkCard.deviceId)
                    }

                    MaterialIcon {
                        id: sinkTypeIcon
                        anchors.left: defaultSinkChip.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        size: 20
                        name: sinkCard.icon || "speaker"
                        weight: mt.settingsIconWeight
                        color: sinkCard.isDefault
                            ? mt.accentCyan
                            : (sinkCard.online ? mt.pInk : mt.pInkSub)
                    }

                    Column {
                        id: sinkMetaCol
                        anchors.left: sinkTypeIcon.right
                        anchors.leftMargin: 10
                        anchors.right: sinkStateRow.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Row {
                            width: parent.width
                            spacing: 8

                            Text {
                                width: Math.min(implicitWidth,
                                    parent.width
                                    - (eqTag.visible ? eqTag.width + 8 : 0)
                                    - (unpluggedSinkTag.visible ? unpluggedSinkTag.width + 8 : 0))
                                elide: Text.ElideRight
                                text: sinkCard.label
                                color: sinkCard.online ? mt.pInk : mt.pInkSub
                                font.family: mt.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                            }

                            Rectangle {
                                id: eqTag
                                visible: sinkCard.isEasyEffects
                                anchors.verticalCenter: parent.verticalCenter
                                width: eqTagText.implicitWidth + 10
                                height: 18
                                radius: 2
                                color: Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.16)
                                border.width: 1
                                border.color: mt.accentYellow

                                Text {
                                    id: eqTagText
                                    anchors.centerIn: parent
                                    text: "EQ"
                                    color: mt.accentYellow
                                    font.family: mt.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }

                            Rectangle {
                                id: unpluggedSinkTag
                                visible: sinkCard.unplugged
                                anchors.verticalCenter: parent.verticalCenter
                                width: unpluggedSinkText.implicitWidth + 10
                                height: 18
                                radius: 2
                                color: Qt.rgba(mt.pInkSub.r, mt.pInkSub.g, mt.pInkSub.b, 0.14)
                                border.width: 1
                                border.color: mt.pInkSub

                                Text {
                                    id: unpluggedSinkText
                                    anchors.centerIn: parent
                                    text: "UNPLUGGED"
                                    color: mt.pInkSub
                                    font.family: mt.monoFontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: sinkCard.online
                                ? (sinkCard.spec || "Online")
                                : "Available on alternate card profile · click Use to activate"
                            color: mt.pInkSub
                            font.family: mt.monoFontFamily
                            font.pixelSize: 11
                        }
                    }

                    Row {
                        id: sinkStateRow
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Rectangle {
                            visible: sinkCard.online && sinkCard.shownVolume > 100
                            anchors.verticalCenter: parent.verticalCenter
                            width: boostLabel.implicitWidth + 10
                            height: 20
                            radius: root.edgy ? 2 : 10
                            color: Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.15)
                            border.width: 1
                            border.color: mt.accentYellow

                            Text {
                                id: boostLabel
                                anchors.centerIn: parent
                                text: "BOOST"
                                color: mt.accentYellow
                                font.family: mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: sinkStateText.implicitWidth + 12
                            height: 20
                            radius: root.edgy ? 2 : 10
                            color: Qt.rgba(root.stateColor(sinkCard.nodeState).r,
                                           root.stateColor(sinkCard.nodeState).g,
                                           root.stateColor(sinkCard.nodeState).b, 0.14)
                            border.width: 1
                            border.color: root.stateColor(sinkCard.nodeState)

                            Text {
                                id: sinkStateText
                                anchors.centerIn: parent
                                text: sinkCard.online ? sinkCard.nodeState : "STANDBY"
                                color: root.stateColor(sinkCard.nodeState)
                                font.family: mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }
                    }
                }

                // Online-only controls (Volume slider, Card Profile, Channel Tests)
                Column {
                    visible: sinkCard.online
                    width: parent.width
                    spacing: 12

                    // Row 2: Mute button + Volume slider (0-150%)
                    Item {
                        width: parent.width
                        height: 72

                        Rectangle {
                            id: sinkMuteBtn
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 44
                            radius: root.edgy ? mt.settingsRadiusInner : 12
                            color: sinkCard.shownMuted
                                ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.18)
                                : (sinkMuteArea.containsMouse
                                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                                    : mt.hudSurface)
                            border.width: 1.5
                            border.color: sinkCard.shownMuted
                                ? mt.accentYellow
                                : (sinkMuteArea.containsMouse ? mt.accentCyan : mt.accentFrame)

                            MaterialIcon {
                                anchors.centerIn: parent
                                size: 22
                                name: sinkCard.shownMuted ? "volume_off" : "volume_up"
                                weight: mt.settingsIconWeight
                                color: sinkCard.shownMuted ? mt.accentYellow : mt.accentCyan
                            }

                            MouseArea {
                                id: sinkMuteArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AudioService.toggleMute(
                                    "sink", sinkCard.key, sinkCard.deviceId, sinkCard.shownMuted)
                            }
                        }

                        SettingSlider {
                            anchors.left: sinkMuteBtn.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            label: sinkCard.shownMuted ? "Volume (Muted)" : "Volume"
                            from: 0
                            to: 150
                            step: 1
                            suffix: "%"
                            value: sinkCard.shownVolume
                            onDraggingChanged: {
                                if (dragging)
                                    AudioService.beginDrag("sink", sinkCard.key, sinkCard.deviceId)
                                else
                                    AudioService.endDrag("sink", sinkCard.key)
                            }
                            onMoved: v => AudioService.setVolume("sink", sinkCard.key, sinkCard.deviceId, v)
                        }
                    }

                    // Row 3a: Card profile picker (when multiple profiles exist for this port)
                    Column {
                        visible: sinkCard.profilesList.length > 1
                        width: parent.width
                        spacing: 6

                        Text {
                            text: root.edgy ? "AUDIO PROFILE" : "Audio profile"
                            color: mt.pInkSub
                            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: root.edgy ? 1.2 : 0
                        }

                        Flow {
                            width: parent.width
                            spacing: 8

                            Repeater {
                                model: sinkCard.profilesList

                                delegate: SettingChip {
                                    required property var modelData
                                    label: modelData.label || modelData.name
                                    capH: 32
                                    fontSize: 13
                                    selected: modelData.name === sinkCard.activeProfile
                                    onClicked: AudioService.setCardProfile(
                                        sinkCard.cardId, modelData.name, sinkCard.portName, sinkCard.isDefault)
                                }
                            }
                        }
                    }

                    // Row 3b: Dynamic per-channel output tests (Stereo / 5.1 / 7.1) + Test All sweep
                    Column {
                        width: parent.width
                        spacing: 6

                        Text {
                            text: root.edgy
                                ? (sinkCard.isSurround
                                    ? ("TEST SPEAKERS (" + sinkCard.channelsList.length + "CH)")
                                    : "TEST OUTPUT")
                                : (sinkCard.isSurround
                                    ? ("Test speakers (" + sinkCard.channelsList.length + "ch)")
                                    : "Test output")
                            color: mt.pInkSub
                            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: root.edgy ? 1.2 : 0
                        }

                        Flow {
                            width: parent.width
                            spacing: 8

                            Repeater {
                                model: sinkCard.channelsList

                                delegate: SettingChip {
                                    required property string modelData
                                    icon: root.channelIcon(modelData)
                                    label: root.channelLabel(modelData, sinkCard.isSurround)
                                    capH: 32
                                    fontSize: 13
                                    selected: sinkCard.isTestingThis && AudioService.testingChannel === modelData
                                    onClicked: AudioService.testOutput(sinkCard.deviceId, modelData)
                                }
                            }

                            SettingChip {
                                icon: (sinkCard.isTestingThis && AudioService.testingSweep) ? "stop" : "surround_sound"
                                label: (sinkCard.isTestingThis && AudioService.testingSweep) ? "Stop" : "Test All"
                                capH: 32
                                fontSize: 13
                                selected: sinkCard.isTestingThis && AudioService.testingSweep
                                onClicked: AudioService.testOutput(sinkCard.deviceId, "sweep")
                            }
                        }
                    }
                }
            }
        }
    }

    // ===== input devices =====
    Text {
        width: parent.width
        text: root.edgy ? "INPUT DEVICES" : "Input devices"
        color: root.edgy ? mt.accentCyan : mt.pInkSub
        font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
        font.pixelSize: root.edgy ? 12 : 14
        font.weight: Font.Bold
        font.letterSpacing: root.edgy ? 1.6 : 0
    }

    Rectangle {
        visible: AudioService.sourcesModel.count === 0
        width: parent.width
        height: 54
        radius: root.edgy ? mt.settingsRadiusInner : 12
        color: root.edgy ? mt.hudSurface : mt.pSurfaceDivider
        border.width: 1
        border.color: root.edgy ? mt.accentFrame : mt.pLine

        Text {
            anchors.centerIn: parent
            text: AudioService.loading
                ? "Scanning PipeWire audio inputs..."
                : "No microphone or audio input devices detected"
            color: mt.pInkSub
            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
            font.pixelSize: 13
        }
    }

    Repeater {
        model: AudioService.sourcesModel

        delegate: Rectangle {
            id: srcCard

            required property string key
            required property string deviceId
            required property string label
            required property string icon
            required property bool online
            required property bool active
            required property bool unplugged
            required property int volume
            required property bool muted
            required property string nodeState
            required property string spec
            required property string cardId
            required property string portName
            required property string activePort
            required property string activeProfile
            required property string switchProfile
            required property bool isEasyEffects

            readonly property bool isLiveDefault: srcCard.online
                && srcCard.deviceId !== ""
                && AudioService.liveSourceReady
                && srcCard.deviceId === AudioService.liveSourceName
            readonly property bool isDefault: srcCard.isLiveDefault || srcCard.active
            readonly property int shownVolume: srcCard.isLiveDefault ? AudioService.liveSourceVolume : srcCard.volume
            readonly property bool shownMuted: srcCard.isLiveDefault ? AudioService.liveSourceMuted : srcCard.muted
            readonly property bool isMetering: srcCard.deviceId !== "" && AudioService.micMeterSourceId === srcCard.deviceId
            readonly property bool isLoopTesting: srcCard.deviceId !== "" && AudioService.micTestSourceId === srcCard.deviceId

            // Fast peak-hold tracker for the 28-segment GPU VU bar
            property int liveLevel: srcCard.isMetering ? AudioService.micLevel : 0
            property int peakLevel: 0
            onLiveLevelChanged: {
                if (liveLevel > peakLevel)
                    peakLevel = liveLevel
            }
            onIsMeteringChanged: {
                if (!isMetering)
                    peakLevel = 0
            }

            Timer {
                interval: 65
                repeat: true
                running: srcCard.isMetering && srcCard.peakLevel > 0
                onTriggered: {
                    if (srcCard.peakLevel > srcCard.liveLevel)
                        srcCard.peakLevel = Math.max(srcCard.liveLevel, srcCard.peakLevel - 3)
                }
            }

            width: root.width
            height: srcBody.implicitHeight + (srcCard.online ? 28 : 22)
            radius: root.edgy ? mt.settingsRadiusInner : 14
            opacity: srcCard.unplugged ? 0.68 : 1.0
            color: root.edgy
                ? Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, srcCard.online ? 0.92 : 0.72)
                : mt.pSurface
            border.width: srcCard.isDefault ? 2 : 1
            border.color: srcCard.isDefault
                ? (root.edgy ? mt.accentCyan : mt.pLine)
                : (root.edgy
                    ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, srcCard.online ? 0.65 : 0.42)
                    : mt.pSurfaceDivider)

            // Left accent rail
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 2
                width: 4
                radius: root.edgy ? 1 : 2
                color: srcCard.isDefault
                    ? mt.accentCyan
                    : (srcCard.online
                        ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.5)
                        : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.25))
            }

            Column {
                id: srcBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 18
                anchors.rightMargin: 14
                anchors.topMargin: srcCard.online ? 14 : 11
                spacing: 12

                // Row 1: Default/Use button, icon + friendly name, state badge
                Item {
                    width: parent.width
                    height: Math.max(defaultSrcChip.height, srcMetaCol.implicitHeight)

                    SettingChip {
                        id: defaultSrcChip
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        icon: srcCard.isDefault ? "check_circle" : "radio_button_unchecked"
                        label: srcCard.isDefault ? "Default" : "Use"
                        capH: 34
                        fontSize: 13
                        selected: srcCard.isDefault
                        onClicked: AudioService.activateDevice(
                            "source", srcCard.cardId, srcCard.switchProfile, srcCard.portName, srcCard.deviceId)
                    }

                    MaterialIcon {
                        id: srcTypeIcon
                        anchors.left: defaultSrcChip.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        size: 20
                        name: srcCard.icon || "mic"
                        weight: mt.settingsIconWeight
                        color: srcCard.isDefault
                            ? mt.accentCyan
                            : (srcCard.online ? mt.pInk : mt.pInkSub)
                    }

                    Column {
                        id: srcMetaCol
                        anchors.left: srcTypeIcon.right
                        anchors.leftMargin: 10
                        anchors.right: srcStatePill.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Row {
                            width: parent.width
                            spacing: 8

                            Text {
                                width: Math.min(implicitWidth,
                                    parent.width - (unpluggedSrcTag.visible ? unpluggedSrcTag.width + 8 : 0))
                                elide: Text.ElideRight
                                text: srcCard.label
                                color: srcCard.online ? mt.pInk : mt.pInkSub
                                font.family: mt.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                            }

                            Rectangle {
                                id: unpluggedSrcTag
                                visible: srcCard.unplugged
                                anchors.verticalCenter: parent.verticalCenter
                                width: unpluggedSrcText.implicitWidth + 10
                                height: 18
                                radius: 2
                                color: Qt.rgba(mt.pInkSub.r, mt.pInkSub.g, mt.pInkSub.b, 0.14)
                                border.width: 1
                                border.color: mt.pInkSub

                                Text {
                                    id: unpluggedSrcText
                                    anchors.centerIn: parent
                                    text: "UNPLUGGED"
                                    color: mt.pInkSub
                                    font.family: mt.monoFontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: srcCard.online
                                ? (srcCard.spec || "Online")
                                : "Available on alternate card profile · click Use to activate"
                            color: mt.pInkSub
                            font.family: mt.monoFontFamily
                            font.pixelSize: 11
                        }
                    }

                    Rectangle {
                        id: srcStatePill
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: srcStateText.implicitWidth + 12
                        height: 20
                        radius: root.edgy ? 2 : 10
                        color: Qt.rgba(root.stateColor(srcCard.nodeState).r,
                                       root.stateColor(srcCard.nodeState).g,
                                       root.stateColor(srcCard.nodeState).b, 0.14)
                        border.width: 1
                        border.color: root.stateColor(srcCard.nodeState)

                        Text {
                            id: srcStateText
                            anchors.centerIn: parent
                            text: srcCard.online ? srcCard.nodeState : "STANDBY"
                            color: root.stateColor(srcCard.nodeState)
                            font.family: mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }
                }

                // Online-only controls (Input gain slider, Live GPU VU meter, 3s Rec/Play)
                Column {
                    visible: srcCard.online
                    width: parent.width
                    spacing: 12

                    // Row 2: Mute button + Input Gain slider (0-150%)
                    Item {
                        width: parent.width
                        height: 72

                        Rectangle {
                            id: srcMuteBtn
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 44
                            radius: root.edgy ? mt.settingsRadiusInner : 12
                            color: srcCard.shownMuted
                                ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.18)
                                : (srcMuteArea.containsMouse
                                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                                    : mt.hudSurface)
                            border.width: 1.5
                            border.color: srcCard.shownMuted
                                ? mt.accentYellow
                                : (srcMuteArea.containsMouse ? mt.accentCyan : mt.accentFrame)

                            MaterialIcon {
                                anchors.centerIn: parent
                                size: 22
                                name: srcCard.shownMuted ? "mic_off" : "mic"
                                weight: mt.settingsIconWeight
                                color: srcCard.shownMuted ? mt.accentYellow : mt.accentCyan
                            }

                            MouseArea {
                                id: srcMuteArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AudioService.toggleMute(
                                    "source", srcCard.key, srcCard.deviceId, srcCard.shownMuted)
                            }
                        }

                        SettingSlider {
                            anchors.left: srcMuteBtn.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            label: srcCard.shownMuted ? "Input gain (Muted)" : "Input gain"
                            from: 0
                            to: 150
                            step: 1
                            suffix: "%"
                            value: srcCard.shownVolume
                            onDraggingChanged: {
                                if (dragging)
                                    AudioService.beginDrag("source", srcCard.key, srcCard.deviceId)
                                else
                                    AudioService.endDrag("source", srcCard.key)
                            }
                            onMoved: v => AudioService.setVolume("source", srcCard.key, srcCard.deviceId, v)
                        }
                    }

                    // Row 3: Live VU meter & 3-second Rec/Play test controls
                    Flow {
                        width: parent.width
                        spacing: 8

                        SettingChip {
                            icon: "graphic_eq"
                            label: srcCard.isMetering ? "Stop meter" : "Live meter"
                            capH: 32
                            fontSize: 13
                            selected: srcCard.isMetering
                            onClicked: AudioService.toggleMicMeter(srcCard.deviceId)
                        }

                        SettingChip {
                            icon: srcCard.isLoopTesting
                                ? (AudioService.micTestPhase === "playing" ? "volume_up" : "fiber_manual_record")
                                : "mic"
                            label: srcCard.isLoopTesting
                                ? (AudioService.micTestPhase === "playing" ? "Playing..." : "Recording...")
                                : "Rec & Play (3s)"
                            capH: 32
                            fontSize: 13
                            selected: srcCard.isLoopTesting
                            onClicked: AudioService.startMicTest(srcCard.deviceId)
                        }
                    }

                    // GPU-native 28-segment live VU meter with peak hold (zero Canvas overhead)
                    Item {
                        visible: srcCard.isMetering
                        width: parent.width
                        height: 24

                        Rectangle {
                            id: vuTrack
                            anchors.left: parent.left
                            anchors.right: vuReadout.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            height: 18
                            radius: root.edgy ? mt.settingsRadiusInner : 9
                            color: mt.hudSurface
                            border.width: 1
                            border.color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)

                            Row {
                                id: vuRow
                                anchors.fill: parent
                                anchors.margins: 3
                                spacing: 3

                                readonly property int segCount: 28
                                readonly property real segW: Math.max(2, (width - (segCount - 1) * spacing) / segCount)
                                readonly property int litCount: Math.round((srcCard.liveLevel / 100.0) * segCount)
                                readonly property int peakIdx: srcCard.peakLevel > 0
                                    ? Math.min(segCount - 1, Math.max(0, Math.round((srcCard.peakLevel / 100.0) * segCount) - 1))
                                    : -1

                                Repeater {
                                    model: vuRow.segCount

                                    delegate: Rectangle {
                                        required property int index
                                        readonly property real frac: (index + 1) / vuRow.segCount
                                        readonly property bool isLit: index < vuRow.litCount
                                        readonly property bool isPeak: index === vuRow.peakIdx && srcCard.peakLevel > 2

                                        width: vuRow.segW
                                        height: vuRow.height
                                        radius: root.edgy ? 1 : 3
                                        color: isPeak
                                            ? mt.accentYellow
                                            : (isLit
                                                ? (frac > 0.80 ? mt.accentYellow
                                                    : (frac > 0.55 ? mt.accentMint : mt.accentCyan))
                                                : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.22))
                                    }
                                }
                            }
                        }

                        Text {
                            id: vuReadout
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            horizontalAlignment: Text.AlignRight
                            text: srcCard.liveLevel + "%"
                            color: srcCard.liveLevel > 80 ? mt.accentYellow : mt.accentCyan
                            font.family: mt.monoFontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                        }
                    }
                }
            }
        }
    }
}
