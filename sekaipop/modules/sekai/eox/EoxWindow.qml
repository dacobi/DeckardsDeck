import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Main Echoes Of XMMS (EOX) floating application window.
// Uses Quickshell's FloatingWindow (real Wayland xdg_toplevel) so it behaves
// like a normal desktop app: floats above other windows, loses & regains focus
// without disappearing, and binds directly to the shell's live Theme,
// EqualizerService, and SettingsService.
//
// When Playlist is snapped ("bottom" | "right" | "left"), BOTH EoxFace and
// EoxPlaylistFace live inside this single transparent FloatingWindow with an
// L-shaped click-through mask: Region, so moving Main has 0ms lag and 0px gap.
FloatingWindow {
    id: eoxWin

    readonly property real uiScale: ShellScale.forScreen(eoxWin.screen)
    readonly property real zoom: EoxService.doubleSize ? 1.35 : 1.0
    readonly property real factor: eoxWin.uiScale * eoxWin.zoom

    readonly property var layout: EM.compositeLayout(
        face.designW,
        face.designH,
        EoxService.playlistW,
        EoxService.playlistH,
        EoxService.dockSide,
        EoxService.playlistOpen
    )

    readonly property int winW: Math.round(eoxWin.layout.winW * eoxWin.factor)
    readonly property int winH: Math.round(eoxWin.layout.winH * eoxWin.factor)

    title: "Echoes Of XMMS"
    visible: EoxService.loaded && EoxService.shown
    color: "transparent"

    implicitWidth: eoxWin.winW
    implicitHeight: eoxWin.winH
    minimumSize: Qt.size(1, 1)
    maximumSize: Qt.size(4096, 4096)

    onFactorChanged: EoxService.lastUiFactor = eoxWin.factor
    Component.onCompleted: EoxService.lastUiFactor = eoxWin.factor

    onVisibleChanged: {
        if (visible && EoxService.alwaysOnTop)
            pinTimer.restart()
        if (visible)
            EoxService.notifyWindowActivity()
    }

    onClosed: EoxService.close()

    Timer {
        id: pinTimer
        interval: 160
        repeat: false
        onTriggered: EoxService.applyPinState()
    }

    // L-shaped click-through mask so transparent cutout beside/below Main passes clicks through
    Item {
        id: mainMask
        x: Math.round(eoxWin.layout.mainX * eoxWin.factor)
        y: Math.round(eoxWin.layout.mainY * eoxWin.factor)
        width: Math.round(face.designW * eoxWin.factor)
        height: Math.round(face.designH * eoxWin.factor)
    }

    Item {
        id: plMask
        x: Math.round(eoxWin.layout.plX * eoxWin.factor)
        y: Math.round(eoxWin.layout.plY * eoxWin.factor)
        width: eoxWin.layout.docked ? Math.round(eoxWin.layout.plW * eoxWin.factor) : 0
        height: eoxWin.layout.docked ? Math.round(eoxWin.layout.plH * eoxWin.factor) : 0
    }

    mask: Region {
        item: mainMask
        regions: [
            Region { item: plMask }
        ]
    }

    FocusScope {
        anchors.fill: parent
        focus: true

        HoverHandler {
            onHoveredChanged: {
                if (hovered)
                    EoxService.prepareWindowAnchor()
            }
        }

        Keys.onPressed: event => {
            if (eoxWin.layout.docked && event.key === Qt.Key_Delete && dockedPl.selectedIndex >= 0) {
                EoxService.removeTrackAt(dockedPl.selectedIndex)
                if (dockedPl.selectedIndex >= EoxService.playlist.length)
                    dockedPl.selectedIndex = EoxService.playlist.length - 1
                event.accepted = true
            } else if (eoxWin.layout.docked && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && dockedPl.selectedIndex >= 0) {
                EoxService.playIndex(dockedPl.selectedIndex)
                event.accepted = true
            } else if (event.key === Qt.Key_Space || event.key === Qt.Key_C) {
                EoxService.playPause()
                event.accepted = true
            } else if (event.key === Qt.Key_X) {
                EoxService.play()
                event.accepted = true
            } else if (event.key === Qt.Key_V) {
                EoxService.stop()
                event.accepted = true
            } else if (event.key === Qt.Key_Z) {
                EoxService.prev()
                event.accepted = true
            } else if (event.key === Qt.Key_B) {
                EoxService.next()
                event.accepted = true
            } else if (event.key === Qt.Key_Left) {
                EoxService.seek(EoxService.position - 5)
                event.accepted = true
            } else if (event.key === Qt.Key_Right) {
                EoxService.seek(EoxService.position + 5)
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                EoxService.setVolume(EoxService.volume + 0.05)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                EoxService.setVolume(EoxService.volume - 0.05)
                event.accepted = true
            } else if (event.key === Qt.Key_S) {
                EoxService.toggleShuffle()
                event.accepted = true
            } else if (event.key === Qt.Key_R) {
                EoxService.cycleRepeat()
                event.accepted = true
            } else if (event.key === Qt.Key_L) {
                EoxService.pickFiles(true)
                event.accepted = true
            }
        }

        ScaleHost {
            anchors.fill: parent
            factor: eoxWin.factor

            EoxFace {
                id: face
                x: eoxWin.layout.mainX
                y: eoxWin.layout.mainY
                onDragRequested: {
                    EoxService.notifyWindowActivity()
                    eoxWin.startSystemMove()
                }
                onMinimizeRequested: eoxWin.minimized = true
                onCloseRequested: EoxService.close()

                // Drag-and-drop audio files / folders / .m3u onto the main deck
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

            // Snapped Playlist panel rendered inside the same FloatingWindow (0ms lag, 0px seam)
            EoxPlaylistFace {
                id: dockedPl
                visible: eoxWin.layout.docked
                docked: true
                x: eoxWin.layout.plX
                y: eoxWin.layout.plY
                width: eoxWin.layout.plW
                height: eoxWin.layout.plH

                onDockedResizeApplied: (newW, newH) => {
                    EoxService.resizeDockedPlaylist(newW, newH, eoxWin.factor)
                }

                onDockedResizeFinished: deltaW => {
                    EoxService.persist()
                    EoxService.pinMainAfterResize()
                }
            }
        }

        // Persistent tear-off drag carrier over the docked Playlist titlebar (excludes X close button).
        // Stays visible while pressed even after dockSide flips to "free", keeping Wayland's implicit
        // pointer grab alive so the detached EOX Playlist window glides smoothly under the cursor
        // in ONE continuous drag without ever releasing the mouse button.
        MouseArea {
            id: tearCarrier
            z: 25
            visible: eoxWin.layout.docked || tearCarrier.pressed
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            x: Math.round((eoxWin.layout.plX + 8) * eoxWin.factor)
            y: Math.round((eoxWin.layout.plY + 4) * eoxWin.factor)
            width: Math.max(20, Math.round((eoxWin.layout.plW - 44) * eoxWin.factor))
            height: Math.round(24 * eoxWin.factor)

            property real startWinX: 0
            property real startWinY: 0
            property bool detached: false

            onEntered: {
                if (eoxWin.layout.docked)
                    EoxService.prepareWindowAnchor()
            }

            onPressed: mouse => {
                const p = tearCarrier.mapToItem(null, mouse.x, mouse.y)
                startWinX = p.x
                startWinY = p.y
                detached = false
                EoxService.prepareWindowAnchor()
            }

            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const p = tearCarrier.mapToItem(null, mouse.x, mouse.y)
                const dx = (p.x + EoxService.activeDetachWinShiftX) - startWinX
                const dy = p.y - startWinY
                if (!detached) {
                    if (Math.hypot(dx, dy) >= 16) {
                        detached = true
                        EoxService.detachDockedPlaylist(dx, dy, eoxWin.factor)
                    }
                    return
                }
                EoxService.updateContinuousDetachDrag(dx, dy)
            }

            onReleased: {
                if (detached)
                    EoxService.finishContinuousDetachDrag()
                detached = false
            }

            onCanceled: {
                if (detached)
                    EoxService.finishContinuousDetachDrag()
                detached = false
            }
        }
    }
}
