import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Horizontal cyberpunk Decked Dock drawer for ControlCenterPopup (mirrors PowerStrip).
// Runs along the BOTTOM of the Control Center when the Bar is at Top, and along
// the TOP in all other Bar positions (Bottom, Left, Right).
//
// Special-case Decked Dock rule:
// Renders ONLY pinned Dock apps, folders, separators, and enabled tools from
// PinnedAppsService. It NEVER grabs unpinned running window icons or applets —
// those continue to play out in WorkspaceClip and/or LauncherBar if present.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property bool open: false
    property var launcher: null
    property var targetScreen: null

    signal dismissRequested()
    signal closePopupRequested()

    property int hoveredIndex: -1
    property int openFolderPinIndex: -1

    onOpenChanged: {
        if (!root.open) {
            root.hoveredIndex = -1
            root.openFolderPinIndex = -1
        }
    }

    readonly property var toolMeta: ({
        search: { label: "Search", icon: "search" },
        files: { label: "Files", icon: "folder" },
        clipboard: { label: "Clipboard", icon: "content_paste" },
        shelf: { label: "Shelf", icon: "inventory_2" },
        timer: { label: "Timer", icon: "timer" }
    })

    function lookupDesktopEntry(cls) {
        if (!cls)
            return null
        try {
            return DesktopEntries.heuristicLookup(String(cls))
        } catch (e) {
            return null
        }
    }

    function appDisplayName(cls, fallback) {
        const e = root.lookupDesktopEntry(cls)
        return (e && e.name) || fallback || cls || ""
    }

    function resolveIconUrl(iconName, cls) {
        const name = String(iconName || "").trim()
        if (name !== "") {
            if (name.startsWith("file://") || name.startsWith("/") || name.startsWith("image://"))
                return name.startsWith("/") ? ("file://" + name) : name
            const p = IconCursorService.path(name, true)
            if (p && p !== "")
                return p
            const qp = Quickshell.iconPath(name, true)
            if (qp && qp !== "")
                return qp
        }
        const e = root.lookupDesktopEntry(cls)
        if (e && e.icon) {
            const ep = IconCursorService.path(e.icon, true)
            if (ep && ep !== "")
                return ep
            const eqp = Quickshell.iconPath(e.icon, true)
            if (eqp && eqp !== "")
                return eqp
        }
        return ""
    }

    // Build pinned-only items (NO running-app autoSlots, NO media/applet grabbing).
    readonly property var rootItems: {
        const out = []
        let skipped = false
        const list = PinnedAppsService.pinned || []
        for (let i = 0; i < list.length; i++) {
            const item = list[i]
            const k = PinnedAppsService.kindOf(item)
            if (k === "sep") {
                if (skipped && (out.length === 0 || out[out.length - 1].kind === "sep"))
                    continue
                out.push({ kind: "sep", key: "sep-" + i, label: "", icon: "", cls: "" })
                skipped = false
            } else if (k === "tool") {
                const m = root.toolMeta[item.id] ?? { label: item.id, icon: "build" }
                out.push({
                    kind: "tool",
                    key: "tool-" + item.id,
                    tool: item.id,
                    label: m.label,
                    icon: m.icon,
                    cls: ""
                })
                skipped = false
            } else if (k === "folder") {
                const shown = (item.apps || []).filter(a => a && a.hidden !== true)
                if (shown.length === 0) {
                    skipped = true
                    continue
                }
                out.push({
                    kind: "folder",
                    key: "folder-" + i,
                    pinIndex: i,
                    label: item.name || "Folder",
                    icon: "folder",
                    cls: "",
                    apps: shown.map(a => ({
                        kind: "app",
                        key: "fapp-" + i + "-" + a.class,
                        cls: a.class,
                        iconName: a.iconName || a.class,
                        label: root.appDisplayName(a.class, a.iconName)
                    }))
                })
                skipped = false
            } else {
                if (!item || item.hidden === true) {
                    skipped = true
                    continue
                }
                out.push({
                    kind: "app",
                    key: "app-" + item.class,
                    cls: item.class,
                    iconName: item.iconName || item.class,
                    label: root.appDisplayName(item.class, item.iconName)
                })
                skipped = false
            }
        }
        if (skipped && out.length > 0 && out[out.length - 1].kind === "sep")
            out.pop()
        return out
    }

    readonly property var activeFolder: {
        if (root.openFolderPinIndex < 0)
            return null
        for (const it of root.rootItems) {
            if (it.kind === "folder" && it.pinIndex === root.openFolderPinIndex)
                return it
        }
        return null
    }

    readonly property var shownItems: {
        if (root.activeFolder) {
            return [{ kind: "back", key: "back", label: "Back to dock", icon: "arrow_back", cls: "" }]
                .concat(root.activeFolder.apps || [])
        }
        return root.rootItems
    }

    readonly property var hoveredItem: (root.hoveredIndex >= 0 && root.hoveredIndex < root.shownItems.length)
        ? root.shownItems[root.hoveredIndex]
        : null

    function launchApp(cls) {
        const entry = root.lookupDesktopEntry(cls)
        if (entry) {
            DefaultAppsService.launchDesktopEntry(entry)
        } else if (cls && String(cls).trim() !== "") {
            Quickshell.execDetached(["gtk-launch", String(cls).trim()])
        }
        root.closePopupRequested()
    }

    function triggerTool(toolId) {
        const scr = root.targetScreen
        if (toolId === "search") {
            root.closePopupRequested()
            if (root.launcher && typeof root.launcher.openOn === "function")
                Qt.callLater(() => root.launcher.openOn(scr, "apps"))
            else
                Quickshell.execDetached(["qs", "-c", "sekaipop", "ipc", "call", "launcher", "open"])
            return
        }
        if (toolId === "clipboard") {
            root.closePopupRequested()
            if (root.launcher && typeof root.launcher.openOn === "function")
                Qt.callLater(() => root.launcher.openOn(scr, "clip"))
            else
                Quickshell.execDetached(["qs", "-c", "sekaipop", "ipc", "call", "launcher", "mode", "clip"])
            return
        }
        if (toolId === "files") {
            root.closePopupRequested()
            const cmd = String(SettingsService.get("dock.filesCommand") || "").trim()
            if (cmd !== "")
                Quickshell.execDetached(["sh", "-c", cmd])
            else
                Quickshell.execDetached(["xdg-open", Quickshell.env("HOME") || "/"])
            return
        }
        // Shelf / Timer tools do not grab applets in Decked mode; close cleanly.
        root.dismissRequested()
    }

    function activate(item) {
        if (!item || item.kind === "sep")
            return
        if (item.kind === "back") {
            root.openFolderPinIndex = -1
            root.hoveredIndex = -1
            return
        }
        if (item.kind === "folder") {
            root.openFolderPinIndex = item.pinIndex
            root.hoveredIndex = -1
            return
        }
        if (item.kind === "tool") {
            root.triggerTool(item.tool)
            return
        }
        if (item.kind === "app")
            root.launchApp(item.cls)
    }

    readonly property real targetHeight: 82
    implicitHeight: root.open ? root.targetHeight : 0
    height: implicitHeight
    opacity: root.open ? 1 : 0
    visible: height > 0.5
    clip: true

    Behavior on implicitHeight {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
        NumberAnimation { duration: 160; easing.type: Easing.OutQuad }
    }

    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 10
        fillColor: Qt.rgba(0.03, 0.05, 0.09, 0.92)
        borderColor: root.mt.accentCyan
        borderWidth: 1.5
    }

    CyberStripe {
        anchors.fill: parent
        anchors.margins: 4
        mode: "grid"
        color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.12)
        gap: 14
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 6
        anchors.bottomMargin: 6

        // Left status / hovered label readout (mirrors PowerStrip's labelCol)
        Column {
            id: labelCol
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 196
            spacing: 2

            Text {
                width: parent.width
                text: root.hoveredItem && root.hoveredItem.label
                    ? ("// " + root.hoveredItem.label.toUpperCase())
                    : (root.activeFolder
                        ? ("// " + root.activeFolder.label.toUpperCase())
                        : "// DECK // DOCK")
                color: root.mt.accentCyan
                font.family: root.mt.monoFontFamily
                font.pixelSize: 12
                font.weight: Font.Black
                font.letterSpacing: 1.0
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: root.hoveredItem && root.hoveredItem.kind === "folder"
                    ? ((root.hoveredItem.apps ? root.hoveredItem.apps.length : 0) + " pinned apps · click to open")
                    : (root.hoveredItem && root.hoveredItem.kind === "app"
                        ? "Click to launch"
                        : (root.shownItems.length === 0
                            ? "Pin apps in Edit Desktop → Dock"
                            : "Pinned launchers · Esc to close"))
                color: root.mt.pInkSub
                font.family: root.mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
        }

        // Scrollable horizontal pinned-items strip
        Flickable {
            id: stripFlick
            anchors.left: labelCol.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 60
            contentWidth: Math.max(width, keysRow.implicitWidth)
            contentHeight: height
            clip: true
            interactive: keysRow.implicitWidth > width
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y
                    const maxX = Math.max(0, stripFlick.contentWidth - stripFlick.width)
                    stripFlick.contentX = Math.max(0, Math.min(maxX, stripFlick.contentX - delta * 0.6))
                }
            }

            Row {
                id: keysRow
                anchors.right: keysRow.implicitWidth <= stripFlick.width ? parent.right : undefined
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Repeater {
                    model: root.shownItems

                    delegate: Item {
                        id: slot
                        required property var modelData
                        required property int index

                        readonly property bool isSep: modelData.kind === "sep"
                        readonly property bool isSelected: !isSep && slotMa.containsMouse
                        readonly property string iconUrl: modelData.kind === "app"
                            ? root.resolveIconUrl(modelData.iconName, modelData.cls)
                            : ""

                        width: isSep ? 8 : 56
                        height: 56
                        scale: root.open ? (!isSep && slotMa.pressed ? 0.94 : (isSelected ? 1.06 : 1.0)) : 0.72
                        Behavior on scale {
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        // Vertical separator line
                        Rectangle {
                            visible: slot.isSep
                            anchors.centerIn: parent
                            width: 2
                            height: 30
                            radius: 1
                            color: Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.35)
                        }

                        CyberBox {
                            visible: !slot.isSep
                            anchors.fill: parent
                            cutTR: 10
                            cutBL: 8
                            fillColor: slot.isSelected
                                ? Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.24)
                                : Qt.rgba(1, 1, 1, 0.05)
                            borderColor: slot.isSelected ? root.mt.accentYellow : root.mt.hudBorder
                            borderWidth: slot.isSelected ? 2 : 1.5
                        }

                        Image {
                            visible: !slot.isSep && slot.modelData.kind === "app" && slot.iconUrl !== ""
                            anchors.centerIn: parent
                            width: 32
                            height: 32
                            source: slot.iconUrl
                            sourceSize: Qt.size(64, 64)
                            smooth: true
                            mipmap: true
                            fillMode: Image.PreserveAspectFit
                        }

                        MaterialIcon {
                            visible: !slot.isSep && (slot.modelData.kind !== "app" || slot.iconUrl === "")
                            anchors.centerIn: parent
                            name: slot.modelData.kind === "app" ? "apps" : (slot.modelData.icon || "apps")
                            size: 24
                            color: slot.isSelected ? root.mt.accentYellow : root.mt.accentCyan
                        }

                        // Small folder app-count pill
                        Rectangle {
                            visible: slot.modelData.kind === "folder"
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 4
                            width: 16
                            height: 14
                            radius: 2
                            color: root.mt.accentCyan

                            Text {
                                anchors.centerIn: parent
                                text: String(slot.modelData.apps ? slot.modelData.apps.length : 0)
                                color: "#050a10"
                                font.family: root.mt.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Black
                            }
                        }

                        MouseArea {
                            id: slotMa
                            anchors.fill: parent
                            enabled: !slot.isSep
                            hoverEnabled: true
                            cursorShape: slot.isSep ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onEntered: root.hoveredIndex = slot.index
                            onExited: if (root.hoveredIndex === slot.index) root.hoveredIndex = -1
                            onClicked: root.activate(slot.modelData)
                        }
                    }
                }
            }
        }
    }
}
