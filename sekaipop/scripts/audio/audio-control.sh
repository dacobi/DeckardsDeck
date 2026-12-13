#!/usr/bin/env bash
# Detailed PipeWire/PulseAudio device management and test helper for
# Settings -> Hyprland -> Sound (services/AudioService.qml).
#
# Usage:
#   audio-control.sh snapshot
#   audio-control.sh set_default_sink <sink_name>
#   audio-control.sh set_default_source <source_name>
#   audio-control.sh set_sink_volume <sink_name> <0..150>
#   audio-control.sh set_sink_mute <sink_name> <0|1>
#   audio-control.sh set_source_volume <source_name> <0..150>
#   audio-control.sh set_source_mute <source_name> <0|1>
#   audio-control.sh set_sink_port <sink_name> <port_name>
#   audio-control.sh set_source_port <source_name> <port_name>
#   audio-control.sh set_card_profile <card_name> <profile_name>
#   audio-control.sh test_output <sink_name> <left|right|tone>
#   audio-control.sh mic_meter <source_name>
#   audio-control.sh mic_loopback_test <source_name> [sink_name]

set -u

cmd="${1:-}"
arg1="${2:-}"
arg2="${3:-}"

clamp_pct() {
    local v="${1:-0}"
    case "$v" in ''|*[!0-9]*) v=0 ;; esac
    [ "$v" -lt 0 ] && v=0
    [ "$v" -gt 150 ] && v=150
    printf '%s' "$v"
}

find_sound() {
    local name
    for name in "$@"; do
        for dir in /usr/share/sounds/freedesktop/stereo /usr/share/sounds/alsa /usr/share/sounds; do
            if [ -r "$dir/$name" ]; then
                printf '%s' "$dir/$name"
                return 0
            fi
        done
    done
    return 1
}

case "$cmd" in
    snapshot)
        def_sink=$(pactl get-default-sink 2>/dev/null || true)
        def_source=$(pactl get-default-source 2>/dev/null || true)
        sinks_json=$(pactl -f json list sinks 2>/dev/null || echo '[]')
        sources_json=$(pactl -f json list sources 2>/dev/null || echo '[]')
        cards_json=$(pactl -f json list cards 2>/dev/null || echo '[]')
        python3 -c '
import sys, json

def_sink, def_source, sinks_raw, sources_raw, cards_raw = sys.argv[1:6]

def load_list(raw):
    try:
        v = json.loads(raw.strip() or "[]")
        return v if isinstance(v, list) else []
    except Exception:
        return []

sinks_in = load_list(sinks_raw)
sources_in = load_list(sources_raw)
cards_in = load_list(cards_raw)

card_by_idx = {}
for c in cards_in:
    if isinstance(c, dict) and c.get("index") is not None:
        card_by_idx[c["index"]] = c

def parse_vol(entry):
    vol = entry.get("volume")
    if isinstance(vol, dict):
        pcts = []
        for ch in vol.values():
            if isinstance(ch, dict) and isinstance(ch.get("value_percent"), str):
                s = ch["value_percent"].rstrip("%").strip()
                if s.isdigit():
                    pcts.append(int(s))
        if pcts:
            return max(0, min(150, round(sum(pcts) / len(pcts))))
    return 100

def parse_ports(entry):
    out = []
    for p in entry.get("ports") or []:
        if not isinstance(p, dict) or not p.get("name"):
            continue
        avail = str(p.get("availability", "")).lower()
        is_avail = avail != "not available"
        out.append({
            "name": str(p["name"]),
            "label": str(p.get("description") or p["name"]),
            "available": is_avail
        })
    return out

def parse_profiles(card, kind):
    if not card:
        return []
    active = str(card.get("active_profile") or "")
    profs = card.get("profiles") or {}
    out = []
    if isinstance(profs, dict):
        items = profs.items()
    else:
        items = []
    for pname, pinfo in items:
        if not isinstance(pinfo, dict):
            continue
        if pname == "off" and pname != active:
            continue
        avail = pinfo.get("available", True)
        if not avail and pname != active:
            continue
        sinks_n = int(pinfo.get("sinks", 0) or 0)
        sources_n = int(pinfo.get("sources", 0) or 0)
        if pname != active:
            if kind == "sink" and sinks_n == 0 and pname != "pro-audio":
                continue
            if kind == "source" and sources_n == 0 and pname != "pro-audio":
                continue
        out.append({
            "name": str(pname),
            "label": str(pinfo.get("description") or pname),
            "priority": int(pinfo.get("priority", 0) or 0)
        })
    out.sort(key=lambda x: (-x["priority"], x["label"]))
    return [{"name": x["name"], "label": x["label"]} for x in out]

def build_device(d, def_name, kind):
    if not isinstance(d, dict) or not d.get("name"):
        return None
    name = str(d["name"])
    if kind == "source" and name.endswith(".monitor"):
        return None
    props = d.get("properties") if isinstance(d.get("properties"), dict) else {}
    desc = str(d.get("description") or props.get("device.description") or props.get("node.description") or name)
    card = card_by_idx.get(d.get("card"))
    channels = [c.strip() for c in str(d.get("channel_map") or "").split(",") if c.strip()]
    return {
        "id": name,
        "index": d.get("index", -1),
        "name": desc,
        "active": name == def_name.strip(),
        "volume": parse_vol(d),
        "muted": bool(d.get("mute", False)),
        "state": str(d.get("state") or "UNKNOWN").upper(),
        "spec": str(d.get("sample_specification") or ""),
        "channels": channels,
        "activePort": str(d.get("active_port") or ""),
        "ports": parse_ports(d),
        "cardId": str(card.get("name") or "") if card else "",
        "activeProfile": str(card.get("active_profile") or "") if card else "",
        "profiles": parse_profiles(card, kind),
        "isEasyEffects": name.startswith("easyeffects_")
    }

sinks = [x for x in (build_device(d, def_sink, "sink") for d in sinks_in) if x]
sources = [x for x in (build_device(d, def_source, "source") for d in sources_in) if x]
sinks.sort(key=lambda x: (not x["active"], x["isEasyEffects"], x["name"].lower()))
sources.sort(key=lambda x: (not x["active"], x["isEasyEffects"], x["name"].lower()))

print(json.dumps({
    "defaultSink": def_sink.strip(),
    "defaultSource": def_source.strip(),
    "sinks": sinks,
    "sources": sources
}))
' "$def_sink" "$def_source" "$sinks_json" "$sources_json" "$cards_json"
        ;;

    set_default_sink)
        [ -n "$arg1" ] || exit 1
        pactl set-default-sink "$arg1"
        ;;

    set_default_source)
        [ -n "$arg1" ] || exit 1
        pactl set-default-source "$arg1"
        ;;

    set_sink_volume)
        [ -n "$arg1" ] || exit 1
        pct=$(clamp_pct "$arg2")
        pactl set-sink-volume "$arg1" "${pct}%"
        ;;

    set_sink_mute)
        [ -n "$arg1" ] || exit 1
        pactl set-sink-mute "$arg1" "${arg2:-toggle}"
        ;;

    set_source_volume)
        [ -n "$arg1" ] || exit 1
        pct=$(clamp_pct "$arg2")
        pactl set-source-volume "$arg1" "${pct}%"
        ;;

    set_source_mute)
        [ -n "$arg1" ] || exit 1
        pactl set-source-mute "$arg1" "${arg2:-toggle}"
        ;;

    set_sink_port)
        [ -n "$arg1" ] && [ -n "$arg2" ] || exit 1
        pactl set-sink-port "$arg1" "$arg2"
        ;;

    set_source_port)
        [ -n "$arg1" ] && [ -n "$arg2" ] || exit 1
        pactl set-source-port "$arg1" "$arg2"
        ;;

    set_card_profile)
        [ -n "$arg1" ] && [ -n "$arg2" ] || exit 1
        pactl set-card-profile "$arg1" "$arg2"
        ;;

    test_output)
        [ -n "$arg1" ] || exit 1
        ch="${arg2:-tone}"
        case "$ch" in
            left)
                snd=$(find_sound audio-channel-front-left.oga Front_Left.wav audio-test-signal.oga bell.oga) || exit 1
                exec paplay --device="$arg1" --channel-map=front-left "$snd"
                ;;
            right)
                snd=$(find_sound audio-channel-front-right.oga Front_Right.wav audio-test-signal.oga bell.oga) || exit 1
                exec paplay --device="$arg1" --channel-map=front-right "$snd"
                ;;
            *)
                snd=$(find_sound audio-test-signal.oga complete.oga bell.oga) || exit 1
                exec paplay --device="$arg1" "$snd"
                ;;
        esac
        ;;

    mic_meter)
        [ -n "$arg1" ] || exit 1
        exec setpriv --pdeathsig TERM sh -c '
            parecord --device="$1" --raw --format=s16le --channels=1 --rate=8000 2>/dev/null \
            | python3 -u -c "
import sys, struct, math
chunk = 1024  # 512 samples @ 8kHz (~64ms)
stdin = sys.stdin.buffer
while True:
    buf = stdin.read(chunk)
    if not buf or len(buf) < 2:
        break
    n = len(buf) // 2
    samples = struct.unpack(f\"<{n}h\", buf[:n*2])
    peak = max(abs(s) for s in samples)
    lvl = min(100, int(((peak / 32767.0) ** 0.55) * 100))
    print(lvl, flush=True)
"' sh "$arg1"
        ;;

    mic_loopback_test)
        [ -n "$arg1" ] || exit 1
        tmpwav=$(mktemp /tmp/sekaipop-mic-test-XXXXXX.wav)
        cleanup() { rm -f "$tmpwav"; }
        trap cleanup EXIT INT TERM
        printf 'RECORDING\n'
        timeout 3 parecord --device="$arg1" --file-format=wav --channels=1 --rate=44100 "$tmpwav" >/dev/null 2>&1 || true
        if [ -s "$tmpwav" ]; then
            printf 'PLAYING\n'
            if [ -n "$arg2" ]; then
                paplay --device="$arg2" "$tmpwav" >/dev/null 2>&1 || true
            else
                paplay "$tmpwav" >/dev/null 2>&1 || true
            fi
        fi
        printf 'DONE\n'
        ;;

    *)
        echo "Usage: audio-control.sh <snapshot|set_default_sink|set_default_source|set_sink_volume|set_sink_mute|set_source_volume|set_source_mute|set_sink_port|set_source_port|set_card_profile|test_output|mic_meter|mic_loopback_test> [args...]" >&2
        exit 1
        ;;
esac
