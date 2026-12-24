.pragma library

// Pure JS helpers for Echoes Of XMMS (EOX) — time formatting, marquee titles,
// playlist navigation (shuffle/repeat), M3U load/save, audio file matching, and
// persisted state normalization. Kept free of QML so Node unit tests run directly.

var AUDIO_EXTS = [
    "mp3", "flac", "ogg", "opus", "wav", "m4a", "aac", "wma",
    "aiff", "aif", "wv", "ape", "mka", "webm", "oga", "spx",
    "mp2", "mpc", "ac3", "dts", "mod", "xm", "it", "s3m"
]

var REPEAT_MODES = ["off", "all", "one"]
var VIZ_MODES = ["bars", "wave", "off"]
var DOCK_SIDES = ["bottom", "right", "left", "free"]

function clamp(v, lo, hi) {
    v = Number(v)
    if (!isFinite(v))
        v = lo
    return Math.max(lo, Math.min(hi, v))
}

function num(v, fallback) {
    v = Number(v)
    return isFinite(v) ? v : fallback
}

function pick(list, v, fallback) {
    return list.indexOf(v) >= 0 ? v : fallback
}

function extOf(path) {
    var s = String(path || "")
    var slash = Math.max(s.lastIndexOf("/"), s.lastIndexOf("\\"))
    var base = slash >= 0 ? s.slice(slash + 1) : s
    var dot = base.lastIndexOf(".")
    if (dot <= 0)
        return ""
    return base.slice(dot + 1).toLowerCase()
}

function isAudioFile(path) {
    var ext = extOf(path)
    return ext !== "" && AUDIO_EXTS.indexOf(ext) >= 0
}

function isPlaylistFile(path) {
    var ext = extOf(path)
    return ext === "m3u" || ext === "m3u8" || ext === "pls"
}

function isStreamUrl(path) {
    return /^https?:\/\/\S+/i.test(String(path || "").trim())
}

function baseNameNoExt(path) {
    var s = String(path || "")
    var slash = Math.max(s.lastIndexOf("/"), s.lastIndexOf("\\"))
    var base = slash >= 0 ? s.slice(slash + 1) : s
    var dot = base.lastIndexOf(".")
    return dot > 0 ? base.slice(0, dot) : base
}

function formatTime(sec, remaining, total) {
    var s = Math.max(0, num(sec, 0))
    var prefix = ""
    if (remaining === true && num(total, 0) > 0) {
        s = Math.max(0, num(total, 0) - s)
        prefix = "-"
    }
    var whole = Math.floor(s)
    var hrs = Math.floor(whole / 3600)
    var mins = Math.floor((whole % 3600) / 60)
    var secs = whole % 60
    var mm = mins < 10 ? ("0" + mins) : String(mins)
    var ss = secs < 10 ? ("0" + secs) : String(secs)
    if (hrs > 0)
        return prefix + hrs + ":" + mm + ":" + ss
    return prefix + mm + ":" + ss
}

function trackLabel(track) {
    if (!track || typeof track !== "object")
        return ""
    var title = String(track.title || "").trim()
    var artist = String(track.artist || "").trim()
    if (artist !== "" && title !== "")
        return artist + " - " + title
    if (title !== "")
        return title
    if (isStreamUrl(track.path))
        return String(track.path || "").trim().replace(/^https?:\/\//i, "")
    return baseNameNoExt(track.path || "")
}

function displayTitle(track, index, liveTitle, liveArtist, liveStation) {
    var lt = String(liveTitle || "").trim()
    var la = String(liveArtist || "").trim()
    var ls = String(liveStation || "").trim()
    var idx = (index !== undefined && index >= 0) ? (String(index + 1) + ". ") : ""
    if (lt !== "") {
        var song = (la !== "" && lt.toLowerCase().indexOf(la.toLowerCase()) < 0) ? (la + " - " + lt) : lt
        var stationTag = (ls !== "" && song.toLowerCase().indexOf(ls.toLowerCase()) < 0) ? ("  //  " + ls) : ""
        return idx + song.toUpperCase() + stationTag.toUpperCase() + " [LIVE]"
    }
    var label = trackLabel(track)
    if (label === "")
        return "EOX // ECHOES OF XMMS — DROP FILES OR CLICK EJECT"
    var dur = num(track && track.duration, 0)
    var durTag = dur > 0
        ? (" (" + formatTime(dur, false, 0) + ")")
        : ((track && track.isLive === true) ? " [LIVE]" : "")
    return idx + label.toUpperCase() + durTag
}

function normalizeTrack(raw) {
    if (typeof raw === "string") {
        var p = raw.trim()
        if (p === "")
            return null
        return {
            path: p,
            title: "",
            artist: "",
            album: "",
            artUrl: "",
            isStream: isStreamUrl(p),
            directStream: false,
            isLive: false,
            duration: 0,
            bitrate: 0,
            sampleRate: 0,
            channels: 0
        }
    }
    if (!raw || typeof raw !== "object")
        return null
    var path = String(raw.path || "").trim()
    if (path === "")
        return null
    return {
        path: path,
        title: String(raw.title || "").trim(),
        artist: String(raw.artist || "").trim(),
        album: String(raw.album || "").trim(),
        artUrl: String(raw.artUrl || "").trim(),
        isStream: raw.isStream === true || isStreamUrl(path),
        directStream: raw.directStream === true,
        isLive: raw.isLive === true,
        duration: Math.max(0, num(raw.duration, 0)),
        bitrate: Math.max(0, Math.round(num(raw.bitrate, 0))),
        sampleRate: Math.max(0, Math.round(num(raw.sampleRate, 0))),
        channels: Math.max(0, Math.round(num(raw.channels, 0)))
    }
}

function nextTrackIndex(current, count, shuffle, repeatMode, manual, rngVal) {
    var n = Math.max(0, Math.round(num(count, 0)))
    if (n === 0)
        return -1
    var cur = Math.round(num(current, -1))
    var rep = pick(REPEAT_MODES, repeatMode, "off")
    if (!manual && rep === "one" && cur >= 0 && cur < n)
        return cur
    if (shuffle === true) {
        if (n === 1)
            return (manual || rep !== "off") ? 0 : -1
        var r = clamp(num(rngVal, Math.random()), 0, 0.999999)
        var pickIdx = Math.floor(r * (n - 1))
        if (cur >= 0 && pickIdx >= cur)
            pickIdx += 1
        return pickIdx % n
    }
    if (cur < 0)
        return 0
    if (cur + 1 < n)
        return cur + 1
    if (rep === "all" || manual)
        return 0
    return -1
}

function prevTrackIndex(current, count, repeatMode) {
    var n = Math.max(0, Math.round(num(count, 0)))
    if (n === 0)
        return -1
    var cur = Math.round(num(current, 0))
    if (cur > 0)
        return cur - 1
    var rep = pick(REPEAT_MODES, repeatMode, "off")
    return (rep === "all" || cur <= 0) ? (n - 1) : 0
}

function dirName(path) {
    var s = String(path || "")
    var slash = s.lastIndexOf("/")
    return slash > 0 ? s.slice(0, slash) : ""
}

function parseM3u(text, baseDir) {
    var lines = String(text || "").split(/\r?\n/)
    var out = []
    var pendingTitle = ""
    var pendingDur = 0
    var base = String(baseDir || "").replace(/\/+$/, "")

    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line === "")
            continue
        if (line.indexOf("#EXTINF:") === 0) {
            var body = line.slice(8)
            var comma = body.indexOf(",")
            if (comma >= 0) {
                var d = parseFloat(body.slice(0, comma))
                pendingDur = (isFinite(d) && d > 0) ? d : 0
                pendingTitle = body.slice(comma + 1).trim()
            }
            continue
        }
        if (line.charAt(0) === "#")
            continue
        var path = line
        if (path.indexOf("file://") === 0) {
            try { path = decodeURIComponent(path.slice(7)) } catch (e) { path = path.slice(7) }
        } else if (path.charAt(0) !== "/" && path.indexOf("://") < 0 && base !== "") {
            path = base + "/" + path
        }
        var artist = ""
        var title = pendingTitle
        var sep = pendingTitle.indexOf(" - ")
        if (sep > 0) {
            artist = pendingTitle.slice(0, sep).trim()
            title = pendingTitle.slice(sep + 3).trim()
        }
        out.push(normalizeTrack({
            path: path,
            artist: artist,
            title: title,
            duration: pendingDur
        }))
        pendingTitle = ""
        pendingDur = 0
    }
    return out.filter(function(x) { return x !== null })
}

function parsePls(text, baseDir) {
    var lines = String(text || "").split(/\r?\n/)
    var base = String(baseDir || "").replace(/\/+$/, "")
    var files = {}
    var titles = {}
    var lengths = {}
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line === "" || line.charAt(0) === "#" || line.charAt(0) === ";" || line.charAt(0) === "[")
            continue
        var m = /^(file|title|length)(\d+)\s*=\s*(.*)$/i.exec(line)
        if (!m)
            continue
        var key = m[1].toLowerCase()
        var idx = parseInt(m[2], 10)
        var val = m[3].trim()
        if (key === "file") files[idx] = val
        else if (key === "title") titles[idx] = val
        else if (key === "length") lengths[idx] = val
    }
    var keys = Object.keys(files).map(function(k) { return parseInt(k, 10) }).sort(function(a, b) { return a - b })
    var out = []
    for (var j = 0; j < keys.length; j++) {
        var id = keys[j]
        var path = files[id]
        if (!path)
            continue
        if (path.indexOf("file://") === 0) {
            try { path = decodeURIComponent(path.slice(7)) } catch (e) { path = path.slice(7) }
        } else if (path.charAt(0) !== "/" && path.indexOf("://") < 0 && base !== "") {
            path = base + "/" + path
        }
        var rawLen = parseFloat(lengths[id])
        var dur = (isFinite(rawLen) && rawLen > 0) ? rawLen : 0
        var stream = isStreamUrl(path)
        var rawTitle = String(titles[id] || "").trim()
        var artist = ""
        var title = rawTitle
        if (!stream) {
            var sep = rawTitle.indexOf(" - ")
            if (sep > 0) {
                artist = rawTitle.slice(0, sep).trim()
                title = rawTitle.slice(sep + 3).trim()
            }
        }
        out.push(normalizeTrack({
            path: path,
            artist: artist,
            title: title,
            duration: dur,
            isStream: stream,
            directStream: stream,
            isLive: stream && dur <= 0
        }))
    }
    return out.filter(function(x) { return x !== null })
}

function parsePlaylist(text, filePath) {
    var trimmed = String(text || "").trim()
    if (extOf(filePath) === "pls" || /^\[playlist\]/i.test(trimmed))
        return parsePls(text, dirName(filePath))
    return parseM3u(text, dirName(filePath))
}

function serializeM3u(tracks) {
    var lines = ["#EXTM3U"]
    var list = Array.isArray(tracks) ? tracks : []
    for (var i = 0; i < list.length; i++) {
        var t = list[i]
        if (!t || !t.path)
            continue
        var dur = Math.round(num(t.duration, -1))
        var lbl = trackLabel(t)
        lines.push("#EXTINF:" + (dur > 0 ? dur : -1) + "," + lbl)
        lines.push(t.path)
    }
    return lines.join("\n") + "\n"
}

function defaultState() {
    return {
        version: 1,
        shown: false,
        playlistOpen: false,
        dockSide: "bottom",
        playlistW: 460,
        playlistH: 300,
        mainX: null,
        mainY: null,
        mainWs: -1,
        mainMonitor: "",
        freePlX: null,
        freePlY: null,
        freePlWs: -1,
        freePlMonitor: "",
        shadeMode: false,
        playlistShadeMode: false,
        doubleSize: false,
        alwaysOnTop: false,
        vizMode: "bars",
        timeRemaining: false,
        shuffle: false,
        repeatMode: "off",
        volume: 0.85,
        balance: 0.0,
        currentIndex: -1,
        playlist: []
    }
}

function optCoord(v) {
    if (v === null || v === undefined || v === "")
        return null
    var n = Number(v)
    return isFinite(n) ? Math.round(n) : null
}

function normalizeState(raw) {
    var d = defaultState()
    if (!raw || typeof raw !== "object")
        return d
    var list = []
    if (Array.isArray(raw.playlist)) {
        for (var i = 0; i < raw.playlist.length; i++) {
            var t = normalizeTrack(raw.playlist[i])
            if (t)
                list.push(t)
        }
    }
    var cur = Math.round(num(raw.currentIndex, list.length > 0 ? 0 : -1))
    if (list.length === 0)
        cur = -1
    else if (cur < -1 || cur >= list.length)
        cur = 0
    var mx = optCoord(raw.mainX)
    var my = optCoord(raw.mainY)
    var fx = optCoord(raw.freePlX)
    var fy = optCoord(raw.freePlY)
    return {
        version: 1,
        shown: raw.shown !== undefined ? raw.shown === true : d.shown,
        playlistOpen: raw.playlistOpen === true,
        dockSide: pick(DOCK_SIDES, raw.dockSide, d.dockSide),
        playlistW: Math.round(clamp(num(raw.playlistW, d.playlistW), 380, 1400)),
        playlistH: Math.round(clamp(num(raw.playlistH, d.playlistH), 210, 1200)),
        mainX: (mx !== null && my !== null) ? mx : null,
        mainY: (mx !== null && my !== null) ? my : null,
        mainWs: Math.round(num(raw.mainWs, -1)),
        mainMonitor: String(raw.mainMonitor || "").trim(),
        freePlX: (fx !== null && fy !== null) ? fx : null,
        freePlY: (fx !== null && fy !== null) ? fy : null,
        freePlWs: Math.round(num(raw.freePlWs, -1)),
        freePlMonitor: String(raw.freePlMonitor || "").trim(),
        shadeMode: raw.shadeMode === true,
        playlistShadeMode: raw.playlistShadeMode === true,
        doubleSize: raw.doubleSize === true,
        alwaysOnTop: raw.alwaysOnTop === true,
        vizMode: pick(VIZ_MODES, raw.vizMode, d.vizMode),
        timeRemaining: raw.timeRemaining === true,
        shuffle: raw.shuffle === true,
        repeatMode: pick(REPEAT_MODES, raw.repeatMode, d.repeatMode),
        volume: clamp(num(raw.volume, d.volume), 0.0, 1.0),
        balance: clamp(num(raw.balance, d.balance), -1.0, 1.0),
        currentIndex: cur,
        playlist: list
    }
}

// Snap Playlist width to Main's exact width (460) when within ±tol design px so right edges align pixel-perfectly.
function snapPlaylistWidth(w, mainW, tol) {
    var mw = Math.round(num(mainW, 460))
    var t = Math.max(0, num(tol, 8))
    var clamped = Math.round(clamp(num(w, mw), 380, 1400))
    return Math.abs(clamped - mw) <= t ? mw : clamped
}

// Composite single-window layout in design pixels when Playlist is snapped to Main.
//   - bottom: Main at (0,0), Playlist at (0, mainH) -> wider Playlist aligns along left edge.
//   - right:  Main at (0,0), Playlist at (mainW, 0) -> taller Playlist aligns along top edge.
//   - left:   Playlist at (0,0), Main at (plW, 0)   -> taller Playlist aligns along top edge.
//   - free / closed: Main only at (0,0).
function compositeLayout(mainW, mainH, plW, plH, dockSide, playlistOpen) {
    var mw = Math.max(1, Math.round(num(mainW, 460)))
    var mh = Math.max(1, Math.round(num(mainH, 196)))
    var pw = Math.max(380, Math.round(num(plW, 460)))
    var ph = Math.max(36, Math.round(num(plH, 300)))
    var docked = playlistOpen === true && (dockSide === "bottom" || dockSide === "right" || dockSide === "left")
    if (!docked) {
        return {
            docked: false,
            winW: mw,
            winH: mh,
            mainX: 0,
            mainY: 0,
            plX: 0,
            plY: 0,
            plW: pw,
            plH: ph
        }
    }
    if (dockSide === "bottom") {
        return {
            docked: true,
            winW: Math.max(mw, pw),
            winH: mh + ph,
            mainX: 0,
            mainY: 0,
            plX: 0,
            plY: mh,
            plW: pw,
            plH: ph
        }
    }
    if (dockSide === "right") {
        return {
            docked: true,
            winW: mw + pw,
            winH: Math.max(mh, ph),
            mainX: 0,
            mainY: 0,
            plX: mw,
            plY: 0,
            plW: pw,
            plH: ph
        }
    }
    // dockSide === "left"
    return {
        docked: true,
        winW: pw + mw,
        winH: Math.max(mh, ph),
        mainX: pw,
        mainY: 0,
        plX: 0,
        plY: 0,
        plW: pw,
        plH: ph
    }
}

// ===== XMMS magnetic window snapping (bottom, right, left — never top) =====

function rectEqual(a, b, tol) {
    if (!a || !b)
        return false
    var t = num(tol, 2)
    return Math.abs(num(a.x, 0) - num(b.x, 0)) <= t
        && Math.abs(num(a.y, 0) - num(b.y, 0)) <= t
        && Math.abs(num(a.w, 0) - num(b.w, 0)) <= t
        && Math.abs(num(a.h, 0) - num(b.h, 0)) <= t
}

// Exact target top-left position for Playlist docked to `side` of Main.
// Bottom aligns along the left edge; right/left align along the top edge.
function dockedPlaylistPos(main, pl, side) {
    if (!main || !pl)
        return null
    var mx = num(main.x, 0)
    var my = num(main.y, 0)
    var mw = Math.max(1, num(main.w, 0))
    var mh = Math.max(1, num(main.h, 0))
    var pw = Math.max(1, num(pl.w, 0))
    if (side === "bottom")
        return { x: Math.round(mx), y: Math.round(my + mh) }
    if (side === "right")
        return { x: Math.round(mx + mw), y: Math.round(my) }
    if (side === "left")
        return { x: Math.round(mx - pw), y: Math.round(my) }
    return null
}

// Detect whether Playlist is within magnetic snap range of Main's bottom, right, or left edge.
// Never snaps above Main ("top").
//   - Snap axis: edge distance must be <= snapDist px.
//   - Opposite axis: shared edge overlap must be >= minOverlapPct% of min(mainSpan, plSpan)
//     (clamped 10..90%, default 50%) to prevent corner flicker.
//   - Bottom: wider (or equal) Playlist aligns along Main's left edge.
//   - Right / Left: taller (or equal) Playlist aligns along Main's top edge.
function detectPlaylistSnap(main, pl, snapDist, alignDist, minOverlapPct) {
    if (!main || !pl)
        return null
    var sd = Math.max(4, num(snapDist, 20))
    var ad = Math.max(sd, num(alignDist, 24))
    var minFrac = clamp(num(minOverlapPct, 50), 10, 90) / 100.0
    var mx = num(main.x, 0)
    var my = num(main.y, 0)
    var mw = Math.max(1, num(main.w, 0))
    var mh = Math.max(1, num(main.h, 0))
    var px = num(pl.x, 0)
    var py = num(pl.y, 0)
    var pw = Math.max(1, num(pl.w, 0))
    var ph = Math.max(1, num(pl.h, 0))

    var overlapX = Math.min(mx + mw, px + pw) - Math.max(mx, px)
    var overlapY = Math.min(my + mh, py + ph) - Math.max(my, py)
    var reqX = Math.min(mw, pw) * minFrac
    var reqY = Math.min(mh, ph) * minFrac

    var best = null

    // 1. Bottom edge (Playlist under Main)
    var dyBottom = Math.abs(py - (my + mh))
    if (dyBottom <= sd && overlapX >= reqX) {
        var bx = mx
        if (pw < mw && Math.abs((px + pw) - (mx + mw)) <= ad && Math.abs(px - mx) > ad)
            bx = mx + mw - pw
        best = { side: "bottom", x: Math.round(bx), y: Math.round(my + mh), dist: dyBottom }
    }

    // 2. Right edge (Playlist beside Main on the right)
    var dxRight = Math.abs(px - (mx + mw))
    if (dxRight <= sd && overlapY >= reqY) {
        var ry = my
        if (ph < mh && Math.abs((py + ph) - (my + mh)) <= ad && Math.abs(py - my) > ad)
            ry = my + mh - ph
        if (!best || dxRight < best.dist)
            best = { side: "right", x: Math.round(mx + mw), y: Math.round(ry), dist: dxRight }
    }

    // 3. Left edge (Playlist beside Main on the left)
    var dxLeft = Math.abs((px + pw) - mx)
    if (dxLeft <= sd && overlapY >= reqY) {
        var ly = my
        if (ph < mh && Math.abs((py + ph) - (my + mh)) <= ad && Math.abs(py - my) > ad)
            ly = my + mh - ph
        if (!best || dxLeft < best.dist)
            best = { side: "left", x: Math.round(mx - pw), y: Math.round(ly), dist: dxLeft }
    }

    return best ? { side: best.side, x: best.x, y: best.y } : null
}

// Clean fixed offset beside Main when tearing off a docked Playlist past the 16px threshold.
// Guarantees separation well outside the configured magnetic snap radius so it never immediately re-snaps.
function detachedPlaylistPos(plX, plY, prevSide, pullDx, pullDy, gap) {
    var g = Math.max(26, num(gap, 34))
    var minAxis = Math.max(24, g - 4)
    var dx = num(pullDx, 0)
    var dy = num(pullDy, 0)
    var mag = Math.sqrt(dx * dx + dy * dy)
    var ox = mag > 0.5 ? (dx / mag) * g : 0
    var oy = mag > 0.5 ? (dy / mag) * g : 0
    if (prevSide === "bottom" && oy < minAxis)
        oy = minAxis
    else if (prevSide === "right" && ox < minAxis)
        ox = minAxis
    else if (prevSide === "left" && ox > -minAxis)
        ox = -minAxis
    return { x: Math.round(num(plX, 0) + ox), y: Math.round(num(plY, 0) + oy) }
}

// Detect whether a shaded EOX window's top edge is within magnetic snap range of the
// monitor's top edge (`monTopY`) or the top Bar's lower visual edge (`barBottomY`, if > monTopY).
// Preserves horizontal `x` so the shaded strip can slide freely along either edge.
function detectTopEdgeSnap(rect, monTopY, barBottomY, snapDist) {
    if (!rect)
        return null
    var sd = Math.max(4, num(snapDist, 20))
    var rx = Math.round(num(rect.x, 0))
    var ry = num(rect.y, 0)
    var topY = Math.round(num(monTopY, 0))
    var barY = (barBottomY !== null && barBottomY !== undefined) ? Math.round(num(barBottomY, 0)) : topY

    var best = null
    var dTop = Math.abs(ry - topY)
    if (dTop <= sd)
        best = { target: "screenTop", x: rx, y: topY, dist: dTop }

    if (barY > topY) {
        var dBar = Math.abs(ry - barY)
        if (dBar <= sd && (!best || dBar < best.dist))
            best = { target: "barBottom", x: rx, y: barY, dist: dBar }
    }

    return best ? { target: best.target, x: best.x, y: best.y } : null
}

// Compute flat continuous-float retry delay in milliseconds:
//   delay = clamp(baseSec, 0.5, 30.0) + rng() * clamp(jitterSec, 0.0, 15.0)
// Optional `rng` (0..1) allows deterministic unit testing.
function ytdlpRetryDelayMs(baseSec, jitterSec, rng) {
    var b = Number(baseSec)
    if (!isFinite(b)) b = 2.0
    b = clamp(b, 0.5, 30.0)
    var j = Number(jitterSec)
    if (!isFinite(j)) j = 2.0
    j = clamp(j, 0.0, 15.0)
    var r = (typeof rng === "function") ? Number(rng()) : Math.random()
    if (!isFinite(r)) r = 0.0
    r = clamp(r, 0.0, 1.0)
    return Math.max(50, Math.round((b + r * j) * 1000))
}

// Compute jittered background prefetch interval in milliseconds (default 4.0..8.0s).
function ytdlpPrefetchDelayMs(minSec, maxSec, rng) {
    var lo = Number(minSec)
    if (!isFinite(lo)) lo = 4.0
    lo = Math.max(0.25, lo)
    var hi = Number(maxSec)
    if (!isFinite(hi)) hi = 8.0
    if (hi < lo) hi = lo
    var r = (typeof rng === "function") ? Number(rng()) : Math.random()
    if (!isFinite(r)) r = 0.0
    r = clamp(r, 0.0, 1.0)
    return Math.max(250, Math.round((lo + r * (hi - lo)) * 1000))
}

// Format EOX display status for yt-dlp stream retries, including the request error.
function formatRetryStatus(attempt, maxRetries, delayMs, errMsg) {
    var a = Math.max(1, Math.round(num(attempt, 1)))
    var m = Math.max(a, Math.round(num(maxRetries, a)))
    var cleanErr = String(errMsg || "")
        .replace(/^ERROR:\s*/i, "")
        .replace(/[\r\n\t]+/g, " ")
        .replace(/\s+/g, " ")
        .trim()
    if (cleanErr.length > 160)
        cleanErr = cleanErr.slice(0, 157) + "..."
    var head = "RETRY " + a + "/" + m
    var d = Number(delayMs)
    if (isFinite(d) && d > 0)
        head += " (" + (d / 1000).toFixed(1) + "s)"
    if (cleanErr !== "")
        return head + " \u00b7 " + cleanErr.toUpperCase()
    return head + "..."
}

// Decide whether a failed FFmpeg stream open should retry the SAME resolved streamUrl
// (e.g. while a freshly resolved YouTube tv_samsung ad gate unlocks) instead of
// immediately evicting and re-resolving via yt-dlp.
// Fresh URLs (<60s old) retry up to 3 times; older cached URLs re-resolve immediately.
function shouldRetrySameStreamUrl(resolvedAtMs, sameUrlAttempts, nowMs) {
    var rAt = Number(resolvedAtMs)
    if (!isFinite(rAt) || rAt <= 0)
        return false
    var now = Number(nowMs)
    if (!isFinite(now))
        now = Date.now()
    var ageMs = now - rAt
    if (ageMs < 0 || ageMs >= 60000)
        return false
    var tries = Math.max(0, Math.round(num(sameUrlAttempts, 0)))
    return tries < 3
}

// Format EOX display status while waiting for a YouTube ad-gate unlock window.
function formatAdGateStatus(waitMs) {
    var ms = Math.max(0, Number(waitMs) || 0)
    return "AD GATE \u00b7 READY IN " + (ms / 1000).toFixed(1) + "s..."
}
