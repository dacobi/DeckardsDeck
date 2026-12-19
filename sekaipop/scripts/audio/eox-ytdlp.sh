#!/usr/bin/env bash
# Opt-in yt-dlp helper for Echoes Of XMMS (EOX).
#
# Subcommands:
#   eox-ytdlp.sh check          -> JSON { available, path, version }
#   eox-ytdlp.sh inspect <url>  -> JSON { ok, isPlaylist, playlistTitle, tracks: [...] }
#   eox-ytdlp.sh resolve <url>  -> JSON { ok, sourceUrl, streamUrl, headers, title, artist, album, duration, artUrl }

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

if [ -z "$YTDLP_PATH" ]; then
    printf '{"ok":false,"error":"yt-dlp is not installed (enable YT-DLP in Edit Desktop -> EOX)"}\n'
    exit 0
fi

URL="${1:-}"
if [ -z "$URL" ]; then
    printf '{"ok":false,"error":"Missing URL"}\n'
    exit 0
fi

case "$CMD" in
    inspect)
        python3 - "$YTDLP_PATH" "$URL" <<'PY'
import json, subprocess, sys

ytdlp, url = sys.argv[1], sys.argv[2]

def clean_str(v):
    return str(v).strip() if v is not None else ""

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
    for line in (proc.stderr or "").splitlines():
        line = line.strip()
        if line:
            err = line
    err = err.replace("ERROR:", "").strip() or "yt-dlp could not read URL"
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
        python3 - "$YTDLP_PATH" "$URL" <<'PY'
import hashlib, json, os, subprocess, sys, urllib.parse, urllib.request

ytdlp, url = sys.argv[1], sys.argv[2]

def clean_str(v):
    return str(v).strip() if v is not None else ""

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
            "--retries", "2",
            "--socket-timeout", "15",
            "--dump-single-json",
            "--no-warnings",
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
    for line in (proc.stderr or "").splitlines():
        line = line.strip()
        if line:
            err = line
    err = err.replace("ERROR:", "").strip() or "yt-dlp could not resolve audio stream"
    print(json.dumps({"ok": False, "error": err[:220]}))
    sys.exit(0)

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
}))
PY
        ;;

    *)
        printf '{"ok":false,"error":"Usage: eox-ytdlp.sh check|inspect <url>|resolve <url>"}\n'
        exit 2
        ;;
esac
