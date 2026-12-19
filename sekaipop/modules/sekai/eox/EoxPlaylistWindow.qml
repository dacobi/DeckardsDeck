import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Free-floating (detached) Playlist window for Echoes Of XMMS (EOX).
// Mounted ONLY while EoxService.dockSide === "free". When snapped to Main's
// bottom, right, or left edge, EoxPlaylistFace renders directly inside
// EoxWindow as one unified zero-lag Wayland window.
FloatingWindow {
    id: plWin

    readonly property real uiScale: ShellScale.forScreen(plWin.screen)
    readonly property real zoom: EoxService.doubleSize ? 1.35 : 1.0
    readonly property real factor: plWin.uiScale * plWin.zoom

    title: "EOX Playlist"
    visible: EoxService.loaded && EoxService.shown && EoxService.playlistOpen && EoxService.freePlaylistMapped
    color: "transparent"

    implicitWidth: Math.round(EoxService.playlistW * plWin.factor)
    implicitHeight: Math.round(EoxService.effectivePlaylistH * plWin.factor)
    minimumSize: Qt.size(Math.round(380 * plWin.factor), Math.round((EoxService.playlistShadeMode ? 36 : 210) * plWin.factor))
    maximumSize: Qt.size(Math.round(1400 * plWin.factor), Math.round((EoxService.playlistShadeMode ? 36 : 1200) * plWin.factor))

    onVisibleChanged: {
        if (visible && EoxService.alwaysOnTop)
            pinTimer.restart()
        if (visible)
            EoxService.notifyWindowActivity()
    }

    onWidthChanged: {
        if (visible && width >= 100) {
            EoxService.setPlaylistSize(Math.round(width / Math.max(0.1, plWin.factor)), EoxService.playlistH, true)
            EoxService.notifyWindowActivity()
        }
    }

    onHeightChanged: {
        if (visible && !EoxService.playlistShadeMode && height >= 100) {
            EoxService.setPlaylistSize(EoxService.playlistW, Math.round(height / Math.max(0.1, plWin.factor)), true)
            EoxService.notifyWindowActivity()
        }
    }

    onClosed: {
        if (EoxService.dockSide === "free" && EoxService.freePlaylistMapped)
            EoxService.setPlaylistOpen(false)
    }

    Timer {
        id: pinTimer
        interval: 160
        repeat: false
        onTriggered: EoxService.applyPinState()
    }

    FocusScope {
        anchors.fill: parent
        focus: true
        opacity: EoxService.freePlaylistReady ? 1.0 : 0.0

        Keys.onPressed: event => {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U && EoxService.ytdlpEnabled) {
                EoxService.requestUrlBar()
                event.accepted = true
                return
            }
            if (plFace.urlInputActive)
                return
            if (event.key === Qt.Key_Delete && plFace.selectedIndex >= 0) {
                EoxService.removeTrackAt(plFace.selectedIndex)
                if (plFace.selectedIndex >= EoxService.playlist.length)
                    plFace.selectedIndex = EoxService.playlist.length - 1
                event.accepted = true
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plFace.selectedIndex >= 0) {
                EoxService.playIndex(plFace.selectedIndex)
                event.accepted = true
            } else if (event.key === Qt.Key_Space) {
                EoxService.playPause()
                event.accepted = true
            }
        }

        ScaleHost {
            anchors.fill: parent
            factor: plWin.factor

            EoxPlaylistFace {
                id: plFace
                anchors.fill: parent
                docked: false
                shaded: EoxService.playlistShadeMode
                onDragRequested: {
                    EoxService.notifyWindowActivity()
                    plWin.startSystemMove()
                }
                onResizeRequested: {
                    EoxService.notifyWindowActivity()
                    plWin.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
                }
            }
        }
    }
}
