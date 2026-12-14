import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Cyberpunk 10-band Equalizer (EasyEffects) panel hosted as the second half of
// Settings -> Hyprland -> Sound.
// Led by a master Equalizer On/Off toggle that defaults to Off and cleanly
// starts/stops EasyEffects on demand. Ports every feature of the former
// handheld EQ into native Cyberpunk settings controls.
Column {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property bool edgy: mt.settingsEdgy

    property bool active: false
    property string newCurveName: ""
    property string newChainName: ""

    spacing: 16

    // ===== master EQ On/Off (first setting, defaults to Off) =====
    Row {
        width: parent.width
        spacing: 12

        SettingToggle {
            icon: "equalizer"
            label: "Equalizer"
            checked: EqualizerService.enabled
            detail: EqualizerService.enabled
                ? (EqualizerService.presetName + " · " + EqualizerService.activePreset)
                : "Off (EasyEffects stopped)"
            onToggled: EqualizerService.toggleEnabled()
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 28
            width: eqStatusText.implicitWidth + 18
            radius: root.edgy ? 2 : 14
            color: EqualizerService.enabled
                ? Qt.rgba(mt.accentMint.r, mt.accentMint.g, mt.accentMint.b, 0.14)
                : Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.14)
            border.width: 1
            border.color: EqualizerService.enabled ? mt.accentMint : mt.accentFrame

            Text {
                id: eqStatusText
                anchors.centerIn: parent
                text: EqualizerService.enabled ? "EASYEFFECTS ACTIVE" : "EASYEFFECTS OFF"
                color: EqualizerService.enabled ? mt.accentMint : mt.pInkSub
                font.family: mt.monoFontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.0
            }
        }
    }

    // ===== collapsible EQ controls (only visible when EQ is enabled) =====
    Column {
        visible: EqualizerService.enabled
        width: parent.width
        spacing: 18

        // Unsaved live preview banner
        Rectangle {
            visible: EqualizerService.pending
            width: parent.width
            height: pendingRow.implicitHeight + 20
            radius: root.edgy ? mt.settingsRadiusInner : 12
            color: Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.12)
            border.width: 1.5
            border.color: mt.accentYellow

            Flow {
                id: pendingRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10

                Text {
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    text: "UNSAVED PREVIEW — active in audio until saved or reverted"
                    color: mt.accentYellow
                    font.family: mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                SettingChip {
                    icon: "save"
                    label: "Save"
                    capH: 32
                    fontSize: 13
                    selected: true
                    onClicked: EqualizerService.save()
                }

                SettingChip {
                    icon: "undo"
                    label: "Revert"
                    capH: 32
                    fontSize: 13
                    onClicked: EqualizerService.revert()
                }
            }
        }

        // Missing lsp-plugins-lv2 DSP plugin warning banner
        Rectangle {
            visible: EqualizerService.pluginMissing
            width: parent.width
            height: pluginWarnCol.implicitHeight + 22
            radius: root.edgy ? mt.settingsRadiusInner : 12
            color: Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.14)
            border.width: 1.5
            border.color: mt.accentYellow

            Column {
                id: pluginWarnCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 8

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "LSP Equalizer plugin (lsp-plugins-lv2) is not installed — without it only Preamp gain works and the 10 EQ bands have no effect. Install with: pkexec pacman -S --needed lsp-plugins-lv2  (then toggle Equalizer Off and On)."
                    color: mt.accentYellow
                    font.family: mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                SettingChip {
                    icon: "refresh"
                    label: "Recheck plugin"
                    capH: 32
                    fontSize: 13
                    selected: true
                    onClicked: EqualizerService.refresh()
                }
            }
        }

        // Needs-manual-save warning banner
        Rectangle {
            visible: EqualizerService.needsManualSave
            width: parent.width
            height: needsCol.implicitHeight + 22
            radius: root.edgy ? mt.settingsRadiusInner : 12
            color: Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.14)
            border.width: 1.5
            border.color: mt.accentYellow

            Column {
                id: needsCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 8

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "EasyEffects preset '" + EqualizerService.activePreset + "' was not found on disk. Pick an existing chain below or create it now so EQ changes apply."
                    color: mt.accentYellow
                    font.family: mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                SettingChip {
                    icon: "add_circle"
                    label: "Create '" + EqualizerService.activePreset + "'"
                    capH: 32
                    fontSize: 13
                    selected: true
                    onClicked: EqualizerService.createActivePreset(EqualizerService.activePreset)
                }
            }
        }

        // ===== 10-band Cyberpunk EQ deck =====
        Rectangle {
            id: deckFrame
            width: parent.width
            height: deckCol.implicitHeight + 28
            radius: root.edgy ? mt.settingsRadiusInner : 14
            color: root.edgy
                ? Qt.rgba(mt.hudSurface.r, mt.hudSurface.g, mt.hudSurface.b, 0.94)
                : mt.pSurface
            border.width: 1.5
            border.color: root.edgy
                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)
                : mt.pLine

            Column {
                id: deckCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 12

                // Deck header row
                Item {
                    width: parent.width
                    height: 36

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.edgy ? "10-BAND GRAPHIC EQ" : "10-Band Graphic EQ"
                            color: root.edgy ? mt.accentCyan : mt.pInk
                            font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                            font.pixelSize: root.edgy ? 13 : 15
                            font.weight: Font.ExtraBold
                            font.letterSpacing: root.edgy ? 1.4 : 0
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 22
                            width: activeCurveText.implicitWidth + 14
                            radius: root.edgy ? 2 : 11
                            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.14)
                            border.width: 1
                            border.color: mt.accentCyan

                            Text {
                                id: activeCurveText
                                anchors.centerIn: parent
                                text: EqualizerService.presetName.toUpperCase()
                                color: mt.accentCyan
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
                            icon: "horizontal_rule"
                            label: "Flat"
                            capH: 32
                            fontSize: 13
                            onClicked: EqualizerService.applyPreset("Flat")
                        }

                        SettingChip {
                            icon: "save"
                            label: "Save"
                            capH: 32
                            fontSize: 13
                            selected: EqualizerService.pending
                            onClicked: EqualizerService.save()
                        }
                    }
                }

                // Response curve Canvas + 10 vertical EqBandSliders
                Item {
                    id: bandStage
                    width: parent.width
                    height: 220

                    Canvas {
                        id: curveCanvas
                        anchors.fill: parent
                        antialiasing: true

                        property var bandsSnapshot: EqualizerService.bands
                        onBandsSnapshotChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()

                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const vals = EqualizerService.bands || [0,0,0,0,0,0,0,0,0,0]
                            const count = vals.length
                            if (count < 2 || width <= 0 || height <= 0)
                                return

                            const padTop = 32
                            const padBottom = 32
                            const usableH = Math.max(20, height - padTop - padBottom)
                            const midY = padTop + usableH / 2
                            const cellW = width / count

                            // Subtle horizontal guide lines (+12 / 0 / -12 dB)
                            ctx.strokeStyle = Qt.rgba(mt.accentFrame.r, mt.accentFrame.g, mt.accentFrame.b, 0.28)
                            ctx.lineWidth = 1
                            ctx.beginPath()
                            ctx.moveTo(0, padTop)
                            ctx.lineTo(width, padTop)
                            ctx.moveTo(0, padTop + usableH)
                            ctx.lineTo(width, padTop + usableH)
                            ctx.stroke()

                            ctx.strokeStyle = Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.35)
                            ctx.beginPath()
                            ctx.moveTo(0, midY)
                            ctx.lineTo(width, midY)
                            ctx.stroke()

                            // Compute band anchor points
                            const pts = []
                            for (let i = 0; i < count; i++) {
                                const v = Math.max(-12, Math.min(12, Number(vals[i]) || 0))
                                const px = (i + 0.5) * cellW
                                const py = midY - (v / 12.0) * (usableH / 2)
                                pts.push({ x: px, y: py })
                            }

                            // Soft cyan fill to 0 dB center line
                            ctx.beginPath()
                            ctx.moveTo(pts[0].x, midY)
                            ctx.lineTo(pts[0].x, pts[0].y)
                            for (let i = 0; i < pts.length - 1; i++) {
                                const cx = (pts[i].x + pts[i + 1].x) / 2
                                const cy = (pts[i].y + pts[i + 1].y) / 2
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, cx, cy)
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y)
                            ctx.lineTo(pts[pts.length - 1].x, midY)
                            ctx.closePath()
                            ctx.fillStyle = Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.10)
                            ctx.fill()

                            // Glowing response curve stroke
                            ctx.beginPath()
                            ctx.moveTo(pts[0].x, pts[0].y)
                            for (let i = 0; i < pts.length - 1; i++) {
                                const cx = (pts[i].x + pts[i + 1].x) / 2
                                const cy = (pts[i].y + pts[i + 1].y) / 2
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, cx, cy)
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y)
                            ctx.strokeStyle = Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.65)
                            ctx.lineWidth = 2
                            ctx.stroke()
                        }
                    }

                    Row {
                        anchors.fill: parent
                        spacing: 0

                        Repeater {
                            model: EqualizerService.bandLabels

                            delegate: EqBandSlider {
                                required property int index
                                required property string modelData

                                width: Math.floor(bandStage.width / EqualizerService.bandLabels.length)
                                height: bandStage.height
                                label: modelData
                                range: EqualizerService.bandRange
                                value: Number(EqualizerService.bands[index]) || 0
                                onMoved: v => EqualizerService.setBand(index, v)
                                onResetRequested: EqualizerService.resetBand(index)
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: "Drag or scroll any band (±12 dB). Double-click or right-click a band to reset to 0 dB."
                    color: mt.pInkSub
                    font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                    font.pixelSize: 11
                }
            }
        }

        // ===== preamp gain =====
        Item {
            width: parent.width
            height: 72

            SettingSlider {
                anchors.left: parent.left
                anchors.right: preampResetChip.visible ? preampResetChip.left : parent.right
                anchors.rightMargin: preampResetChip.visible ? 12 : 0
                anchors.verticalCenter: parent.verticalCenter
                icon: "tune"
                label: "Preamp gain"
                from: -EqualizerService.preampRange
                to: EqualizerService.preampRange
                step: 1
                suffix: " dB"
                specialValue: 0
                specialText: "0 dB"
                value: EqualizerService.preamp
                onMoved: v => EqualizerService.setPreamp(v)
            }

            SettingChip {
                id: preampResetChip
                visible: Math.round(EqualizerService.preamp) !== 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: "0 dB"
                capH: 34
                fontSize: 13
                onClicked: EqualizerService.setPreamp(0)
            }
        }

        // ===== curve presets (built-in + custom) =====
        Column {
            width: parent.width
            spacing: 10

            Text {
                width: parent.width
                text: root.edgy ? "CURVE PRESETS" : "Curve presets"
                color: root.edgy ? mt.accentCyan : mt.pInkSub
                font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                font.pixelSize: root.edgy ? 12 : 14
                font.weight: Font.Bold
                font.letterSpacing: root.edgy ? 1.6 : 0
            }

            Flow {
                width: parent.width
                spacing: 8

                Repeater {
                    model: EqualizerService.presetNames

                    delegate: SettingChip {
                        required property string modelData
                        label: modelData
                        capH: 36
                        fontSize: 14
                        selected: EqualizerService.presetName === modelData
                        onClicked: EqualizerService.applyPreset(modelData)
                    }
                }

                Repeater {
                    model: EqualizerService.customNames

                    delegate: Row {
                        id: customCurveRow
                        required property string modelData
                        spacing: 2

                        SettingChip {
                            icon: "star"
                            label: customCurveRow.modelData
                            capH: 36
                            fontSize: 14
                            selected: EqualizerService.presetName === customCurveRow.modelData
                            onClicked: EqualizerService.applyCustom(customCurveRow.modelData)
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            radius: root.edgy ? mt.settingsRadiusInner : 14
                            color: delCurveArea.containsMouse
                                ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.22)
                                : mt.hudSurface
                            border.width: 1
                            border.color: delCurveArea.containsMouse ? mt.accentYellow : mt.accentFrame

                            MaterialIcon {
                                anchors.centerIn: parent
                                size: 16
                                name: "close"
                                color: delCurveArea.containsMouse ? mt.accentYellow : mt.pInkSub
                            }

                            MouseArea {
                                id: delCurveArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: EqualizerService.deleteCustom(customCurveRow.modelData)
                            }
                        }
                    }
                }
            }

            // Save custom curve row
            Item {
                width: parent.width
                height: Math.max(saveCurveField.height, saveCurveBtn.height)

                SettingText {
                    id: saveCurveField
                    anchors.left: parent.left
                    anchors.right: saveCurveBtn.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    label: "Save curve as"
                    sublabel: "Store current 10-band curve"
                    value: root.newCurveName
                    placeholder: "e.g. Night, Studio, Synth..."
                    clearable: false
                    onEdited: text => root.newCurveName = text
                    onSubmitted: text => {
                        const n = text.trim()
                        if (n !== "") {
                            EqualizerService.saveCustom(n)
                            root.newCurveName = ""
                            saveCurveField.reset()
                        }
                    }
                }

                SettingChip {
                    id: saveCurveBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "bookmark_add"
                    label: "Save As"
                    capH: 40
                    fontSize: 14
                    selected: root.newCurveName.trim() !== ""
                    onClicked: {
                        const n = root.newCurveName.trim()
                        if (n !== "") {
                            EqualizerService.saveCustom(n)
                            root.newCurveName = ""
                            saveCurveField.reset()
                        }
                    }
                }
            }
        }

        // ===== Auto-EQ by genre =====
        Column {
            width: parent.width
            spacing: 12

            Text {
                width: parent.width
                text: root.edgy ? "AUTO-EQ BY GENRE" : "Auto-EQ by genre"
                color: root.edgy ? mt.accentCyan : mt.pInkSub
                font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                font.pixelSize: root.edgy ? 12 : 14
                font.weight: Font.Bold
                font.letterSpacing: root.edgy ? 1.6 : 0
            }

            Flow {
                width: parent.width
                spacing: 12

                SettingToggle {
                    icon: "auto_awesome"
                    label: "Auto EQ"
                    checked: EqualizerService.autoEnabled
                    detail: EqualizerService.autoEnabled
                        ? (EqualizerService.lastfmKey !== "" ? "Following track genre" : "Needs Last.fm API key")
                        : "Off"
                    onToggled: EqualizerService.toggleAuto()
                }

                SettingAction {
                    icon: "delete_sweep"
                    label: "Clear genre cache"
                    detail: "Re-query Last.fm tags"
                    onActivated: EqualizerService.clearGenreCache()
                }
            }

            SettingText {
                width: parent.width
                label: "Last.fm API key"
                sublabel: "Used by Auto EQ for Spotify / YouTube genre lookup"
                value: EqualizerService.lastfmKey
                placeholder: "Paste your free Last.fm API key"
                clearable: true
                onSubmitted: text => EqualizerService.setLastfmKey(text)
                onCleared: EqualizerService.setLastfmKey("")
            }
        }

        // ===== EasyEffects chain preset =====
        Column {
            width: parent.width
            spacing: 10

            Item {
                width: parent.width
                height: 34

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.edgy ? "EASYEFFECTS CHAIN PRESET" : "EasyEffects chain preset"
                    color: root.edgy ? mt.accentCyan : mt.pInkSub
                    font.family: root.edgy ? mt.monoFontFamily : mt.fontFamily
                    font.pixelSize: root.edgy ? 12 : 14
                    font.weight: Font.Bold
                    font.letterSpacing: root.edgy ? 1.6 : 0
                }

                SettingChip {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "refresh"
                    label: "Refresh"
                    capH: 30
                    fontSize: 12
                    onClicked: EqualizerService.refresh()
                }
            }

            Flow {
                width: parent.width
                spacing: 8

                Repeater {
                    model: EqualizerService.availablePresets

                    delegate: Row {
                        id: eeChainRow
                        required property string modelData
                        readonly property bool isActiveChain: modelData === EqualizerService.activePreset
                        spacing: 2

                        SettingChip {
                            icon: "layers"
                            label: eeChainRow.modelData
                            capH: 36
                            fontSize: 14
                            selected: eeChainRow.isActiveChain
                            onClicked: EqualizerService.setActivePreset(eeChainRow.modelData)
                        }

                        Rectangle {
                            visible: !eeChainRow.isActiveChain
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            radius: root.edgy ? mt.settingsRadiusInner : 14
                            color: delChainArea.containsMouse
                                ? Qt.rgba(mt.accentYellow.r, mt.accentYellow.g, mt.accentYellow.b, 0.22)
                                : mt.hudSurface
                            border.width: 1
                            border.color: delChainArea.containsMouse ? mt.accentYellow : mt.accentFrame

                            MaterialIcon {
                                anchors.centerIn: parent
                                size: 16
                                name: "delete"
                                color: delChainArea.containsMouse ? mt.accentYellow : mt.pInkSub
                            }

                            MouseArea {
                                id: delChainArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: EqualizerService.deleteActiveChain(eeChainRow.modelData)
                            }
                        }
                    }
                }
            }

            // Create new EasyEffects chain preset
            Item {
                width: parent.width
                height: Math.max(newChainField.height, newChainBtn.height)

                SettingText {
                    id: newChainField
                    anchors.left: parent.left
                    anchors.right: newChainBtn.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    label: "New chain preset"
                    sublabel: "Creates a fresh EasyEffects output preset"
                    value: root.newChainName
                    placeholder: "e.g. headphones, speakers..."
                    clearable: false
                    onEdited: text => root.newChainName = text
                    onSubmitted: text => {
                        const n = text.trim()
                        if (n !== "") {
                            EqualizerService.createActivePreset(n)
                            root.newChainName = ""
                            newChainField.reset()
                        }
                    }
                }

                SettingChip {
                    id: newChainBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "add_circle"
                    label: "Create"
                    capH: 40
                    fontSize: 14
                    selected: root.newChainName.trim() !== ""
                    onClicked: {
                        const n = root.newChainName.trim()
                        if (n !== "") {
                            EqualizerService.createActivePreset(n)
                            root.newChainName = ""
                            newChainField.reset()
                        }
                    }
                }
            }
        }
    }
}
