#!/usr/bin/env bash
# Compiles the native Echoes Of XMMS (EOX) FFmpeg + PipeWire audio engine
# (sekaipop/native/eox-engine/eox_engine.c) into ~/.local/bin/eox-engine.
set -euo pipefail

FORCE=0
DEST="${EOX_ENGINE_BIN:-$HOME/.local/bin/eox-engine}"
for arg in "$@"; do
    case "$arg" in
        --force|-f) FORCE=1 ;;
        --dest=*)   DEST="${arg#--dest=}" ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/../../native/eox-engine/eox_engine.c"

if [ ! -f "$SRC" ]; then
    echo "eox_engine.c not found at $SRC" >&2
    exit 1
fi

if [ "$FORCE" -eq 0 ] && [ -x "$DEST" ] && [ "$DEST" -nt "$SRC" ]; then
    printf '%s\n' "$DEST"
    exit 0
fi

mkdir -p "$(dirname "$DEST")"
CC="${CC:-gcc}"
CFLAGS="$(pkg-config --cflags libavformat libavcodec libavutil libswresample libpulse-simple)"
LIBS="$(pkg-config --libs libavformat libavcodec libavutil libswresample libpulse-simple)"

if pkg-config --exists libsystemd; then
    CFLAGS="$CFLAGS $(pkg-config --cflags libsystemd)"
    LIBS="$LIBS $(pkg-config --libs libsystemd)"
else
    CFLAGS="$CFLAGS -DEOX_NO_MPRIS"
fi

TMP="${DEST}.tmp.$$"
# shellcheck disable=SC2086
"$CC" -O2 -std=c11 -Wall -Wextra $CFLAGS "$SRC" -o "$TMP" $LIBS -lm -lpthread
chmod 755 "$TMP"
mv -f "$TMP" "$DEST"
printf '%s\n' "$DEST"
