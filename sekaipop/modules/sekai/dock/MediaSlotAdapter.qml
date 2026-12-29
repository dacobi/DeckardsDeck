import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.services
import "../mediaControls/MediaOwner.js" as Owner

// Bridges MPRIS players to owning WorkspaceClip / LauncherBar app icon slots
// when the Dock is in Decked mode (`dock.position === "decked"` and `dock.media` on),
// and adapts any selected MprisPlayer into the `source` shape DockMediaCard expects.
Scope {
    id: root

    // Bumped whenever any MPRIS player changes playback state, track title, or art URL
    // so bindings calling `playerForSlot(...)` re-evaluate immediately.
    property int rev: 0

    readonly property bool active: SettingsService.get("dock.position") === "decked"
        && SettingsService.flag("dock.media")

    // The player currently shown inside DockMediaCard (set when hovering a coinhabited icon).
    property var player: null

    readonly property bool present: root.player !== null
    readonly property bool playing: root.player !== null
        && root.player.playbackState === MprisPlaybackState.Playing

    readonly property string title: {
        const _r = root.rev
        if (root.player === null)
            return ""
        const t = root.player.trackTitle ?? ""
        return t !== "" ? t : (root.player.identity ?? "")
    }

    readonly property string artist: {
        const _r = root.rev
        return root.player?.trackArtist ?? ""
    }

    readonly property string artUrl: {
        const _r = root.rev
        if (root.player === null)
            return ""
        const direct = root.player.trackArtUrl ?? ""
        return direct !== "" ? direct : root.youtubeThumbnail(root.player)
    }

    function youtubeThumbnail(p) {
        const md = p ? p.metadata : null
        const url = md ? md["xesam:url"] : undefined
        if (typeof url !== "string")
            return ""
        const m = url.match(/(?:[?&]v=|youtu\.be\/|\/shorts\/)([A-Za-z0-9_-]{11})/)
        return m ? "https://i.ytimg.com/vi/" + m[1] + "/mqdefault.jpg" : ""
    }

    function togglePlaying() {
        if (root.player !== null && root.player.canTogglePlaying)
            root.player.togglePlaying()
    }

    function next() {
        if (root.player !== null && root.player.canGoNext)
            root.player.next()
    }

    function previous() {
        if (root.player !== null && root.player.canGoPrevious)
            root.player.previous()
    }

    function _normToken(s) {
        return String(s ?? "").toLowerCase().replace(/\.desktop$/, "").trim()
    }

    function _playerTokens(p) {
        const out = []
        const add = v => {
            const t = root._normToken(v)
            if (t !== "" && out.indexOf(t) === -1)
                out.push(t)
        }
        add(p.desktopEntry)
        add(p.identity)
        add(String(p.dbusName ?? "").replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance.*$/, ""))
        for (const part of String(p.identity ?? "").toLowerCase().split(/\s+/)) {
            if (part !== "mozilla" && part.length > 2)
                add(part)
        }
        return out
    }

    function _appTokens(appObj) {
        const out = []
        const add = v => {
            const t = root._normToken(v)
            if (t !== "" && out.indexOf(t) === -1)
                out.push(t)
        }
        if (!appObj)
            return out
        add(appObj.class)
        add(appObj.id)
        add(appObj.name)
        add(appObj.icon)
        return out
    }

    function isPlayerLive(p) {
        if (!p)
            return false
        return p.playbackState === MprisPlaybackState.Playing
            || String(p.trackTitle ?? "").trim() !== ""
    }

    // Returns the active MPRIS player (playing or paused with a track) owned by a
    // Clip or Launcher icon slot, or null when inactive / no player belongs to it.
    function playerForSlot(runInfo, appObj, allowTrayFallback) {
        const _r = root.rev
        if (!root.active)
            return null
        const players = Mpris.players.values
        if (!players || players.length === 0)
            return null
        const toplevels = Hyprland.toplevels.values

        const slotAddrs = {}
        let hasWins = false
        if (runInfo && Array.isArray(runInfo.wins)) {
            for (let i = 0; i < runInfo.wins.length; i++) {
                const a = DockService.hexAddr(runInfo.wins[i]?.address)
                if (a !== "") {
                    slotAddrs[a] = true
                    hasWins = true
                }
            }
        }

        let best = null
        let bestScore = -1
        const appToks = allowTrayFallback ? root._appTokens(appObj) : []

        for (let i = 0; i < players.length; i++) {
            const p = players[i]
            if (!root.isPlayerLive(p))
                continue
            const playing = p.playbackState === MprisPlaybackState.Playing
            const owner = Owner.resolve(p, toplevels)

            let matched = false
            let score = playing ? 20 : 10

            if (hasWins && owner.matches.length > 0) {
                for (let j = 0; j < owner.matches.length; j++) {
                    const a = DockService.hexAddr(owner.matches[j]?.address)
                    if (a !== "" && slotAddrs[a]) {
                        matched = true
                        score += owner.viaFallback ? 2 : 5
                        break
                    }
                }
            } else if (allowTrayFallback && owner.matches.length === 0 && appToks.length > 0) {
                // Tray-only player (no open Hyprland window, e.g. Spotify closed to tray).
                const pToks = root._playerTokens(p)
                for (let j = 0; j < pToks.length && !matched; j++) {
                    const pt = pToks[j]
                    for (let k = 0; k < appToks.length; k++) {
                        const at = appToks[k]
                        if (pt === at || at.indexOf(pt) !== -1 || pt.indexOf(at) !== -1) {
                            matched = true
                            score += 1
                            break
                        }
                    }
                }
            }

            if (matched && score > bestScore) {
                best = p
                bestScore = score
            }
        }
        return best
    }

    Instantiator {
        model: Mpris.players

        onObjectAdded: root.rev += 1
        onObjectRemoved: {
            root.rev += 1
            if (root.player !== null && Mpris.players.values.indexOf(root.player) === -1)
                root.player = null
        }

        delegate: Connections {
            required property var modelData
            target: modelData

            function onPlaybackStateChanged() { root.rev += 1 }
            function onTrackTitleChanged() { root.rev += 1 }
            function onTrackArtistChanged() { root.rev += 1 }
            function onTrackArtUrlChanged() { root.rev += 1 }
            function onMetadataChanged() { root.rev += 1 }
        }
    }
}
