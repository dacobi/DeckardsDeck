import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Resizable cyberpunk XMMS-style Playlist window for Echoes Of XMMS (EOX).
// Opens/closes via the PL button on the main EOX player.
FloatingWindow {
    id: plWin

    readonly property var mt: Theme.of(plWin.screen)
    readonly property url hudDotTile: Directories.asset("images/hud-dot-tile.png")
    readonly property real uiScale: ShellScale.forScreen(plWin.screen)

    property int selectedIndex: -1

    title: "EOX Playlist"
    visible: EoxService.loaded && EoxService.shown && EoxService.playlistOpen
    color: "transparent"

    implicitWidth: Math.round(460 * plWin.uiScale)
    implicitHeight: Math.round(300 * plWin.uiScale)
    minimumSize: Qt.size(Math.round(380 * plWin.uiScale), Math.round(210 * plWin.uiScale))

    onVisibleChanged: {
        if (visible && EoxService.alwaysOnTop)
            pinTimer.restart()
        if (visible)
            EoxService.notifyWindowActivity()
    }

    onWidthChanged: EoxService.notifyWindowActivity()
    onHeightChanged: EoxService.notifyWindowActivity()

    onClosed: EoxService.setPlaylistOpen(false)

    Timer {
        id: pinTimer
        interval: 160
        repeat: false
        onTriggered: EoxService.applyPinState()
    }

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

    FocusScope {
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Delete && plWin.selectedIndex >= 0) {
                EoxService.removeTrackAt(plWin.selectedIndex)
                if (plWin.selectedIndex >= EoxService.playlist.length)
                    plWin.selectedIndex = EoxService.playlist.length - 1
                event.accepted = true
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plWin.selectedIndex >= 0) {
                EoxService.playIndex(plWin.selectedIndex)
                event.accepted = true
            } else if (event.key === Qt.Key_Space) {
                EoxService.playPause()
                event.accepted = true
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
                source: plWin.hudDotTile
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

        // Titlebar (draggable)
        Item {
            id: plHeader
            x: 8
            y: 4
            width: parent.width - 16
            height: 24

            MouseArea {
                anchors.fill: parent
                onPressed: {
                    EoxService.notifyWindowActivity()
                    plWin.startSystemMove()
                }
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
                width: Math.max(8, plCloseBtn.x - x - 8)
                height: 6
                barWidth: 2
                gap: 3
                color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.34)
            }

            PlBtn {
                id: plCloseBtn
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 16
                icon: "close"
                accent: true
                onClicked: EoxService.togglePlaylist()
            }
        }

        // Smoked-glass LCD track list viewport
        CyberBox {
            id: listWell
            x: 10
            y: 32
            width: parent.width - 20
            height: Math.max(80, parent.height - 78)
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
                model: EoxService.playlist
                spacing: 2

                delegate: Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === EoxService.currentIndex
                    readonly property bool isSelected: index === plWin.selectedIndex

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
                        width: Math.max(40, parent.width - 96)
                        elide: Text.ElideRight
                        text: EM.trackLabel(rowItem.modelData)
                        color: rowItem.isCurrent ? mt.accentCyan : mt.ink
                        font.family: mt.monoFontFamily
                        font.pixelSize: 11
                        font.weight: rowItem.isCurrent ? Font.Black : Font.Medium
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: Number(rowItem.modelData?.duration || 0) > 0
                            ? EM.formatTime(rowItem.modelData.duration, false, 0)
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
                        onClicked: plWin.selectedIndex = rowItem.index
                        onDoubleClicked: {
                            plWin.selectedIndex = rowItem.index
                            EoxService.playIndex(rowItem.index)
                        }
                    }
                }
            }

            // Empty playlist hint
            Text {
                visible: EoxService.playlist.length === 0
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: "NO TRACKS LOADED\nDROP AUDIO FILES / FOLDERS HERE OR CLICK +FILE"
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

        // Bottom XMMS Playlist toolbar
        Row {
            x: 10
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            height: 26
            spacing: 5

            PlBtn { width: 52; height: 26; label: "+FILE"; accent: true; onClicked: EoxService.pickFiles(false) }
            PlBtn { width: 48; height: 26; label: "+DIR"; onClicked: EoxService.pickFolder(false) }
            PlBtn {
                width: 48; height: 26; label: "-REM"
                onClicked: {
                    if (plWin.selectedIndex >= 0) {
                        EoxService.removeTrackAt(plWin.selectedIndex)
                        if (plWin.selectedIndex >= EoxService.playlist.length)
                            plWin.selectedIndex = EoxService.playlist.length - 1
                    }
                }
            }
            PlBtn { width: 46; height: 26; label: "CLR"; onClicked: { plWin.selectedIndex = -1; EoxService.clearPlaylist() } }
            PlBtn { width: 46; height: 26; label: "SORT"; onClicked: EoxService.sortPlaylist() }
            PlBtn { width: 48; height: 26; label: "LOAD"; onClicked: EoxService.pickLoadM3u() }
            PlBtn { width: 48; height: 26; label: "SAVE"; onClicked: EoxService.pickSaveM3u() }
        }

        // Total duration + bottom-right resize grip
        Text {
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
                anchors.fill: parent
                cursorShape: Qt.SizeFDiagCursor
                onPressed: {
                    EoxService.notifyWindowActivity()
                    plWin.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
                }
            }
        }
    }
}
