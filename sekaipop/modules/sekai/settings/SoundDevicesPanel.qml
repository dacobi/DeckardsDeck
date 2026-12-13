import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Detailed PipeWire/PulseAudio input & output device manager hosted inside
// Settings -> Hyprland -> Sound.
// Enumerates all available sinks and hardware input sources with default
// selection, per-device volume (0-150%) & mute, port and card-profile pickers,
// per-channel output testing (L / R / Tone), live microphone VU meter, and a
// 3-second record & playback loopback test.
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
                    text: AudioService.sinks.length + " OUT · " + AudioService.sources.length + " IN"
                    color: root.edgy ? mt.accentCyan : mt.pInkSub
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }
            }
        }

        SettingChip {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            icon: "refresh"
            label: AudioService.loading ? "Scanning" : "Refresh"
            capH: 34
            fontSize: 14
            selected: AudioService.loading
            onClicked: AudioService.refresh()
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
        visible: AudioService.sinks.length === 0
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
        model: AudioService.sinks

        delegate: Rectangle {
            id: sinkCard
            required property var modelData
            required property int index

            readonly property bool isDefault: !!modelData.active
            readonly property bool isTestingThis: AudioService.testingSinkId === modelData.id
            readonly property var portsList: Array.isArray(modelData.ports) ? modelData.ports : []
            readonly property var profilesList: Array.isArray(modelData.profiles) ? modelData.profiles : []

            width: root.width
            height: sinkBody.implicitHeight + 28
            radius: root.edgy ? mt.settingsRadiusInner : 14
            color: root.edgy
                ? Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, 0.92)
                : mt.pSurface
            border.width: isDefault ? 2 : 1
            border.color: isDefault
                ? (root.edgy ? mt.accentCyan : mt.pLine)
                : (root.edgy ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.65) : mt.pSurfaceDivider)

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
                    : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.4)
            }

            Column {
                id: sinkBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 18
                anchors.rightMargin: 14
                anchors.topMargin: 14
                spacing: 12

                // Row 1: Default button, name, [EQ] badge, state & spec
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
                        onClicked: AudioService.setDefaultSink(sinkCard.modelData.id)
                    }

                    Column {
                        id: sinkMetaCol
                        anchors.left: defaultSinkChip.right
                        anchors.leftMargin: 12
                        anchors.right: sinkStateRow.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Row {
                            width: parent.width
                            spacing: 8

                            Text {
                                width: Math.min(implicitWidth, parent.width - (eqTag.visible ? eqTag.width + 8 : 0))
                                elide: Text.ElideRight
                                text: sinkCard.modelData.label || sinkCard.modelData.id
                                color: mt.pInk
                                font.family: mt.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                            }

                            Rectangle {
                                id: eqTag
                                visible: !!sinkCard.modelData.isEasyEffects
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
                        }

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: sinkCard.modelData.spec || ""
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
                            visible: Number(sinkCard.modelData.volume) > 100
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
                            color: Qt.rgba(root.stateColor(sinkCard.modelData.state).r,
                                           root.stateColor(sinkCard.modelData.state).g,
                                           root.stateColor(sinkCard.modelData.state).b, 0.14)
                            border.width: 1
                            border.color: root.stateColor(sinkCard.modelData.state)

                            Text {
                                id: sinkStateText
                                anchors.centerIn: parent
                                text: String(sinkCard.modelData.state || "IDLE").toUpperCase()
                                color: root.stateColor(sinkCard.modelData.state)
                                font.family: mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }
                    }
                }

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
                        color: sinkCard.modelData.muted
                            ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.18)
                            : (sinkMuteArea.containsMouse
                                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                                : mt.hudSurface)
                        border.width: 1.5
                        border.color: sinkCard.modelData.muted
                            ? mt.accentYellow
                            : (sinkMuteArea.containsMouse ? mt.accentCyan : mt.accentFrame)

                        MaterialIcon {
                            anchors.centerIn: parent
                            size: 22
                            name: sinkCard.modelData.muted ? "volume_off" : "volume_up"
                            weight: mt.settingsIconWeight
                            color: sinkCard.modelData.muted ? mt.accentYellow : mt.accentCyan
                        }

                        MouseArea {
                            id: sinkMuteArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AudioService.toggleMute("sink", sinkCard.modelData.id, !!sinkCard.modelData.muted)
                        }
                    }

                    SettingSlider {
                        anchors.left: sinkMuteBtn.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        label: sinkCard.modelData.muted ? "Volume (Muted)" : "Volume"
                        from: 0
                        to: 150
                        step: 1
                        suffix: "%"
                        value: Number(sinkCard.modelData.volume) || 0
                        onDraggingChanged: {
                            if (dragging)
                                AudioService.beginDrag("sink", sinkCard.modelData.id)
                            else
                                AudioService.endDrag("sink", sinkCard.modelData.id)
                        }
                        onMoved: v => AudioService.setVolume("sink", sinkCard.modelData.id, v)
                    }
                }

                // Row 3a: Port picker (when multiple ports exist)
                Column {
                    visible: sinkCard.portsList.length > 1
                    width: parent.width
                    spacing: 6

                    Text {
                        text: root.edgy ? "PORT" : "Port"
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
                            model: sinkCard.portsList

                            delegate: SettingChip {
                                required property var modelData
                                label: modelData.label || modelData.name
                                capH: 32
                                fontSize: 13
                                selected: modelData.name === sinkCard.modelData.activePort
                                onClicked: AudioService.setPort("sink", sinkCard.modelData.id, modelData.name)
                            }
                        }
                    }
                }

                // Row 3b: Card profile picker (when parent card has >1 profile)
                Column {
                    visible: sinkCard.profilesList.length > 1
                    width: parent.width
                    spacing: 6

                    Text {
                        text: root.edgy ? "CARD PROFILE" : "Card profile"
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
                                selected: modelData.name === sinkCard.modelData.activeProfile
                                onClicked: AudioService.setCardProfile(sinkCard.modelData.cardId, modelData.name)
                            }
                        }
                    }
                }

                // Row 3c: Per-channel output test buttons
                Row {
                    width: parent.width
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.edgy ? "TEST OUTPUT" : "Test output"
                        color: mt.pInkSub
                        font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: root.edgy ? 1.2 : 0
                    }

                    SettingChip {
                        icon: "hearing"
                        label: "Test L"
                        capH: 32
                        fontSize: 13
                        selected: sinkCard.isTestingThis && AudioService.testingChannel === "left"
                        onClicked: AudioService.testOutput(sinkCard.modelData.id, "left")
                    }

                    SettingChip {
                        icon: "hearing"
                        label: "Test R"
                        capH: 32
                        fontSize: 13
                        selected: sinkCard.isTestingThis && AudioService.testingChannel === "right"
                        onClicked: AudioService.testOutput(sinkCard.modelData.id, "right")
                    }

                    SettingChip {
                        icon: "music_note"
                        label: "Test"
                        capH: 32
                        fontSize: 13
                        selected: sinkCard.isTestingThis && AudioService.testingChannel === "tone"
                        onClicked: AudioService.testOutput(sinkCard.modelData.id, "tone")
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
        visible: AudioService.sources.length === 0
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
        model: AudioService.sources

        delegate: Rectangle {
            id: srcCard
            required property var modelData
            required property int index

            readonly property bool isDefault: !!modelData.active
            readonly property bool isMetering: AudioService.micMeterSourceId === modelData.id
            readonly property bool isLoopTesting: AudioService.micTestSourceId === modelData.id
            readonly property var portsList: Array.isArray(modelData.ports) ? modelData.ports : []

            width: root.width
            height: srcBody.implicitHeight + 28
            radius: root.edgy ? mt.settingsRadiusInner : 14
            color: root.edgy
                ? Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, 0.92)
                : mt.pSurface
            border.width: isDefault ? 2 : 1
            border.color: isDefault
                ? (root.edgy ? mt.accentCyan : mt.pLine)
                : (root.edgy ? Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.65) : mt.pSurfaceDivider)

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
                    : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.4)
            }

            Column {
                id: srcBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 18
                anchors.rightMargin: 14
                anchors.topMargin: 14
                spacing: 12

                // Row 1: Default button, name, state & spec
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
                        onClicked: AudioService.setDefaultSource(srcCard.modelData.id)
                    }

                    Column {
                        id: srcMetaCol
                        anchors.left: defaultSrcChip.right
                        anchors.leftMargin: 12
                        anchors.right: srcStatePill.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: srcCard.modelData.label || srcCard.modelData.id
                            color: mt.pInk
                            font.family: mt.fontFamily
                            font.pixelSize: 16
                            font.weight: Font.ExtraBold
                            font.styleName: mt.fontStyleBold
                        }

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: srcCard.modelData.spec || ""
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
                        color: Qt.rgba(root.stateColor(srcCard.modelData.state).r,
                                       root.stateColor(srcCard.modelData.state).g,
                                       root.stateColor(srcCard.modelData.state).b, 0.14)
                        border.width: 1
                        border.color: root.stateColor(srcCard.modelData.state)

                        Text {
                            id: srcStateText
                            anchors.centerIn: parent
                            text: String(srcCard.modelData.state || "IDLE").toUpperCase()
                            color: root.stateColor(srcCard.modelData.state)
                            font.family: mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }
                }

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
                        color: srcCard.modelData.muted
                            ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.18)
                            : (srcMuteArea.containsMouse
                                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                                : mt.hudSurface)
                        border.width: 1.5
                        border.color: srcCard.modelData.muted
                            ? mt.accentYellow
                            : (srcMuteArea.containsMouse ? mt.accentCyan : mt.accentFrame)

                        MaterialIcon {
                            anchors.centerIn: parent
                            size: 22
                            name: srcCard.modelData.muted ? "mic_off" : "mic"
                            weight: mt.settingsIconWeight
                            color: srcCard.modelData.muted ? mt.accentYellow : mt.accentCyan
                        }

                        MouseArea {
                            id: srcMuteArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AudioService.toggleMute("source", srcCard.modelData.id, !!srcCard.modelData.muted)
                        }
                    }

                    SettingSlider {
                        anchors.left: srcMuteBtn.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        label: srcCard.modelData.muted ? "Input gain (Muted)" : "Input gain"
                        from: 0
                        to: 150
                        step: 1
                        suffix: "%"
                        value: Number(srcCard.modelData.volume) || 0
                        onDraggingChanged: {
                            if (dragging)
                                AudioService.beginDrag("source", srcCard.modelData.id)
                            else
                                AudioService.endDrag("source", srcCard.modelData.id)
                        }
                        onMoved: v => AudioService.setVolume("source", srcCard.modelData.id, v)
                    }
                }

                // Row 3a: Port picker (when multiple ports exist)
                Column {
                    visible: srcCard.portsList.length > 1
                    width: parent.width
                    spacing: 6

                    Text {
                        text: root.edgy ? "INPUT PORT" : "Input port"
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
                            model: srcCard.portsList

                            delegate: SettingChip {
                                required property var modelData
                                label: modelData.label || modelData.name
                                capH: 32
                                fontSize: 13
                                selected: modelData.name === srcCard.modelData.activePort
                                onClicked: AudioService.setPort("source", srcCard.modelData.id, modelData.name)
                            }
                        }
                    }
                }

                // Row 3b: Live VU meter & 3-second Rec/Play test controls
                Flow {
                    width: parent.width
                    spacing: 8

                    SettingChip {
                        icon: "graphic_eq"
                        label: srcCard.isMetering ? "Stop meter" : "Live meter"
                        capH: 32
                        fontSize: 13
                        selected: srcCard.isMetering
                        onClicked: AudioService.toggleMicMeter(srcCard.modelData.id)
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
                        onClicked: AudioService.startMicTest(srcCard.modelData.id)
                    }
                }

                // Live microphone VU level strip (lit when live meter is running)
                Item {
                    visible: srcCard.isMetering
                    width: parent.width
                    height: 22

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: vuReadout.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 16
                        radius: root.edgy ? mt.settingsRadiusInner : 8
                        color: mt.hudSurface
                        border.width: 1
                        border.color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)

                        CyberStripe {
                            anchors.fill: parent
                            anchors.margins: 2
                            mode: "stripes"
                            fillRatio: (srcCard.isMetering ? AudioService.micLevel : 0) / 100.0
                            color: AudioService.micLevel > 85 ? mt.accentYellow : mt.accentCyan
                            altColor: mt.accentMint
                            trackColor: Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.25)
                            stripeWidth: 5
                            gap: 3
                        }
                    }

                    Text {
                        id: vuReadout
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        horizontalAlignment: Text.AlignRight
                        text: (srcCard.isMetering ? AudioService.micLevel : 0) + "%"
                        color: AudioService.micLevel > 85 ? mt.accentYellow : mt.accentCyan
                        font.family: mt.monoFontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }
                }
            }
        }
    }
}
