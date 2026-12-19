#!/usr/bin/env bash
# Manages Echoes Of XMMS (EOX) XDG desktop entry, icon, and lossless audio/playlist
# MIME-type registration & restoration in ~/.config/mimeapps.list.
#
# Usage:
#   eox-mime.sh status           -> JSON status summary
#   eox-mime.sh install-desktop  -> install eox.svg + eox.desktop (with resolved eox-open.sh %U)
#   eox-mime.sh remove-desktop   -> remove ~/.local/share/applications/eox.desktop
#   eox-mime.sh register         -> backup prior handlers (once), install desktop, register all audio/M3U MIMEs
#   eox-mime.sh restore          -> restore exact prior mimeapps.list state & remove backup

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SEKAIPOP_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
CMD="${1:-status}"

exec python3 - "$CMD" "$SCRIPT_DIR" "$SEKAIPOP_DIR" <<'PY'
import json
import os
import shutil
import subprocess
import sys

cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
script_dir = sys.argv[2]
sekaipop_dir = sys.argv[3]

EOX_MIMES = [
    # Core & lossless audio formats decoded by FFmpeg in eox-engine
    "audio/mpeg",
    "audio/mp3",
    "audio/flac",
    "audio/x-flac",
    "audio/ogg",
    "audio/x-vorbis+ogg",
    "audio/opus",
    "audio/x-opus+ogg",
    "audio/wav",
    "audio/x-wav",
    "audio/mp4",
    "audio/x-m4a",
    "audio/aac",
    "audio/x-ms-wma",
    "audio/aiff",
    "audio/x-aiff",
    "audio/x-wavpack",
    "audio/x-ape",
    "audio/x-matroska",
    "audio/webm",
    "audio/x-speex+ogg",
    "audio/ac3",
    "audio/vnd.dts",
    "audio/x-musepack",
    "audio/x-mod",
    "audio/x-xm",
    "audio/x-it",
    "audio/x-s3m",
    # M3U playlists
    "audio/x-mpegurl",
    "audio/mpegurl",
    "application/vnd.apple.mpegurl",
    "application/x-mpegurl",
]

DESKTOP_ID = "eox.desktop"

xdg_config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
xdg_data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
xdg_state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")

mimeapps_path = os.path.join(xdg_config, "mimeapps.list")
apps_dir = os.path.join(xdg_data, "applications")
desktop_path = os.path.join(apps_dir, DESKTOP_ID)
icons_dir = os.path.join(xdg_data, "icons", "hicolor", "scalable", "apps")
icon_dest = os.path.join(icons_dir, "eox.svg")
icon_src = os.path.join(sekaipop_dir, "assets", "icons", "eox.svg")
open_script = os.path.join(script_dir, "eox-open.sh")
state_dir = os.path.join(xdg_state, "sekaipop")
backup_path = os.path.join(state_dir, "eox-mime-backup.json")


def atomic_write(path, content):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(content)
    os.replace(tmp, path)


def parse_ini_sections(text):
    """Preserve exact comments, ordering, and non-matching lines across sections."""
    sections = []  # list of (section_name_or_None, [lines])
    cur_name = None
    cur_lines = []
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]") and len(s) >= 2:
            sections.append((cur_name, cur_lines))
            cur_name = s[1:-1]
            cur_lines = []
        else:
            cur_lines.append(line)
    sections.append((cur_name, cur_lines))
    return sections


def serialize_ini_sections(sections):
    out = []
    for name, lines in sections:
        if name is not None:
            if out and out[-1] != "":
                out.append("")
            out.append(f"[{name}]")
        out.extend(lines)
    while out and out[-1] == "":
        out.pop()
    return ("\n".join(out) + "\n") if out else ""


def get_section_map(sections, target_name):
    result = {}
    for name, lines in sections:
        if name != target_name:
            continue
        for line in lines:
            s = line.strip()
            if not s or s.startswith("#") or s.startswith(";") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            result[k.strip()] = v.strip()
    return result


def set_section_keys(sections, target_name, updates):
    """Apply {key: value_or_None} updates to target_name section cleanly."""
    found = False
    for idx, (name, lines) in enumerate(sections):
        if name != target_name:
            continue
        found = True
        seen = set()
        new_lines = []
        for line in lines:
            s = line.strip()
            if not s or s.startswith("#") or s.startswith(";") or "=" not in line:
                new_lines.append(line)
                continue
            k = line.split("=", 1)[0].strip()
            if k in updates:
                if k in seen:
                    continue
                seen.add(k)
                val = updates[k]
                if val is not None and val != "":
                    new_lines.append(f"{k}={val}")
            else:
                new_lines.append(line)
        for k, val in updates.items():
            if k not in seen and val is not None and val != "":
                # Insert before trailing blank lines inside this section
                insert_at = len(new_lines)
                while insert_at > 0 and new_lines[insert_at - 1].strip() == "":
                    insert_at -= 1
                new_lines.insert(insert_at, f"{k}={val}")
        sections[idx] = (name, new_lines)
        break

    if not found:
        new_lines = [f"{k}={val}" for k, val in updates.items() if val is not None and val != ""]
        if new_lines:
            sections.append((target_name, new_lines))


def load_mimeapps():
    if os.path.isfile(mimeapps_path):
        try:
            with open(mimeapps_path, "r", encoding="utf-8") as f:
                return parse_ini_sections(f.read())
        except Exception:
            pass
    return [(None, [])]


def refresh_desktop_db():
    if shutil.which("update-desktop-database") and os.path.isdir(apps_dir):
        try:
            subprocess.run(
                ["update-desktop-database", "-q", apps_dir],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
        except Exception:
            pass


def install_desktop():
    os.makedirs(apps_dir, exist_ok=True)
    if os.path.isfile(icon_src):
        os.makedirs(icons_dir, exist_ok=True)
        shutil.copyfile(icon_src, icon_dest)
    mime_line = ";".join(EOX_MIMES) + ";"
    exec_line = f'"{open_script}" %U' if " " in open_script else f"{open_script} %U"
    content = "\n".join([
        "[Desktop Entry]",
        "Type=Application",
        "Name=Echoes Of XMMS",
        "GenericName=Audio Player",
        "Comment=Cyberpunk XMMS-inspired FFmpeg audio player for Deckard's Deck",
        f"Exec={exec_line}",
        "Icon=eox",
        "Terminal=false",
        "Categories=AudioVideo;Audio;Player;",
        "Keywords=music;audio;player;xmms;eox;mp3;flac;",
        f"MimeType={mime_line}",
        "StartupWMClass=eox",
        "",
    ])
    atomic_write(desktop_path, content)
    refresh_desktop_db()


def remove_desktop():
    try:
        if os.path.lexists(desktop_path):
            os.remove(desktop_path)
    except Exception:
        pass
    refresh_desktop_db()


def split_desktop_list(val):
    return [x.strip() for x in (val or "").split(";") if x.strip()]


def register_mimes():
    install_desktop()
    sections = load_mimeapps()
    cur_defaults = get_section_map(sections, "Default Applications")
    cur_added = get_section_map(sections, "Added Associations")

    # Never overwrite an existing backup so original pre-EOX handlers are always preserved
    if not os.path.isfile(backup_path):
        backup = {
            "version": 1,
            "defaults": {m: cur_defaults.get(m, None) for m in EOX_MIMES},
            "added": {m: cur_added.get(m, None) for m in EOX_MIMES},
        }
        atomic_write(backup_path, json.dumps(backup, indent=2) + "\n")

    default_updates = {m: DESKTOP_ID for m in EOX_MIMES}
    added_updates = {}
    for m in EOX_MIMES:
        items = split_desktop_list(cur_added.get(m, ""))
        if DESKTOP_ID not in items:
            items.append(DESKTOP_ID)
        added_updates[m] = ";".join(items) + ";"

    set_section_keys(sections, "Added Associations", added_updates)
    set_section_keys(sections, "Default Applications", default_updates)
    atomic_write(mimeapps_path, serialize_ini_sections(sections))
    refresh_desktop_db()


def restore_mimes():
    sections = load_mimeapps()
    cur_defaults = get_section_map(sections, "Default Applications")
    cur_added = get_section_map(sections, "Added Associations")

    backup = None
    if os.path.isfile(backup_path):
        try:
            with open(backup_path, "r", encoding="utf-8") as f:
                parsed = json.load(f)
                if isinstance(parsed, dict):
                    backup = parsed
        except Exception:
            backup = None

    default_updates = {}
    added_updates = {}

    if backup is not None:
        bk_defaults = backup.get("defaults") or {}
        bk_added = backup.get("added") or {}
        for m in EOX_MIMES:
            prev_def = bk_defaults.get(m, None)
            default_updates[m] = prev_def if prev_def else None
            prev_add = bk_added.get(m, None)
            added_updates[m] = prev_add if prev_add else None
    else:
        for m in EOX_MIMES:
            if cur_defaults.get(m, "") == DESKTOP_ID:
                default_updates[m] = None
            items = [x for x in split_desktop_list(cur_added.get(m, "")) if x != DESKTOP_ID]
            if m in cur_added:
                added_updates[m] = (";".join(items) + ";") if items else None

    if default_updates:
        set_section_keys(sections, "Default Applications", default_updates)
    if added_updates:
        set_section_keys(sections, "Added Associations", added_updates)
    if os.path.isfile(mimeapps_path) or default_updates or added_updates:
        atomic_write(mimeapps_path, serialize_ini_sections(sections))

    try:
        if os.path.lexists(backup_path):
            os.remove(backup_path)
    except Exception:
        pass
    refresh_desktop_db()


def get_status():
    sections = load_mimeapps()
    cur_defaults = get_section_map(sections, "Default Applications")
    reg_count = sum(1 for m in EOX_MIMES if cur_defaults.get(m, "") == DESKTOP_ID)
    total = len(EOX_MIMES)
    return {
        "desktopInstalled": os.path.isfile(desktop_path),
        "registered": reg_count == total and total > 0,
        "partial": 0 < reg_count < total,
        "registeredCount": reg_count,
        "totalCount": total,
        "hasBackup": os.path.isfile(backup_path),
    }


if cmd == "install-desktop":
    install_desktop()
elif cmd == "remove-desktop":
    remove_desktop()
elif cmd == "register":
    register_mimes()
elif cmd == "restore":
    restore_mimes()
elif cmd == "status":
    pass
else:
    sys.stderr.write(f"eox-mime.sh: unknown command: {cmd}\n")
    sys.exit(2)

print(json.dumps(get_status()))
PY
