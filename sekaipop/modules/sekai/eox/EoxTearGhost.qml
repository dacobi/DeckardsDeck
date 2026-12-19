import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Full-screen click-through Overlay ghost shown while tearing a docked Playlist
// off Echoes Of XMMS (same pattern as EditDragGhost.qml / AppDragGhost.qml).
// Keeps Wayland's implicit pointer grab alive on EoxWindow at 144 Hz with zero
// focus steal, and magnetically snaps its preview onto Main's bottom/right/left
// edges within 14 px before releasing.
PanelWindow {
    id: ghostWin

    screen: Quickshell.screens.find(s => s.name === EoxService.tearGhostScreenName) ?? Quickshell.screens[0]

    visible: EoxService.tearGhostActive

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sekaipop-eox-tear"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    mask: Region {}

    readonly property var hyprMon: {
        const name = ghostWin.screen ? ghostWin.screen.name : ""
        const mons = Hyprland.monitors?.values ?? []
        for (let i = 0; i < mons.length; i++) {
            if (mons[i] && mons[i].name === name)
                return mons[i]
        }
        return null
    }
    readonly property real monX: ghostWin.hyprMon ? Number(ghostWin.hyprMon.x || 0) : 0
    readonly property real monY: ghostWin.hyprMon ? Number(ghostWin.hyprMon.y || 0) : 0

    readonly property real factor: Math.max(0.25, EoxService.tearGhostFactor || EoxService.lastUiFactor || 1.0)
    readonly property int ghostW: Math.round(EoxService.playlistW * ghostWin.factor)
    readonly property int ghostH: Math.round(EoxService.effectivePlaylistH * ghostWin.factor)

    Item {
        x: Math.round(EoxService.tearGhostX - ghostWin.monX)
        y: Math.round(EoxService.tearGhostY - ghostWin.monY)
        width: ghostWin.ghostW
        height: ghostWin.ghostH

        ScaleHost {
            anchors.fill: parent
            factor: ghostWin.factor

            EoxPlaylistFace {
                anchors.fill: parent
                docked: false
                shaded: EoxService.playlistShadeMode
                enabled: false
            }
        }
    }
}
