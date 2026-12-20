import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/EoxMath.js" as EM

// Main Echoes Of XMMS (EOX) floating application window (double-buffered: slot 0 / slot 1).
// Uses Quickshell's FloatingWindow (real Wayland xdg_toplevel) sized strictly to Main
// (460x196 normal, 460x36 shaded) so there is NEVER an L-shaped transparent cutout that
// steals Hyprland follow_mouse focus from apps underneath.
//
// When Playlist is docked (bottom / right / left), it renders inside a tight, non-grabbing
// Wayland PopupWindow (xdg_popup, grabFocus: false) anchored directly to eoxWin so Hyprland
// moves both surfaces in atomic 0ms / 0px compositor lockstep with zero empty dead zone.
FloatingWindow {
    id: eoxWin

    property int slot: 0

    readonly property var slotCfg: eoxWin.slot === 0 ? EoxService.slot0 : EoxService.slot1
    readonly property real uiScale: ShellScale.forScreen(eoxWin.screen)
    readonly property real zoom: eoxWin.slotCfg.doubleSize ? 1.35 : 1.0
    readonly property real factor: eoxWin.uiScale * eoxWin.zoom

    readonly property real mainDesignH: eoxWin.slotCfg.shadeMode ? 36 : 196
    readonly property real plDesignH: eoxWin.slotCfg.playlistShadeMode ? 36 : eoxWin.slotCfg.playlistH
    readonly property bool docked: eoxWin.slotCfg.playlistOpen === true
        && (eoxWin.slotCfg.dockSide === "bottom" || eoxWin.slotCfg.dockSide === "right" || eoxWin.slotCfg.dockSide === "left")

    readonly property int winW: Math.round(460 * eoxWin.factor)
    readonly property int winH: Math.round(eoxWin.mainDesignH * eoxWin.factor)
    readonly property int plWinW: Math.round(eoxWin.slotCfg.playlistW * eoxWin.factor)
    readonly property int plWinH: Math.round(eoxWin.plDesignH * eoxWin.factor)

    title: "Echoes Of XMMS"
    visible: EoxService.loaded && EoxService.shown && eoxWin.slotCfg.mapped
    color: "transparent"

    implicitWidth: eoxWin.winW
    implicitHeight: eoxWin.winH
    minimumSize: Qt.size(eoxWin.winW, eoxWin.winH)
    maximumSize: Qt.size(eoxWin.winW, eoxWin.winH)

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

    function _syncPopupAnchor() {
        if (dockedPlPopup.visible)
            dockedPlPopup.anchor.updateAnchor()
    }

    onWinWChanged: eoxWin._syncPopupAnchor()
    onWinHChanged: eoxWin._syncPopupAnchor()
    onPlWinWChanged: eoxWin._syncPopupAnchor()
    onPlWinHChanged: eoxWin._syncPopupAnchor()
    onSlotCfgChanged: eoxWin._syncPopupAnchor()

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
            if (eoxWin.docked && dockedPl.urlBarOpen) {
                if (dockedPl.handleExternalKey(event))
                    return
            }
            if (eoxWin.docked && dockedPl.urlInputActive)
                return
            if (eoxWin.docked && event.key === Qt.Key_Delete && dockedPl.selectedIndex >= 0) {
                EoxService.removeTrackAt(dockedPl.selectedIndex)
                if (dockedPl.selectedIndex >= EoxService.playlist.length)
                    dockedPl.selectedIndex = EoxService.playlist.length - 1
                event.accepted = true
            } else if (eoxWin.docked && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && dockedPl.selectedIndex >= 0) {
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
                x: 0
                y: 0
                onDragRequested: {
                    EoxService.notifyWindowActivity()
                    eoxWin.startSystemMove()
                }
                onMinimizeRequested: eoxWin.minimized = true
                onCloseRequested: EoxService.close()

                // Drag-and-drop audio files / folders / .m3u / stream URLs onto the main deck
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
        }
    }

    // Tight, non-grabbing Wayland PopupWindow (xdg_popup) hosting the docked Playlist.
    // Anchored directly to eoxWin so Hyprland moves it in 0ms / 0px compositor lockstep
    // with ZERO L-shaped transparent cutout underneath Main or beside Playlist.
    PopupWindow {
        id: dockedPlPopup

        visible: eoxWin.visible && eoxWin.backingWindowVisible && eoxWin.slotCfg.ready && eoxWin.docked
        color: "transparent"
        grabFocus: false

        anchor.window: eoxWin
        anchor.rect.x: 0
        anchor.rect.y: 0
        anchor.rect.width: eoxWin.winW
        anchor.rect.height: eoxWin.winH
        anchor.edges: eoxWin.slotCfg.dockSide === "right"
            ? (Edges.Top | Edges.Right)
            : (eoxWin.slotCfg.dockSide === "left"
                ? (Edges.Top | Edges.Left)
                : (Edges.Bottom | Edges.Left))
        anchor.gravity: eoxWin.slotCfg.dockSide === "left"
            ? (Edges.Bottom | Edges.Left)
            : (Edges.Bottom | Edges.Right)
        anchor.adjustment: PopupAdjustment.None

        implicitWidth: eoxWin.plWinW
        implicitHeight: eoxWin.plWinH

        ScaleHost {
            anchors.fill: parent
            factor: eoxWin.factor

            EoxPlaylistFace {
                id: dockedPl
                anchors.fill: parent
                // Keep popup mapped during tear-off so Wayland preserves dragArea's implicit pointer grab
                opacity: (EoxService.tearGhostActive && eoxWin.slot === EoxService.tearGhostSlot) ? 0.0 : 1.0
                docked: true
                shaded: eoxWin.slotCfg.playlistShadeMode === true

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

                onDockedResizeApplied: (newW, newH) => {
                    EoxService.resizeDockedPlaylist(newW, newH, eoxWin.factor)
                }

                onDockedResizeFinished: deltaW => {
                    EoxService.persist()
                }
            }
        }
    }
}
