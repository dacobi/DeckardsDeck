#!/usr/bin/env bash
# Detailed PipeWire/PulseAudio device management and test helper for
# Settings -> Hyprland -> Sound (services/AudioService.qml).
#
# Usage:
#   audio-control.sh snapshot [--all]
#   audio-control.sh activate_output <card_name> <profile> <port_name> [sink_name]
#   audio-control.sh activate_input <card_name> <profile> <port_name> [source_name]
#   audio-control.sh set_default_sink <sink_name>
#   audio-control.sh set_default_source <source_name>
#   audio-control.sh set_sink_volume <sink_name> <0..150>
#   audio-control.sh set_sink_mute <sink_name> <0|1>
#   audio-control.sh set_source_volume <source_name> <0..150>
#   audio-control.sh set_source_mute <source_name> <0|1>
#   audio-control.sh set_sink_port <sink_name> <port_name>
#   audio-control.sh set_source_port <source_name> <port_name>
#   audio-control.sh set_card_profile <card_name> <profile_name> [port_name] [keep_default]
#   audio-control.sh test_output <sink_name> <channel|sweep|tone>
#   audio-control.sh mic_meter <source_name>
#   audio-control.sh mic_loopback_test <source_name> [sink_name]

set -u

cmd="${1:-}"
arg1="${2:-}"
arg2="${3:-}"
arg3="${4:-}"
arg4="${5:-}"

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

migrate_sink_inputs() {
    local sink="$1" inp
    for inp in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do
        pactl move-sink-input "$inp" "$sink" >/dev/null 2>&1 || true
    done
}

migrate_source_outputs() {
    local src="$1" out
    for out in $(pactl list short source-outputs 2>/dev/null | awk '{print $1}'); do
        pactl move-source-output "$out" "$src" >/dev/null 2>&1 || true
    done
}

wake_sink_for_test() {
    local sink="$1" state="" bytes=0
    state=$(python3 -c '
import sys, json, subprocess
try:
    sinks = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "sinks"], text=True, stderr=subprocess.DEVNULL) or "[]")
except Exception:
    sinks = []
for s in sinks:
    if isinstance(s, dict) and s.get("name") == sys.argv[1]:
        print(str(s.get("state") or "").upper())
        break
' "$sink")
    case "$state" in
        RUNNING)
            return 0
            ;;
        IDLE)
            # ~250 ms of 48 kHz mono s16le silence (96,000 bytes/s -> 24,000 bytes)
            bytes=24000
            ;;
        *)
            # SUSPENDED / unknown: ~650 ms so PipeWire resumes ALSA and S/PDIF/HDMI receivers lock PCM
            bytes=62400
            ;;
    esac
    dd if=/dev/zero bs="$bytes" count=1 2>/dev/null \
        | paplay --device="$sink" --raw --rate=48000 --format=s16le --channels=1 >/dev/null 2>&1 || true
}

play_lfe_pulse() {
    local sink="$1" tmpwav
    tmpwav=$(mktemp /tmp/sekaipop-lfe-XXXXXX.wav)
    python3 -c '
import sys, math, struct, wave
out_path = sys.argv[1]
sr = 48000
dur = 0.75
n = int(sr * dur)
freq = 65.0
with wave.open(out_path, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    frames = bytearray()
    for i in range(n):
        t = i / sr
        env = 0.5 * (1.0 - math.cos(2.0 * math.pi * i / (n - 1)))
        val = int(max(-32767, min(32767, math.sin(2.0 * math.pi * freq * t) * env * 24000)))
        frames += struct.pack("<h", val)
    w.writeframes(frames)
' "$tmpwav" 2>/dev/null
    if [ -s "$tmpwav" ]; then
        paplay --device="$sink" --channel-map=lfe "$tmpwav" >/dev/null 2>&1 || true
    fi
    rm -f "$tmpwav"
}

play_single_channel() {
    local sink="$1" ch="$2" snd=""
    case "$ch" in
        left|front-left)
            snd=$(find_sound audio-channel-front-left.oga Front_Left.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=front-left "$snd" >/dev/null 2>&1 || true
            ;;
        right|front-right)
            snd=$(find_sound audio-channel-front-right.oga Front_Right.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=front-right "$snd" >/dev/null 2>&1 || true
            ;;
        front-center)
            snd=$(find_sound audio-channel-front-center.oga Front_Center.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=front-center "$snd" >/dev/null 2>&1 || true
            ;;
        rear-left)
            snd=$(find_sound audio-channel-rear-left.oga Rear_Left.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=rear-left "$snd" >/dev/null 2>&1 || true
            ;;
        rear-right)
            snd=$(find_sound audio-channel-rear-right.oga Rear_Right.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=rear-right "$snd" >/dev/null 2>&1 || true
            ;;
        rear-center)
            snd=$(find_sound audio-channel-rear-center.oga Rear_Center.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=rear-center "$snd" >/dev/null 2>&1 || true
            ;;
        side-left)
            snd=$(find_sound audio-channel-side-left.oga Side_Left.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=side-left "$snd" >/dev/null 2>&1 || true
            ;;
        side-right)
            snd=$(find_sound audio-channel-side-right.oga Side_Right.wav audio-test-signal.oga bell.oga) || return 1
            paplay --device="$sink" --channel-map=side-right "$snd" >/dev/null 2>&1 || true
            ;;
        lfe)
            play_lfe_pulse "$sink"
            ;;
        *)
            snd=$(find_sound audio-test-signal.oga complete.oga bell.oga) || return 1
            paplay --device="$sink" "$snd" >/dev/null 2>&1 || true
            ;;
    esac
}

find_card_node() {
    local kind="$1" card_name="$2" port_name="$3" exclude_name="${4:-}"
    python3 -c '
import sys, json, subprocess

kind, card_name, port_name, exclude_name = sys.argv[1:5]
list_type = "sinks" if kind == "sink" else "sources"
try:
    cards = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "cards"], text=True, stderr=subprocess.DEVNULL) or "[]")
    nodes = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", list_type], text=True, stderr=subprocess.DEVNULL) or "[]")
except Exception:
    sys.exit(0)

target_card = None
for c in cards:
    if isinstance(c, dict) and c.get("name") == card_name:
        target_card = c
        break

if target_card is None:
    sys.exit(0)

c_idx = target_card.get("index")
c_props = target_card.get("properties") if isinstance(target_card.get("properties"), dict) else {}
c_obj_id = str(c_props.get("object.id") or "").strip()
c_alsa = str(c_props.get("alsa.card") or "").strip()
c_stem = ""
for cp in ("alsa_card.", "bluez_card."):
    if card_name.startswith(cp):
        c_stem = card_name[len(cp):]
        break

def belongs_to_card(n):
    props = n.get("properties") if isinstance(n.get("properties"), dict) else {}
    n_dev = str(props.get("device.id") or "").strip()
    if n_dev and (n_dev == c_obj_id or (c_idx is not None and n_dev == str(c_idx))):
        return True
    nc = n.get("card")
    if isinstance(nc, int) and c_idx is not None and nc == c_idx:
        return True
    n_alsa = str(props.get("alsa.card") or "").strip()
    if c_alsa and n_alsa and n_alsa == c_alsa:
        return True
    n_name = str(n.get("name") or "")
    if c_stem:
        for np in ("alsa_output.", "alsa_input.", "bluez_output.", "bluez_input."):
            if n_name.startswith(np):
                rest = n_name[len(np):]
                if rest == c_stem or rest.startswith(c_stem + "."):
                    return True
    return False

matches = []
for n in nodes:
    if not isinstance(n, dict):
        continue
    name = str(n.get("name") or "")
    if not name or (exclude_name and name == exclude_name):
        continue
    if kind == "source" and name.endswith(".monitor"):
        continue
    if not belongs_to_card(n):
        continue
    ports = [str(p.get("name") or "") for p in (n.get("ports") or []) if isinstance(p, dict)]
    if port_name:
        if n.get("active_port") == port_name or port_name in ports:
            print(name)
            sys.exit(0)
    else:
        matches.append(name)

if not port_name and matches:
    print(matches[0])
' "$kind" "$card_name" "$port_name" "$exclude_name"
}

case "$cmd" in
    snapshot)
        show_all=0
        [ "$arg1" = "--all" ] && show_all=1
        def_sink=$(pactl get-default-sink 2>/dev/null || true)
        def_source=$(pactl get-default-source 2>/dev/null || true)
        sinks_json=$(pactl -f json list sinks 2>/dev/null || echo '[]')
        sources_json=$(pactl -f json list sources 2>/dev/null || echo '[]')
        cards_json=$(pactl -f json list cards 2>/dev/null || echo '[]')
        sink_inputs_json='[]'
        case "$def_sink" in
            easyeffects_*) sink_inputs_json=$(pactl -f json list sink-inputs 2>/dev/null || echo '[]') ;;
        esac
        python3 -c '
import sys, json

def_sink, def_source, sinks_raw, sources_raw, cards_raw, show_all_str, sink_inputs_raw = sys.argv[1:8]
def_sink = def_sink.strip()
def_source = def_source.strip()
show_all = show_all_str == "1"

def load_list(raw):
    try:
        v = json.loads(raw.strip() or "[]")
        return v if isinstance(v, list) else []
    except Exception:
        return []

sinks_in = load_list(sinks_raw)
sources_in = load_list(sources_raw)
cards_in = load_list(cards_raw)
sink_inputs_in = load_list(sink_inputs_raw)

# EasyEffects virtual sinks/sources are internal DSP filter nodes (hidden like
# GNOME Sound settings). If PipeWire reports easyeffects_sink as default, resolve
# the underlying hardware sink EasyEffects is feeding so it stays highlighted.
if def_sink.startswith("easyeffects_"):
    hw_sinks = [s for s in sinks_in if isinstance(s, dict) and s.get("name") and not str(s["name"]).startswith("easyeffects_")]
    hw_by_idx = {s.get("index"): str(s["name"]) for s in hw_sinks}
    resolved = ""
    for inp in sink_inputs_in:
        if not isinstance(inp, dict):
            continue
        props = inp.get("properties") if isinstance(inp.get("properties"), dict) else {}
        vals = " ".join(str(props.get(k) or "") for k in ("application.process.binary", "application.name", "node.name", "media.name")).lower()
        if "easyeffects" in vals or "easy effects" in vals or "ee_soe_" in vals:
            cand = hw_by_idx.get(inp.get("sink"), "")
            if cand:
                resolved = cand
                break
    if not resolved:
        for wanted in ("RUNNING", "IDLE", ""):
            for s in hw_sinks:
                if not wanted or str(s.get("state") or "").upper() == wanted:
                    resolved = str(s["name"])
                    break
            if resolved:
                break
    if resolved:
        def_sink = resolved

card_by_name = {}
for c in cards_in:
    if isinstance(c, dict) and c.get("name"):
        card_by_name[str(c["name"])] = c

def match_card_name(entry):
    props = entry.get("properties") if isinstance(entry.get("properties"), dict) else {}
    n_dev_id = str(props.get("device.id") or "").strip()
    n_card = entry.get("card")
    n_alsa = str(props.get("alsa.card") or "").strip()
    n_name = str(entry.get("name") or "")

    # 1. PipeWire object.id == device.id (or card.index == device.id)
    if n_dev_id:
        for cname, c in card_by_name.items():
            cprops = c.get("properties") if isinstance(c.get("properties"), dict) else {}
            if str(cprops.get("object.id") or "").strip() == n_dev_id:
                return cname
        for cname, c in card_by_name.items():
            if c.get("index") is not None and str(c.get("index")) == n_dev_id:
                return cname

    # 2. Classic PulseAudio card index
    if isinstance(n_card, int) and n_card >= 0:
        for cname, c in card_by_name.items():
            if c.get("index") == n_card:
                return cname

    # 3. ALSA kernel card number
    if n_alsa:
        for cname, c in card_by_name.items():
            cprops = c.get("properties") if isinstance(c.get("properties"), dict) else {}
            if str(cprops.get("alsa.card") or "").strip() == n_alsa:
                return cname

    # 4. Card name stem (alsa_card.<X> <-> alsa_output.<X>.*, bluez_card.<X> <-> bluez_output.<X>.*)
    for np in ("alsa_output.", "alsa_input.", "bluez_output.", "bluez_input."):
        if n_name.startswith(np):
            rest = n_name[len(np):]
            cp = "alsa_card." if np.startswith("alsa_") else "bluez_card."
            for cname in card_by_name:
                if cname.startswith(cp):
                    stem = cname[len(cp):]
                    if stem and (rest == stem or rest.startswith(stem + ".")):
                        return cname
    return ""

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

def port_direction(port_name, port_info, card):
    d = str(port_info.get("direction") or "").lower()
    if d in ("output", "input"):
        return d
    pn = port_name.lower()
    if pn.startswith("[out]") or "output" in pn or "lineout" in pn or "hdmi" in pn or "iec958" in pn or "spdif" in pn or "speaker" in pn or "headphone" in pn:
        return "output"
    if pn.startswith("[in]") or "input" in pn or "linein" in pn or "mic" in pn or "headset" in pn:
        return "input"
    ptype = str(port_info.get("type") or "").lower()
    if ptype in ("hdmi", "speaker", "headphones", "spdif", "tv", "hifi"):
        return "output"
    if ptype in ("mic", "headset"):
        return "input"
    profs = card.get("profiles") if isinstance(card.get("profiles"), dict) else {}
    has_sink = False
    has_src = False
    for pr in (port_info.get("profiles") or []):
        pinfo = profs.get(pr)
        if isinstance(pinfo, dict):
            if int(pinfo.get("sinks", 0) or 0) > 0:
                has_sink = True
            if int(pinfo.get("sources", 0) or 0) > 0:
                has_src = True
    if has_sink and not has_src:
        return "output"
    if has_src and not has_sink:
        return "input"
    return "output"

def port_icon(port_name, port_info, direction):
    ptype = str(port_info.get("type") or "").lower()
    pn = port_name.lower()
    pprops = port_info.get("properties") if isinstance(port_info.get("properties"), dict) else {}
    icon_prop = str(pprops.get("device.icon_name") or "").lower()
    if "hdmi" in ptype or "hdmi" in pn or "video-display" in icon_prop:
        return "tv"
    if "spdif" in ptype or "iec958" in pn or "spdif" in pn:
        return "cable"
    if "headphone" in ptype or "headphone" in pn or "headset" in ptype or "headset" in pn:
        return "headphones"
    if direction == "input" or "mic" in ptype or "mic" in pn:
        return "mic"
    return "speaker"

def profiles_for_port(card, port_profiles, direction):
    profs = card.get("profiles") if isinstance(card.get("profiles"), dict) else {}
    active = str(card.get("active_profile") or "")
    out = []
    for pr in (port_profiles or []):
        pinfo = profs.get(pr)
        if not isinstance(pinfo, dict):
            continue
        if pr == "off" and pr != active:
            continue
        avail = pinfo.get("available", True)
        if avail is False and pr != active:
            continue
        sinks_n = int(pinfo.get("sinks", 0) or 0)
        sources_n = int(pinfo.get("sources", 0) or 0)
        if pr != active:
            if direction == "output" and sinks_n == 0 and pr != "pro-audio":
                continue
            if direction == "input" and sources_n == 0 and pr != "pro-audio":
                continue
        out.append({
            "name": str(pr),
            "label": str(pinfo.get("description") or pr),
            "priority": int(pinfo.get("priority", 0) or 0),
        })
    out.sort(key=lambda x: (-x["priority"], x["label"]))
    best = out[0]["name"] if out else (port_profiles[0] if port_profiles else "")
    return best, [{"name": x["name"], "label": x["label"]} for x in out]

def friendly_label(port_desc, card_desc, product):
    base_port = port_desc
    if product and product.lower() not in port_desc.lower() and product.lower() not in card_desc.lower():
        base_port = f"{port_desc} ({product})"
    if card_desc and card_desc.lower() not in base_port.lower():
        return f"{base_port} — {card_desc}"
    return base_port or card_desc

SWEEP_ORDER = [
    "front-left", "front-center", "front-right",
    "side-right", "rear-right", "rear-center", "rear-left", "side-left",
    "lfe", "mono",
]

def parse_channels(entry):
    if not entry:
        return []
    raw = [c.strip().lower() for c in str(entry.get("channel_map") or "").split(",") if c.strip()]
    ordered = [c for c in SWEEP_ORDER if c in raw]
    for c in raw:
        if c not in ordered:
            ordered.append(c)
    return ordered

# Index live sinks & hardware sources by matched card name
sinks_by_card = {}
for s in sinks_in:
    if isinstance(s, dict) and s.get("name"):
        cn = match_card_name(s)
        if cn:
            sinks_by_card.setdefault(cn, []).append(s)

sources_by_card = {}
for s in sources_in:
    if isinstance(s, dict) and s.get("name") and not str(s["name"]).endswith(".monitor"):
        cn = match_card_name(s)
        if cn:
            sources_by_card.setdefault(cn, []).append(s)

def match_live_node(nodes_on_card, port_name):
    for n in nodes_on_card:
        if str(n.get("active_port") or "") == port_name:
            return n
    return None

out_devices = []
in_devices = []
matched_sinks = set()
matched_sources = set()
cards_with_out_ports = set()
cards_with_in_ports = set()

for card in cards_in:
    if not isinstance(card, dict) or not card.get("name"):
        continue
    cname = str(card["name"])
    cprops = card.get("properties") if isinstance(card.get("properties"), dict) else {}
    cdesc = str(cprops.get("device.description") or cprops.get("device.nick") or cname)
    active_profile = str(card.get("active_profile") or "")
    ports_map = card.get("ports") if isinstance(card.get("ports"), dict) else {}

    for pname, pinfo in ports_map.items():
        if not isinstance(pinfo, dict):
            continue
        direction = port_direction(pname, pinfo, card)
        if direction == "output":
            cards_with_out_ports.add(cname)
        else:
            cards_with_in_ports.add(cname)

        avail = str(pinfo.get("availability") or "").lower()
        is_unplugged = (avail == "not available")
        pprops = pinfo.get("properties") if isinstance(pinfo.get("properties"), dict) else {}
        product = str(pprops.get("device.product.name") or "").strip()
        pdesc = str(pinfo.get("description") or pname)
        pprofs = pinfo.get("profiles") if isinstance(pinfo.get("profiles"), list) else []
        best_prof, prof_list = profiles_for_port(card, pprofs, direction)

        nodes_on_card = sinks_by_card.get(cname, []) if direction == "output" else sources_by_card.get(cname, [])
        live = match_live_node(nodes_on_card, pname)
        def_target = def_sink if direction == "output" else def_source
        live_name = str(live.get("name") or "") if live else ""
        is_default = bool(live and live_name == def_target)

        if live:
            if direction == "output":
                matched_sinks.add(live_name)
            else:
                matched_sources.add(live_name)

        if is_unplugged and not show_all and not is_default:
            continue

        # Also check if a live node exists on this card that exposes this port (just not active_port yet)
        shared_node_id = ""
        if not live:
            for n in nodes_on_card:
                nports = [str(x.get("name") or "") for x in (n.get("ports") or []) if isinstance(x, dict)]
                if pname in nports:
                    shared_node_id = str(n.get("name") or "")
                    break

        lbl = friendly_label(pdesc, cdesc, product)
        entry = {
            "key": f"card:{cname}::{pname}",
            "id": live_name or shared_node_id,
            "label": lbl,
            "name": lbl,
            "icon": port_icon(pname, pinfo, direction),
            "online": bool(live),
            "active": is_default,
            "unplugged": is_unplugged,
            "volume": parse_vol(live) if live else 100,
            "muted": bool(live.get("mute", False)) if live else False,
            "state": str(live.get("state") or "IDLE").upper() if live else "INACTIVE",
            "spec": str(live.get("sample_specification") or "") if live else "",
            "cardId": cname,
            "portName": pname,
            "activePort": str(live.get("active_port") or "") if live else "",
            "activeProfile": active_profile,
            "switchProfile": active_profile if (live or shared_node_id) else best_prof,
            "profiles": prof_list,
            "channels": parse_channels(live) if direction == "output" else [],
            "isEasyEffects": False,
        }
        if direction == "output":
            out_devices.append(entry)
        else:
            in_devices.append(entry)

# Include standalone / virtual sinks & sources (Bluetooth, cards without ports),
# excluding internal EasyEffects DSP filter nodes so toggling EQ never shifts the list.
def add_standalone(nodes, matched_set, cards_with_ports, def_target, dest, direction):
    for n in nodes:
        if not isinstance(n, dict) or not n.get("name"):
            continue
        name = str(n["name"])
        if name.startswith("easyeffects_"):
            continue
        if direction == "input" and name.endswith(".monitor"):
            continue
        if name in matched_set:
            continue
        cn = match_card_name(n)
        is_default = (name == def_target)
        # If this node belongs to a hardware card whose ports for this direction are all unplugged,
        # hide it unless it is the current default or --all is requested.
        if cn and cn in cards_with_ports and not is_default and not show_all:
            continue
        props = n.get("properties") if isinstance(n.get("properties"), dict) else {}
        desc = str(n.get("description") or props.get("device.description") or props.get("node.description") or name)
        card = card_by_name.get(cn) if cn else None
        is_ee = name.startswith("easyeffects_")
        dest.append({
            "key": f"node:{name}",
            "id": name,
            "label": desc,
            "name": desc,
            "icon": "equalizer" if is_ee else ("mic" if direction == "input" else "speaker"),
            "online": True,
            "active": is_default,
            "unplugged": False,
            "volume": parse_vol(n),
            "muted": bool(n.get("mute", False)),
            "state": str(n.get("state") or "IDLE").upper(),
            "spec": str(n.get("sample_specification") or ""),
            "cardId": str(card.get("name") or "") if card else "",
            "portName": str(n.get("active_port") or ""),
            "activePort": str(n.get("active_port") or ""),
            "activeProfile": str(card.get("active_profile") or "") if card else "",
            "switchProfile": "",
            "profiles": [],
            "channels": parse_channels(n) if direction == "output" else [],
            "isEasyEffects": is_ee,
        })

add_standalone(sinks_in, matched_sinks, cards_with_out_ports, def_sink, out_devices, "output")
add_standalone(sources_in, matched_sources, cards_with_in_ports, def_source, in_devices, "input")

def sort_key(x):
    return (
        not x["active"],
        x["unplugged"],
        x["isEasyEffects"],
        not x["online"],
        x["label"].lower(),
    )

out_devices.sort(key=sort_key)
in_devices.sort(key=sort_key)

print(json.dumps({
    "defaultSink": def_sink,
    "defaultSource": def_source,
    "sinks": out_devices,
    "sources": in_devices,
}))
' "$def_sink" "$def_source" "$sinks_json" "$sources_json" "$cards_json" "$show_all" "$sink_inputs_json"
        ;;

    activate_output)
        card_name="$arg1"; profile="$arg2"; port_name="$arg3"; sink_id="$arg4"
        switched_profile=0
        if [ -n "$card_name" ] && [ -n "$profile" ]; then
            cur_prof=$(python3 -c '
import sys, json, subprocess
try:
    cards = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "cards"], text=True, stderr=subprocess.DEVNULL) or "[]")
    for c in cards:
        if isinstance(c, dict) and c.get("name") == sys.argv[1]:
            print(c.get("active_profile") or "")
            break
except Exception:
    pass
' "$card_name")
            if [ "$cur_prof" != "$profile" ]; then
                prev_id=$(find_card_node sink "$card_name" "")
                pactl set-card-profile "$card_name" "$profile" >/dev/null 2>&1 || true
                switched_profile=1
                sink_id=""
                i=0
                while [ "$i" -lt 40 ]; do
                    sink_id=$(find_card_node sink "$card_name" "$port_name" "$prev_id")
                    [ -n "$sink_id" ] && break
                    sleep 0.05
                    i=$((i + 1))
                done
                if [ -z "$sink_id" ]; then
                    sink_id=$(find_card_node sink "$card_name" "$port_name")
                fi
            fi
        fi
        if [ -z "$sink_id" ] && [ -n "$card_name" ]; then
            sink_id=$(find_card_node sink "$card_name" "$port_name")
        fi
        if [ -n "$sink_id" ]; then
            if [ -n "$port_name" ]; then
                pactl set-sink-port "$sink_id" "$port_name" >/dev/null 2>&1 || true
            fi
            pactl set-default-sink "$sink_id" >/dev/null 2>&1 || true
            migrate_sink_inputs "$sink_id"
            if [ "$switched_profile" = "1" ]; then
                sleep 0.1
                cur_def=$(pactl get-default-sink 2>/dev/null || true)
                if [ "$cur_def" != "$sink_id" ]; then
                    pactl set-default-sink "$sink_id" >/dev/null 2>&1 || true
                    migrate_sink_inputs "$sink_id"
                fi
            fi
        fi
        ;;

    activate_input)
        card_name="$arg1"; profile="$arg2"; port_name="$arg3"; src_id="$arg4"
        switched_profile=0
        if [ -n "$card_name" ] && [ -n "$profile" ]; then
            cur_prof=$(python3 -c '
import sys, json, subprocess
try:
    cards = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "cards"], text=True, stderr=subprocess.DEVNULL) or "[]")
    for c in cards:
        if isinstance(c, dict) and c.get("name") == sys.argv[1]:
            print(c.get("active_profile") or "")
            break
except Exception:
    pass
' "$card_name")
            if [ "$cur_prof" != "$profile" ]; then
                prev_id=$(find_card_node source "$card_name" "")
                pactl set-card-profile "$card_name" "$profile" >/dev/null 2>&1 || true
                switched_profile=1
                src_id=""
                i=0
                while [ "$i" -lt 40 ]; do
                    src_id=$(find_card_node source "$card_name" "$port_name" "$prev_id")
                    [ -n "$src_id" ] && break
                    sleep 0.05
                    i=$((i + 1))
                done
                if [ -z "$src_id" ]; then
                    src_id=$(find_card_node source "$card_name" "$port_name")
                fi
            fi
        fi
        if [ -z "$src_id" ] && [ -n "$card_name" ]; then
            src_id=$(find_card_node source "$card_name" "$port_name")
        fi
        if [ -n "$src_id" ]; then
            if [ -n "$port_name" ]; then
                pactl set-source-port "$src_id" "$port_name" >/dev/null 2>&1 || true
            fi
            pactl set-default-source "$src_id" >/dev/null 2>&1 || true
            migrate_source_outputs "$src_id"
            if [ "$switched_profile" = "1" ]; then
                sleep 0.1
                cur_def=$(pactl get-default-source 2>/dev/null || true)
                if [ "$cur_def" != "$src_id" ]; then
                    pactl set-default-source "$src_id" >/dev/null 2>&1 || true
                    migrate_source_outputs "$src_id"
                fi
            fi
        fi
        ;;

    set_default_sink)
        [ -n "$arg1" ] || exit 1
        pactl set-default-sink "$arg1"
        migrate_sink_inputs "$arg1"
        ;;

    set_default_source)
        [ -n "$arg1" ] || exit 1
        pactl set-default-source "$arg1"
        migrate_source_outputs "$arg1"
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
        if [ "$arg4" = "1" ]; then
            exec bash "$0" activate_output "$arg1" "$arg2" "$arg3" ""
        fi
        pactl set-card-profile "$arg1" "$arg2"
        ;;

    test_output)
        [ -n "$arg1" ] || exit 1
        ch="${arg2:-tone}"
        wake_sink_for_test "$arg1"
        if [ "$ch" = "sweep" ] || [ "$ch" = "all" ]; then
            channels=$(python3 -c '
import sys, json, subprocess
order = ["front-left", "front-center", "front-right", "side-right", "rear-right", "rear-center", "rear-left", "side-left", "lfe", "mono"]
try:
    sinks = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "sinks"], text=True, stderr=subprocess.DEVNULL) or "[]")
except Exception:
    sinks = []
raw = []
for s in sinks:
    if isinstance(s, dict) and s.get("name") == sys.argv[1]:
        raw = [c.strip().lower() for c in str(s.get("channel_map") or "").split(",") if c.strip()]
        break
if not raw:
    raw = ["front-left", "front-right"]
ordered = [c for c in order if c in raw]
for c in raw:
    if c not in ordered:
        ordered.append(c)
for c in ordered:
    print(c)
' "$arg1")
            for c in $channels; do
                printf 'CHANNEL:%s\n' "$c"
                play_single_channel "$arg1" "$c"
                sleep 0.12
            done
            printf 'DONE\n'
        else
            printf 'CHANNEL:%s\n' "$ch"
            play_single_channel "$arg1" "$ch"
            printf 'DONE\n'
        fi
        ;;

    mic_meter)
        [ -n "$arg1" ] || exit 1
        exec setpriv --pdeathsig TERM sh -c '
            parecord --device="$1" --raw --format=s16le --channels=1 --rate=16000 --latency-msec=25 --process-time-msec=20 2>/dev/null \
            | python3 -u -c "
import os, sys, struct, time
fd = 0
smooth = 0.0
last_out = -1
last_t = 0.0
while True:
    buf = os.read(fd, 640)
    if not buf:
        break
    n = len(buf) // 2
    if n <= 0:
        continue
    samples = struct.unpack(f\"<{n}h\", buf[:n*2])
    peak = max(abs(s) for s in samples)
    lvl = min(100.0, ((peak / 32767.0) ** 0.50) * 100.0)
    if lvl >= smooth:
        smooth = lvl
    else:
        smooth = smooth * 0.78 + lvl * 0.22
    val = int(round(smooth))
    now = time.monotonic()
    if val != last_out or (now - last_t) >= 0.05:
        sys.stdout.write(f\"{val}\n\")
        sys.stdout.flush()
        last_out = val
        last_t = now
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

    cycle_output)
        snap=$(bash "$0" snapshot 2>/dev/null)
        [ -n "$snap" ] || exit 1
        pick=$(printf '%s' "$snap" | python3 -c '
import sys, json
try:
    data = json.loads(sys.stdin.read() or "{}")
except Exception:
    sys.exit(1)
sinks = [s for s in (data.get("sinks") or []) if isinstance(s, dict)]
choices = [
    s for s in sinks
    if s.get("available", True)
    and "easyeffects" not in str(s.get("deviceId") or "").lower()
    and "easyeffects" not in str(s.get("label") or "").lower()
]
if len(choices) < 2:
    sys.exit(0)
cur = -1
for i, s in enumerate(choices):
    if s.get("isDefault"):
        cur = i
        break
nxt = choices[(cur + 1) % len(choices)]
parts = [
    str(nxt.get("cardId") or ""),
    str(nxt.get("switchProfile") or ""),
    str(nxt.get("portName") or ""),
    str(nxt.get("deviceId") or ""),
    str(nxt.get("label") or nxt.get("deviceId") or "Audio output")
]
print("\t".join(p.replace("\t", " ").replace("\n", " ") for p in parts))
')
        [ -n "$pick" ] || exit 0
        IFS='	' read -r c_id c_prof c_port c_dev c_label <<EOF2
$pick
EOF2
        bash "$0" activate_output "$c_id" "$c_prof" "$c_port" "$c_dev"
        if command -v notify-send >/dev/null 2>&1; then
            notify-send -a "Audio" -r 94821 -t 1800 "Audio output" "$c_label" >/dev/null 2>&1 || true
        fi
        ;;

    *)
        echo "Usage: audio-control.sh <snapshot|activate_output|activate_input|cycle_output|set_default_sink|set_default_source|set_sink_volume|set_sink_mute|set_source_volume|set_source_mute|set_sink_port|set_source_port|set_card_profile|test_output|mic_meter|mic_loopback_test> [args...]" >&2
        exit 1
        ;;
esac
