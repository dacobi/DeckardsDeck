#!/usr/bin/env sh
# Cyberpunk Rofi launcher & picker entrypoint for Deckard's Deck.
# Modes: apps (default), run, term, window, clip, emoji
# Calling again while Rofi is open toggles it closed.

set -eu

mode="${1:-apps}"
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
theming_dir=$(CDPATH= cd -- "$here/../theming" && pwd)
cfg_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rofi"
theme_file="$cfg_dir/sekaipop-cyberpunk.rasi"
colors_file="$cfg_dir/sekaipop-colors.rasi"
frame_svg="$cfg_dir/sekaipop-frame.svg"
term_script="$here/rofi-term-mode.sh"

# Toggle closed if Rofi is already running.
if pkill -x rofi 2>/dev/null; then
    exit 0
fi

resolve_terminal() {
    cfg="${XDG_CONFIG_HOME:-$HOME/.config}/sekaipop/settings.json"
    if [ -f "$cfg" ] && command -v jq >/dev/null 2>&1; then
        t=$(jq -r '."apps.terminal" // empty' "$cfg" 2>/dev/null || true)
        if [ -n "$t" ]; then
            t_bin="${t%.desktop}"
            t_bin="${t_bin##*.}"
            if command -v "$t_bin" >/dev/null 2>&1; then
                printf '%s\n' "$t_bin"
                return 0
            fi
        fi
    fi
    for cand in kitty foot alacritty wezterm ghostty konsole gnome-terminal xterm; do
        if command -v "$cand" >/dev/null 2>&1; then
            printf '%s\n' "$cand"
            return 0
        fi
    done
    printf '%s\n' "kitty"
}

# Ensure theme, fallback palette, and 45-deg cut-corner SVG frame exist even before AppThemeService runs.
mkdir -p "$cfg_dir"
if [ -f "$theming_dir/rofi-cyberpunk.rasi" ]; then
    if [ ! -f "$theme_file" ] || ! cmp -s "$theming_dir/rofi-cyberpunk.rasi" "$theme_file"; then
        cp "$theming_dir/rofi-cyberpunk.rasi" "$theme_file"
    fi
fi
if [ ! -f "$colors_file" ]; then
    cat > "$colors_file" <<'EOF'
/* Deckard's Deck fallback cyberpunk Rofi palette (overwritten live by AppThemeService) */
* {
    background:     #0d121c;
    background-alt: #162033;
    hud-bg:         #090c12ee;
    foreground:     #e2f1f8;
    muted:          #7c93a8;
    selected:       #00f0ff;
    active:         #00ff9c;
    accent-frame:   #9d176d;
    yellow:         #fcee0a;
    urgent:         #ff2a6d;
    border:         #1f2f46;
    on-selected:    #050a10;
}
EOF
fi
if [ ! -f "$frame_svg" ]; then
    cat > "$frame_svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="720" height="472" viewBox="0 0 720 472">
  <polygon points="1,1 695,1 719,25 719,471 21,471 1,451"
           fill="#090c12" fill-opacity="0.93"
           stroke="#00f0ff" stroke-width="2" stroke-linejoin="miter"/>
  <polyline points="687,5 693,5 715,27 715,33"
            fill="none" stroke="#fcee0a" stroke-width="1.5" stroke-opacity="0.85"/>
  <polyline points="5,439 5,449 23,467 33,467"
            fill="none" stroke="#9d176d" stroke-width="1.5" stroke-opacity="0.85"/>
  <rect x="0" y="0" width="22" height="3" fill="#00f0ff"/>
  <rect x="656" y="468" width="64" height="4" fill="#00f0ff"/>
</svg>
EOF
fi

term_bin=$(resolve_terminal)
modi_spec="drun,run,term:$term_script,window"

case "$mode" in
    apps|drun)
        exec rofi -modi "$modi_spec" -show drun -show-icons -terminal "$term_bin" -theme "$theme_file"
        ;;
    run)
        exec rofi -modi "$modi_spec" -show run -show-icons -terminal "$term_bin" -theme "$theme_file"
        ;;
    term|terminal)
        exec rofi -modi "$modi_spec" -show term -show-icons -terminal "$term_bin" -theme "$theme_file"
        ;;
    window|win)
        exec rofi -modi "$modi_spec" -show window -show-icons -terminal "$term_bin" -theme "$theme_file"
        ;;
    clip|clipboard)
        if ! command -v cliphist >/dev/null 2>&1; then
            notify-send -u critical "Clipboard" "cliphist is not installed." 2>/dev/null || true
            exit 1
        fi
        sel=$(cliphist list | rofi -dmenu -i -p "CLIP" -theme "$theme_file" -theme-str 'listview { columns: 1; lines: 10; } mode-switcher { enabled: false; }') || exit 0
        [ -n "$sel" ] || exit 0
        printf '%s\n' "$sel" | cliphist decode | wl-copy
        ;;
    emoji)
        data="$here/emojis.txt"
        if [ ! -f "$data" ]; then
            notify-send -u critical "Emoji picker" "Emoji dataset missing ($data)." 2>/dev/null || true
            exit 1
        fi
        sel=$(rofi -dmenu -i -p "EMOJI" -theme "$theme_file" -theme-str 'listview { columns: 2; lines: 10; } mode-switcher { enabled: false; }' < "$data") || exit 0
        [ -n "$sel" ] || exit 0
        glyph=$(printf '%s' "$sel" | awk -F '\t' '{print $1}')
        [ -n "$glyph" ] && printf '%s' "$glyph" | wl-copy
        ;;
    *)
        exec rofi -modi "$modi_spec" -show drun -show-icons -terminal "$term_bin" -theme "$theme_file"
        ;;
esac
