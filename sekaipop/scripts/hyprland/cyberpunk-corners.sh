#!/bin/sh

# Build & lifecycle helper for the minimal Hyprland `cyberpunk-corners` plugin,
# which reloads Hyprland's GLSL corner shaders for asymmetric Cyberpunk Cut
# window corners (upper-left & lower-right radius 0; upper-right & lower-left 45° cut).
#
#   cyberpunk-corners.sh ensure-built   Sync shaders & build .so if missing/stale
#   cyberpunk-corners.sh plugin-path    Print the installed .so path
#   cyberpunk-corners.sh status         Print 1 if loaded in Hyprland, else 0
#   cyberpunk-corners.sh enable         Build (if needed) & load into Hyprland
#   cyberpunk-corners.sh disable        Unload from Hyprland (restores stock shaders)

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC_DIR="$SCRIPT_DIR/cyberpunk-corners"
DATA_BASE="${XDG_DATA_HOME:-$HOME/.local/share}/sekaipop"
PLUGIN_DIR="$DATA_BASE/hypr-plugins"
SHADER_DST="$DATA_BASE/hypr-shaders/cyberpunk-cut"
PLUGIN_SO="$PLUGIN_DIR/cyberpunk-corners.so"
STAMP_FILE="$PLUGIN_DIR/cyberpunk-corners.stamp"

current_abi() {
    abi=""
    if command -v hyprctl >/dev/null 2>&1; then
        abi=$(hyprctl version 2>/dev/null | sed -n 's/^Version ABI string: *//p' | head -n 1 || true)
    fi
    if [ -z "$abi" ] && command -v pkg-config >/dev/null 2>&1; then
        abi=$(pkg-config --modversion hyprland 2>/dev/null || true)
    fi
    src_hash=$(sha256sum "$SRC_DIR/main.cpp" 2>/dev/null | cut -d' ' -f1 || echo "nohash")
    printf '%s|%s' "${abi:-unknown}" "$src_hash"
}

sync_shaders() {
    mkdir -p "$SHADER_DST"
    cp -f "$SRC_DIR"/shaders/*.glsl "$SRC_DIR"/shaders/*.frag "$SHADER_DST/"
}

ensure_built() {
    sync_shaders
    mkdir -p "$PLUGIN_DIR"
    want_stamp=$(current_abi)
    have_stamp=""
    [ -f "$STAMP_FILE" ] && have_stamp=$(cat "$STAMP_FILE" 2>/dev/null || true)
    if [ -f "$PLUGIN_SO" ] && [ "$have_stamp" = "$want_stamp" ]; then
        printf '%s\n' "$PLUGIN_SO"
        return 0
    fi
    if ! command -v g++ >/dev/null 2>&1; then
        echo "cyberpunk-corners: g++ not found" >&2
        return 1
    fi
    if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists hyprland; then
        echo "cyberpunk-corners: hyprland development headers (pkg-config hyprland) not found" >&2
        return 1
    fi
    cflags=$(pkg-config --cflags hyprland)
    tmp_so="$PLUGIN_SO.tmp.$$"
    # shellcheck disable=SC2086
    g++ -shared -fPIC -O2 -std=c++23 $cflags "$SRC_DIR/main.cpp" -o "$tmp_so"
    mv -f "$tmp_so" "$PLUGIN_SO"
    printf '%s' "$want_stamp" > "$STAMP_FILE"
    printf '%s\n' "$PLUGIN_SO"
}

is_loaded() {
    command -v hyprctl >/dev/null 2>&1 || return 1
    hyprctl plugins list 2>/dev/null | grep -q 'Plugin cyberpunk-corners'
}

case "${1:-}" in
    plugin-path)
        printf '%s\n' "$PLUGIN_SO"
        ;;
    ensure-built)
        ensure_built
        ;;
    status)
        if is_loaded; then
            printf '1\n'
        else
            printf '0\n'
        fi
        ;;
    enable)
        so_path=$(ensure_built)
        command -v hyprctl >/dev/null 2>&1 || exit 0
        if is_loaded; then
            hyprctl plugin unload "$so_path" >/dev/null 2>&1 || true
        fi
        hyprctl plugin load "$so_path" >/dev/null 2>&1
        ;;
    disable)
        command -v hyprctl >/dev/null 2>&1 || exit 0
        if is_loaded; then
            hyprctl plugin unload "$PLUGIN_SO" >/dev/null 2>&1 || true
        fi
        ;;
    *)
        echo "usage: $0 ensure-built | plugin-path | status | enable | disable" >&2
        exit 2
        ;;
esac
