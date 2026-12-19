#!/usr/bin/env bash
# Desktop-entry launcher for Echoes Of XMMS (EOX).
# Opens EOX directly when invoked with no arguments, or forwards one or more
# file paths / file:// URIs (newline-delimited) to EoxService via Quickshell IPC.

set -euo pipefail

if [ "$#" -eq 0 ]; then
    exec qs -c sekaipop ipc call eox open
fi

PAYLOAD=$(printf '%s\n' "$@")
exec qs -c sekaipop ipc call eox openUrls "$PAYLOAD"
