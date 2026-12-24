import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The EOX tab of Edit Desktop's shelf (EditTray.qml): Echoes Of XMMS audio
// player settings in the same loose EditPickKey style as EditClipBoard.qml.
//
//   EOX             Enabled / Disabled                 SettingsService "eox.enabled"
//   MIME TYPES      Register all / Restore previous    EoxService.registerMimeTypes() / restoreMimeTypes()
//   ON FILE OPEN    Append & play / Replace & play /   SettingsService "eox.openMode"
//                   Enqueue
//   SNAP DISTANCE   Magnetic snap distance (6..60 px)  SettingsService "eox.snapDistance"
//   SNAP ALIGNMENT  Opposite-axis overlap (10%..90%)   SettingsService "eox.snapAlignment"
//   YT-DLP          Opt-in URL streaming via yt-dlp    SettingsService "eox.ytdlpEnabled"
//   YT-DLP RETRIES  Max stream open retries (0..15)    SettingsService "eox.ytdlpRetries"
//   RETRY DELAY     Base delay between retries (s)     SettingsService "eox.ytdlpRetryDelay"
//   RETRY JITTER    Max random float jitter (s)        SettingsService "eox.ytdlpRetryJitter"
//   PREVENT SLEEP   Inhibit suspend while playing      SettingsService "eox.inhibitSleep"
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    readonly property var openModeOptions: [
        { id: "append_play",  label: "Append & play",  icon: "play_stream" },
        { id: "replace_play", label: "Replace & play", icon: "play" },
        { id: "enqueue",      label: "Enqueue",        icon: "playlist" }
    ]

    property bool enableHover: false
    property string mimeHover: ""
    property string openModeHover: ""
    property bool snapDistHover: false
    property bool snapAlignHover: false
    property bool ytdlpHover: false
    property bool ytdlpRetriesHover: false
    property bool ytdlpRetryDelayHover: false
    property bool ytdlpRetryJitterHover: false
    property bool sleepInhibitHover: false

    function labelFor(options, id) {
        for (const o of options) {
            if (o.id === id)
                return o.label
        }
        return ""
    }

    onVisibleChanged: {
        if (visible) {
            EoxService.refreshMimeStatus()
            EoxService.checkYtdlp()
        }
    }

    Flow {
        id: groups
        x: 6
        width: root.width - 12
        y: Math.max(0, Math.round((root.height - groups.height) / 2))
        spacing: 26

        // 1. Enable / Disable EOX
        Column {
            spacing: 9

            EditPickHead {
                title: "EOX"
                value: root.enableHover
                    ? (EoxService.enabled ? "Disable & restore MIME" : "Enable Echoes Of XMMS")
                    : (EoxService.enabled ? "Enabled" : "Disabled")
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "music_note"
                    on: EoxService.enabled
                    onPicked: EoxService.setEnabled(!EoxService.enabled)
                    onHoveredChanged: root.enableHover = hovered
                }
            }
        }

        // 2. Audio & Playlist MIME Registration / Restore (only when EOX is enabled)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "MIME TYPES"
                value: {
                    if (root.mimeHover === "register") {
                        return EoxService.mimeRegistered
                            ? "Click to restore previous"
                            : ("Register all " + EoxService.mimeTotal + " audio & M3U types")
                    }
                    if (root.mimeHover === "restore")
                        return "Restore previous MIME defaults"
                    if (EoxService.mimeBusy)
                        return "Updating\u2026"
                    if (EoxService.mimeRegistered)
                        return "Registered (" + EoxService.mimeCount + " types)"
                    if (EoxService.mimePartial)
                        return "Partial (" + EoxService.mimeCount + "/" + EoxService.mimeTotal + ")"
                    return "System defaults"
                }
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "music_library"
                    on: EoxService.mimeRegistered
                    onPicked: {
                        if (EoxService.mimeBusy)
                            return
                        if (EoxService.mimeRegistered)
                            EoxService.restoreMimeTypes()
                        else
                            EoxService.registerMimeTypes()
                    }
                    onHoveredChanged: {
                        if (hovered)
                            root.mimeHover = "register"
                        else if (root.mimeHover === "register")
                            root.mimeHover = ""
                    }
                }

                EditPickKey {
                    visible: EoxService.mimeRegistered || EoxService.mimePartial || EoxService.mimeHasBackup
                    icon: "undo_left"
                    on: false
                    onPicked: {
                        if (!EoxService.mimeBusy)
                            EoxService.restoreMimeTypes()
                    }
                    onHoveredChanged: {
                        if (hovered)
                            root.mimeHover = "restore"
                        else if (root.mimeHover === "restore")
                            root.mimeHover = ""
                    }
                }
            }
        }

        // 3. File-manager open behavior (only when EOX is enabled)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "ON FILE OPEN"
                value: root.labelFor(root.openModeOptions,
                    root.openModeHover !== "" ? root.openModeHover : EoxService.openMode)
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.openModeOptions

                    EditPickKey {
                        required property var modelData
                        icon: modelData.icon
                        on: EoxService.openMode === modelData.id
                        onPicked: EoxService.setOpenMode(modelData.id)
                        onHoveredChanged: {
                            if (hovered)
                                root.openModeHover = modelData.id
                            else if (root.openModeHover === modelData.id)
                                root.openModeHover = ""
                        }
                    }
                }
            }
        }

        // 4. Magnetic snap distance on snap axis (6..60 px, +/- 2 px)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "SNAP DISTANCE"
                value: EoxService.snapDistance + " px"
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "remove"
                    onPicked: EoxService.setSnapDistance(EoxService.snapDistance - 2)
                    onHoveredChanged: root.snapDistHover = hovered
                }

                EditPickKey {
                    icon: "add"
                    onPicked: EoxService.setSnapDistance(EoxService.snapDistance + 2)
                    onHoveredChanged: root.snapDistHover = hovered
                }
            }
        }

        // 5. Opposite-axis alignment overlap required before snap triggers (10%..90%)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "SNAP ALIGNMENT"
                value: root.snapAlignHover
                    ? (EoxService.snapAlignment + "% overlap (10\u201390%)")
                    : (EoxService.snapAlignment + "%")
            }

            Item {
                id: alignSlider
                width: 176
                height: 34

                readonly property real minVal: 10
                readonly property real maxVal: 90
                readonly property real frac: Math.max(0, Math.min(1, (EoxService.snapAlignment - minVal) / (maxVal - minVal)))

                function setFromX(mx) {
                    const pad = 12
                    const span = Math.max(1, alignSlider.width - pad * 2)
                    const t = Math.max(0, Math.min(1, (mx - pad) / span))
                    const raw = alignSlider.minVal + t * (alignSlider.maxVal - alignSlider.minVal)
                    EoxService.setSnapAlignment(Math.round(raw))
                }

                Pill {
                    anchors.fill: parent
                    cornerRadius: 11
                    ringWidth: 3
                    shadowDy: 3
                    fillColor: alignArea.containsMouse ? root.mt.pSurfaceHover : root.mt.pSurface

                    // Recessed track
                    Rectangle {
                        id: track
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 24
                        height: 8
                        radius: root.mt.edgy ? 0 : 4
                        color: root.mt.pSurfaceDivider

                        // Mint -> Cyan active fill
                        Rectangle {
                            width: Math.max(6, Math.round(track.width * alignSlider.frac))
                            height: parent.height
                            radius: parent.radius
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: root.mt.accentMint }
                                GradientStop { position: 1.0; color: root.mt.accentCyan }
                            }
                        }
                    }

                    // Thumb handle
                    Rectangle {
                        x: Math.round(12 + (alignSlider.width - 24) * alignSlider.frac - width / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12
                        height: 18
                        radius: root.mt.edgy ? 0 : 4
                        color: root.mt.accentCyan
                        border.width: 2
                        border.color: root.mt.colBorder
                    }
                }

                MouseArea {
                    id: alignArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: root.snapAlignHover = containsMouse
                    onPressed: mouse => alignSlider.setFromX(mouse.x)
                    onPositionChanged: mouse => {
                        if (pressed)
                            alignSlider.setFromX(mouse.x)
                    }
                    onWheel: wheel => {
                        const step = wheel.angleDelta.y > 0 ? 5 : -5
                        EoxService.setSnapAlignment(EoxService.snapAlignment + step)
                    }
                }
            }
        }

        // 6. Opt-in yt-dlp remote audio/playlist streaming (+ADD -> +URL)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "YT-DLP"
                value: {
                    if (root.ytdlpHover) {
                        return EoxService.ytdlpEnabled
                            ? "Disable +URL streaming"
                            : "Download yt-dlp & enable +URL streaming"
                    }
                    if (EoxService.ytdlpInstalling)
                        return "Installing yt-dlp\u2026"
                    if (!EoxService.ytdlpEnabled)
                        return "Off"
                    if (EoxService.ytdlpAvailable)
                        return EoxService.ytdlpVersion !== "" ? ("Enabled \u00b7 " + EoxService.ytdlpVersion) : "Enabled"
                    return "yt-dlp not found"
                }
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "link"
                    on: EoxService.ytdlpEnabled
                    onPicked: {
                        if (!EoxService.ytdlpInstalling)
                            EoxService.setYtdlpEnabled(!EoxService.ytdlpEnabled)
                    }
                    onHoveredChanged: root.ytdlpHover = hovered
                }
            }
        }

        // 7. Max yt-dlp stream retries (0..15, default 5; visible when YT-DLP is enabled)
        Column {
            visible: EoxService.enabled && EoxService.ytdlpEnabled
            spacing: 9

            EditPickHead {
                title: "YT-DLP RETRIES"
                value: root.ytdlpRetriesHover
                    ? (EoxService.ytdlpRetries === 0 ? "No automatic retries" : ("Retry up to " + EoxService.ytdlpRetries + " times"))
                    : String(EoxService.ytdlpRetries)
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "remove"
                    onPicked: EoxService.setYtdlpRetries(EoxService.ytdlpRetries - 1)
                    onHoveredChanged: root.ytdlpRetriesHover = hovered
                }

                EditPickKey {
                    icon: "add"
                    onPicked: EoxService.setYtdlpRetries(EoxService.ytdlpRetries + 1)
                    onHoveredChanged: root.ytdlpRetriesHover = hovered
                }
            }
        }

        // 7b. Base retry delay (0.5..30.0s, default 2.0s; visible when YT-DLP is enabled)
        Column {
            visible: EoxService.enabled && EoxService.ytdlpEnabled
            spacing: 9

            EditPickHead {
                title: "RETRY DELAY"
                value: root.ytdlpRetryDelayHover
                    ? ("Wait " + EoxService.ytdlpRetryDelay.toFixed(1) + "s base before each retry")
                    : (EoxService.ytdlpRetryDelay.toFixed(1) + "s")
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "remove"
                    onPicked: EoxService.setYtdlpRetryDelay(EoxService.ytdlpRetryDelay - 0.5)
                    onHoveredChanged: root.ytdlpRetryDelayHover = hovered
                }

                EditPickKey {
                    icon: "add"
                    onPicked: EoxService.setYtdlpRetryDelay(EoxService.ytdlpRetryDelay + 0.5)
                    onHoveredChanged: root.ytdlpRetryDelayHover = hovered
                }
            }
        }

        // 7c. Random retry jitter (0.0..15.0s, default 2.0s; visible when YT-DLP is enabled)
        Column {
            visible: EoxService.enabled && EoxService.ytdlpEnabled
            spacing: 9

            EditPickHead {
                title: "RETRY JITTER"
                value: root.ytdlpRetryJitterHover
                    ? (EoxService.ytdlpRetryJitter <= 0
                        ? "No random jitter"
                        : ("Add random 0.0\u2013" + EoxService.ytdlpRetryJitter.toFixed(1) + "s float delay"))
                    : ("+0\u2013" + EoxService.ytdlpRetryJitter.toFixed(1) + "s")
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "remove"
                    onPicked: EoxService.setYtdlpRetryJitter(EoxService.ytdlpRetryJitter - 0.5)
                    onHoveredChanged: root.ytdlpRetryJitterHover = hovered
                }

                EditPickKey {
                    icon: "add"
                    onPicked: EoxService.setYtdlpRetryJitter(EoxService.ytdlpRetryJitter + 0.5)
                    onHoveredChanged: root.ytdlpRetryJitterHover = hovered
                }
            }
        }

        // 8. Prevent system sleep/suspend while playing (screensaver & screen blanking still run)
        Column {
            visible: EoxService.enabled
            spacing: 9

            EditPickHead {
                title: "PREVENT SLEEP"
                value: {
                    if (root.sleepInhibitHover) {
                        return EoxService.inhibitSleep
                            ? "Allow system sleep during playback"
                            : "Block system sleep while playing (screen still blanks)"
                    }
                    if (!EoxService.inhibitSleep)
                        return "Off"
                    return EoxService.sleepInhibited ? "Active (playing)" : "While playing"
                }
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "coffee"
                    on: EoxService.inhibitSleep
                    onPicked: EoxService.setInhibitSleep(!EoxService.inhibitSleep)
                    onHoveredChanged: root.sleepInhibitHover = hovered
                }
            }
        }
    }
}
