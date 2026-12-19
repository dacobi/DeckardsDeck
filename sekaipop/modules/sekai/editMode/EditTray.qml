import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Edit Desktop's shelf: a long card that slides up from the bottom edge while
// the desktop shrinks into its frame above it. It replaces the old side
// drawer's ON / OFF tiles with the widgets themselves: each one is drawn as it
// really looks (EditTraySlot.qml, from the picture the widget's own window
// takes of its card, EditPreview.qml).
//
//   left of the shelf    the title and a three-line "how to" (L add / edit,
//                        R remove, drag to move), which also says which widget
//                        is being edited
//   the shelf            one slot per widget: left click adds it (or edits it,
//                        if it is on the desktop already), right click removes
//   right of the shelf   Lock all (it can only be changed here) and Done
//
// Esc stops editing the selected widget first, and leaves the mode the next
// time. Done leaves at once.
//
// It is a full-width Overlay window along the bottom edge, only while a
// monitor is being edited, and its click region is just the card itself, so
// everything beside and above it keeps working as normal. It takes the
// keyboard (Esc) while the mode is on, but NOT with Exclusive for the whole
// time: a layer surface that holds Exclusive keyboard focus also holds the
// pointer, so the widgets above could not be clicked or dragged (p3dro's
// EditMode hit the same thing). Exclusive is held for a beat when the mode
// opens, to seed keyboard focus, then dropped to OnDemand, which keeps the
// focus but frees the pointer. `qs -c sekaipop ipc call desktopedit close`
// still ends the mode if anything ever goes wrong.
//
// The layer namespace is still "sekaipop-edit-drawer": a layerrule written for
// the old drawer keeps working.
//
// To put another widget on the shelf, add it to EditMode.widgetList (and to
// widgetOn / addWidget / removeWidget there). Nothing changes in this file. Desktop widget
// plugins join the shelf by themselves (EditMode.shelfList, services/PluginService.qml).
//
// Six tabs, on the left of the shelf: WIDGETS (the slots above), BAR (the
// bar's style and edge, then its left / center / right arrangement, EditBarLayout.qml),
// DOCK (its edge, hiding and pin, EditDockBoard.qml), VIEWS (the Quick Panel
// phone's 2.5D / 2D, the overview's style, side and size, and how many workspace
// pills the bar shows, EditViewsBoard.qml),
// THEME (the colour groups as little previews, EditThemeBoard.qml; Ctrl+Shift+T and
// `ipc call theme toggle` open Edit Desktop straight on it) and PRESETS (the
// whole look saved under a name, EditPresetBoard.qml; `ipc call presets
// toggle` opens Edit Desktop straight on it).
PanelWindow {
    id: win

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(screen)

    screen: Quickshell.screens.find(s => s.name === EditMode.screenName) ?? Quickshell.screens[0]

    readonly property real uiScale: ShellScale.forScreen(win.screen)

    visible: EditMode.screenName !== ""

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sekaipop-edit-drawer"
    // Exclusive only for the first moments of the mode (see the header).
    property bool focusSeed: false

    Timer {
        id: focusSeedTimer
        interval: 150
        onTriggered: win.focusSeed = false
    }

    // Which tab the shelf shows: "widgets", "bar", "dock", "clip", "eox", "views", "theme" or "presets".
    property string tab: "widgets"

    // The tabs made of little pick keys (DOCK, CLIP, EOX, VIEWS): a click changes it, and it applies at once.
    readonly property bool pickTab: win.tab === "dock" || win.tab === "clip" || win.tab === "eox" || win.tab === "views"
    // Two-tier stacked layout on narrow / portrait screens (< 1680 design px wide).
    readonly property bool stacked: EditMode.stackedTray

    // EditMode asks for a tab when it opens (or while it is open), and wants
    // to know which one is showing (Ctrl+Shift+T closes it from the THEME tab).
    onTabChanged: EditMode.currentTab = win.tab

    function seedFocus() {
        if (!EditMode.active)
            return
        win.focusSeed = true
        focusSeedTimer.restart()
    }

    Connections {
        target: EditMode

        function onActiveChanged() {
            if (EditMode.active) {
                win.tab = EditMode.requestedTab
                win.seedFocus()
            } else {
                win.focusSeed = false
                focusSeedTimer.stop()
            }
        }
    }

    Connections {
        target: EditMode

        function onTabSerialChanged() {
            if (!EditMode.active)
                return
            if (EditMode.requestedTab !== "widgets")
                EditMode.select("")
            win.tab = EditMode.requestedTab
        }
    }

    onVisibleChanged: {
        if (win.visible)
            win.seedFocus()
    }

    WlrLayershell.keyboardFocus: win.focusSeed ? WlrKeyboardFocus.Exclusive
        : (EditMode.active ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    implicitHeight: Math.round(EditMode.trayHeight * win.uiScale)

    anchors {
        left: true
        right: true
        bottom: true
    }

    // Only the card takes clicks (plus what pokes out above it: the tape, the
    // slots' corner badges). In real window pixels, so the design rectangle
    // times the scale; it follows the slide-in.
    Item {
        id: hit
        x: Math.max(0, Math.round(tray.x * win.uiScale))
        y: Math.max(0, Math.round((tray.y - 14) * win.uiScale))
        width: Math.max(1, Math.round(tray.width * win.uiScale))
        height: Math.max(1, Math.round((tray.height + 14) * win.uiScale))
    }

    mask: Region {
        item: hit
    }

    // Esc: stop editing the selected widget; with none selected, leave.
    Item {
        id: escKeys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            // A widget being dragged off the shelf: put it back, and nothing else.
            if (EditMode.dragId !== "") {
                EditMode.endDrag(false)
                return
            }
            // The Matugen controls are up: back to the theme tiles first.
            if (win.tab === "theme" && themeBoard.tuning) {
                themeBoard.tuning = false
                return
            }
            if (EditMode.editTarget !== "")
                EditMode.select("")
            else
                EditMode.close()
        }
    }

    function titleOf(id) {
        for (const w of EditMode.shelfList) {
            if (w.id === id)
                return w.title
        }
        // One of the pictures on the desktop (ImageWidget.qml): "image:<id>".
        if (id.indexOf("image:") === 0)
            return "Image"
        if (id.indexOf("clip:") === 0)
            return "Clip"
        return id
    }

    // One line of the how-to: a keycap, then what it does.
    component HintRow: Item {
        id: hr

        // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
        readonly property var mt: Theme.of(QsWindow.window)

        property string keyText: ""
        property string keyIcon: ""
        property string label: ""

        width: 214
        height: 26

        Pill {
            width: 34
            height: 26
            cornerRadius: 8
            ringWidth: 3
            shadowDy: 3
            fillColor: mt.chipFill

            Text {
                anchors.centerIn: parent
                visible: hr.keyIcon === ""
                text: hr.keyText
                color: mt.chipInk
                font.family: mt.fontFamily
                font.pixelSize: 11
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: hr.keyIcon !== ""
                name: hr.keyIcon
                size: 13
                weight: 700
                color: mt.chipInk
            }
        }

        Text {
            x: 44
            anchors.verticalCenter: parent.verticalCenter
            text: hr.label
            color: mt.pInk
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
        }
    }

    // One of the six tabs on the left of the shelf: a big key (icon over name) in the
    // same look as Lock all / Done on the right (ring 4, shadow 4, corner 15).
    component TabKey: Item {
        id: tk

        // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
        readonly property var mt: Theme.of(QsWindow.window)

        property string icon: ""
        property string label: ""
        property bool on: false

        signal activated()

        width: 76
        height: 62

        Gradient {
            id: tkFill
            GradientStop { position: 0.0; color: mt.accentMint }
            GradientStop { position: 1.0; color: mt.accentCyan }
        }

        Pill {
            anchors.fill: parent
            cornerRadius: 15
            ringWidth: 7
            shadowDy: 4
            pressed: tkArea.pressed
            fillColor: tkArea.containsMouse && !tk.on ? mt.pSurfaceHover : mt.pSurface
            fillGradient: tk.on ? tkFill : null

            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -2
                spacing: 1

                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: tk.icon
                    size: 26
                    weight: 600
                    color: tk.on ? mt.colBorder : mt.pInk
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: tk.label
                    color: tk.on ? mt.colBorder : mt.pInk
                    font.family: mt.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                    font.letterSpacing: 0.8
                }
            }
        }

        MouseArea {
            id: tkArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: tk.activated()
        }
    }

    ScaleHost {
        id: host
        anchors.fill: parent
        factor: win.uiScale

        // ===== the card =====
        Pill {
            id: tray

            // Keeps the classic (white) look in the first dark mode; see Theme.classicFor.
            readonly property bool classicPanel: true

            // Comes up from the bottom edge along the same progress the desktop
            // shrinks with, so it overshoots and settles with it (never past
            // its resting place: the window ends right above it).
            readonly property real slide: Math.max(0, 1 - EditMode.progress) * (tray.height + 60)

            x: 22
            width: parent.width - 44
            height: win.stacked ? 288 : 192
            y: parent.height - 14 - tray.height + tray.slide

            cornerRadius: mt.radiusOuter
            ringWidth: mt.borderWidth + mt.outerRingWidth
            ringColorTop: mt.pSurfaceRing
            ringColorBottom: ringColorTop
            fillColor: mt.pSurface

            // ===== left =====
            Column {
                id: info
                x: 16
                y: win.stacked ? 18 : Math.round((parent.height - height) / 2)
                width: 214
                spacing: 6

                Item {
                    width: info.width
                    height: 38

                    Rectangle {
                        id: headDiamond
                        x: 4
                        y: 4
                        width: 16
                        height: 16
                        radius: 4
                        rotation: 45
                        color: mt.accentMint
                        border.width: 2
                        border.color: mt.pLine
                        antialiasing: true
                    }

                    Text {
                        anchors.left: headDiamond.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: headDiamond.verticalCenter
                        text: "EDIT DESKTOP"
                        color: mt.pInk
                        font.family: mt.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.ExtraBold
                        font.styleName: mt.fontStyleBold
                    }

                    // Matugen re-running while its controls are up: the shell's busy glyph
                    // in front of the line below.
                    MaterialIcon {
                        id: busyGlyph
                        visible: win.tab === "theme" && themeBoard.tuning && ThemeService.matugenBusy
                        y: 25
                        name: "sync"
                        size: 13
                        weight: 700
                        color: mt.pInk
                        transformOrigin: Item.Center

                        RotationAnimator on rotation {
                            running: busyGlyph.visible
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 800
                        }
                    }

                    // What is going on, in a few words.
                    Text {
                        x: busyGlyph.visible ? 19 : 0
                        y: 25
                        width: parent.width - x
                        elide: Text.ElideRight
                        text: PanelImages.framing !== ""
                            ? "Framing: pick the part that shows."
                            : win.tab === "theme" && themeBoard.tuning
                            ? (ThemeService.matugenBusy ? "Re-colouring from the wallpaper\u2026" : "Tune the wallpaper colours.")
                            : win.tab === "theme"
                            ? "Pick the colours the shell wears."
                            : win.tab === "presets"
                            ? "Save the whole look, wear it again."
                            : win.tab === "bar"
                            ? "Its look, its edge, and what sits on it."
                            : win.tab === "dock"
                            ? "Its look, where it sits, when it hides."
                            : win.tab === "clip"
                            ? "Per-monitor workspace Clip, corner & shrink."
                            : win.tab === "eox"
                            ? "Echoes Of XMMS player, MIME & file open."
                            : win.tab === "views"
                            ? "Widget style, the overview, and the bar's workspaces."
                            : (EditMode.editTarget !== ""
                            ? "Editing " + win.titleOf(EditMode.editTarget) + " \u2014 click the card to let go"
                            : "Pick it, place it, tweak it.")
                        color: (win.tab === "widgets" && EditMode.editTarget !== "") || (win.tab === "theme" && themeBoard.tuning && ThemeService.matugenBusy)
                            ? mt.pInk : mt.pInkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                }

                HintRow {
                    visible: !win.stacked
                    keyText: PanelImages.framing !== "" ? "" : (win.tab === "bar" ? "" : "L")
                    keyIcon: PanelImages.framing !== "" ? "open_with" : (win.tab === "bar" ? "open_with" : "")
                    label: PanelImages.framing !== "" ? "Drag: move the picture"
                        : win.tab === "bar" ? "Drag: move, or into OFF"
                        : (win.tab === "theme" && themeBoard.tuning ? "Click: changes it live"
                        : win.tab === "theme" ? "Click: wear this theme"
                        : (win.tab === "presets" ? "Click: wear this look"
                        : (win.pickTab ? "Click: change it" : "Left click: add / edit")))
                }

                HintRow {
                    visible: !win.stacked
                    keyText: PanelImages.framing !== "" ? "" : (win.tab === "bar" ? "L" : (win.tab === "theme" && themeBoard.tuning ? "Esc" : (win.tab === "theme" || win.pickTab ? "" : "R")))
                    keyIcon: PanelImages.framing !== "" ? "mouse" : (win.tab === "theme" && themeBoard.tuning ? "" : (win.tab === "theme" || win.pickTab ? "mouse" : ""))
                    label: PanelImages.framing !== "" ? "Wheel: zoom in and out"
                        : win.tab === "bar" ? "Click: next zone / back on"
                        : (win.tab === "theme" && themeBoard.tuning ? "Back to the themes"
                        : win.tab === "theme" ? "Wheel: more themes"
                        : (win.tab === "presets" ? "Right click twice: delete"
                        : (win.pickTab ? "Hover: see its name" : "Right click: remove")))
                }

                // THEME: "Matugen: from wallpaper", or, while it is the theme on, how to reach
                // its controls; in the controls, what the pin does.
                HintRow {
                    visible: !win.stacked
                    readonly property bool matugenOn: ThemeService.themeFor(themeBoard.screenName) === "matugen" && ThemeService.matugenInstalled
                    keyText: PanelImages.framing !== "" ? "Esc" : (win.tab === "bar" ? "R" : (win.tab === "theme" && !themeBoard.tuning && matugenOn ? "L" : ""))
                    keyIcon: PanelImages.framing !== "" ? "" : win.tab === "bar" ? ""
                        : (win.tab === "theme" ? (themeBoard.tuning ? "push_pin" : (matugenOn ? "" : "wallpaper"))
                        : (win.tab === "presets" ? "sync" : (win.pickTab ? "check" : "open_with")))
                    label: PanelImages.framing !== "" ? "Esc: cancel, as it was"
                        : win.tab === "bar" ? "Right click: remove"
                        : (win.tab === "theme" && themeBoard.tuning ? "Pin: keep an accent"
                        : win.tab === "theme" && matugenOn ? "Matugen again: tune it"
                        : win.tab === "theme" ? "Matugen: from wallpaper"
                        : (win.tab === "presets" ? "Hover: save over it" : (win.pickTab ? "Applies at once" : "Drag: move")))
                }
            }

            Rectangle {
                id: dividerLeft
                visible: !win.stacked
                x: 16 + 214 + 14
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 132
                radius: 1
                color: mt.pSurfaceDivider
            }

            // ===== right: Lock all and Done =====
            Grid {
                id: actions
                anchors.right: parent.right
                anchors.rightMargin: 16
                y: win.stacked ? 14 : Math.round((parent.height - height) / 2)
                columns: win.stacked ? 2 : 1
                spacing: win.stacked ? 10 : 12

                // Locks every widget at once. Locked widgets can't be moved on the
                // normal desktop; here, while editing, they can always be dragged,
                // and the lock applies again after Done.
                Item {
                    id: lockTile
                    width: win.stacked ? 164 : 170
                    height: 54

                    Gradient {
                        id: lockFill
                        GradientStop { position: 0.0; color: mt.accentMint }
                        GradientStop { position: 1.0; color: mt.accentCyan }
                    }

                    Pill {
                        anchors.fill: parent
                        cornerRadius: 15
                        ringWidth: 4
                        shadowDx: 0
                        shadowDy: 4
                        pressed: lockArea.pressed
                        fillColor: lockArea.containsMouse ? mt.pSurfaceHover : mt.pSurface
                        fillGradient: EditMode.widgetsLocked ? lockFill : null

                        MaterialIcon {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            name: EditMode.widgetsLocked ? "lock" : "lock_open"
                            size: 22
                            weight: 600
                            color: EditMode.widgetsLocked ? mt.colBorder : mt.pInk
                        }

                        Column {
                            x: 44
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0

                            Text {
                                text: "LOCK ALL"
                                color: EditMode.widgetsLocked ? mt.colBorder : mt.pInk
                                font.family: mt.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                                font.letterSpacing: 0.8
                            }

                            Text {
                                text: EditMode.widgetsLocked ? "stay put after Done" : "free on the desktop"
                                color: EditMode.widgetsLocked ? mt.colBorder : mt.pInkSub
                                font.family: mt.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    MouseArea {
                        id: lockArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: EditMode.toggleWidgetsLocked()
                    }
                }

                Item {
                    id: doneTile
                    width: win.stacked ? 126 : 170
                    height: 54

                    Pill {
                        anchors.fill: parent
                        cornerRadius: 15
                        ringWidth: 4
                        shadowDx: 0
                        shadowDy: 4
                        pressed: doneArea.pressed
                        fillGradient: Gradient {
                            GradientStop { position: 0.0; color: mt.accentMint }
                            GradientStop { position: 1.0; color: mt.accentCyan }
                        }

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "check"
                                size: 22
                                weight: 700
                                color: mt.colBorder
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "DONE"
                                color: mt.colBorder
                                font.family: mt.fontFamily
                                font.pixelSize: 17
                                font.weight: Font.ExtraBold
                                font.styleName: mt.fontStyleBold
                                font.letterSpacing: 1
                            }
                        }
                    }

                    MouseArea {
                        id: doneArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: EditMode.close()
                    }
                }
            }

            Rectangle {
                id: dividerRight
                visible: !win.stacked
                anchors.right: actions.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 132
                radius: 1
                color: mt.pSurfaceDivider
            }

            // Horizontal divider separating top chrome from full-width tab stage on portrait screens.
            Rectangle {
                id: dividerHoriz
                visible: win.stacked
                x: 16
                y: 80
                width: parent.width - 32
                height: 2
                radius: 1
                color: mt.pSurfaceDivider
            }

            // ===== the tabs =====
            // Wide: 4 x 2 grid beside the info column.
            // Stacked (portrait/narrow): 8 x 1 single row centered in the top tier.
            Grid {
                id: tabs
                x: win.stacked
                    ? Math.max(info.x + info.width + 12,
                               Math.round((info.x + info.width + actions.x - width) / 2))
                    : (dividerLeft.x + dividerLeft.width + 14)
                y: win.stacked ? 10 : Math.round((parent.height - height) / 2)
                columns: win.stacked ? 8 : 4
                spacing: 6

                TabKey {
                    icon: "widgets"
                    label: "WIDGETS"
                    on: win.tab === "widgets"
                    onActivated: win.tab = "widgets"
                }

                TabKey {
                    icon: "dock_to_bottom"
                    label: "BAR"
                    on: win.tab === "bar"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "bar"
                    }
                }

                TabKey {
                    icon: "bottom_navigation"
                    label: "DOCK"
                    on: win.tab === "dock"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "dock"
                    }
                }

                TabKey {
                    icon: "layers"
                    label: "CLIP"
                    on: win.tab === "clip"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "clip"
                    }
                }

                TabKey {
                    icon: "music_note"
                    label: "EOX"
                    on: win.tab === "eox"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "eox"
                    }
                }

                TabKey {
                    icon: "smartphone"
                    label: "VIEWS"
                    on: win.tab === "views"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "views"
                    }
                }

                TabKey {
                    icon: "palette"
                    label: "THEME"
                    on: win.tab === "theme"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "theme"
                    }
                }

                TabKey {
                    icon: "bookmarks"
                    label: "PRESETS"
                    on: win.tab === "presets"
                    onActivated: {
                        EditMode.select("")
                        win.tab = "presets"
                    }
                }
            }

            // ===== active tab stage =====
            // Wide: sits between the tabs and the right actions column.
            // Stacked (portrait/narrow): spans the full width of the tray below the top bar.
            Item {
                id: tabStage
                x: win.stacked ? 14 : (tabs.x + tabs.width + 14)
                y: win.stacked ? (dividerHoriz.y + dividerHoriz.height + 4) : 0
                width: win.stacked
                    ? Math.max(0, parent.width - 28)
                    : Math.max(0, dividerRight.x - 14 - x)
                height: win.stacked
                    ? Math.max(0, parent.height - y - 4)
                    : parent.height

                // ===== the bar tab =====
                EditBarLayout {
                    id: barEditor
                    visible: win.tab === "bar"
                    anchors.fill: parent
                    anchors.topMargin: win.stacked ? 6 : 14
                    anchors.bottomMargin: win.stacked ? 8 : 14
                }

                // ===== the dock tab =====
                EditDockBoard {
                    visible: win.tab === "dock"
                    anchors.fill: parent
                    anchors.topMargin: win.stacked ? 6 : 14
                    anchors.bottomMargin: win.stacked ? 8 : 14
                }

                // ===== the clip tab =====
                EditClipBoard {
                    visible: win.tab === "clip"
                    anchors.fill: parent
                    anchors.topMargin: win.stacked ? 6 : 14
                    anchors.bottomMargin: win.stacked ? 8 : 14
                }

                // ===== the eox tab =====
                EditEoxBoard {
                    visible: win.tab === "eox"
                    anchors.fill: parent
                    anchors.topMargin: win.stacked ? 6 : 14
                    anchors.bottomMargin: win.stacked ? 8 : 14
                }

                // ===== the views tab =====
                EditViewsBoard {
                    visible: win.tab === "views"
                    anchors.fill: parent
                    anchors.topMargin: win.stacked ? 6 : 14
                    anchors.bottomMargin: win.stacked ? 8 : 14
                }

                // ===== the theme tab =====
                EditThemeBoard {
                    id: themeBoard
                    visible: win.tab === "theme"
                    anchors.fill: parent

                    // The Matugen controls' hex field took the keyboard; give it back.
                    onFinished: escKeys.forceActiveFocus()
                }

                // ===== the presets tab =====
                EditPresetBoard {
                    visible: win.tab === "presets"
                    anchors.fill: parent

                    // The name field took the keyboard; give it back so Esc
                    // still leaves Edit Desktop.
                    onFinished: escKeys.forceActiveFocus()
                }

                // ===== the shelf =====
                Flickable {
                    id: shelf
                    visible: win.tab === "widgets"
                    anchors.fill: parent

                    // Room around the row: a slot's tilt, hover lift, corner badge
                    // and name tag all poke out past its frame, so the row sits
                    // inside padding instead of touching the shelf's clip edge.
                    readonly property real padX: 22
                    readonly property real padTop: 20
                    readonly property real padBottom: 18

                    contentWidth: Math.max(shelf.width, shelfRow.width + shelf.padX * 2)
                    contentHeight: shelf.height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    // Not clipped while everything fits, so a slot's corner badge and
                    // its lift can poke out above the shelf.
                    clip: shelf.contentWidth > shelf.width + 1

                    // The wheel scrolls the shelf sideways (a notch moves Theme.wheelStep px,
                    // a touchpad follows the fingers). Dragging still works as before.
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            const hi = Math.max(0, shelf.contentWidth - shelf.width)
                            if (hi <= 0)
                                return
                            const raw = mt.wheelPx(event, true)
                            shelf.cancelFlick()
                            shelf.contentX = Math.max(0, Math.min(hi, shelf.contentX - raw))
                        }
                    }

                    Row {
                        id: shelfRow
                        x: Math.max(shelf.padX, (shelf.width - shelfRow.width) / 2)
                        y: shelf.padTop
                        spacing: 32

                        Repeater {
                            model: EditMode.shelfList

                            EditTraySlot {
                                required property var modelData
                                required property int index

                                widgetId: modelData.id
                                title: modelData.title
                                icon: modelData.icon
                                thumb: modelData.thumb ?? ""
                                slotIndex: index
                            }
                        }
                    }
                }

                // A thin marker under the shelf while it has more than fits: where you are.
                Rectangle {
                    readonly property real span: Math.max(1, shelf.contentWidth)
                    readonly property bool needed: win.tab === "widgets" && shelf.contentWidth > shelf.width + 1

                    visible: needed
                    height: 4
                    radius: 2
                    y: parent.height - 10
                    width: Math.max(36, shelf.width * shelf.width / span)
                    x: shelf.x + (shelf.width - width) * (shelf.contentWidth > shelf.width
                        ? shelf.contentX / (shelf.contentWidth - shelf.width) : 0)
                    color: mt.pInkSub
                    opacity: 0.55
                }
            }
        }

        // ===== tape across the top corners =====
        WashiTape {
            visible: !win.mt.edgy
            x: tray.x + 56
            y: tray.y - 12
            width: 92
            height: 24
            rotation: 0
            color: ScrapbookTheme.tapeMint
        }

        WashiTape {
            visible: !win.mt.edgy
            x: tray.x + tray.width - 150
            y: tray.y - 12
            width: 92
            height: 24
            rotation: 0
            color: ScrapbookTheme.tapePink
        }
    }
}
