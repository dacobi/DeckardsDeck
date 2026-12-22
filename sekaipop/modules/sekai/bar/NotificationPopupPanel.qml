import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.quickPanel

// Bar-anchored Notifications Popout (standard SekaiPopup HUD style, matching WeatherPopup).
// Keeps the existing Notifications inner layout (grouped cards with stacked peeks,
// expand/collapse children, swipe/click/middle/right-click dismiss, Clear All stagger,
// Blade Runner empty quotes), with ZERO shaking animation and error-only auto-popout
// that auto-hides after 3 seconds unless hovered or clicked.
SekaiPopup {
    id: root

    property var notificationSource: null
    property var quickSource: null
    // True when opened automatically by an Error Notification (auto-hides after 3000ms).
    property bool autoPopped: false

    signal promoted()

    readonly property var notifications: root.notificationSource ? root.notificationSource.entries : []
    readonly property bool doNotDisturb: root.quickSource ? !root.quickSource.notificationsOn : false
    readonly property real cardW: 484
    readonly property real pad: 16
    readonly property real listMaxH: 470
    readonly property real listW: root.cardW - 10

    contentWidth: root.cardW + root.pad * 2
    contentHeight: {
        const emptyH = 148
        const rowsH = listModel.count > 0
            ? Math.min(root.listMaxH, Math.max(120, list.contentHeight + 12))
            : emptyH
        return root.pad + 42 + 12 + rowsH + root.pad
    }

    // Don't steal keyboard/focus grab while auto-popped for an error notification.
    grabFocus: !root.autoPopped

    // 3-second auto-hide timer for Error Notification auto-popouts (pauses while hovered).
    Timer {
        id: autoHideTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (root.open && root.autoPopped && !popupHover.hovered)
                root.closeRequested()
        }
    }

    function restartAutoHide() {
        if (root.open && root.autoPopped && !popupHover.hovered)
            autoHideTimer.restart()
    }

    onOpenChanged: {
        if (root.open) {
            nowMs = Date.now()
            syncNotifications()
            if (root.autoPopped)
                autoHideTimer.restart()
            else
                autoHideTimer.stop()
        } else {
            autoHideTimer.stop()
        }
    }

    onAutoPoppedChanged: {
        if (root.open && root.autoPopped && !popupHover.hovered)
            autoHideTimer.restart()
        else if (!root.autoPopped)
            autoHideTimer.stop()
    }

    // Keep relative timestamps ("now", "5m", "3h") fresh while open.
    property double nowMs: Date.now()
    Timer {
        interval: 30000
        repeat: true
        running: root.open
        onTriggered: root.nowMs = Date.now()
    }

    function ago(ms) {
        const s = Math.max(0, Math.floor((root.nowMs - ms) / 1000))
        if (s < 60)
            return "now"
        if (s < 3600)
            return Math.floor(s / 60) + "m"
        if (s < 86400)
            return Math.floor(s / 3600) + "h"
        return Math.floor(s / 86400) + "d"
    }

    // ===== App grouping (matches original QuickPanelFace inner layout) =====
    ListModel { id: listModel }

    property var expandedGroups: ({})

    function groupIdOf(n) {
        return n.app !== "" ? n.app : "#" + n.key
    }

    function toggleGroup(gid) {
        const m = Object.assign({}, expandedGroups)
        if (m[gid])
            delete m[gid]
        else
            m[gid] = true
        expandedGroups = m
    }

    function groupItems(gid) {
        return root.notifications.filter(n => groupIdOf(n) === gid)
    }

    function groupKeys(gid) {
        return groupItems(gid).map(n => n.key)
    }

    function groupsOf(list) {
        const order = []
        const map = Object.create(null)
        for (let i = 0; i < list.length; i++) {
            const gid = groupIdOf(list[i])
            if (!(gid in map)) {
                map[gid] = { gid: gid, count: 0, urgency: 0, n: list[i] }
                order.push(gid)
            }
            map[gid].count++
            map[gid].urgency = Math.max(map[gid].urgency, list[i].urgency)
        }
        return order.map(gid => map[gid])
    }

    function cardData(g) {
        return {
            gid: g.gid,
            key: g.n.key,
            app: g.n.app,
            title: g.n.title,
            body: g.n.body,
            time: g.n.time,
            urgency: g.urgency,
            icon: g.n.icon,
            groupCount: g.count
        }
    }

    function syncNotifications() {
        const incoming = groupsOf(root.notifications)
        const want = Object.create(null)
        for (let i = 0; i < incoming.length; i++)
            want[incoming[i].gid] = incoming[i].count

        let stale = false
        for (const gid in expandedGroups) {
            if (!(want[gid] > 1))
                stale = true
        }
        if (stale) {
            const m = {}
            for (const gid in expandedGroups) {
                if (want[gid] > 1)
                    m[gid] = true
            }
            expandedGroups = m
        }

        for (let i = listModel.count - 1; i >= 0; i--) {
            if (!(listModel.get(i).gid in want))
                listModel.remove(i)
        }

        for (let i = 0; i < incoming.length; i++) {
            const g = incoming[i]
            const n = g.n
            if (i < listModel.count && listModel.get(i).gid === g.gid) {
                const row = listModel.get(i)
                if (row.key !== n.key || row.app !== n.app || row.title !== n.title || row.body !== n.body
                        || row.urgency !== g.urgency || row.time !== n.time
                        || row.icon !== n.icon || row.groupCount !== g.count)
                    listModel.set(i, cardData(g))
                continue
            }
            let found = -1
            for (let j = i + 1; j < listModel.count; j++) {
                if (listModel.get(j).gid === g.gid) {
                    found = j
                    break
                }
            }
            if (found >= 0) {
                listModel.move(found, i, 1)
                listModel.set(i, cardData(g))
            } else {
                listModel.insert(i, cardData(g))
            }
        }
    }

    onNotificationsChanged: syncNotifications()
    Component.onCompleted: syncNotifications()

    function promoteIfAuto() {
        if (root.autoPopped) {
            autoHideTimer.stop()
            root.promoted()
        }
    }

    property bool clearing: false
    signal clearAllTriggered()

    Timer {
        id: clearAllTimer
        interval: 5 * 35 + 140 + 20
        onTriggered: {
            if (root.notificationSource)
                root.notificationSource.clearAll()
            root.clearing = false
            root.closeRequested()
        }
    }

    // ===== Card Content =====
    Item {
        id: bodyRoot
        x: root.pad
        y: root.pad
        width: root.cardW
        height: root.contentHeight - root.pad * 2

        HoverHandler {
            id: popupHover
            onHoveredChanged: {
                if (!root.open || !root.autoPopped)
                    return
                if (hovered)
                    autoHideTimer.stop()
                else
                    autoHideTimer.restart()
            }
        }

        // Header row: "// NOTIFICATIONS" (or "// CLEAR ALL" on hover) + DND toggle pill
        Item {
            id: headerRow
            width: parent.width
            height: 42

            readonly property bool canClear: root.notifications.length > 0 && !root.clearing
            readonly property bool clearHover: canClear && clearMa.containsMouse

            CyberBox {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(210, headerLabel.implicitWidth + 32)
                height: 36
                cutTR: 10
                cutBL: 8
                fillColor: headerRow.clearHover
                    ? root.mt.accentFrame
                    : Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.12)
                borderColor: headerRow.clearHover ? root.mt.accentYellow : root.mt.accentCyan
                borderWidth: 1.5

                Text {
                    id: headerLabel
                    anchors.centerIn: parent
                    text: headerRow.clearHover
                        ? "// CLEAR ALL"
                        : ("// NOTIFICATIONS" + (root.notifications.length > 0 ? " [" + root.notifications.length + "]" : ""))
                    color: headerRow.clearHover ? "#ffffff" : root.mt.accentCyan
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Black
                    font.letterSpacing: 1.1
                }

                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: headerRow.canClear ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        root.promoteIfAuto()
                        if (!headerRow.canClear)
                            return
                        root.clearing = true
                        root.clearAllTriggered()
                        clearAllTimer.restart()
                    }
                }
            }

            // Do Not Disturb toggle pill
            CyberBox {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: dndRow.implicitWidth + 24
                height: 36
                cutTR: 9
                cutBL: 7
                fillColor: root.doNotDisturb
                    ? root.mt.accentFrame
                    : (dndMa.containsMouse
                        ? Qt.rgba(root.mt.accentCyan.r, root.mt.accentCyan.g, root.mt.accentCyan.b, 0.16)
                        : Qt.rgba(1, 1, 1, 0.04))
                borderColor: root.doNotDisturb ? root.mt.accentYellow : root.mt.hudBorder
                borderWidth: 1.5

                Row {
                    id: dndRow
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.doNotDisturb ? "notifications_off" : "notifications"
                        size: 16
                        color: root.doNotDisturb ? "#ffffff" : root.mt.pInk
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.doNotDisturb ? "DND ON" : "DND"
                        color: root.doNotDisturb ? "#ffffff" : root.mt.pInk
                        font.family: root.mt.monoFontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 0.9
                    }
                }

                MouseArea {
                    id: dndMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.promoteIfAuto()
                        if (root.quickSource)
                            root.quickSource.toggleNotifications()
                    }
                }
            }
        }

        // Notifications inner bay (preserving original QuickPanelFace inner look)
        Item {
            id: listBay
            y: headerRow.height + 12
            width: parent.width
            height: parent.height - y

            readonly property bool empty: root.notifications.length === 0

            // Empty state quote
            Column {
                id: emptyNote

                readonly property bool shown: listBay.empty && !root.clearing
                readonly property var lines: [
                    "Nothing on the wire. Sector 4 is quiet.",
                    "No incoming dispatches. Rain keeps falling.",
                    "Voight-Kampff baseline steady. Zero alerts.",
                    "Terminal clear. All Nexus units accounted for.",
                    "Silence on the LAPD spinner frequency.",
                    "Off-world comms idle. Enjoy the neon."
                ]
                property string line: lines[0]

                function pick() {
                    let next = emptyNote.line
                    while (emptyNote.lines.length > 1 && next === emptyNote.line)
                        next = emptyNote.lines[Math.floor(Math.random() * emptyNote.lines.length)]
                    emptyNote.line = next
                }

                onShownChanged: if (shown) pick()
                Component.onCompleted: pick()

                anchors.centerIn: parent
                width: Math.min(parent.width - 24, 380)
                spacing: 8
                opacity: emptyNote.shown ? 1 : 0
                visible: opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: 200 } }

                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "bedtime"
                    size: 26
                    color: root.mt.pInkSub
                    opacity: 0.8
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: emptyNote.line
                    color: root.mt.pInkSub
                    font.family: root.mt.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }

            WheelScroll { scroller: list }

            ListView {
                id: list
                x: 0
                y: 0
                width: root.listW
                height: listBay.height
                clip: true
                spacing: 7
                boundsBehavior: Flickable.StopAtBounds
                model: listModel

                add: Transition {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 }
                }
                remove: Transition {
                    NumberAnimation { property: "opacity"; to: 0; duration: 140 }
                }
                displaced: Transition {
                    NumberAnimation { properties: "y"; duration: 240; easing.type: Easing.OutCubic }
                }

                footer: Item { width: root.listW; height: 6 }

                delegate: Item {
                    id: row

                    required property int index
                    required property string gid
                    required property var key
                    required property string app
                    required property string title
                    required property string body
                    required property double time
                    required property int urgency
                    required property string icon
                    required property int groupCount

                    readonly property bool group: groupCount > 1
                    readonly property bool open: group && root.expandedGroups[gid] === true
                    readonly property real headerH: 95.06

                    width: root.listW
                    height: headerH + (open ? 7 + childCol.implicitHeight : (group ? 8 : 0))
                    clip: true
                    Behavior on height {
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }

                    property real peekShow: row.open ? 0 : 1
                    Behavior on peekShow { NumberAnimation { duration: 150 } }

                    // Stacked peek rectangles behind collapsed groups
                    Rectangle {
                        visible: row.group
                        opacity: row.peekShow * head.slideOpacity
                        x: 9 + head.slideX
                        y: row.headerH - 30
                        width: root.listW - 18
                        height: 35
                        radius: root.mt.quickRadiusInner
                        color: Qt.darker(root.mt.hudSurface, 1.2)
                        border.width: 1
                        border.color: Qt.rgba(root.mt.accentFrame.r, root.mt.accentFrame.g, root.mt.accentFrame.b, 0.4)
                        antialiasing: true
                    }

                    Rectangle {
                        visible: row.group
                        opacity: row.peekShow * head.slideOpacity
                        x: 18 + head.slideX
                        y: row.headerH - 30
                        width: root.listW - 36
                        height: 38
                        radius: root.mt.quickRadiusInner
                        color: Qt.darker(root.mt.hudSurface, 1.35)
                        border.width: 1
                        border.color: Qt.rgba(root.mt.accentFrame.r, root.mt.accentFrame.g, root.mt.accentFrame.b, 0.3)
                        antialiasing: true
                    }

                    NotificationCard {
                        id: head

                        cardWidth: root.listW
                        key: row.key
                        app: row.app
                        title: row.open ? row.groupCount + " notifications" : row.title
                        body: row.open ? "Swipe to clear them all" : row.body
                        time: row.time
                        urgency: row.urgency
                        icon: row.icon
                        agoText: root.ago(row.time)
                        groupCount: row.groupCount
                        expanded: row.open
                        blocked: root.clearing
                        clearIndex: row.index

                        onDismissed: {
                            root.promoteIfAuto()
                            if (!root.notificationSource)
                                return
                            if (row.group)
                                root.notificationSource.dismissMany(root.groupKeys(row.gid))
                            else
                                root.notificationSource.dismiss(row.key)
                        }
                        onToggled: {
                            root.promoteIfAuto()
                            root.toggleGroup(row.gid)
                        }
                        onActivated: {
                            root.promoteIfAuto()
                            if (!root.notificationSource)
                                return
                            if (root.notificationSource.activate(row.key))
                                root.closeRequested()
                            else
                                root.notificationSource.dismiss(row.key)
                        }

                        Connections {
                            target: root
                            function onClearAllTriggered() { head.clearOut() }
                        }
                    }

                    Column {
                        id: childCol
                        x: 12
                        y: row.headerH + 7
                        spacing: 7
                        opacity: row.open ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 160 } }

                        Repeater {
                            model: row.open ? root.groupItems(row.gid) : []

                            delegate: NotificationCard {
                                required property var modelData

                                cardWidth: root.listW - 14
                                key: modelData.key
                                app: modelData.app
                                title: modelData.title
                                body: modelData.body
                                time: modelData.time
                                urgency: modelData.urgency
                                icon: modelData.icon
                                agoText: root.ago(modelData.time)
                                blocked: root.clearing
                                onDismissed: {
                                    root.promoteIfAuto()
                                    if (root.notificationSource)
                                        root.notificationSource.dismiss(modelData.key)
                                }
                                onActivated: {
                                    root.promoteIfAuto()
                                    if (!root.notificationSource)
                                        return
                                    if (root.notificationSource.activate(modelData.key))
                                        root.closeRequested()
                                    else
                                        root.notificationSource.dismiss(modelData.key)
                                }
                            }
                        }
                    }
                }
            }

            // Scrollbar indicator
            Rectangle {
                visible: !listBay.empty && list.visibleArea.heightRatio < 1
                x: root.cardW - 6
                y: list.visibleArea.yPosition * listBay.height
                width: 4
                height: Math.max(28, list.visibleArea.heightRatio * listBay.height)
                radius: 2
                color: root.mt.pSurfaceRing
                antialiasing: true
            }
        }
    }
}
