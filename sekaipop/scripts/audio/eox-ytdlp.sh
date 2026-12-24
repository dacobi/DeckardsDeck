#!/usr/bin/env bash
# Opt-in yt-dlp + native internet radio / playlist helper for Echoes Of XMMS (EOX).
#
# Subcommands:
#   eox-ytdlp.sh check                    -> JSON { available, path, version }
#   eox-ytdlp.sh inspect <url> [0|1]      -> JSON { ok, isPlaylist, playlistTitle, tracks: [...] }
#   eox-ytdlp.sh resolve <url> [0|1]      -> JSON { ok, sourceUrl, streamUrl, headers, title, artist, album, duration, artUrl, directStream, isLive }
#
# Native handling (works even with yt-dlp disabled/uninstalled):
#   - Remote .m3u/.m3u8 (including headerless classic radio M3U) and .pls playlists
#   - Direct HTTP/HTTPS audio & Icecast/Shoutcast streams (audio/*, icy-* headers)
# Web pages (YouTube, SoundCloud, etc.) fall through to yt-dlp when enabled.

set -u

find_ytdlp() {
    local preferred="${YTDLP_BIN:-$HOME/.local/bin/yt-dlp}"
    if [ -x "$preferred" ]; then
        printf '%s' "$preferred"
        return 0
    fi
    local p
    p=$(command -v yt-dlp 2>/dev/null || true)
    if [ -n "$p" ] && [ -x "$p" ]; then
        printf '%s' "$p"
        return 0
    fi
    return 1
}

CMD="${1:-}"
shift || true

YTDLP_PATH=""
if YTDLP_PATH=$(find_ytdlp); then
    :
else
    YTDLP_PATH=""
fi

if [ "$CMD" = "check" ]; then
    if [ -n "$YTDLP_PATH" ]; then
        VER=$("$YTDLP_PATH" --version 2>/dev/null | head -n1 | tr -d ' \t\r\n' || true)
        python3 - "$YTDLP_PATH" "$VER" <<'PY'
import json, sys
print(json.dumps({
    "available": True,
    "path": sys.argv[1],
    "version": sys.argv[2],
}))
PY
    else
        printf '{"available":false,"path":"","version":""}\n'
    fi
    exit 0
fi

URL="${1:-}"
ALLOW_YTDLP="${2:-1}"
if [ -z "$URL" ]; then
    printf '{"ok":false,"error":"Missing URL"}\n'
    exit 0
fi

case "$CMD" in
    inspect)
        python3 - "$YTDLP_PATH" "$URL" "$ALLOW_YTDLP" <<'PY'
import http.client, json, re, subprocess, sys, urllib.error, urllib.parse, urllib.request

ytdlp, url, allow_ytdlp = sys.argv[1], sys.argv[2], (sys.argv[3] != "0")

AUDIO_EXTS = {
    ".mp3", ".ogg", ".oga", ".opus", ".flac", ".aac", ".m4a", ".wav",
    ".wma", ".webm", ".mka", ".aiff", ".aif", ".spx", ".mp2",
}
M3U_CTYPES = {
    "audio/mpegurl", "audio/x-mpegurl", "application/vnd.apple.mpegurl",
    "application/x-mpegurl", "application/mpegurl",
}
PLS_CTYPES = {
    "audio/x-scpls", "application/pls+xml", "application/x-scpls",
}
UA = "EchoesOfXMMS/1.0"

def clean_str(v):
    return str(v).strip() if v is not None else ""

def url_basename(u):
    try:
        p = urllib.parse.urlparse(u)
        seg = urllib.parse.unquote((p.path or "").rstrip("/").rsplit("/", 1)[-1])
        if seg:
            return re.sub(r"\.(m3u8?|pls|mp3|ogg|opus|flac|aac|wav|m4a)$", "", seg, flags=re.I)
        return p.netloc or u
    except Exception:
        return u

def url_ext(u):
    try:
        path = (urllib.parse.urlparse(u).path or "").lower()
        dot = path.rfind(".")
        slash = path.rfind("/")
        return path[dot:] if dot > slash else ""
    except Exception:
        return ""

def parse_int(v, default=0):
    try:
        return max(0, int(float(str(v).strip())))
    except Exception:
        return default

def probe_stream_headers(target_url, timeout=4.5):
    """Open a lightweight GET with Icy-MetaData: 1 and inspect response headers only."""
    req = urllib.request.Request(target_url, headers={"User-Agent": UA, "Icy-MetaData": "1", "Accept": "*/*"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            final_url = resp.geturl() or target_url
            hdrs = {k.lower(): clean_str(v) for k, v in resp.headers.items()}
            ctype = hdrs.get("content-type", "").split(";", 1)[0].strip().lower()
            has_icy = any(k.startswith("icy-") or k.startswith("ice-") for k in hdrs)
            clen = hdrs.get("content-length", "")
            ext = url_ext(final_url) or url_ext(target_url)

            if ctype in M3U_CTYPES or (ext in (".m3u", ".m3u8") and ctype not in ("text/html", "application/xhtml+xml")):
                body = resp.read(256 * 1024).decode("utf-8", errors="replace")
                return {"kind": "m3u", "url": final_url, "body": body, "headers": hdrs, "ctype": ctype}

            if ctype in PLS_CTYPES or (ext == ".pls" and ctype not in ("text/html", "application/xhtml+xml")):
                body = resp.read(256 * 1024).decode("utf-8", errors="replace")
                return {"kind": "pls", "url": final_url, "body": body, "headers": hdrs, "ctype": ctype}

            is_audio = (
                ctype.startswith("audio/")
                or ctype in ("application/ogg", "video/ogg")
                or has_icy
                or (ext in AUDIO_EXTS and ctype not in ("text/html", "application/xhtml+xml", "application/json"))
            )
            if is_audio:
                is_live = has_icy or (clen == "" or clen == "0")
                return {
                    "kind": "audio",
                    "url": final_url,
                    "headers": hdrs,
                    "ctype": ctype,
                    "title": hdrs.get("icy-name", "") or url_basename(final_url),
                    "album": hdrs.get("icy-genre", ""),
                    "bitrate": parse_int(hdrs.get("icy-br", "")),
                    "isLive": is_live,
                }

            # Small text/plain body might still be a headerless .m3u or [playlist] .pls
            if ctype == "text/plain" and (clen == "" or parse_int(clen, 999999) <= 65536):
                body = resp.read(64 * 1024).decode("utf-8", errors="replace")
                stripped = body.lstrip()
                if stripped.lower().startswith("[playlist]"):
                    return {"kind": "pls", "url": final_url, "body": body, "headers": hdrs, "ctype": ctype}
                if stripped.startswith("#EXTM3U"):
                    return {"kind": "m3u", "url": final_url, "body": body, "headers": hdrs, "ctype": ctype}
                non_empty = [ln.strip() for ln in body.splitlines() if ln.strip() and not ln.strip().startswith("#")]
                if non_empty and all(re.match(r"^https?://\S+$", ln, re.I) for ln in non_empty[:8]):
                    return {"kind": "m3u", "url": final_url, "body": body, "headers": hdrs, "ctype": ctype}

            return {"kind": "other", "url": final_url, "ctype": ctype}
    except http.client.BadStatusLine as exc:
        # Classic Shoutcast v1 responds with "ICY 200 OK" instead of "HTTP/1.x 200 OK"
        if "ICY" in str(exc).upper():
            return {
                "kind": "audio",
                "url": target_url,
                "headers": {},
                "ctype": "audio/mpeg",
                "title": url_basename(target_url),
                "album": "",
                "bitrate": 0,
                "isLive": True,
            }
        return {"kind": "other", "url": target_url, "ctype": ""}
    except Exception:
        return {"kind": "other", "url": target_url, "ctype": ""}

def parse_pls_entries(body, base_url):
    files = {}
    titles = {}
    lengths = {}
    for raw in body.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith(";") or line.startswith("["):
            continue
        m = re.match(r"^(file|title|length)(\d+)\s*=\s*(.*)$", line, re.I)
        if not m:
            continue
        k = m.group(1).lower()
        idx = int(m.group(2))
        val = m.group(3).strip()
        if k == "file":
            files[idx] = urllib.parse.urljoin(base_url, val)
        elif k == "title":
            titles[idx] = val
        elif k == "length":
            lengths[idx] = val
    out = []
    for idx in sorted(files.keys()):
        u = files[idx]
        if not re.match(r"^https?://\S+$", u, re.I):
            continue
        raw_len = lengths.get(idx, "")
        try:
            dur = float(raw_len)
            dur = dur if dur > 0 else 0.0
        except Exception:
            dur = 0.0
        out.append({"url": u, "title": titles.get(idx, ""), "duration": dur})
    return out

def parse_m3u_entries(body, base_url):
    # Detect HLS adaptive/segmented manifests; FFmpeg plays these directly as a single stream
    for raw in body.splitlines()[:25]:
        s = raw.strip()
        if s.startswith(("#EXT-X-TARGETDURATION", "#EXT-X-STREAM-INF", "#EXT-X-VERSION", "#EXT-X-MEDIA-SEQUENCE")):
            return None
    out = []
    pending_title = ""
    pending_dur = 0.0
    for raw in body.splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("#EXTINF:"):
            part = line[8:]
            if "," in part:
                d_str, t_str = part.split(",", 1)
                try:
                    d = float(d_str.strip())
                    pending_dur = d if d > 0 else 0.0
                except Exception:
                    pending_dur = 0.0
                pending_title = t_str.strip()
            continue
        if line.startswith("#"):
            continue
        u = urllib.parse.urljoin(base_url, line)
        if re.match(r"^https?://\S+$", u, re.I):
            out.append({"url": u, "title": pending_title, "duration": pending_dur})
        pending_title = ""
        pending_dur = 0.0
    return out

def resolve_native_inspect(target_url, depth=0):
    info = probe_stream_headers(target_url, timeout=8.0 if depth == 0 else 4.5)
    kind = info.get("kind")
    if kind == "audio":
        return {
            "ok": True,
            "isPlaylist": False,
            "playlistTitle": "",
            "tracks": [{
                "path": info["url"],
                "title": info.get("title") or url_basename(info["url"]),
                "artist": "",
                "album": info.get("album", ""),
                "duration": 0.0,
                "bitrate": info.get("bitrate", 0),
                "artUrl": "",
                "isStream": True,
                "directStream": True,
                "isLive": info.get("isLive", True),
            }],
        }
    if kind in ("m3u", "pls"):
        entries = parse_m3u_entries(info["body"], info["url"]) if kind == "m3u" else parse_pls_entries(info["body"], info["url"])
        if entries is None:
            # HLS playlist -> let FFmpeg play the .m3u8 URL directly
            return {
                "ok": True,
                "isPlaylist": False,
                "playlistTitle": "",
                "tracks": [{
                    "path": info["url"],
                    "title": url_basename(info["url"]),
                    "artist": "",
                    "album": "",
                    "duration": 0.0,
                    "artUrl": "",
                    "isStream": True,
                    "directStream": True,
                    "isLive": True,
                }],
            }
        tracks = []
        probed_count = 0
        for e in entries[:200]:
            eu = e["url"]
            etitle = clean_str(e.get("title"))
            edur = float(e.get("duration") or 0.0)
            ebitrate = 0
            ealbum = ""
            elive = edur <= 0.0
            # Probe first few entries so bare stream URLs in .m3u/.pls get their real station icy-name
            if probed_count < 6:
                probed_count += 1
                sub = probe_stream_headers(eu, timeout=4.5)
                if sub.get("kind") in ("m3u", "pls") and depth < 2:
                    nested = resolve_native_inspect(eu, depth + 1)
                    if nested and nested.get("ok") and nested.get("tracks"):
                        tracks.extend(nested["tracks"])
                        continue
                elif sub.get("kind") == "audio":
                    eu = sub["url"]
                    if not etitle and sub.get("title"):
                        etitle = sub["title"]
                    ealbum = sub.get("album", "")
                    ebitrate = sub.get("bitrate", 0)
                    elive = sub.get("isLive", elive)
            artist = ""
            title = etitle or url_basename(eu)
            if " - " in etitle and not elive:
                artist, title = [s.strip() for s in etitle.split(" - ", 1)]
            tracks.append({
                "path": eu,
                "title": title,
                "artist": artist,
                "album": ealbum,
                "duration": edur,
                "bitrate": ebitrate,
                "artUrl": "",
                "isStream": True,
                "directStream": True,
                "isLive": elive,
            })
        if tracks:
            return {
                "ok": True,
                "isPlaylist": len(tracks) > 1,
                "playlistTitle": url_basename(info["url"]),
                "tracks": tracks,
            }
    return None

native = resolve_native_inspect(url)
if native is not None:
    print(json.dumps(native))
    sys.exit(0)

if not allow_ytdlp:
    print(json.dumps({"ok": False, "error": "Enable YT-DLP in Edit Desktop -> EOX for web URLs"}))
    sys.exit(0)
if not ytdlp:
    print(json.dumps({"ok": False, "error": "yt-dlp is not installed (enable YT-DLP in Edit Desktop -> EOX)"}))
    sys.exit(0)

def pick_artist(item, fallback=""):
    for k in ("artist", "creator", "uploader", "channel"):
        s = clean_str(item.get(k))
        if s:
            return s
    return fallback

def pick_thumb(item):
    t = clean_str(item.get("thumbnail"))
    if t.startswith("http://") or t.startswith("https://"):
        return t
    thumbs = item.get("thumbnails")
    if isinstance(thumbs, list):
        for cand in reversed(thumbs):
            if isinstance(cand, dict):
                u = clean_str(cand.get("url"))
                if u.startswith("http://") or u.startswith("https://"):
                    return u
    return ""

def canonical_entry_url(entry, parent_ie=""):
    for k in ("webpage_url", "original_url", "url"):
        u = clean_str(entry.get(k))
        if u.startswith("http://") or u.startswith("https://"):
            return u
    eid = clean_str(entry.get("id") or entry.get("url"))
    ie = clean_str(entry.get("ie_key") or entry.get("extractor_key") or parent_ie).lower()
    if eid and "youtube" in ie:
        return "https://www.youtube.com/watch?v=" + eid
    return ""

try:
    proc = subprocess.run(
        [
            ytdlp,
            "--flat-playlist",
            "--dump-single-json",
            "--no-warnings",
            "--skip-download",
            "--playlist-end", "200",
            "--",
            url,
        ],
        capture_output=True,
        text=True,
        timeout=45,
    )
except subprocess.TimeoutExpired:
    print(json.dumps({"ok": False, "error": "yt-dlp timed out inspecting URL"}))
    sys.exit(0)
except Exception as exc:
    print(json.dumps({"ok": False, "error": str(exc)}))
    sys.exit(0)

if proc.returncode != 0 or not proc.stdout.strip():
    err = ""
    fallback = ""
    for line in (proc.stderr or "").splitlines():
        line = line.strip()
        if not line:
            continue
        fallback = line
        if "ERROR:" in line:
            err = line.split("ERROR:", 1)[1].strip()
    err = (err or fallback.replace("ERROR:", "").strip() or "yt-dlp could not read URL")
    print(json.dumps({"ok": False, "error": err[:220]}))
    sys.exit(0)

try:
    data = json.loads(proc.stdout)
except Exception as exc:
    print(json.dumps({"ok": False, "error": f"Invalid yt-dlp output: {exc}"}))
    sys.exit(0)

entries = data.get("entries")
tracks = []
is_playlist = isinstance(entries, list)
playlist_title = clean_str(data.get("title")) if is_playlist else ""
parent_ie = clean_str(data.get("extractor_key") or data.get("ie_key"))
parent_artist = pick_artist(data)

if is_playlist:
    for e in entries:
        if not isinstance(e, dict):
            continue
        title = clean_str(e.get("title"))
        if title in ("[Deleted video]", "[Private video]"):
            continue
        eurl = canonical_entry_url(e, parent_ie)
        if not eurl:
            continue
        dur = e.get("duration")
        try:
            dur = max(0.0, float(dur)) if dur is not None else 0.0
        except Exception:
            dur = 0.0
        tracks.append({
            "path": eurl,
            "title": title,
            "artist": pick_artist(e, parent_artist),
            "album": clean_str(e.get("album")) or playlist_title,
            "duration": dur,
            "artUrl": pick_thumb(e),
            "isStream": True,
        })
else:
    canonical = canonical_entry_url(data, parent_ie) or url
    dur = data.get("duration")
    try:
        dur = max(0.0, float(dur)) if dur is not None else 0.0
    except Exception:
        dur = 0.0
    tracks.append({
        "path": canonical,
        "title": clean_str(data.get("title")),
        "artist": pick_artist(data),
        "album": clean_str(data.get("album")),
        "duration": dur,
        "artUrl": pick_thumb(data),
        "isStream": True,
    })

if not tracks:
    print(json.dumps({"ok": False, "error": "No playable tracks found at URL"}))
    sys.exit(0)

print(json.dumps({
    "ok": True,
    "isPlaylist": is_playlist,
    "playlistTitle": playlist_title,
    "tracks": tracks,
}))
PY
        ;;

    resolve)
        python3 - "$YTDLP_PATH" "$URL" "$ALLOW_YTDLP" <<'PY'
import hashlib, http.client, json, os, re, subprocess, sys, urllib.parse, urllib.request

ytdlp, url, allow_ytdlp = sys.argv[1], sys.argv[2], (sys.argv[3] != "0")
UA = "EchoesOfXMMS/1.0"
AUDIO_EXTS = {
    ".mp3", ".ogg", ".oga", ".opus", ".flac", ".aac", ".m4a", ".wav",
    ".wma", ".webm", ".mka", ".aiff", ".aif", ".spx", ".mp2",
}
M3U_CTYPES = {
    "audio/mpegurl", "audio/x-mpegurl", "application/vnd.apple.mpegurl",
    "application/x-mpegurl", "application/mpegurl",
}
PLS_CTYPES = {
    "audio/x-scpls", "application/pls+xml", "application/x-scpls",
}

def clean_str(v):
    return str(v).strip() if v is not None else ""

def url_basename(u):
    try:
        p = urllib.parse.urlparse(u)
        seg = urllib.parse.unquote((p.path or "").rstrip("/").rsplit("/", 1)[-1])
        if seg:
            return re.sub(r"\.(m3u8?|pls|mp3|ogg|opus|flac|aac|wav|m4a)$", "", seg, flags=re.I)
        return p.netloc or u
    except Exception:
        return u

def url_ext(u):
    try:
        path = (urllib.parse.urlparse(u).path or "").lower()
        dot = path.rfind(".")
        slash = path.rfind("/")
        return path[dot:] if dot > slash else ""
    except Exception:
        return ""

def try_native_resolve(target_url, depth=0):
    req = urllib.request.Request(target_url, headers={"User-Agent": UA, "Icy-MetaData": "1", "Accept": "*/*"})
    try:
        with urllib.request.urlopen(req, timeout=6.0) as resp:
            final_url = resp.geturl() or target_url
            hdrs = {k.lower(): clean_str(v) for k, v in resp.headers.items()}
            ctype = hdrs.get("content-type", "").split(";", 1)[0].strip().lower()
            has_icy = any(k.startswith("icy-") or k.startswith("ice-") for k in hdrs)
            clen = hdrs.get("content-length", "")
            ext = url_ext(final_url) or url_ext(target_url)

            if depth < 2 and (ctype in M3U_CTYPES or (ext in (".m3u", ".m3u8") and ctype not in ("text/html", "application/xhtml+xml"))):
                body = resp.read(256 * 1024).decode("utf-8", errors="replace")
                if any(ln.strip().startswith(("#EXT-X-TARGETDURATION", "#EXT-X-STREAM-INF")) for ln in body.splitlines()[:25]):
                    return {
                        "ok": True, "sourceUrl": target_url, "streamUrl": final_url, "headers": "",
                        "title": url_basename(final_url), "artist": "", "album": "", "duration": 0.0,
                        "artUrl": "", "directStream": True, "isLive": True,
                    }
                for ln in body.splitlines():
                    s = ln.strip()
                    if s and not s.startswith("#"):
                        nxt = urllib.parse.urljoin(final_url, s)
                        if re.match(r"^https?://\S+$", nxt, re.I):
                            sub = try_native_resolve(nxt, depth + 1)
                            if sub:
                                sub["sourceUrl"] = target_url
                                return sub
                            return {
                                "ok": True, "sourceUrl": target_url, "streamUrl": nxt, "headers": "",
                                "title": url_basename(nxt), "artist": "", "album": "", "duration": 0.0,
                                "artUrl": "", "directStream": True, "isLive": True,
                            }
                return None

            if depth < 2 and (ctype in PLS_CTYPES or (ext == ".pls" and ctype not in ("text/html", "application/xhtml+xml"))):
                body = resp.read(256 * 1024).decode("utf-8", errors="replace")
                for ln in body.splitlines():
                    m = re.match(r"^file\d+\s*=\s*(.*)$", ln.strip(), re.I)
                    if m:
                        nxt = urllib.parse.urljoin(final_url, m.group(1).strip())
                        if re.match(r"^https?://\S+$", nxt, re.I):
                            sub = try_native_resolve(nxt, depth + 1)
                            if sub:
                                sub["sourceUrl"] = target_url
                                return sub
                            return {
                                "ok": True, "sourceUrl": target_url, "streamUrl": nxt, "headers": "",
                                "title": url_basename(nxt), "artist": "", "album": "", "duration": 0.0,
                                "artUrl": "", "directStream": True, "isLive": True,
                            }
                return None

            is_audio = (
                ctype.startswith("audio/")
                or ctype in ("application/ogg", "video/ogg")
                or has_icy
                or (ext in AUDIO_EXTS and ctype not in ("text/html", "application/xhtml+xml", "application/json"))
            )
            if is_audio:
                return {
                    "ok": True,
                    "sourceUrl": target_url,
                    "streamUrl": final_url,
                    "headers": "",
                    "title": hdrs.get("icy-name", "") or url_basename(final_url),
                    "artist": "",
                    "album": hdrs.get("icy-genre", ""),
                    "duration": 0.0,
                    "artUrl": "",
                    "directStream": True,
                    "isLive": has_icy or (clen == "" or clen == "0"),
                }
            return None
    except http.client.BadStatusLine as exc:
        if "ICY" in str(exc).upper():
            return {
                "ok": True, "sourceUrl": target_url, "streamUrl": target_url, "headers": "",
                "title": url_basename(target_url), "artist": "", "album": "", "duration": 0.0,
                "artUrl": "", "directStream": True, "isLive": True,
            }
        return None
    except Exception:
        return None

native_res = try_native_resolve(url)
if native_res is not None:
    print(json.dumps(native_res))
    sys.exit(0)

if not allow_ytdlp:
    print(json.dumps({"ok": False, "error": "Enable YT-DLP in Edit Desktop -> EOX for web URLs"}))
    sys.exit(0)
if not ytdlp:
    print(json.dumps({"ok": False, "error": "yt-dlp is not installed (enable YT-DLP in Edit Desktop -> EOX)"}))
    sys.exit(0)

def pick_artist(item):
    for k in ("artist", "creator", "uploader", "channel"):
        s = clean_str(item.get(k))
        if s:
            return s
    return ""

def pick_thumb(item):
    t = clean_str(item.get("thumbnail"))
    if t.startswith("http://") or t.startswith("https://"):
        return t
    thumbs = item.get("thumbnails")
    if isinstance(thumbs, list):
        for cand in reversed(thumbs):
            if isinstance(cand, dict):
                u = clean_str(cand.get("url"))
                if u.startswith("http://") or u.startswith("https://"):
                    return u
    return ""

def cache_thumbnail(source_url, thumb_url):
    if not thumb_url:
        return ""
    xdg = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    art_dir = os.path.join(xdg, "sekaipop", "eox-art")
    try:
        os.makedirs(art_dir, exist_ok=True)
    except Exception:
        return ""
    digest = hashlib.sha1(source_url.encode("utf-8", errors="ignore")).hexdigest()
    ext = "jpg"
    lower = thumb_url.split("?", 1)[0].lower()
    if lower.endswith(".png"):
        ext = "png"
    elif lower.endswith(".webp"):
        ext = "webp"
    dest = os.path.join(art_dir, f"yt-{digest}.{ext}")
    if not (os.path.isfile(dest) and os.path.getsize(dest) > 64):
        tmp = f"{dest}.tmp.{os.getpid()}"
        try:
            req = urllib.request.Request(thumb_url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=8) as resp:
                blob = resp.read(5 * 1024 * 1024)
            if len(blob) > 64:
                with open(tmp, "wb") as fp:
                    fp.write(blob)
                os.replace(tmp, dest)
            else:
                return ""
        except Exception:
            try:
                if os.path.exists(tmp):
                    os.unlink(tmp)
            except Exception:
                pass
            return ""
    if os.path.isfile(dest) and os.path.getsize(dest) > 64:
        return "file://" + urllib.parse.quote(dest, safe="/:-_.~")
    return ""

try:
    proc = subprocess.run(
        [
            ytdlp,
            "-f", "bestaudio[protocol^=http][protocol!=m3u8_native][protocol!=m3u8][acodec!=none]/bestaudio[acodec!=none]/bestaudio/best",
            "--no-playlist",
            "--retries", "0",
            "--socket-timeout", "15",
            "--dump-single-json",
            "--verbose",
            "--",
            url,
        ],
        capture_output=True,
        text=True,
        timeout=45,
    )
except subprocess.TimeoutExpired:
    print(json.dumps({"ok": False, "error": "yt-dlp timed out resolving stream"}))
    sys.exit(0)
except Exception as exc:
    print(json.dumps({"ok": False, "error": str(exc)}))
    sys.exit(0)

if proc.returncode != 0 or not proc.stdout.strip():
    err = ""
    fallback = ""
    for line in (proc.stderr or "").splitlines():
        line = line.strip()
        if not line:
            continue
        if "ERROR:" in line:
            err = line.split("ERROR:", 1)[1].strip()
        elif not line.startswith("[debug]"):
            fallback = line
    err = (err or fallback.replace("ERROR:", "").strip() or "yt-dlp could not resolve audio stream")
    print(json.dumps({"ok": False, "error": err[:220]}))
    sys.exit(0)

ad_wait_sec = 0.0
for line in (proc.stderr or "").splitlines():
    m_skip = re.search(r"Detected a\s+(\d+(?:\.\d+)?)s\s+ad\s+skippable\s+after\s+(\d+(?:\.\d+)?)s", line, re.I)
    if m_skip:
        try:
            ad_wait_sec = max(ad_wait_sec, min(20.0, float(m_skip.group(2)) + 0.8))
        except Exception:
            pass
        continue
    m_ad = re.search(r"Detected a\s+(\d+(?:\.\d+)?)s\s+ad\b", line, re.I)
    if m_ad:
        try:
            ad_wait_sec = max(ad_wait_sec, min(20.0, float(m_ad.group(1)) + 0.8))
        except Exception:
            pass

try:
    data = json.loads(proc.stdout)
except Exception as exc:
    print(json.dumps({"ok": False, "error": f"Invalid yt-dlp output: {exc}"}))
    sys.exit(0)

stream_url = clean_str(data.get("url"))
http_headers = data.get("http_headers") if isinstance(data.get("http_headers"), dict) else {}

if not stream_url and isinstance(data.get("requested_formats"), list):
    picked = None
    for fmt in data["requested_formats"]:
        if isinstance(fmt, dict) and clean_str(fmt.get("url")):
            if clean_str(fmt.get("vcodec")) == "none" or clean_str(fmt.get("acodec")) != "none":
                picked = fmt
                break
    if not picked and data["requested_formats"]:
        picked = data["requested_formats"][0]
    if isinstance(picked, dict):
        stream_url = clean_str(picked.get("url"))
        if isinstance(picked.get("http_headers"), dict) and picked["http_headers"]:
            http_headers = picked["http_headers"]

if not stream_url:
    print(json.dumps({"ok": False, "error": "yt-dlp returned no direct audio stream URL"}))
    sys.exit(0)

header_lines = []
for k in ("User-Agent", "Referer", "Accept", "Accept-Language", "Cookie"):
    val = clean_str(http_headers.get(k))
    if val and "\r" not in val and "\n" not in val:
        header_lines.append(f"{k}: {val}")
headers_str = ("\r\n".join(header_lines) + "\r\n") if header_lines else ""

canonical = clean_str(data.get("webpage_url")) or url
dur = data.get("duration")
try:
    dur = max(0.0, float(dur)) if dur is not None else 0.0
except Exception:
    dur = 0.0

art_url = cache_thumbnail(canonical, pick_thumb(data))

print(json.dumps({
    "ok": True,
    "sourceUrl": canonical,
    "streamUrl": stream_url,
    "headers": headers_str,
    "title": clean_str(data.get("title")),
    "artist": pick_artist(data),
    "album": clean_str(data.get("album")),
    "duration": dur,
    "artUrl": art_url,
    "adWaitSec": round(ad_wait_sec, 2),
}))
PY
        ;;

    *)
        printf '{"ok":false,"error":"Usage: eox-ytdlp.sh check|inspect <url>|resolve <url>"}\n'
        exit 2
        ;;
esac
