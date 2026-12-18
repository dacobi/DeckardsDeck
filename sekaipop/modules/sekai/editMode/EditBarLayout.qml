import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Edit Desktop's BAR tab (EditTray.qml). On the left, loose on the shelf with
// no box round them: the bar's STYLE (Float / Straight / Transparent / Capsule)
// and its POSITION (top / right / bottom / left), a row of four little screen
// drawings each (EditPickKey.qml, the same ScreenGlyph the Settings Panel uses). Click one and
// the bar changes at once; hovering one shows its name. They are the very same
// switches as Settings Panel -> Bar -> Style / Position (BarStyleService.qml and
// BarPositionService.qml), so the two always agree. To the right: arrange the bar's modules into its
// three zones, LEFT, CENTER and RIGHT (on a standing bar: top, middle and
// bottom), or take them off the bar. One lane per zone plus an OFF lane, one
// keycap per module (EditBarChip.qml):
//
//   drag a keycap     move it, within its lane or into another one; drop it
//                     in OFF to take it off the bar, or from OFF onto a zone
//                     to put it back
//   click a keycap    on the bar: send it to the next zone; in OFF: put it back
//   right click       take it off the bar
//   RESET             the default bar (its modules back on, in the default order)
//   CLEAR ALL         every module off the bar (they land in OFF; RESET brings the default back)
//
// "Off the bar" is the very same switch as Settings Panel -> Bar -> Modules
// (SettingsService "bar.<module>"), so the two always agree (with separate bars
// OFF is this monitor's own list: the Settings switch stays the master one). A module that is
// off remembers its zone; putting it back by click returns it there. The
// arrangement is BarLayoutService.qml's (saved; shared by every monitor's bar,
// unless Settings -> Bar -> "Separate bar per monitor" is on, then this shelf
// edits the bar of the monitor it is open on and no other); the bar in the card
// above follows it as soon as a keycap lands.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    // The monitor this shelf is open on (the bar it edits when the bars are separate).
    readonly property string screenName: EditMode.screenName

    readonly property var zoneNames: ["left", "center", "right"]
    // The lanes, left to right: the three zones, then the modules that are off.
    readonly property var laneNames: ["left", "center", "right", "off"]
    readonly property var zoneTitles: ({ left: "LEFT", center: "CENTER", right: "RIGHT", off: "OFF" })
    readonly property real laneGap: 12
    readonly property real chipH: 32

    // ===== style and position =====
    // The strip of controls on the left, and the open space before the lanes
    // start. The lanes get what is left (lanesW).
    readonly property real ctlW: 244
    readonly property real ctlGap: 26
    readonly property real lanesW: Math.max(0, root.width - root.ctlW - root.ctlGap)
    readonly property real headerH: 26
    readonly property real headerGap: 6
    readonly property real lanesY: root.headerH + root.headerGap
    readonly property real laneH: Math.max(76, root.height - root.lanesY)

    // What the pointer is over ("" = nothing), so the heading can name it.
    property string styleHover: ""
    property string positionHover: ""

    // ===== keycap sizes =====
    readonly property real flowSpacing: 6
    // The keycaps start 28px down in a lane and keep 6px clear of its bottom edge.
    readonly property int maxRows: Math.max(1, Math.floor((root.laneH - 28 - 6 + root.flowSpacing) / (root.chipH + root.flowSpacing)))
    property var chipWidths: ({})
    property real iconW: 44

    function measure() {
        const o = {}
        let changed = false
        for (let i = 0; i < measurer.count; i++) {
            const c = measurer.itemAt(i)
            if (!c)
                continue
            o[c.moduleId] = c.fullWidth
            if (root.chipWidths[c.moduleId] !== c.fullWidth)
                changed = true
            if (root.iconW !== c.iconWidth)
                root.iconW = c.iconWidth
        }
        if (changed)
            root.chipWidths = o
    }

    Repeater {
        id: measurer
        model: BarLayoutService.modules

        EditBarChip {
            required property var modelData

            visible: false
            moduleId: modelData.id
            onFullWidthChanged: root.measure()
        }

        onItemAdded: root.measure()
    }

    function chipWidth(id, compact) {
        return compact ? root.iconW : (root.chipWidths[id] ?? 120)
    }

    // ===== lane sizes =====
    function weight(zone) {
        return Math.max(2, root.idsIn(zone).length + 0.5)
    }

    // How many rows `ids` take when they are wrapped at `w` pixels (the same
    // rule as the Flow the lanes use).
    function rowsFor(ids, w, compact) {
        let rows = 1
        let x = 0
        for (const id of ids) {
            const cw = root.chipWidth(id, compact)
            if (x > 0 && x + cw > w) {
                rows++
                x = 0
            }
            x += cw + root.flowSpacing
        }
        return rows
    }

    // The narrowest the lane can be while its keycaps still fit in maxRows.
    function laneMin(zone, compact) {
        const ids = root.idsIn(zone)
        if (ids.length === 0)
            return compact ? 68 : 96
        let lo = 0
        let hi = 0
        for (const id of ids) {
            lo = Math.max(lo, root.chipWidth(id, compact))
            hi += root.chipWidth(id, compact) + root.flowSpacing
        }
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2)
            if (root.rowsFor(ids, mid, compact) <= root.maxRows)
                hi = mid
            else
                lo = mid + 1
        }
        return lo + 20
    }

    // When the keycaps with their names would not all fit (a small screen, or
    // a lane with many in it), every keycap shows only its icon instead: the
    // name is in the tooltip. Nothing ever has to scroll or leave its lane.
    readonly property bool compact: {
        let sum = 0
        for (const z of root.laneNames)
            sum += root.laneMin(z, false)
        return root.lanesW > 0 && sum > root.lanesW - 3 * root.laneGap
    }

    function laneWidth(zone) {
        const avail = root.lanesW - 3 * root.laneGap
        let sumMin = 0
        let sumWeight = 0
        for (const z of root.laneNames) {
            sumMin += root.laneMin(z, root.compact)
            sumWeight += root.weight(z)
        }
        const mine = root.laneMin(zone, root.compact)
        if (sumMin >= avail)
            return Math.max(0, avail * mine / Math.max(1, sumMin))
        return mine + (avail - sumMin) * root.weight(zone) / sumWeight
    }

    // ===== the name of an icon-only keycap =====
    property string tipId: ""
    property real tipX: 0
    property real tipY: 0

    function showTip(id, item) {
        const p = item.mapToItem(root, item.width / 2, 0)
        root.tipId = id
        root.tipX = p.x
        root.tipY = p.y
    }

    function hideTip(id) {
        if (root.tipId === id)
            root.tipId = ""
    }

    // ===== what is where =====
    function isOn(id) {
        return BarLayoutService.isOn(id, root.screenName)
    }

    // The keycaps of a lane, in order: the modules that are on the bar and sit
    // in that zone, or (for "off") every module that has been taken off.
    function idsIn(zone) {
        if (zone === "off")
            return BarLayoutService.modules.map(m => m.id).filter(id => !root.isOn(id))
        return BarLayoutService.layoutFor(root.screenName)[zone].filter(id => root.isOn(id))
    }

    // Where in the zone's full list (which also holds the modules that are
    // off) the `before`-th visible keycap is: `track` counts only what you see.
    function fullIndex(zone, id, before) {
        const full = BarLayoutService.layoutFor(root.screenName)[zone].filter(x => x !== id)
        const vis = full.filter(x => root.isOn(x))
        if (before < vis.length)
            return full.indexOf(vis[before])
        return vis.length > 0 ? full.indexOf(vis[vis.length - 1]) + 1 : full.length
    }

    // ===== dragging =====
    property string dragId: ""
    // The pointer, and where on the keycap it took hold, in this item's pixels.
    property real dragX: 0
    property real dragY: 0
    property real grabX: 0
    property real grabY: 0
    // Where it would land right now ("" = nowhere, it would be dropped back).
    property string dropZone: ""
    property int dropIndex: 0
    property real markerX: 0
    property real markerY: 0

    function beginDrag(id, gx, gy) {
        root.tipId = ""
        root.dragId = id
        root.grabX = gx
        root.grabY = gy
        root.dropZone = ""
    }

    function laneAt(px) {
        let best = 0
        let bestDist = 1e9
        for (let i = 0; i < 4; i++) {
            const l = lanes.itemAt(i)
            if (!l)
                continue
            const lx = laneRow.x + l.x
            const d = px < lx ? lx - px : (px > lx + l.width ? px - (lx + l.width) : 0)
            if (d < bestDist) {
                bestDist = d
                best = i
            }
        }
        return best
    }

    // Works out where the dragged keycap would land: the lane under the
    // pointer, and its place among that lane's other keycaps (reading order:
    // a keycap is "before" the pointer when it is on a row above it, or on the
    // same row and left of it).
    function track(px, py) {
        root.dragX = px
        root.dragY = py
        // Far above or below the shelf: let go there and nothing happens.
        if (py < -90 || py > root.height + 50) {
            root.dropZone = ""
            return
        }
        const li = root.laneAt(px)
        const lane = lanes.itemAt(li)
        if (!lane)
            return
        const zone = root.laneNames[li]
        // OFF has no order: dropping anywhere in it is enough.
        if (zone === "off") {
            root.dropZone = "off"
            root.dropIndex = 0
            return
        }
        const ids = root.idsIn(zone)

        let before = 0
        let mx = laneRow.x + lane.x + 10
        let my = laneRow.y + 28
        for (let i = 0; i < ids.length; i++) {
            if (ids[i] === root.dragId)
                continue
            const c = lane.chipAt(i)
            if (!c)
                continue
            const p = c.mapToItem(root, 0, 0)
            const belowRow = py > p.y + root.chipH
            const inRow = !belowRow && py >= p.y
            if (belowRow || (inRow && px > p.x + c.width / 2)) {
                before++
                mx = p.x + c.width + 5
                my = p.y
            } else {
                mx = p.x - 5
                my = p.y
                break
            }
        }
        root.dropZone = zone
        root.dropIndex = before
        root.markerX = mx
        root.markerY = my
    }

    function endDrag() {
        const id = root.dragId
        const zone = root.dropZone
        const index = root.dropIndex
        root.dragId = ""
        root.dropZone = ""
        if (id === "" || zone === "")
            return
        // (After this handler: the keycap that is being let go is rebuilt by the move.)
        Qt.callLater(() => {
            if (zone === "off") {
                BarLayoutService.setOff(id, true, root.screenName)
                return
            }
            // Dropped from OFF (or back on the bar): switch it on first.
            BarLayoutService.setOff(id, false, root.screenName)
            BarLayoutService.move(id, zone, root.fullIndex(zone, id, index), root.screenName)
        })
    }

    function cancelDrag() {
        root.dragId = ""
        root.dropZone = ""
    }

    // A click: on the bar, on to the next zone (at its end); in OFF, back on the
    // bar in the zone it had.
    function nudge(id) {
        if (!root.isOn(id)) {
            Qt.callLater(() => BarLayoutService.setOff(id, false, root.screenName))
            return
        }
        const next = root.zoneNames[(root.zoneNames.indexOf(BarLayoutService.zoneOf(id, root.screenName)) + 1) % 3]
        Qt.callLater(() => BarLayoutService.move(id, next, 9999, root.screenName))
    }

    // Right click: off the bar.
    function remove(id) {
        if (root.isOn(id))
            Qt.callLater(() => BarLayoutService.setOff(id, true, root.screenName))
    }

    // ===== style and position =====
    readonly property var styleOptions: [
        { id: "float", label: "Float", variant: "float" },
        { id: "straight", label: "Straight", variant: "straight" },
        { id: "transparent", label: "Transparent", variant: "transparent" },
        { id: "capsule", label: "Capsule", variant: "capsule" }
    ]

    readonly property var positionOptions: [
        { id: "top", label: "Top" },
        { id: "right", label: "Right" },
        { id: "bottom", label: "Bottom" },
        { id: "left", label: "Left" }
    ]

    function labelFor(options, id) {
        for (const o of options) {
            if (o.id === id)
                return o.label
        }
        return ""
    }

    Column {
        id: controls
        x: 6
        width: root.ctlW - 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 26

        Column {
            spacing: 9

            EditPickHead {
                title: "STYLE"
                value: root.styleHover !== "" ? root.labelFor(root.styleOptions, root.styleHover)
                    : root.labelFor(root.styleOptions, BarStyleService.style)
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.styleOptions

                    EditPickKey {
                        required property var modelData

                        // The drawing needs an edge; style is shown on the top one, as in Settings.
                        edge: "top"
                        variant: modelData.variant
                        on: BarStyleService.style === modelData.id
                        onPicked: BarStyleService.setStyle(modelData.id)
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

        Column {
            spacing: 9

            EditPickHead {
                title: "POSITION"
                value: root.positionHover !== "" ? root.labelFor(root.positionOptions, root.positionHover)
                    : root.labelFor(root.positionOptions, BarPositionService.position)
            }

            Row {
                spacing: 8

                Repeater {
                    model: root.positionOptions

                    EditPickKey {
                        required property var modelData

                        edge: modelData.id
                        on: BarPositionService.position === modelData.id
                        onPicked: BarPositionService.setPosition(modelData.id)
                        onHoveredChanged: {
                            if (hovered)
                                root.positionHover = modelData.id
                            else if (root.positionHover === modelData.id)
                                root.positionHover = ""
                        }
                    }
                }
            }
        }
    }

    // ===== dedicated lanes header strip: label + RESET / CLEAR ALL =====
    Item {
        id: laneHeader
        x: root.ctlW + root.ctlGap
        y: 0
        width: root.lanesW
        height: root.headerH

        Text {
            x: 2
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, keyRow.x - 10)
            elide: Text.ElideRight
            text: laneHeader.width >= 520 ? "BAR MODULES \u002f\u002f DRAG TO MOVE \u00b7 CLICK NEXT \u00b7 R-CLICK REMOVE" : "BAR MODULES"
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.72)
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 1.1
        }

        Row {
            id: keyRow
            layoutDirection: Qt.RightToLeft
            spacing: 8
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Item {
                id: resetKey
                visible: (BarLayoutService.customizedFor(root.screenName) || root.idsIn("off").some(id => BarLayoutService.onByDefault(id))) && root.dragId === ""
                width: 78
                height: 24

                Pill {
                    anchors.fill: parent
                    cornerRadius: 8
                    ringWidth: 3
                    shadowDy: 2
                    pressed: resetArea.pressed
                    fillColor: resetArea.containsMouse ? mt.pSurfaceHover : mt.pSurface

                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "restart_alt"
                            size: 13
                            weight: 700
                            color: mt.pInk
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "RESET"
                            color: mt.pInk
                            font.family: mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }
                    }
                }

                MouseArea {
                    id: resetArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: BarLayoutService.resetAll(root.screenName)
                }
            }

            Item {
                id: clearKey
                visible: root.dragId === "" && root.zoneNames.some(z => root.idsIn(z).length > 0)
                width: 92
                height: 24

                Pill {
                    anchors.fill: parent
                    cornerRadius: 8
                    ringWidth: 3
                    shadowDy: 2
                    pressed: clearArea.pressed
                    fillColor: clearArea.containsMouse ? mt.pSurfaceHover : mt.pSurface

                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "delete_sweep"
                            size: 13
                            weight: 700
                            color: mt.pInk
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "CLEAR ALL"
                            color: mt.pInk
                            font.family: mt.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }
                    }
                }

                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: BarLayoutService.clearAll(root.screenName)
                }
            }
        }
    }

    // ===== the lanes =====
    Row {
        id: laneRow
        x: root.ctlW + root.ctlGap
        y: root.lanesY
        spacing: root.laneGap

        Repeater {
            id: lanes
            model: root.laneNames

            Item {
                id: lane

                required property string modelData
                readonly property string zone: lane.modelData
                readonly property bool hot: root.dragId !== "" && root.dropZone === lane.zone

                width: root.laneWidth(lane.zone)
                height: root.laneH

                Behavior on width {
                    NumberAnimation { duration: 180; easing.type: Easing.OutQuad }
                }

                function chipAt(i) {
                    return rep.itemAt(i)
                }

                CyberBox {
                    anchors.fill: parent
                    cutTR: 10
                    cutBL: 8
                    fillColor: lane.hot
                        ? Qt.tint(Qt.alpha(mt.hudSurface, 0.90),
                                  Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.24))
                        : Qt.alpha(mt.hudSurface, 0.64)
                    borderWidth: lane.hot ? 1.8 : 1.2
                    borderColor: lane.hot ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.72)

                    Rectangle {
                        x: 0
                        y: 0
                        width: Math.min(18, parent.width - 12)
                        height: 2
                        color: lane.zone === "off" ? mt.accentYellow : mt.accentCyan
                        opacity: lane.hot ? 1.0 : 0.65
                    }
                }

                Text {
                    x: 10
                    y: 7
                    width: Math.max(0, parent.width - 20)
                    elide: Text.ElideRight
                    text: root.zoneTitles[lane.zone]
                    color: lane.zone === "off" ? mt.accentYellow : mt.accentCyan
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                }

                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 8
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 10
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: root.idsIn(lane.zone).length === 0 && root.dragId === ""
                    text: lane.zone === "off"
                        ? (lane.width < 92 ? "empty" : "nothing removed")
                        : "drop modules here"
                    color: mt.pInkSub
                    font.family: mt.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                Flickable {
                    id: laneFlick
                    x: 10
                    y: 28
                    width: Math.max(0, lane.width - 20)
                    height: Math.max(0, lane.height - 34)
                    clip: true
                    flickableDirection: Flickable.VerticalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    contentWidth: width
                    contentHeight: chipFlow.implicitHeight

                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            const hi = Math.max(0, laneFlick.contentHeight - laneFlick.height)
                            if (hi <= 0)
                                return
                            laneFlick.cancelFlick()
                            laneFlick.contentY = Math.max(0, Math.min(hi, laneFlick.contentY - mt.wheelPx(event)))
                            event.accepted = true
                        }
                    }

                    Flow {
                        id: chipFlow
                        width: laneFlick.width
                        spacing: root.flowSpacing

                        Repeater {
                            id: rep
                            model: root.idsIn(lane.zone)

                            EditBarChip {
                                required property string modelData

                                moduleId: modelData
                                editor: root
                                iconOnly: root.compact
                                lifted: root.dragId === modelData
                                off: lane.zone === "off"
                            }
                        }
                    }
                }

                // Slim cyan scroll thumb when chips overflow vertically (e.g. after CLEAR ALL).
                Rectangle {
                    readonly property real maxS: Math.max(0, laneFlick.contentHeight - laneFlick.height)
                    visible: maxS > 1
                    anchors.right: parent.right
                    anchors.rightMargin: 3
                    y: laneFlick.y + (maxS > 0 ? (laneFlick.contentY / maxS) * Math.max(0, laneFlick.height - height) : 0)
                    width: 3
                    height: Math.max(18, laneFlick.height * laneFlick.height / Math.max(1, laneFlick.contentHeight))
                    color: mt.accentCyan
                    opacity: 0.65
                }
            }
        }
    }

    // ===== where it would land =====
    Rectangle {
        visible: root.dragId !== "" && root.dropZone !== "" && root.dropZone !== "off"
        x: root.markerX - 2
        y: root.markerY - 2
        width: 4
        height: root.chipH + 4
        radius: 2
        color: mt.accentMint
        border.width: 1
        border.color: mt.pLine
        z: 20
    }

    // ===== the keycap in the hand =====
    EditBarChip {
        visible: root.dragId !== ""
        moduleId: root.dragId
        ghost: true
        iconOnly: root.compact
        x: root.dragX - root.grabX
        y: root.dragY - root.grabY
        z: 30
    }

    // ===== the tooltip of an icon-only keycap =====
    Pill {
        id: tip
        visible: root.tipId !== "" && root.dragId === ""
        width: tipText.implicitWidth + 24
        height: 26
        cornerRadius: 9
        ringWidth: 3
        shadowDy: 3
        fillColor: mt.pSurface
        x: Math.max(0, Math.min(root.width - tip.width, root.tipX - tip.width / 2))
        y: root.tipY - tip.height - 8
        z: 40

        Text {
            id: tipText
            anchors.centerIn: parent
            text: BarLayoutService.labelOf(root.tipId)
            color: mt.pInk
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
        }
    }
}
