#!/bin/sh

# Helper for EoxService.qml: persists Echoes Of XMMS (EOX) player state & playlist
# across restarts in ~/.local/state/sekaipop/eox.json.
#
#   eox-state.sh save <json>
#   eox-state.sh load

mode="$1"
dir="${XDG_STATE_HOME:-$HOME/.local/state}/sekaipop"
file="$dir/eox.json"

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
