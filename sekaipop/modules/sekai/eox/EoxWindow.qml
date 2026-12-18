import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Main Echoes Of XMMS (EOX) floating application window.
// Uses Quickshell's FloatingWindow (real Wayland xdg_toplevel) so it behaves
// like a normal desktop app: floats above other windows, loses & regains focus
// without disappearing, can be minimized/restored, and still binds directly to
// the shell's live Theme, EqualizerService, and SettingsService.
FloatingWindow {
    id: eoxWin

    readonly property real uiScale: ShellScale.forScreen(eoxWin.screen)
    readonly property real zoom: EoxService.doubleSize ? 1.35 : 1.0
    readonly property real factor: eoxWin.uiScale * eoxWin.zoom
    readonly property int winW: Math.round(face.designW * eoxWin.factor)
    readonly property int winH: Math.round(face.designH * eoxWin.factor)

    title: "Echoes Of XMMS"
    visible: EoxService.loaded && EoxService.shown
    color: "transparent"

    implicitWidth: eoxWin.winW
    implicitHeight: eoxWin.winH
    minimumSize: Qt.size(eoxWin.winW, eoxWin.winH)
    maximumSize: Qt.size(eoxWin.winW, eoxWin.winH)

    onVisibleChanged: {
        if (visible && EoxService.alwaysOnTop)
            pinTimer.restart()
        if (visible)
            EoxService.notifyWindowActivity()
    }

    onWinWChanged: EoxService.notifyWindowActivity()
    onWinHChanged: EoxService.notifyWindowActivity()

    onClosed: EoxService.close()

    Timer {
        id: pinTimer
        interval: 160
        repeat: false
        onTriggered: EoxService.applyPinState()
    }

    FocusScope {
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_C) {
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
                onDragRequested: {
                    EoxService.notifyWindowActivity()
                    eoxWin.startSystemMove()
                }
                onMinimizeRequested: eoxWin.minimized = true
                onCloseRequested: EoxService.close()
            }

            // Drag-and-drop audio files / folders / .m3u straight onto the player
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
