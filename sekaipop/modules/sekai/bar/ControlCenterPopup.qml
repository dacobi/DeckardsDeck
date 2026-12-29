import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.quickPanel
import "../../common/functions/QuickTiles.js" as QT

// Horizontal Bar-anchored Control Center Popout (replaces the vertical 2.5D Phone).
// Anchors to the Bar's Wi-Fi / Bluetooth / Sound pill (`StatusPill`), popping down
// when Bar is Top, up when Bar is Bottom, right when Bar is Left, left when Bar is Right.
//
// Layout:
//   - Left: Current UserCard (`ControlUserCard.qml`) with Settings, Refresh, Edit, and
//           dedicated Cyberpunk Power toggle button.
//   - Right: Control Bay growing SIDEWAYS (`QT.packSideways`) with arrangeable toggles,
//            volume sliders, full-width Gamma/Brightness slider, inline right-click dialogs,
//            and sideways Edit Add-Column.
//   - PowerStrip: Runs along the BOTTOM when `barEdge === "top"`, and along the TOP in
//                 all other Bar positions ("bottom", "left", "right").
SekaiPopup {
    id: root

    property var quickSource: null
    property var settingsOverlay: null
    property var launcher: null
    property string clockText: "00:00"
    property string dateText: "Sun, 20 Sep"
    property bool powerOpen: false
    property bool dockOpen: false
    readonly property bool dockDecked: SettingsService.get("dock.position") === "decked"

    signal powerToggleRequested()
    signal dockToggleRequested()
    signal powerDismissRequested()
    signal dockDismissRequested()

    onDockDeckedChanged: {
        if (!dockDecked && root.dockOpen)
            root.dockDismissRequested()
    }

    // Right-click in-bay dialogs
    property bool networkDialogOpen: false
    property bool bluetoothDialogOpen: false
    property bool nightLightDialogOpen: false
    property string audioDialogKind: ""       // "" | "speaker" | "microphone"
    property string audioDialogShownKind: "speaker"

    onAudioDialogKindChanged: {
        if (audioDialogKind !== "")
            audioDialogShownKind = audioDialogKind
    }

    function closeSubPanels() {
        root.networkDialogOpen = false
        root.bluetoothDialogOpen = false
        root.nightLightDialogOpen = false
        root.audioDialogKind = ""
    }

    onOpenChanged: {
        if (!root.open) {
            root.closeSubPanels()
            if (root.quickSource && root.quickSource.editing)
                root.quickSource.editing = false
        } else if (root.quickSource && root.parentWindow) {
            root.quickSource.targetScreen = root.parentWindow.screen
        }
    }

    onKeyed: event => {
        if (root.powerOpen) {
            const strip = root.barEdge === "top" ? bottomPowerStrip : topPowerStrip
            if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                strip.move(-1)
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                strip.move(1)
                event.accepted = true
                return
            }
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && strip.currentIndex >= 0) {
                strip.trigger(strip.currentIndex)
                event.accepted = true
                return
            }
        }
    }

    readonly property var tiles: root.quickSource ? root.quickSource.tiles : QT.defaultTiles
    readonly property bool editing: root.quickSource ? root.quickSource.editing : false
    readonly property var sideLayout: QT.packSideways(root.tiles, QT.sideMaxHeight)
    readonly property var unplacedTiles: QT.catalog.filter(id => !root.tiles.some(t => t.id === id))
    readonly property real pad: 14
    readonly property real userCardW: 340
    readonly property real bayH: 360
    readonly property real editColW: (root.editing && root.unplacedTiles.length > 0) ? 186 : 0
    readonly property real rightBayW: Math.max(270, root.sideLayout.width + 24) + (root.editColW > 0 ? root.editColW + 12 : 0)
    readonly property real mainRowW: root.userCardW + 14 + root.rightBayW
    readonly property bool anyStripOpen: root.powerOpen || (root.dockDecked && root.dockOpen)
    readonly property real stripH: root.anyStripOpen ? (82 + 10) : 0

    // Keep transparent PopupWindow surface non-shrinking while open so removing
    // tiles in Edit Mode never triggers Wayland xdg_popup resize/flash glitches.
    latchSurfaceSize: true
    contentWidth: root.mainRowW + root.pad * 2
    contentHeight: root.bayH + root.stripH + root.pad * 2

    // Refresh Hyprland + Quickshell (matches original Refresh button)
    Process {
        id: refreshHyprland
        command: ["hyprctl", "reload"]
        onExited: Quickshell.reload(true)
    }

    // ===== Tile Metadata & State Helpers =====
    function tileName(id) {
        switch (id) {
        case "network": return root.quickSource && root.quickSource.networkKind === "ethernet" ? "Ethernet" : "Wi-Fi"
        case "bluetooth": return "Bluetooth"
        case "keepAwake": return "Keep Awake"
        case "microphone": return "Microphone"
        case "speaker": return "Speaker"
        case "notifications": return "Notifications"
        case "nightLight": return "Night Light"
        case "gameMode": return "Game Mode"
        case "darkMode": return "Dark Mode"
        case "easyEffects": return "Equalizer"
        case "warp": return "WARP"
        case "screenSnip": return "Screen Snip"
        case "colorPicker": return "Color Picker"
        case "keyboard": return "Keyboard"
        case "powerProfile": return "Power Profile"
        case "musicRecognition": return "Song ID"
        case "antiFlashbang": return "Anti-Flash"
        }
        return id
    }

    function tileOn(id) {
        const s = root.quickSource
        if (!s) return false
        switch (id) {
        case "network": return s.networkOn
        case "bluetooth": return s.bluetoothOn
        case "keepAwake": return s.keepAwakeOn
        case "microphone": return s.microphoneOn
        case "speaker": return s.speakerOn
        case "notifications": return s.notificationsOn
        case "nightLight": return s.nightLightOn
        case "gameMode": return s.gameModeOn
        case "darkMode": return ThemeService.dark
        case "easyEffects": return s.easyEffectsOn
        case "warp": return s.warpOn || s.warpConnecting
        case "keyboard": return s.keyboardOn
        case "powerProfile": return s.powerProfileName === "performance"
        case "musicRecognition": return s.musicListening
        case "antiFlashbang": return s.antiFlashbangOn
        }
        return false
    }

    function tileSubtitle(id) {
        const s = root.quickSource
        if (!s) return ""
        switch (id) {
        case "network": return s.networkDetail
        case "bluetooth": return s.bluetoothDetail
        case "keepAwake": return s.keepAwakeOn ? "ON" : "OFF"
        case "microphone": return s.microphoneOn ? "ON" : "Muted"
        case "speaker": return s.speakerOn ? "ON" : "Muted"
        case "notifications": return s.notificationsOn ? "ON" : "Muted"
        case "nightLight": return s.nightLightOn ? s.nightLightTemperature + "K"
                                                 : (s.nightLightAuto ? "AUTO" : "OFF")
        case "gameMode": return s.gameModeOn ? "ON" : "OFF"
        case "darkMode": return ThemeService.dark ? (ThemeService.darker ? "Darker" : "Dark") : "Light"
        case "easyEffects": return s.easyEffectsOn ? "ON" : "OFF"
        case "warp": return !s.warpInstalled ? "Not installed"
                            : (s.warpConnecting ? "Connecting…" : (s.warpOn ? "ON" : "OFF"))
        case "screenSnip": return "Tap"
        case "colorPicker": return "Tap"
        case "keyboard": return s.keyboardOn ? "ON" : "OFF"
        case "powerProfile": return s.powerProfileName === "saver" ? "Saver"
                                    : (s.powerProfileName === "performance" ? "Performance" : "Balanced")
        case "musicRecognition": return s.musicListening ? "Listening…" : "Tap"
        case "antiFlashbang": return s.antiFlashbangLevel === 1 ? "Weak"
                                     : (s.antiFlashbangLevel === 2 ? "Strong" : "OFF")
        }
        return ""
    }

    function tileIcon(id) {
        const s = root.quickSource
        if (!s) return "circle"
        switch (id) {
        case "network":
            return s.networkKind === "ethernet" ? "settings_ethernet"
                                                : (s.networkOn ? "wifi" : "wifi_off")
        case "bluetooth":
            return !s.bluetoothOn ? "bluetooth_disabled"
                                  : (s.bluetoothDevice !== "" ? "bluetooth_connected" : "bluetooth")
        case "keepAwake": return "emoji_food_beverage"
        case "microphone": return s.microphoneOn ? "mic" : "mic_off"
        case "speaker": return s.speakerOn ? "volume_up" : "volume_off"
        case "notifications": return s.notificationsOn ? "notifications_active" : "notifications_off"
        case "nightLight": return "bedtime"
        case "gameMode": return "gamepad"
        case "darkMode": return ThemeService.dark ? (ThemeService.darker ? "bedtime" : "dark_mode") : "light_mode"
        case "easyEffects": return "graphic_eq"
        case "warp": return "vpn_lock"
        case "screenSnip": return "screenshot_region"
        case "colorPicker": return "colorize"
        case "keyboard": return "keyboard"
        case "powerProfile": return s.powerProfileName === "saver" ? "energy_savings_leaf"
                                    : (s.powerProfileName === "performance" ? "speed" : "balance")
        case "musicRecognition": return "music_cast"
        case "antiFlashbang": return "flash_off"
        }
        return ""
    }

    function tileFilled(id) {
        return (id === "nightLight" || id === "gameMode"
                || id === "easyEffects" || id === "warp" || id === "keyboard"
                || id === "musicRecognition" || id === "antiFlashbang") && root.tileOn(id)
    }

    function handleTileClick(id) {
        const s = root.quickSource
        if (!s) return
        switch (id) {
        case "network": s.toggleNetwork(); break
        case "bluetooth": s.toggleBluetooth(); break
        case "keepAwake": s.toggleKeepAwake(); break
        case "microphone": s.toggleMicrophone(); break
        case "speaker": s.toggleSpeaker(); break
        case "notifications": s.toggleNotifications(); break
        case "nightLight": s.toggleNightLight(); break
        case "gameMode": s.toggleGameMode(); break
        case "darkMode": s.toggleDarkMode(); break
        case "easyEffects": s.toggleEasyEffects(); break
        case "warp": s.toggleWarp(); break
        case "keyboard": s.toggleKeyboard(); break
        case "powerProfile": s.cyclePowerProfile(); break
        case "musicRecognition": s.toggleMusicRecognition(); break
        case "antiFlashbang": s.toggleAntiFlashbang(); break
        case "screenSnip":
        case "colorPicker":
            root.closeRequested()
            s.runTileAction(id)
            break
        }
    }

    function handleTileRightClick(id) {
        const s = root.quickSource
        if (!s) return
        if (id === "network" && s.networkKind !== "ethernet") {
            root.closeSubPanels()
            root.networkDialogOpen = true
            s.scanWifi(false, false)
        } else if (id === "bluetooth") {
            root.closeSubPanels()
            root.bluetoothDialogOpen = true
            s.scanBluetooth(false)
        } else if (id === "nightLight") {
            root.closeSubPanels()
            root.nightLightDialogOpen = true
        } else if (id === "speaker" || id === "microphone") {
            root.closeSubPanels()
            root.audioDialogKind = id
            s.scanAudioDevices(false)
        }
    }

    // ===== Root Horizontal + Position-Aware PowerStrip / DockStrip Stack =====
    Column {
        x: root.pad
        y: root.pad
        width: root.mainRowW
        spacing: root.anyStripOpen ? 10 : 0

        // PowerStrip at TOP for Bottom, Left, and Right Bar positions
        PowerStrip {
            id: topPowerStrip
            width: parent.width
            open: root.powerOpen && root.barEdge !== "top"
            onDismissRequested: root.powerDismissRequested()
            onPowerOffRequested: if (root.quickSource) root.quickSource.powerOff()
            onRebootRequested: if (root.quickSource) root.quickSource.reboot()
            onLogoutRequested: if (root.quickSource) root.quickSource.logout()
            onSwitchUserRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.switchUser()
            }
            onLockRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.lock()
            }
            onSleepRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.sleep()
            }
            onHibernateRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.hibernate()
            }
            onFirmwareRequested: if (root.quickSource) root.quickSource.firmwareReboot()
            onSystemMonitorRequested: if (root.quickSource) root.quickSource.openSystemMonitor()
        }

        // Decked DockStrip at TOP for Bottom, Left, and Right Bar positions
        DockStrip {
            id: topDockStrip
            width: parent.width
            open: root.dockDecked && root.dockOpen && root.barEdge !== "top"
            launcher: root.launcher
            targetScreen: root.parentWindow ? root.parentWindow.screen : null
            onDismissRequested: root.dockDismissRequested()
            onClosePopupRequested: root.closeRequested()
        }

        // Main Horizontal Row: UserCard (left) + Sideways Control Bay (right)
        Row {
            id: mainRow
            spacing: 14
            height: root.bayH

            ControlUserCard {
                id: userCard
                width: root.userCardW
                height: root.bayH
                clockText: root.clockText
                dateText: root.dateText
                userName: root.quickSource ? root.quickSource.userName : "user"
                hostName: root.quickSource ? root.quickSource.hostName : "deck"
                downloadBps: root.quickSource ? root.quickSource.downloadBps : 0
                uploadBps: root.quickSource ? root.quickSource.uploadBps : 0
                editing: root.editing
                powerOpen: root.powerOpen
                dockDecked: root.dockDecked
                dockOpen: root.dockOpen
                screenName: root.parentWindow && root.parentWindow.screen ? root.parentWindow.screen.name : ""

                onSettingsRequested: {
                    const scr = root.parentWindow ? root.parentWindow.screen : null
                    const targetOverlay = root.settingsOverlay
                    root.closeRequested()
                    if (targetOverlay)
                        Qt.callLater(() => targetOverlay.openSettings(scr))
                }
                onRefreshRequested: {
                    root.closeRequested()
                    refreshHyprland.running = true
                }
                onEditToggled: {
                    root.closeSubPanels()
                    if (root.quickSource)
                        root.quickSource.toggleEditing()
                }
                onPowerToggled: {
                    root.closeSubPanels()
                    root.powerToggleRequested()
                }
                onDockToggled: {
                    root.closeSubPanels()
                    root.dockToggleRequested()
                }
            }

            // Right Sideways-Growing Control Bay
            Item {
                id: rightBay
                width: root.rightBayW
                height: root.bayH

                CyberBox {
                    anchors.fill: parent
                    cutTR: 12
                    cutBL: 12
                    fillColor: Qt.rgba(0, 0, 0, 0.24)
                    borderColor: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.45)
                    borderWidth: 1.5
                }

                CyberStripe {
                    anchors.fill: parent
                    anchors.margins: 6
                    mode: "grid"
                    color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.08)
                    gap: 16
                }

                // Sideways-packed tile grid (grows left -> right with tight per-column widths)
                Item {
                    id: tilesArea
                    x: 12
                    y: 10
                    width: Math.max(246, root.sideLayout.width)
                    height: QT.sideMaxHeight

                    Repeater {
                        model: QT.catalog

                        delegate: Item {
                            id: tile
                            required property string modelData

                            readonly property int pos: {
                                const t = root.tiles
                                for (let i = 0; i < t.length; i++) {
                                    if (t[i].id === tile.modelData)
                                        return i
                                }
                                return -1
                            }
                            readonly property bool placed: pos >= 0
                            readonly property var slot: pos >= 0 ? root.sideLayout.slots[pos] : undefined
                            readonly property string sizeName: placed ? root.tiles[pos].size : "small"
                            readonly property bool big: sizeName !== "small"
                            readonly property bool sliderMode: QT.isSlider(modelData) && big

                            x: slot ? slot.x : 0
                            y: slot ? slot.y : 0
                            width: slot ? slot.w : 74
                            height: sliderMode ? slider.implicitHeight : toggle.implicitHeight
                            visible: placed
                            opacity: placed ? 1 : 0

                            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            VolumeSlider {
                                id: slider
                                flatShadow: true
                                visible: tile.sliderMode
                                sliderWidth: tile.width
                                enabled: !root.editing
                                label: root.tileName(tile.modelData)
                                icon: root.tileIcon(tile.modelData)
                                muted: !root.tileOn(tile.modelData)
                                value: root.quickSource
                                    ? (tile.modelData === "microphone" ? root.quickSource.microphoneVolume : root.quickSource.speakerVolume)
                                    : 0
                                onIconClicked: root.handleTileClick(tile.modelData)
                                onMoved: val => {
                                    if (!root.quickSource) return
                                    if (tile.modelData === "microphone")
                                        root.quickSource.setMicrophoneVolume(val)
                                    else
                                        root.quickSource.setSpeakerVolume(val)
                                }
                                onRightClicked: root.handleTileRightClick(tile.modelData)
                            }

                            QuickToggle {
                                id: toggle
                                flatShadow: true
                                visible: !tile.sliderMode
                                kind: tile.big ? "wide" : "round"
                                wideWidth: tile.width
                                enabled: !root.editing
                                on: root.tileOn(tile.modelData)
                                icon: root.tileIcon(tile.modelData)
                                iconFilled: root.tileFilled(tile.modelData)
                                label: root.tileName(tile.modelData)
                                subtitle: root.tileSubtitle(tile.modelData)
                                onClicked: root.handleTileClick(tile.modelData)
                                onRightClicked: root.handleTileRightClick(tile.modelData)
                            }

                            // Edit mode controls (remove / resize) overlaid on placed tiles
                            Item {
                                anchors.fill: parent
                                visible: root.editing && tile.placed
                                z: 10

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        if (root.quickSource)
                                            root.quickSource.resizeTile(tile.pos)
                                    }
                                }

                                CyberBox {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    width: 22; height: 22; cutTR: 4; cutBL: 4
                                    fillColor: root.mt.accentFrame
                                    borderColor: root.mt.accentYellow; borderWidth: 1

                                    MaterialIcon { anchors.centerIn: parent; name: "close"; size: 13; color: "#ffffff" }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.quickSource) root.quickSource.removeTile(tile.pos)
                                    }
                                }
                            }
                        }
                    }
                }

                // Gamma + Brightness slider spanning full width along bottom of the tile columns
                GammaBrightnessSlider {
                    x: 12
                    y: root.bayH - height - 4
                    sliderWidth: tilesArea.width
                    gammaWidth: Math.min(180, Math.round(tilesArea.width * 0.34))
                    gamma: root.quickSource ? root.quickSource.gamma : 100
                    gammaMin: root.quickSource ? root.quickSource.gammaMin : 10
                    brightness: root.quickSource ? root.quickSource.brightness : 100
                    onGammaMoved: val => { if (root.quickSource) root.quickSource.setGamma(val) }
                    onBrightnessMoved: val => { if (root.quickSource) root.quickSource.setBrightness(val) }
                }

                // Edit mode: sideways Add-Buttons column on the far right
                Item {
                    visible: root.editColW > 0
                    x: tilesArea.x + tilesArea.width + 12
                    y: 10
                    width: root.editColW
                    height: root.bayH - 20

                    CyberBox {
                        anchors.fill: parent
                        cutTR: 10; cutBL: 8
                        fillColor: Qt.rgba(0.03, 0.05, 0.09, 0.78)
                        borderColor: root.mt.accentYellow
                        borderWidth: 1.5
                    }

                    Text {
                        id: addHdr
                        x: 10; y: 8
                        text: "// ADD TILES"
                        color: root.mt.accentYellow
                        font.family: root.mt.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Black
                        font.letterSpacing: 1.0
                    }

                    ListView {
                        x: 8
                        y: 28
                        width: parent.width - 16
                        height: parent.height - 36
                        clip: true
                        spacing: 5
                        model: root.unplacedTiles

                        delegate: Item {
                            id: addRow
                            required property string modelData
                            width: ListView.view.width
                            height: 34

                            CyberBox {
                                anchors.fill: parent
                                cutTR: 6; cutBL: 5
                                fillColor: addMa.containsMouse
                                    ? Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.22)
                                    : Qt.rgba(1, 1, 1, 0.05)
                                borderColor: addMa.containsMouse ? root.mt.accentCyan : root.mt.hudBorder
                                borderWidth: 1
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7

                                MaterialIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: root.tileIcon(addRow.modelData)
                                    size: 16
                                    color: root.mt.accentCyan
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.tileName(addRow.modelData)
                                    color: root.mt.pInk
                                    font.family: root.mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                id: addMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.quickSource) root.quickSource.addTile(addRow.modelData)
                            }
                        }
                    }
                }
            }
        }

        // PowerStrip at BOTTOM when Bar is in Top Position
        PowerStrip {
            id: bottomPowerStrip
            width: parent.width
            open: root.powerOpen && root.barEdge === "top"
            onDismissRequested: root.powerDismissRequested()
            onPowerOffRequested: if (root.quickSource) root.quickSource.powerOff()
            onRebootRequested: if (root.quickSource) root.quickSource.reboot()
            onLogoutRequested: if (root.quickSource) root.quickSource.logout()
            onSwitchUserRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.switchUser()
            }
            onLockRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.lock()
            }
            onSleepRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.sleep()
            }
            onHibernateRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.hibernate()
            }
            onFirmwareRequested: if (root.quickSource) root.quickSource.firmwareReboot()
            onSystemMonitorRequested: if (root.quickSource) root.quickSource.openSystemMonitor()
        }

        // Decked DockStrip at BOTTOM when Bar is in Top Position
        DockStrip {
            id: bottomDockStrip
            width: parent.width
            open: root.dockDecked && root.dockOpen && root.barEdge === "top"
            launcher: root.launcher
            targetScreen: root.parentWindow ? root.parentWindow.screen : null
            onDismissRequested: root.dockDismissRequested()
            onClosePopupRequested: root.closeRequested()
        }
    }

    // ===== Inline Right-Click Dialogs Overlay =====
    Item {
        x: root.pad
        y: root.pad
        width: root.mainRowW
        height: root.bayH + root.stripH
        z: 30

        NetworkDialog {
            open: root.networkDialogOpen
            networks: root.quickSource ? root.quickSource.wifiNetworks : []
            scanning: root.quickSource ? root.quickSource.wifiScanning : false
            manualScanning: root.quickSource ? root.quickSource.wifiManualScanning : false
            connectingSsid: root.quickSource ? root.quickSource.wifiConnectingSsid : ""
            errorText: root.quickSource ? root.quickSource.wifiConnectError : ""
            onCloseRequested: root.networkDialogOpen = false
            onScanRequested: if (root.quickSource) root.quickSource.scanWifi(true, true)
            onAdvancedRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.openNetworkSettings()
            }
            onConnectRequested: (ssid, password) => { if (root.quickSource) root.quickSource.connectWifi(ssid, password) }
            onDisconnectRequested: ssid => { if (root.quickSource) root.quickSource.disconnectWifi(ssid) }
        }

        BluetoothDialog {
            open: root.bluetoothDialogOpen
            devices: root.quickSource ? root.quickSource.bluetoothDevices : []
            scanning: root.quickSource ? root.quickSource.bluetoothScanning : false
            manualScanning: root.quickSource ? root.quickSource.bluetoothManualScanning : false
            connectingAddress: root.quickSource ? root.quickSource.bluetoothConnectingAddress : ""
            errorText: root.quickSource ? root.quickSource.bluetoothConnectError : ""
            onCloseRequested: root.bluetoothDialogOpen = false
            onScanRequested: if (root.quickSource) root.quickSource.scanBluetooth(true)
            onAdvancedRequested: {
                root.closeRequested()
                if (root.quickSource) root.quickSource.openBluetoothSettings()
            }
            onConnectRequested: address => { if (root.quickSource) root.quickSource.connectBluetoothDevice(address) }
            onDisconnectRequested: address => { if (root.quickSource) root.quickSource.disconnectBluetoothDevice(address) }
        }

        VolumeMixerDialog {
            open: root.audioDialogKind !== ""
            kind: root.audioDialogShownKind === "microphone" ? "microphone" : "speaker"
            title: root.audioDialogShownKind === "microphone" ? "Microphone" : "Speaker"
            deviceCaption: root.audioDialogShownKind === "microphone" ? "Input" : "Output"
            devices: root.quickSource
                ? (root.audioDialogShownKind === "microphone" ? root.quickSource.microphoneDevices : root.quickSource.speakerDevices)
                : []
            streams: root.quickSource
                ? (root.audioDialogShownKind === "microphone" ? root.quickSource.microphoneStreams : root.quickSource.speakerStreams)
                : []
            scanning: root.quickSource ? root.quickSource.audioDevicesScanning : false
            manualScanning: root.quickSource ? root.quickSource.audioDevicesManualScanning : false
            selectingDeviceId: root.quickSource ? root.quickSource.audioDeviceSelectingId : ""
            onCloseRequested: root.audioDialogKind = ""
            onScanRequested: if (root.quickSource) root.quickSource.scanAudioDevices(true)
            onDeviceSelected: id => {
                if (!root.quickSource) return
                if (root.audioDialogShownKind === "microphone")
                    root.quickSource.setDefaultSource(id)
                else
                    root.quickSource.setDefaultSink(id)
            }
            onStreamVolumeChanged: (id, value) => {
                if (!root.quickSource) return
                root.quickSource.setStreamVolume(root.audioDialogShownKind === "microphone" ? "source-output" : "sink-input", id, value)
            }
            onStreamMuteToggled: (id, muted) => {
                if (!root.quickSource) return
                root.quickSource.setStreamMuted(root.audioDialogShownKind === "microphone" ? "source-output" : "sink-input", id, muted)
            }
            onStreamDragStarted: id => {
                if (!root.quickSource) return
                root.quickSource.beginStreamDrag(root.audioDialogShownKind === "microphone" ? "source-output" : "sink-input", id)
            }
            onStreamDragEnded: id => {
                if (!root.quickSource) return
                root.quickSource.endStreamDrag(root.audioDialogShownKind === "microphone" ? "source-output" : "sink-input", id)
            }
        }

        NightLightDialog {
            open: root.nightLightDialogOpen
            nightOn: root.quickSource ? root.quickSource.nightLightOn : false
            temperature: root.quickSource ? root.quickSource.nightLightTemperature : 4500
            autoOn: root.quickSource ? root.quickSource.nightLightAuto : false
            autoFrom: root.quickSource ? root.quickSource.nightLightAutoFrom : 20
            autoTo: root.quickSource ? root.quickSource.nightLightAutoTo : 6
            onCloseRequested: root.nightLightDialogOpen = false
            onToggleRequested: if (root.quickSource) root.quickSource.toggleNightLight()
            onTemperatureMoved: k => { if (root.quickSource) root.quickSource.setNightLightTemperature(k) }
            onAutoRequested: on => { if (root.quickSource) root.quickSource.setNightLightAuto(on) }
            onScheduleRequested: (from, to) => { if (root.quickSource) root.quickSource.setNightLightSchedule(from, to) }
        }
    }
}
