import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Reusable cyberpunk XMMS-style Playlist panel for Echoes Of XMMS (EOX).
// Rendered INSIDE the composite EoxWindow when snapped (0ms lag, 0px gap)
// and inside its own FloatingWindow (EoxPlaylistWindow) when detached ("free").
Item {
    id: face

    readonly property var mt: Theme.of(QsWindow.window)
    readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")

    property bool docked: false
    property bool shaded: false
    property int selectedIndex: -1
    property bool addMenuOpen: false
    property bool urlBarOpen: false
    readonly property bool urlInputActive: face.urlBarOpen && !face.shaded && urlInput.activeFocus
    readonly property bool resizingDocked: face.docked && !face.shaded && resizeArea.pressed

    function openUrlBar() {
        if (!EoxService.ytdlpEnabled || face.shaded)
            return
        face.addMenuOpen = false
        face.urlBarOpen = true
        Qt.callLater(() => {
            urlInput.forceActiveFocus()
            urlInput.selectAll()
        })
    }

    function submitUrl() {
        const raw = String(urlInput.text || "").trim()
        if (raw === "")
            return
        if (EoxService.addStreamUrl(raw, EoxService.playlist.length === 0)) {
            urlInput.text = ""
            face.urlBarOpen = false
        }
    }

    // Forward keystrokes routed from parent EoxWindow when docked inside a non-grabbing PopupWindow.
    function handleExternalKey(event) {
        if (!face.urlBarOpen || face.shaded)
            return false
        if (urlInput.activeFocus)
            return true
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        if (event.key === Qt.Key_Escape) {
            face.urlBarOpen = false
            event.accepted = true
            return true
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            face.submitUrl()
            event.accepted = true
            return true
        }
        if (ctrl && event.key === Qt.Key_V) {
            urlInput.paste()
            event.accepted = true
            return true
        }
        if (ctrl && event.key === Qt.Key_A) {
            urlInput.selectAll()
            event.accepted = true
            return true
        }
        if (event.key === Qt.Key_Backspace) {
            if (urlInput.selectedText.length > 0) {
                urlInput.remove(urlInput.selectionStart, urlInput.selectionEnd)
            } else if (urlInput.text.length > 0) {
                urlInput.text = urlInput.text.slice(0, -1)
            }
            event.accepted = true
            return true
        }
        if (!ctrl && event.text && event.text.length > 0 && event.text.charCodeAt(0) >= 32) {
            if (urlInput.selectedText.length > 0)
                urlInput.remove(urlInput.selectionStart, urlInput.selectionEnd)
            urlInput.text = urlInput.text + event.text
            event.accepted = true
            return true
        }
        event.accepted = true
        return true
    }

    onShadedChanged: {
        if (face.shaded) {
            face.addMenuOpen = false
            face.urlBarOpen = false
        }
    }

    Connections {
        target: EoxService
        function onYtdlpEnabledChanged() {
            if (!EoxService.ytdlpEnabled) {
                face.addMenuOpen = false
                face.urlBarOpen = false
            }
        }
        function onUrlBarFocusSeqChanged() {
            if (face.visible && !face.shaded && EoxService.ytdlpEnabled)
                face.openUrlBar()
        }
    }

    signal dragRequested()
    signal resizeRequested()
    signal tearGhostBegin(real dx, real dy)
    signal tearGhostMove(real dx, real dy)
    signal tearGhostDrop(real dx, real dy)
    signal dockedResizeApplied(real newW, real newH)
    signal dockedResizeFinished(real deltaW)

    component PlBtn: Item {
        id: pb
        property string label: ""
        property string icon: ""
        property bool accent: false
        signal clicked()

        CyberBox {
            anchors.fill: parent
            cutTR: 5
            cutBL: 4
            fillColor: pbArea.pressed
                ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.30)
                : (pbArea.containsMouse
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
                    : Qt.darker(mt.hudSurface, 1.35))
            borderWidth: pbArea.containsMouse ? 1.4 : 1.0
            borderColor: (pb.accent || pbArea.containsMouse) ? mt.accentCyan : Qt.alpha(mt.hudBorder, 0.78)
        }

        Row {
            anchors.centerIn: parent
            spacing: 4
            MaterialIcon {
                visible: pb.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: pb.icon
                size: 13
                color: (pb.accent || pbArea.containsMouse) ? mt.accentCyan : mt.ink
            }
            Text {
                visible: pb.label !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: pb.label
                color: (pb.accent || pbArea.containsMouse) ? mt.accentCyan : mt.ink
                font.family: mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Black
                font.letterSpacing: 0.5
            }
        }

        MouseArea {
            id: pbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pb.clicked()
        }
    }

    // Outer cyberpunk chassis
    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 10
        fillColor: Qt.alpha(mt.hudSurface, 0.94)
        borderWidth: 1.8
        borderColor: mt.hudBorder

        Image {
            anchors.fill: parent
            anchors.margins: 6
            source: face.hudDotTile
            fillMode: Image.Tile
            mipmap: true
            opacity: 0.22
        }

        Rectangle { x: 0; y: 0; width: 22; height: 2.5; color: mt.accentCyan }
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 24
            height: 2.5
            color: mt.accentYellow
        }
    }

    // Titlebar (normal mode): free drag (>=4px) when undocked, tear-off (>=16px) when docked,
    // double-click to toggle Playlist shade mode.
    Item {
        id: plHeader
        visible: !face.shaded
        x: 8
        y: 4
        width: parent.width - 16
        height: 24

        MouseArea {
            id: dragArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

            property real pressX: 0
            property real pressY: 0
            property bool ghosting: false
            property bool dragStarted: false

            onEntered: {
                if (face.docked)
                    EoxService.prepareWindowAnchor()
            }

            onPressed: mouse => {
                pressX = mouse.x
                pressY = mouse.y
                ghosting = false
                dragStarted = false
                if (face.docked)
                    EoxService.prepareWindowAnchor()
            }

            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const dx = mouse.x - pressX
                const dy = mouse.y - pressY
                if (!face.docked) {
                    if (!dragStarted && Math.hypot(dx, dy) >= 4) {
                        dragStarted = true
                        face.dragRequested()
                    }
                    return
                }
                if (!ghosting) {
                    if (Math.hypot(dx, dy) >= 16) {
                        ghosting = true
                        face.tearGhostBegin(dx, dy)
                    }
                    return
                }
                face.tearGhostMove(dx, dy)
            }

            onReleased: mouse => {
                if (!face.docked)
                    return
                const wasGhosting = ghosting
                ghosting = false
                if (wasGhosting)
                    face.tearGhostDrop(mouse.x - pressX, mouse.y - pressY)
            }

            onCanceled: {
                if (ghosting) {
                    ghosting = false
                    face.tearGhostDrop(0, 0)
                }
            }

            onDoubleClicked: EoxService.togglePlaylistShade()
        }

        Rectangle {
            x: 2
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 14
            radius: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
            border.width: 1
            border.color: mt.accentCyan
            Text {
                anchors.centerIn: parent
                text: "PL"
                color: mt.accentCyan
                font.family: mt.monoFontFamily
                font.pixelSize: 8
                font.weight: Font.Black
            }
        }

        CyberStripe {
            x: 32
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(8, plTitle.x - 40)
            height: 6
            barWidth: 2
            gap: 3
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
        }

        Text {
            id: plTitle
            anchors.centerIn: parent
            text: "EOX // PLAYLIST (" + EoxService.playlist.length + ")"
            color: mt.ink
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Black
            font.letterSpacing: 1.4
        }

        CyberStripe {
            x: plTitle.x + plTitle.width + 8
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(8, plControls.x - x - 8)
            height: 6
            barWidth: 2
            gap: 3
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
        }

        Row {
            id: plControls
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            PlBtn {
                width: 18
                height: 16
                icon: "keyboard_arrow_up"
                onClicked: EoxService.togglePlaylistShade()
            }

            PlBtn {
                id: plCloseBtn
                width: 18
                height: 16
                icon: "close"
                accent: true
                onClicked: EoxService.setPlaylistOpen(false)
            }
        }
    }

    // ===== SHADE MODE MINI BAR (36px, matching EoxFace shade strip) =====
    Item {
        id: plShadeBar
        visible: face.shaded
        anchors.fill: parent

        // Drag (>=4px free / >=16px docked tear-off) + double-click to expand Playlist
        MouseArea {
            id: shadeDragArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

            property real pressX: 0
            property real pressY: 0
            property bool ghosting: false
            property bool dragStarted: false

            onEntered: {
                if (face.docked)
                    EoxService.prepareWindowAnchor()
            }

            onPressed: mouse => {
                pressX = mouse.x
                pressY = mouse.y
                ghosting = false
                dragStarted = false
                if (face.docked)
                    EoxService.prepareWindowAnchor()
            }

            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const dx = mouse.x - pressX
                const dy = mouse.y - pressY
                if (!face.docked) {
                    if (!dragStarted && Math.hypot(dx, dy) >= 4) {
                        dragStarted = true
                        face.dragRequested()
                    }
                    return
                }
                if (!ghosting) {
                    if (Math.hypot(dx, dy) >= 16) {
                        ghosting = true
                        face.tearGhostBegin(dx, dy)
                    }
                    return
                }
                face.tearGhostMove(dx, dy)
            }

            onReleased: mouse => {
                if (!face.docked)
                    return
                const wasGhosting = ghosting
                ghosting = false
                if (wasGhosting)
                    face.tearGhostDrop(mouse.x - pressX, mouse.y - pressY)
            }

            onCanceled: {
                if (ghosting) {
                    ghosting = false
                    face.tearGhostDrop(0, 0)
                }
            }

            onDoubleClicked: EoxService.togglePlaylistShade()
        }

        Rectangle {
            id: shadeBadge
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 18
            radius: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.18)
            border.width: 1
            border.color: mt.accentCyan
            Text {
                anchors.centerIn: parent
                text: "PL"
                color: mt.accentCyan
                font.family: mt.monoFontFamily
                font.pixelSize: 9
                font.weight: Font.Black
            }
        }

        Text {
            anchors.left: shadeBadge.right
            anchors.leftMargin: 8
            anchors.right: shadeCountText.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: EoxService.currentTrack
                ? EM.displayTitle(EoxService.currentTrack, EoxService.currentIndex)
                : (EoxService.playlist.length > 0
                    ? ("PLAYLIST READY — " + EoxService.playlist.length + " TRACKS")
                    : "PLAYLIST EMPTY — DROP FILES")
            color: mt.accentCyan
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Bold
        }

        Text {
            id: shadeCountText
            anchors.right: shadeControls.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: EoxService.playlist.length > 0
                ? ((EoxService.currentIndex >= 0 ? (EoxService.currentIndex + 1) : 0) + "/" + EoxService.playlist.length)
                : "0/0"
            color: mt.accentMint
            font.family: mt.monoFontFamily
            font.pixelSize: 10
            font.weight: Font.Black
        }

        Row {
            id: shadeControls
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            PlBtn {
                width: 18
                height: 20
                icon: "keyboard_arrow_down"
                onClicked: EoxService.togglePlaylistShade()
            }

            PlBtn {
                width: 18
                height: 20
                icon: "close"
                accent: true
                onClicked: EoxService.setPlaylistOpen(false)
            }
        }
    }

    // Smoked-glass LCD track list viewport
    CyberBox {
        id: listWell
        visible: !face.shaded
        x: 10
        y: 32
        width: parent.width - 20
        height: Math.max(56, parent.height - ((face.urlBarOpen && EoxService.ytdlpEnabled) ? 112 : 78))
        cutTR: 6
        cutBL: 6
        fillColor: Qt.rgba(0.02, 0.04, 0.07, 0.96)
        borderWidth: 1.4
        borderColor: Qt.alpha(mt.accentCyan, 0.52)

        ListView {
            id: trackList
            anchors.fill: parent
            anchors.margins: 5
            clip: true
            model: EoxService.playlist.length
            spacing: 2

            property real savedContentY: 0
            property bool _restoringScroll: false

            onContentYChanged: {
                if (!_restoringScroll && count > 0)
                    savedContentY = Math.max(0, contentY)
            }
            onCountChanged: {
                if (count <= 0) {
                    savedContentY = 0
                    return
                }
                const targetY = savedContentY
                Qt.callLater(() => {
                    const maxY = Math.max(0, trackList.contentHeight - trackList.height)
                    trackList._restoringScroll = true
                    trackList.contentY = Math.max(0, Math.min(targetY, maxY))
                    trackList._restoringScroll = false
                })
            }

            delegate: Item {
                id: rowItem
                required property int index
                readonly property var track: EoxService.playlist[rowItem.index] ?? null
                readonly property bool isCurrent: index === EoxService.currentIndex
                readonly property bool isSelected: index === face.selectedIndex
                readonly property bool isStream: rowItem.track?.isStream === true || EM.isStreamUrl(rowItem.track?.path || "")
                readonly property bool isCachedStream: rowItem.isStream && EoxService.isStreamCached(rowItem.track?.path || "", EoxService.streamCacheVersion)

                width: trackList.width
                height: 24

                Rectangle {
                    anchors.fill: parent
                    radius: 2
                    color: rowItem.isCurrent
                        ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.22)
                        : (rowItem.isSelected
                            ? Qt.rgba(mt.accentMint.r, mt.accentMint.g, mt.accentMint.b, 0.14)
                            : (rowArea.containsMouse ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08) : "transparent"))
                    border.width: rowItem.isSelected || rowItem.isCurrent ? 1 : 0
                    border.color: rowItem.isCurrent ? mt.accentCyan : Qt.alpha(mt.accentMint, 0.6)
                }

                Text {
                    x: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    text: (rowItem.index + 1) + "."
                    color: rowItem.isCurrent ? mt.accentCyan : mt.inkSub
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }

                Text {
                    x: 34
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(40, parent.width - (rowItem.isStream ? 128 : 96))
                    elide: Text.ElideRight
                    text: EM.trackLabel(rowItem.track)
                    color: rowItem.isCurrent ? mt.accentCyan : mt.ink
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: rowItem.isCurrent ? Font.Black : Font.Medium
                }

                Rectangle {
                    visible: rowItem.isStream
                    anchors.right: rowDurText.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 13
                    radius: 2
                    color: rowItem.isCachedStream
                        ? Qt.rgba(mt.accentMint.r, mt.accentMint.g, mt.accentMint.b, 0.24)
                        : Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.08)
                    border.width: 1
                    border.color: rowItem.isCachedStream
                        ? mt.accentMint
                        : Qt.alpha(mt.accentCyan, 0.45)
                    Text {
                        anchors.centerIn: parent
                        text: "NET"
                        color: rowItem.isCachedStream ? mt.accentMint : Qt.alpha(mt.accentCyan, 0.65)
                        font.family: mt.monoFontFamily
                        font.pixelSize: 7
                        font.weight: Font.Black
                    }
                }

                Text {
                    id: rowDurText
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: Number(rowItem.track?.duration || 0) > 0
                        ? EM.formatTime(rowItem.track.duration, false, 0)
                        : "--:--"
                    color: rowItem.isCurrent ? mt.accentMint : mt.inkSub
                    font.family: mt.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }

                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: face.selectedIndex = rowItem.index
                    onDoubleClicked: {
                        face.selectedIndex = rowItem.index
                        EoxService.playIndex(rowItem.index)
                    }
                }
            }
        }

        Text {
            visible: EoxService.playlist.length === 0
            anchors.centerIn: parent
            horizontalAlignment: Text.AlignHCenter
            text: EoxService.ytdlpEnabled
                ? "NO TRACKS LOADED\nDROP AUDIO FILES / URLS HERE OR CLICK +ADD"
                : "NO TRACKS LOADED\nDROP AUDIO FILES / FOLDERS HERE OR CLICK +FILE"
            color: Qt.alpha(mt.accentCyan, 0.55)
            font.family: mt.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Bold
            lineHeight: 1.5
        }

        DropArea {
            anchors.fill: parent
            onDropped: drop => {
                if (drop.hasUrls && drop.urls.length > 0) {
                    EoxService.handleDroppedUrls(drop.urls)
                    drop.accept(Qt.CopyAction)
                }
            }
        }
    }

    // Inline cyberpunk URL input bar (shown via +ADD -> +URL or Ctrl+U when yt-dlp is opted in)
    CyberBox {
        id: urlBar
        visible: face.urlBarOpen && !face.shaded && EoxService.ytdlpEnabled
        x: 10
        anchors.bottom: bottomToolbar.top
        anchors.bottomMargin: 6
        width: parent.width - 20
        height: 28
        cutTR: 6
        cutBL: 5
        fillColor: Qt.rgba(0.02, 0.04, 0.08, 0.98)
        borderWidth: urlInput.activeFocus ? 1.5 : 1.2
        borderColor: EoxService.ytdlpBusy ? mt.accentMint : mt.accentCyan

        Rectangle {
            id: urlTag
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 15
            radius: 2
            color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.16)
            border.width: 1
            border.color: mt.accentCyan
            Text {
                anchors.centerIn: parent
                text: "URL"
                color: mt.accentCyan
                font.family: mt.monoFontFamily
                font.pixelSize: 8
                font.weight: Font.Black
            }
        }

        Item {
            id: urlInputBox
            anchors.left: urlTag.right
            anchors.leftMargin: 6
            anchors.right: urlBarBtns.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            height: 20
            clip: true

            Text {
                visible: urlInput.text === ""
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                elide: Text.ElideRight
                text: EoxService.ytdlpBusy
                    ? (EoxService.ytdlpStatus || "RESOLVING STREAM...")
                    : "PASTE STREAM / PLAYLIST URL..."
                color: Qt.alpha(mt.accentCyan, 0.48)
                font.family: mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
            }

            TextInput {
                id: urlInput
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                color: mt.ink
                selectionColor: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.35)
                selectedTextColor: mt.ink
                font.family: mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                selectByMouse: true
                Keys.onReturnPressed: face.submitUrl()
                Keys.onEnterPressed: face.submitUrl()
                Keys.onEscapePressed: face.urlBarOpen = false
            }
        }

        Row {
            id: urlBarBtns
            anchors.right: parent.right
            anchors.rightMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            PlBtn {
                width: 40
                height: 20
                label: "PASTE"
                onClicked: {
                    urlInput.forceActiveFocus()
                    urlInput.selectAll()
                    urlInput.paste()
                }
            }

            PlBtn {
                width: 34
                height: 20
                label: EoxService.ytdlpBusy ? "..." : "ADD"
                accent: true
                onClicked: face.submitUrl()
            }

            PlBtn {
                width: 20
                height: 20
                icon: "close"
                onClicked: face.urlBarOpen = false
            }
        }
    }

    // Click-outside backdrop to dismiss the +ADD pop-up menu
    MouseArea {
        visible: face.addMenuOpen && !face.shaded && EoxService.ytdlpEnabled
        anchors.fill: parent
        z: 19
        onClicked: face.addMenuOpen = false
    }

    // Classic XMMS +ADD pop-up menu (+ FILE / + DIR / + URL)
    CyberBox {
        id: addMenuPopup
        visible: face.addMenuOpen && !face.shaded && EoxService.ytdlpEnabled
        z: 20
        x: 10
        anchors.bottom: bottomToolbar.top
        anchors.bottomMargin: 4
        width: 106
        height: 86
        cutTR: 8
        cutBL: 6
        fillColor: Qt.rgba(0.03, 0.05, 0.09, 0.98)
        borderWidth: 1.5
        borderColor: mt.accentCyan

        Column {
            anchors.fill: parent
            anchors.margins: 4
            spacing: 3

            PlBtn {
                width: parent.width
                height: 24
                icon: "music_note"
                label: "+ FILE"
                onClicked: {
                    face.addMenuOpen = false
                    EoxService.pickFiles(false)
                }
            }

            PlBtn {
                width: parent.width
                height: 24
                icon: "folder_open"
                label: "+ DIR"
                onClicked: {
                    face.addMenuOpen = false
                    EoxService.pickFolder(false)
                }
            }

            PlBtn {
                width: parent.width
                height: 24
                icon: "link"
                label: "+ URL"
                accent: true
                onClicked: face.openUrlBar()
            }
        }
    }

    // Bottom XMMS Playlist toolbar
    Row {
        id: bottomToolbar
        visible: !face.shaded
        x: 10
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        height: 26
        spacing: 5

        PlBtn {
            visible: !EoxService.ytdlpEnabled
            width: 52; height: 26; label: "+FILE"; accent: true
            onClicked: EoxService.pickFiles(false)
        }
        PlBtn {
            visible: !EoxService.ytdlpEnabled
            width: 48; height: 26; label: "+DIR"
            onClicked: EoxService.pickFolder(false)
        }
        PlBtn {
            visible: EoxService.ytdlpEnabled
            width: 62; height: 26
            label: face.addMenuOpen ? "+ADD \u25b4" : "+ADD \u25be"
            accent: true
            onClicked: face.addMenuOpen = !face.addMenuOpen
        }
        PlBtn {
            width: 48; height: 26; label: "-REM"
            onClicked: {
                if (face.selectedIndex >= 0) {
                    EoxService.removeTrackAt(face.selectedIndex)
                    if (face.selectedIndex >= EoxService.playlist.length)
                        face.selectedIndex = EoxService.playlist.length - 1
                }
            }
        }
        PlBtn { width: 46; height: 26; label: "CLR"; onClicked: { face.selectedIndex = -1; EoxService.clearPlaylist() } }
        PlBtn { width: 46; height: 26; label: "SORT"; onClicked: EoxService.sortPlaylist() }
        PlBtn { width: 48; height: 26; label: "LOAD"; onClicked: EoxService.pickLoadM3u() }
        PlBtn { width: 48; height: 26; label: "SAVE"; onClicked: EoxService.pickSaveM3u() }
    }

    // Total duration + bottom-right resize grip
    Text {
        visible: !face.shaded
        anchors.right: resizeGrip.left
        anchors.rightMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        text: EoxService.totalPlaylistDuration > 0
            ? EM.formatTime(EoxService.totalPlaylistDuration, false, 0)
            : "00:00"
        color: mt.accentMint
        font.family: mt.monoFontFamily
        font.pixelSize: 11
        font.weight: Font.Black
    }

    Item {
        id: resizeGrip
        visible: !face.shaded
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 4
        width: 16
        height: 16

        Canvas {
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = mt.accentCyan
                ctx.lineWidth = 1.4
                ctx.beginPath()
                ctx.moveTo(4, 14); ctx.lineTo(14, 4)
                ctx.moveTo(9, 14); ctx.lineTo(14, 9)
                ctx.stroke()
            }
        }

        MouseArea {
            id: resizeArea
            anchors.fill: parent
            cursorShape: Qt.SizeFDiagCursor

            property real startPtX: 0
            property real startPtY: 0
            property real startW: 460
            property real startH: 300

            onPressed: mouse => {
                if (!face.docked) {
                    face.resizeRequested()
                    return
                }
                const pt = resizeArea.mapToItem(face, mouse.x, mouse.y)
                startPtX = pt.x
                startPtY = pt.y
                startW = EoxService.playlistW
                startH = EoxService.playlistH
            }

            onPositionChanged: mouse => {
                if (!face.docked || !pressed)
                    return
                const pt = resizeArea.mapToItem(face, mouse.x, mouse.y)
                const nw = Math.max(380, Math.min(1400, Math.round(startW + (pt.x - startPtX))))
                const nh = Math.max(210, Math.min(1200, Math.round(startH + (pt.y - startPtY))))
                face.dockedResizeApplied(nw, nh)
            }

            onReleased: {
                if (!face.docked)
                    return
                face.dockedResizeFinished(EoxService.playlistW - startW)
            }
        }
    }
}
