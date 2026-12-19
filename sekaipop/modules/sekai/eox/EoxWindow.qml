import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Main Echoes Of XMMS (EOX) floating application window (double-buffered: slot 0 / slot 1).
// Uses Quickshell's FloatingWindow (real Wayland xdg_toplevel) so it behaves
// like a normal desktop app: floats above other windows, loses & regains focus
// without disappearing, and binds directly to the shell's live Theme,
// EqualizerService, and SettingsService.
//
// Double-buffering ensures any size change (snap / detach / side-switch / PL / Shade / zoom)
// spawns the spare slot ALREADY at its exact final (winW × winH) from Frame 0
// (bufferSize === m_vRealSize), eliminating Hyprland's misc:background_color square flash.
FloatingWindow {
    id: eoxWin

    property int slot: 0
    property bool resizingDocked: false

    readonly property var slotCfg: eoxWin.slot === 0 ? EoxService.slot0 : EoxService.slot1
    readonly property real uiScale: ShellScale.forScreen(eoxWin.screen)
    readonly property real zoom: eoxWin.slotCfg.doubleSize ? 1.35 : 1.0
    readonly property real factor: eoxWin.uiScale * eoxWin.zoom

    readonly property real mainDesignH: eoxWin.slotCfg.shadeMode ? 36 : 196
    readonly property real plDesignH: eoxWin.slotCfg.playlistShadeMode ? 36 : eoxWin.slotCfg.playlistH
    readonly property var layout: EM.compositeLayout(
        460,
        eoxWin.mainDesignH,
        eoxWin.slotCfg.playlistW,
        eoxWin.plDesignH,
        eoxWin.slotCfg.dockSide,
        eoxWin.slotCfg.playlistOpen
    )

    readonly property int winW: Math.round(eoxWin.layout.winW * eoxWin.factor)
    readonly property int winH: Math.round(eoxWin.layout.winH * eoxWin.factor)

    title: "Echoes Of XMMS"
    visible: EoxService.loaded && EoxService.shown && eoxWin.slotCfg.mapped
    color: "transparent"

    implicitWidth: eoxWin.winW
    implicitHeight: eoxWin.winH
    // Lock exact size so Hyprland's resize_on_border can never silently stretch Main's transparent
    // box past EoxFace; temporarily unlock only while dragging the docked Playlist corner grip.
    minimumSize: eoxWin.resizingDocked ? Qt.size(1, 1) : Qt.size(eoxWin.winW, eoxWin.winH)
    maximumSize: eoxWin.resizingDocked ? Qt.size(4096, 4096) : Qt.size(eoxWin.winW, eoxWin.winH)

    onFactorChanged: {
        if (eoxWin.slot === EoxService.activeWindowSlot)
            EoxService.lastUiFactor = eoxWin.factor
    }
    Component.onCompleted: {
        if (eoxWin.slot === EoxService.activeWindowSlot)
            EoxService.lastUiFactor = eoxWin.factor
    }

    onVisibleChanged: {
        if (visible && EoxService.alwaysOnTop)
            pinTimer.restart()
        if (visible && eoxWin.slot === EoxService.activeWindowSlot) {
            EoxService.lastUiFactor = eoxWin.factor
            EoxService.notifyWindowActivity()
        }
    }

    onClosed: {
        if (eoxWin.slot === EoxService.activeWindowSlot && eoxWin.slotCfg.mapped && !EoxService.swappingWindow)
            EoxService.close()
    }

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
        width: Math.round(460 * eoxWin.factor)
        height: Math.round(eoxWin.mainDesignH * eoxWin.factor)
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
        opacity: eoxWin.slotCfg.ready ? 1.0 : 0.0

        HoverHandler {
            onHoveredChanged: {
                if (hovered && eoxWin.slot === EoxService.activeWindowSlot)
                    EoxService.prepareWindowAnchor()
            }
        }

        Keys.onPressed: event => {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U && EoxService.ytdlpEnabled) {
                EoxService.requestUrlBar()
                event.accepted = true
                return
            }
            if (eoxWin.layout.docked && dockedPl.urlInputActive)
                return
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
                opacity: (EoxService.tearGhostActive && eoxWin.slot === EoxService.tearGhostSlot) ? 0.0 : 1.0
                docked: true
                shaded: eoxWin.slotCfg.playlistShadeMode === true
                x: eoxWin.layout.plX
                y: eoxWin.layout.plY
                width: eoxWin.layout.plW
                height: eoxWin.layout.plH

                onTearGhostBegin: (dx, dy) => {
                    EoxService.beginTearGhost(
                        dx * eoxWin.factor,
                        dy * eoxWin.factor,
                        eoxWin.factor,
                        eoxWin.screen ? eoxWin.screen.name : ""
                    )
                }

                onTearGhostMove: (dx, dy) => {
                    EoxService.updateTearGhost(dx * eoxWin.factor, dy * eoxWin.factor)
                }

                onTearGhostDrop: (dx, dy) => {
                    EoxService.finishTearGhost(dx * eoxWin.factor, dy * eoxWin.factor)
                }

                onResizingDockedChanged: eoxWin.resizingDocked = dockedPl.resizingDocked

                onDockedResizeApplied: (newW, newH) => {
                    EoxService.resizeDockedPlaylist(newW, newH, eoxWin.factor)
                }

                onDockedResizeFinished: deltaW => {
                    EoxService.persist()
                    EoxService.pinMainAfterResize()
                }
            }
        }
    }
}
