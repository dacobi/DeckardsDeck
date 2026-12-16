import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/ClipMath.js" as CM

// The CLIP tab of Edit Desktop's shelf (EditTray.qml): built-in per-monitor
// Workspace Clip settings in the same loose EditPickKey style as EditDockBoard.qml.
//
//   CLIP            On / Off                          SettingsService "clip.visible"
//   DEFAULT CORNER  Top-Left / Top-Right /            ClipService.setDefaultCorner()
//                   Bottom-Left / Bottom-Right
//   STYLE           Float / Bar / Capsule / Clear     SettingsService "clip.style"
//   HIDING          Always shown / Auto-hide / Smart  SettingsService "clip.hideMode"
//   SHRINK          Auto-shrink & Hover to open       clip.autoShrink / clip.shrinkHoverOpen
//   WORKSPACES      Split on combined / Hide in Dock  clip.splitCombined / clip.hideFromDock
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    readonly property var cornerOptions: [
        { id: "top-left", label: "Top-Left" },
        { id: "top-right", label: "Top-Right" },
        { id: "bottom-left", label: "Bottom-Left" },
        { id: "bottom-right", label: "Bottom-Right" }
    ]

    readonly property var styleOptions: [
        { id: "float", label: "Float", icon: "crop_16_9" },
        { id: "bar", label: "Bar", icon: "dock_to_right" },
        { id: "capsule", label: "Capsule", icon: "pill" },
        { id: "transparent", label: "Clear", icon: "blur_on" }
    ]

    readonly property var hideOptions: [
        { id: "off", label: "Always shown", icon: "visibility" },
        { id: "auto", label: "Auto-hide", icon: "vertical_align_bottom" },
        { id: "smart", label: "Smart hide", icon: "auto_awesome" }
    ]

    property string cornerHover: ""
    property string styleHover: ""
    property string hideHover: ""
    property string shrinkHover: ""
    property string behaviorHover: ""

    function labelFor(options, id) {
        for (const o of options) {
            if (o.id === id)
                return o.label
        }
        return ""
    }

    // Mini screen drawing highlighting one of the four corners (matching EditPickKey geometry).
    component CornerPickKey: Item {
        id: ck
        readonly property var mt: Theme.of(QsWindow.window)
        property string cornerId: "top-right"
        property bool on: false
        signal picked()
        readonly property bool hovered: ckArea.containsMouse

        width: 52
        height: 34

        Gradient {
            id: ckFill
            GradientStop { position: 0.0; color: mt.accentMint }
            GradientStop { position: 1.0; color: mt.accentCyan }
        }

        Pill {
            anchors.fill: parent
            cornerRadius: 11
            ringWidth: 3
            shadowDy: 3
            pressed: ckArea.pressed
            fillColor: ck.hovered && !ck.on ? mt.pSurfaceHover : mt.pSurface
            fillGradient: ck.on ? ckFill : null

            Item {
                anchors.centerIn: parent
                width: 30
                height: 20

                readonly property color inkCol: ck.on ? mt.colBorder : mt.pInk
                readonly property bool isRight: ck.cornerId === "top-right" || ck.cornerId === "bottom-right"
                readonly property bool isBottom: ck.cornerId === "bottom-left" || ck.cornerId === "bottom-right"
                readonly property bool barVert: BarPositionService.vertical

                // Outer mini-monitor outline
                Rectangle {
                    anchors.fill: parent
                    radius: 4
                    color: "transparent"
                    border.width: 2
                    border.color: parent.inkCol
                    antialiasing: true
                }

                // Square Clip anchor marker in the chosen corner
                Rectangle {
                    x: parent.isRight ? parent.width - width - 3 : 3
                    y: parent.isBottom ? parent.height - height - 3 : 3
                    width: 6
                    height: 6
                    radius: 1
                    color: parent.inkCol
                }

                // Growth-direction tail showing auto-orientation relative to the Bar edge
                Rectangle {
                    readonly property bool horiz: parent.barVert
                    x: horiz
                        ? (parent.isRight ? parent.width - 3 - 6 - 2 - width : 3 + 6 + 2)
                        : (parent.isRight ? parent.width - 3 - 5 : 4)
                    y: horiz
                        ? (parent.isBottom ? parent.height - 3 - 5 : 4)
                        : (parent.isBottom ? parent.height - 3 - 6 - 2 - height : 3 + 6 + 2)
                    width: horiz ? 8 : 4
                    height: horiz ? 4 : 6
                    radius: 1
                    color: parent.inkCol
                    opacity: 0.65
                }
            }
        }

        MouseArea {
            id: ckArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: ck.picked()
        }
    }

    Flow {
        id: groups
        x: 6
        width: root.width - 12
        y: Math.max(0, Math.round((root.height - groups.height) / 2))
        spacing: 22

        // 1. Enable / Disable Clip (one per monitor)
        Column {
            spacing: 9

            EditPickHead {
                title: "CLIP"
                value: SettingsService.flag("clip.visible") ? "On · all monitors" : "Off"
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "layers"
                    on: SettingsService.flag("clip.visible")
                    onPicked: SettingsService.toggle("clip.visible")
                }
            }
        }

        // 2. Default Corner (applies auto-orientation relative to Bar edge)
        Column {
            spacing: 9

            EditPickHead {
                title: "DEFAULT CORNER"
                value: root.labelFor(root.cornerOptions,
                    root.cornerHover !== "" ? root.cornerHover : ClipService.defaultCorner)
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.cornerOptions

                    CornerPickKey {
                        required property var modelData
                        cornerId: modelData.id
                        on: ClipService.defaultCorner === modelData.id
                        onPicked: ClipService.setDefaultCorner(modelData.id, true)
                        onHoveredChanged: {
                            if (hovered)
                                root.cornerHover = modelData.id
                            else if (root.cornerHover === modelData.id)
                                root.cornerHover = ""
                        }
                    }
                }
            }
        }

        // 3. Style
        Column {
            spacing: 9

            EditPickHead {
                title: "STYLE"
                value: root.labelFor(root.styleOptions,
                    root.styleHover !== "" ? root.styleHover : SettingsService.get("clip.style"))
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.styleOptions

                    EditPickKey {
                        required property var modelData
                        icon: modelData.icon
                        on: SettingsService.get("clip.style") === modelData.id
                        onPicked: {
                            SettingsService.set("clip.style", modelData.id)
                            ClipService.applyAll({ style: modelData.id })
                        }
                        onHoveredChanged: {
                            if (hovered)
                                root.styleHover = modelData.id
                            else if (root.styleHover === modelData.id)
                                root.styleHover = ""
                        }
                    }
                }
            }
        }

        // 4. Hiding
        Column {
            spacing: 9

            EditPickHead {
                title: "HIDING"
                value: root.labelFor(root.hideOptions,
                    root.hideHover !== "" ? root.hideHover : SettingsService.get("clip.hideMode"))
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.hideOptions

                    EditPickKey {
                        required property var modelData
                        icon: modelData.icon
                        on: SettingsService.get("clip.hideMode") === modelData.id
                        onPicked: {
                            SettingsService.set("clip.hideMode", modelData.id)
                            ClipService.applyAll({ hideMode: modelData.id, reserveSpace: false })
                        }
                        onHoveredChanged: {
                            if (hovered)
                                root.hideHover = modelData.id
                            else if (root.hideHover === modelData.id)
                                root.hideHover = ""
                        }
                    }
                }
            }
        }

        // 5. Auto-shrink & Hover-to-open
        Column {
            spacing: 9

            EditPickHead {
                title: "SHRINK"
                value: root.shrinkHover !== ""
                    ? root.shrinkHover
                    : (SettingsService.flag("clip.autoShrink")
                        ? (SettingsService.flag("clip.shrinkHoverOpen") ? "Auto · hover open" : "Auto · click open")
                        : "Manual click")
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "unfold_less"
                    on: SettingsService.flag("clip.autoShrink")
                    onPicked: {
                        const next = !SettingsService.flag("clip.autoShrink")
                        SettingsService.set("clip.autoShrink", next)
                        ClipService.applyAll({ autoShrink: next })
                    }
                    onHoveredChanged: root.shrinkHover = hovered ? ("Auto-shrink · " + (SettingsService.flag("clip.autoShrink") ? "on" : "off")) : ""
                }

                EditPickKey {
                    icon: "ads_click"
                    on: SettingsService.flag("clip.shrinkHoverOpen")
                    onPicked: {
                        const next = !SettingsService.flag("clip.shrinkHoverOpen")
                        SettingsService.set("clip.shrinkHoverOpen", next)
                        ClipService.applyAll({ shrinkHoverOpen: next })
                    }
                    onHoveredChanged: root.shrinkHover = hovered ? ("Hover to open · " + (SettingsService.flag("clip.shrinkHoverOpen") ? "on" : "off")) : ""
                }
            }
        }

        // 6. Combined-workspace split & Dock handoff
        Column {
            spacing: 9

            EditPickHead {
                title: "BEHAVIOUR"
                value: root.behaviorHover !== ""
                    ? root.behaviorHover
                    : ((SettingsService.flag("clip.splitCombined") ? "Split" : "Shared")
                        + " · "
                        + (SettingsService.flag("clip.hideFromDock") ? "Dock off" : "Dock on"))
            }

            Row {
                spacing: 8

                EditPickKey {
                    icon: "view_column"
                    on: SettingsService.flag("clip.splitCombined")
                    onPicked: SettingsService.toggle("clip.splitCombined")
                    onHoveredChanged: root.behaviorHover = hovered
                        ? ("Split combined workspaces · " + (SettingsService.flag("clip.splitCombined") ? "on" : "off"))
                        : ""
                }

                EditPickKey {
                    icon: "dock_to_bottom"
                    on: SettingsService.flag("clip.hideFromDock")
                    onPicked: SettingsService.toggle("clip.hideFromDock")
                    onHoveredChanged: root.behaviorHover = hovered
                        ? ("Hide open apps from Dock · " + (SettingsService.flag("clip.hideFromDock") ? "on" : "off"))
                        : ""
                }

                EditPickKey {
                    icon: "autorenew"
                    on: SettingsService.flag("workspaces.autoRecreate")
                    onPicked: SettingsService.toggle("workspaces.autoRecreate")
                    onHoveredChanged: root.behaviorHover = hovered
                        ? ("Auto recreate on first create · " + (SettingsService.flag("workspaces.autoRecreate") ? "on" : "off"))
                        : ""
                }
            }
        }
    }
}
