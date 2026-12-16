#!/bin/sh

# Helper for ClipService.qml: persists per-monitor Workspace Clip layout and
# overrides across restarts in ~/.local/state/sekaipop/clip.json.
#
#   clip-state.sh save <json>
#   clip-state.sh load

mode="$1"
dir="${XDG_STATE_HOME:-$HOME/.local/state}/sekaipop"
file="$dir/clip.json"

case "$mode" in
    save)
        mkdir -p "$dir" || exit 1
        printf '%s\n' "$2" > "$file.tmp" || exit 1
        mv "$file.tmp" "$file"
        ;;
    load)
        [ -f "$file" ] && cat "$file"
        exit 0
        ;;
    *)
        echo "usage: $0 save <json>|load" >&2
        exit 2
        ;;
esac
