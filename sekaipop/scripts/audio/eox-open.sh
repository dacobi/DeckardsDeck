#!/usr/bin/env bash
# Desktop-entry launcher for Echoes Of XMMS (EOX).
# Opens EOX directly when invoked with no arguments, or forwards file paths /
# file:// URIs to EoxService via Quickshell IPC using the configured openMode.

set -euo pipefail

if [ "$#" -eq 0 ]; then
    exec qs -c sekaipop ipc call eox open
fi

PAYLOAD=$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$@")
exec qs -c sekaipop ipc call eox openUrls "$PAYLOAD"
