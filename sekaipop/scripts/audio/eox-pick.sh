#!/usr/bin/env bash
# File/folder & M3U playlist picker helper for Echoes Of XMMS (EOX).
#
# Usage:
#   eox-pick.sh files               -> newline-separated selected audio/m3u files
#   eox-pick.sh dir                 -> newline-separated audio files inside chosen folder
#   eox-pick.sh scan <path...>      -> expand directories into audio files (newline-separated)
#   eox-pick.sh load-m3u            -> first line = path, remaining lines = file contents
#   eox-pick.sh read-m3u <path>     -> print file contents of an .m3u/.m3u8 file
#   eox-pick.sh save-m3u <content>  -> prompt for target .m3u path and write contents

set -euo pipefail

MODE="${1:-files}"
shift || true

START_DIR="${HOME}/Music"
[ -d "$START_DIR" ] || START_DIR="$HOME"

scan_paths() {
    for p in "$@"; do
        [ -e "$p" ] || continue
        if [ -d "$p" ]; then
            find "$p" -type f \( \
                -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' \
                -o -iname '*.wav' -o -iname '*.m4a' -o -iname '*.aac' -o -iname '*.wma' \
                -o -iname '*.aiff' -o -iname '*.aif' -o -iname '*.wv' -o -iname '*.ape' \
                -o -iname '*.mka' -o -iname '*.webm' -o -iname '*.mod' -o -iname '*.xm' \
                -o -iname '*.it' -o -iname '*.s3m' \
            \) | sort -V
        else
            printf '%s\n' "$p"
        fi
    done
}

case "$MODE" in
    files)
        if command -v zenity >/dev/null 2>&1; then
            zenity --file-selection --multiple --separator=$'\n' \
                --title="EOX — Select Audio Files" \
                --filename="$START_DIR/" \
                --file-filter="Audio & Playlists | *.mp3 *.flac *.ogg *.opus *.wav *.m4a *.aac *.wma *.aiff *.wv *.ape *.mka *.webm *.mod *.xm *.it *.s3m *.m3u *.m3u8 *.pls" \
                --file-filter="All files | *" 2>/dev/null || true
        elif command -v kdialog >/dev/null 2>&1; then
            kdialog --getopenfilename --multiple --separate-output "$START_DIR" \
                "Audio Files (*.mp3 *.flac *.ogg *.opus *.wav *.m4a *.aac *.m3u *.m3u8 *.pls);;All Files (*)" \
                --title "EOX — Select Audio Files" 2>/dev/null || true
        fi
        ;;
    dir)
        picked=""
        if command -v zenity >/dev/null 2>&1; then
            picked=$(zenity --file-selection --directory \
                --title="EOX — Add Music Folder" \
                --filename="$START_DIR/" 2>/dev/null || true)
        elif command -v kdialog >/dev/null 2>&1; then
            picked=$(kdialog --getexistingdirectory "$START_DIR" \
                --title "EOX — Add Music Folder" 2>/dev/null || true)
        fi
        [ -n "$picked" ] && scan_paths "$picked"
        ;;
    scan)
        scan_paths "$@"
        ;;
    load-m3u)
        picked=""
        if command -v zenity >/dev/null 2>&1; then
            picked=$(zenity --file-selection \
                --title="EOX — Load Playlist" \
                --filename="$START_DIR/" \
                --file-filter="Playlists | *.m3u *.m3u8 *.pls" 2>/dev/null || true)
        elif command -v kdialog >/dev/null 2>&1; then
            picked=$(kdialog --getopenfilename "$START_DIR" \
                "Playlists (*.m3u *.m3u8 *.pls)" \
                --title "EOX — Load Playlist" 2>/dev/null || true)
        fi
        if [ -n "$picked" ] && [ -f "$picked" ]; then
            printf '%s\n' "$picked"
            cat "$picked"
        fi
        ;;
    read-m3u)
        f="${1:-}"
        if [ -n "$f" ] && [ -f "$f" ]; then
            printf '%s\n' "$f"
            cat "$f"
        fi
        ;;
    save-m3u)
        content="${1:-}"
        picked=""
        if command -v zenity >/dev/null 2>&1; then
            picked=$(zenity --file-selection --save --confirm-overwrite \
                --title="EOX — Save Playlist" \
                --filename="$START_DIR/eox-playlist.m3u" \
                --file-filter="M3U Playlists | *.m3u *.m3u8" 2>/dev/null || true)
        elif command -v kdialog >/dev/null 2>&1; then
            picked=$(kdialog --getsavefilename "$START_DIR/eox-playlist.m3u" \
                "M3U Playlists (*.m3u *.m3u8)" \
                --title "EOX — Save Playlist" 2>/dev/null || true)
        fi
        if [ -n "$picked" ]; then
            case "$picked" in
                *.m3u|*.m3u8) ;;
                *) picked="${picked}.m3u" ;;
            esac
            printf '%s' "$content" > "$picked"
            printf '%s\n' "$picked"
        fi
        ;;
esac
