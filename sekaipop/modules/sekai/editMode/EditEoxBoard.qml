import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The EOX tab of Edit Desktop's shelf (EditTray.qml): Echoes Of XMMS audio
// player settings in the same loose EditPickKey style as EditClipBoard.qml.
//
//   EOX           Enabled / Disabled                 SettingsService "eox.enabled"
//   MIME TYPES    Register all / Restore previous    EoxService.registerMimeTypes() / restoreMimeTypes()
//   ON FILE OPEN  Append & play / Replace & play /   SettingsService "eox.openMode"
//                 Enqueue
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

    function labelFor(options, id) {
        for (const o of options) {
            if (o.id === id)
                return o.label
        }
        return ""
    }

    onVisibleChanged: {
        if (visible)
            EoxService.refreshMimeStatus()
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
    }
}
