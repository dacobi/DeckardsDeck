import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Centered flat 2D cyberpunk App Picker overlay for LauncherBar's '+' button.
// Displays all installed .desktop applications (via AppSource) with live search,
// crisp app icons, and Grid / List view toggle buttons. Clicking an app pins it
// to the originating LauncherBar and closes immediately.
Scope {
    id: host

    property bool open: false
    property var parentWindow: null
    property Item anchorItem: null
    property var appSource: null
    property string launcherId: ""
    property string position: "bottom"
    property string viewMode: "grid"   // "grid" | "list"

    signal appPicked(var appObj)
    signal closeRequested()

    readonly property var targetScreen: host.parentWindow ? host.parentWindow.screen : null
    readonly property var mt: Theme.of(host.parentWindow)
    readonly property real uiScale: ShellScale.forScreen(host.targetScreen)
    readonly property int cardWidth: 620
    readonly property int cardHeight: 540

    property string query: ""
    readonly property var filteredEntries: {
        if (!host.open || !host.appSource)
            return []
        const q = host.query.trim()
        const raw = q.length > 0 ? host.appSource.rankEntries(q) : host.appSource.entries
        return raw || []
    }

    // AppSource.iconFor() already returns a full file:/// URI (or image:// / empty).
    // Only prepend file:// when a plain filesystem path is returned.
    function iconUrl(raw) {
        const s = String(raw || "")
        if (s === "")
            return ""
        if (s.startsWith("file://") || s.startsWith("image://") || s.startsWith("qrc:/"))
            return s
        return s.startsWith("/") ? ("file://" + s) : s
    }

    function pickEntry(entry) {
        if (!entry)
            return
        const app = entry.app || null
        const id = app ? (app.id || entry.key || "") : (entry.key || "")
        if (id === "")
            return
        if (host.launcherId !== "" && LauncherBarService.hasApp(host.launcherId, id))
            return
        const name = (entry.name || (app && app.name) || id)
        const icon = (entry.icon || (app && app.icon) || "")
        const wmClass = (app && app.startupClass) ? String(app.startupClass) : ""
        host.appPicked({
            id: String(id),
            name: String(name),
            icon: String(icon),
            wmClass: wmClass
        })
        host.closeRequested()
    }

    onOpenChanged: {
        if (host.open) {
            host.query = ""
            if (host.appSource && host.appSource.sync)
                host.appSource.sync()
            focusTimer.restart()
        } else {
            focusTimer.stop()
        }
    }

    Connections {
        target: LockState
        function onPhaseChanged() {
            if (LockState.phase !== "idle" && host.open)
                host.closeRequested()
        }
    }

    Connections {
        target: WelcomeService
        function onActiveChanged() {
            if (WelcomeService.active && host.open)
                host.closeRequested()
        }
    }

    Timer {
        id: focusTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (host.open && win.visible)
                searchInput.forceActiveFocus()
        }
    }

    PanelWindow {
        id: win

        screen: host.targetScreen
        visible: host.open && host.targetScreen !== null && !WelcomeService.active
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.namespace: "sekaipop-app-picker"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: host.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // Translucent click-away scrim behind the centered modal card
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.01, 0.02, 0.04, 0.42)

            MouseArea {
                anchors.fill: parent
                onClicked: host.closeRequested()
            }
        }

        ScaleHost {
            anchors.fill: parent
            factor: host.uiScale

            Item {
                id: cardHost
                anchors.centerIn: parent
                width: host.cardWidth
                height: host.cardHeight
                focus: host.open
                Keys.onEscapePressed: host.closeRequested()

                // Swallow clicks inside the card so they don't hit the click-away scrim
                MouseArea { anchors.fill: parent }

                // Chamfered drop shadow
                CyberBox {
                    anchors.fill: parent
                    anchors.margins: -6
                    anchors.topMargin: -1
                    anchors.bottomMargin: -11
                    cutTR: 22
                    cutBL: 20
                    fillColor: Qt.rgba(0, 0, 0, 0.52)
                    borderWidth: 0
                }

                // Main cyberpunk cut-corner HUD card
                CyberBox {
                    anchors.fill: parent
                    cutTR: 20
                    cutBL: 18
                    fillColor: host.mt.hudSurface
                    borderColor: host.mt.accentCyan
                    borderWidth: 2
                }

                CyberStripe {
                    anchors.fill: parent
                    anchors.margins: 8
                    mode: "grid"
                    color: Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.07)
                    gap: 18
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    // Header row: title + Grid/List toggles + Close button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "// ADD APP TO LAUNCHER"
                            color: host.mt.accentCyan
                            font.family: host.mt.monoFontFamily
                            font.pixelSize: 13
                            font.weight: Font.Black
                            font.letterSpacing: 1.3
                            Layout.fillWidth: true
                        }

                        // View mode toggles: GRID / LIST
                        Row {
                            spacing: 6

                            Repeater {
                                model: [
                                    { id: "grid", icon: "grid_view", label: "GRID" },
                                    { id: "list", icon: "view_list", label: "LIST" }
                                ]

                                delegate: Item {
                                    id: modeBtn
                                    required property var modelData
                                    readonly property bool selected: host.viewMode === modelData.id
                                    width: 70
                                    height: 28

                                    CyberBox {
                                        anchors.fill: parent
                                        cutTR: 6
                                        cutBL: 5
                                        fillColor: modeBtn.selected
                                            ? host.mt.accentCyan
                                            : (modeMa.containsMouse
                                                ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.18)
                                                : Qt.rgba(1, 1, 1, 0.05))
                                        borderColor: modeBtn.selected ? host.mt.accentYellow : host.mt.hudBorder
                                        borderWidth: 1.5
                                    }

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 4

                                        MaterialIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: modeBtn.modelData.icon
                                            size: 15
                                            color: modeBtn.selected ? "#050a10" : host.mt.accentCyan
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modeBtn.modelData.label
                                            color: modeBtn.selected ? "#050a10" : host.mt.pInk
                                            font.family: host.mt.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Black
                                            font.letterSpacing: 0.7
                                        }
                                    }

                                    MouseArea {
                                        id: modeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: host.viewMode = modeBtn.modelData.id
                                    }
                                }
                            }
                        }

                        // Close button
                        CyberBox {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            cutTR: 6
                            cutBL: 5
                            fillColor: closeMa.containsMouse ? host.mt.accentFrame : Qt.rgba(1, 1, 1, 0.05)
                            borderColor: closeMa.containsMouse ? host.mt.accentYellow : host.mt.hudBorder
                            borderWidth: 1.5

                            MaterialIcon {
                                anchors.centerIn: parent
                                name: "close"
                                size: 16
                                color: closeMa.containsMouse ? "#ffffff" : host.mt.pInk
                            }

                            MouseArea {
                                id: closeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: host.closeRequested()
                            }
                        }
                    }

                    // Search box
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40

                        CyberBox {
                            anchors.fill: parent
                            cutTR: 9
                            cutBL: 8
                            fillColor: Qt.rgba(0, 0, 0, 0.42)
                            borderColor: searchInput.activeFocus ? host.mt.accentCyan : host.mt.hudBorder
                            borderWidth: searchInput.activeFocus ? 1.5 : 1
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            MaterialIcon {
                                name: "search"
                                size: 18
                                color: host.mt.accentCyan
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                text: host.query
                                color: host.mt.pInk
                                selectionColor: host.mt.accentCyan
                                selectedTextColor: "#050a10"
                                font.family: host.mt.fontFamily
                                font.pixelSize: 14
                                clip: true
                                onTextChanged: host.query = text
                                Keys.onEscapePressed: host.closeRequested()
                                Keys.onReturnPressed: {
                                    if (host.filteredEntries.length > 0)
                                        host.pickEntry(host.filteredEntries[0])
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search installed apps..."
                                    color: host.mt.pInkSub
                                    font: parent.font
                                    visible: searchInput.text.length === 0
                                }
                            }

                            Text {
                                text: host.filteredEntries.length + " APPS"
                                color: host.mt.pInkSub
                                font.family: host.mt.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }
                    }

                    // Apps container (Grid view or List view)
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // ===== GRID VIEW =====
                        WheelScroll { scroller: appGrid }
                        GridView {
                            id: appGrid
                            anchors.fill: parent
                            visible: host.viewMode === "grid"
                            clip: true
                            cellWidth: Math.floor(width / 4)
                            cellHeight: 106
                            boundsBehavior: Flickable.StopAtBounds
                            model: host.viewMode === "grid" ? host.filteredEntries : []

                            delegate: Item {
                                id: gridTile
                                required property var modelData
                                width: appGrid.cellWidth
                                height: appGrid.cellHeight

                                readonly property string desktopId: modelData && modelData.app ? (modelData.app.id || modelData.key || "") : ""
                                readonly property bool alreadyAdded: host.launcherId !== "" && desktopId !== "" && LauncherBarService.hasApp(host.launcherId, desktopId)
                                readonly property string iconSrc: host.iconUrl(
                                    (host.appSource && modelData && modelData.icon)
                                        ? host.appSource.iconFor(modelData.icon)
                                        : ((host.appSource && modelData && modelData.app && modelData.app.icon)
                                            ? host.appSource.iconFor(modelData.app.icon) : "")
                                )

                                Item {
                                    anchors.fill: parent
                                    anchors.margins: 4

                                    CyberBox {
                                        anchors.fill: parent
                                        cutTR: 10
                                        cutBL: 8
                                        fillColor: gridMa.containsMouse && !gridTile.alreadyAdded
                                            ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.18)
                                            : Qt.rgba(1, 1, 1, 0.03)
                                        borderColor: gridTile.alreadyAdded
                                            ? Qt.rgba(host.mt.accentMint.r, host.mt.accentMint.g, host.mt.accentMint.b, 0.55)
                                            : (gridMa.containsMouse ? host.mt.accentCyan : Qt.rgba(1, 1, 1, 0.09))
                                        borderWidth: gridMa.containsMouse && !gridTile.alreadyAdded ? 1.5 : 1
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 14
                                        spacing: 6

                                        Item {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 42
                                            height: 42

                                            Image {
                                                id: gridIcon
                                                anchors.fill: parent
                                                source: gridTile.iconSrc
                                                sourceSize.width: 48
                                                sourceSize.height: 48
                                                fillMode: Image.PreserveAspectFit
                                                smooth: true
                                                mipmap: true
                                                opacity: gridTile.alreadyAdded ? 0.55 : 1.0
                                                visible: status === Image.Ready
                                            }

                                            MaterialIcon {
                                                anchors.centerIn: parent
                                                name: "apps"
                                                size: 28
                                                color: host.mt.accentCyan
                                                visible: gridIcon.status !== Image.Ready
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: gridTile.modelData ? (gridTile.modelData.name || gridTile.desktopId) : ""
                                            color: gridTile.alreadyAdded ? host.mt.pInkSub : host.mt.pInk
                                            font.family: host.mt.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // ADDED badge
                                    Rectangle {
                                        visible: gridTile.alreadyAdded
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 4
                                        width: addedLbl.implicitWidth + 8
                                        height: 15
                                        radius: 2
                                        color: host.mt.accentMint

                                        Text {
                                            id: addedLbl
                                            anchors.centerIn: parent
                                            text: "ADDED"
                                            color: "#050a10"
                                            font.family: host.mt.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Black
                                        }
                                    }

                                    MouseArea {
                                        id: gridMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: gridTile.alreadyAdded ? Qt.ArrowCursor : Qt.PointingHandCursor
                                        onClicked: host.pickEntry(gridTile.modelData)
                                    }
                                }
                            }
                        }

                        // ===== LIST VIEW =====
                        WheelScroll { scroller: appList }
                        ListView {
                            id: appList
                            anchors.fill: parent
                            visible: host.viewMode === "list"
                            clip: true
                            spacing: 5
                            boundsBehavior: Flickable.StopAtBounds
                            model: host.viewMode === "list" ? host.filteredEntries : []

                            delegate: Item {
                                id: rowItem
                                required property var modelData
                                width: appList.width
                                height: 48

                                readonly property string desktopId: modelData && modelData.app ? (modelData.app.id || modelData.key || "") : ""
                                readonly property bool alreadyAdded: host.launcherId !== "" && desktopId !== "" && LauncherBarService.hasApp(host.launcherId, desktopId)
                                readonly property string iconSrc: host.iconUrl(
                                    (host.appSource && modelData && modelData.icon)
                                        ? host.appSource.iconFor(modelData.icon)
                                        : ((host.appSource && modelData && modelData.app && modelData.app.icon)
                                            ? host.appSource.iconFor(modelData.app.icon) : "")
                                )

                                CyberBox {
                                    anchors.fill: parent
                                    cutTR: 8
                                    cutBL: 6
                                    fillColor: rowMa.containsMouse && !rowItem.alreadyAdded
                                        ? Qt.rgba(host.mt.accentCyan.r, host.mt.accentCyan.g, host.mt.accentCyan.b, 0.16)
                                        : Qt.rgba(1, 1, 1, 0.03)
                                    borderColor: rowItem.alreadyAdded
                                        ? Qt.rgba(host.mt.accentMint.r, host.mt.accentMint.g, host.mt.accentMint.b, 0.5)
                                        : (rowMa.containsMouse ? host.mt.accentCyan : Qt.rgba(1, 1, 1, 0.08))
                                    borderWidth: 1
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Item {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32

                                        Image {
                                            id: listIcon
                                            anchors.fill: parent
                                            source: rowItem.iconSrc
                                            sourceSize.width: 36
                                            sourceSize.height: 36
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                            mipmap: true
                                            opacity: rowItem.alreadyAdded ? 0.55 : 1.0
                                            visible: status === Image.Ready
                                        }

                                        MaterialIcon {
                                            anchors.centerIn: parent
                                            name: "apps"
                                            size: 22
                                            color: host.mt.accentCyan
                                            visible: listIcon.status !== Image.Ready
                                        }
                                    }

                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            width: parent.width
                                            text: rowItem.modelData ? (rowItem.modelData.name || rowItem.desktopId) : ""
                                            color: rowItem.alreadyAdded ? host.mt.pInkSub : host.mt.pInk
                                            font.family: host.mt.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            visible: text !== ""
                                            text: rowItem.modelData ? (rowItem.modelData.generic || "") : ""
                                            color: host.mt.pInkSub
                                            font.family: host.mt.fontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Text {
                                        visible: rowItem.alreadyAdded
                                        text: "ADDED"
                                        color: host.mt.accentMint
                                        font.family: host.mt.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                MouseArea {
                                    id: rowMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: rowItem.alreadyAdded ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: host.pickEntry(rowItem.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
