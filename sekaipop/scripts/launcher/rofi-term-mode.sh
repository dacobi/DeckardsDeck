#!/usr/bin/env sh
# Rofi custom script mode ("TERM"): executes commands inside the user's terminal.
# Used by rofi-launch.sh via -modi "drun,run,term:<this-script>,window".

set -eu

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

if [ "${ROFI_RETV:-0}" = "0" ]; then
    printf '\000prompt\037TERM\n'
    printf '\000message\037Type or pick any command to execute inside your terminal\n'
    # List unique executables from $PATH (fast, sorted).
    OLD_IFS="$IFS"
    IFS=:
    for d in $PATH; do
        [ -d "$d" ] || continue
        ls -1 "$d" 2>/dev/null || true
    done | LC_ALL=C sort -u
    IFS="$OLD_IFS"
    exit 0
fi

cmd="${1:-}"
[ -n "$cmd" ] || exit 0
term_bin=$(resolve_terminal)

# Run detached inside the terminal and pause cleanly on exit so output stays readable.
case "$term_bin" in
    foot|alacritty|kitty|wezterm|ghostty|xterm|konsole)
        setsid "$term_bin" -e sh -lc "$cmd; printf '\n[exit %s] Press any key to close...' \"\$?\"; read -r -n 1 _ 2>/dev/null || read -r _" </dev/null >/dev/null 2>&1 &
        ;;
    gnome-terminal)
        setsid "$term_bin" -- sh -lc "$cmd; printf '\n[exit %s] Press any key to close...' \"\$?\"; read -r -n 1 _ 2>/dev/null || read -r _" </dev/null >/dev/null 2>&1 &
        ;;
    *)
        setsid "$term_bin" -e sh -lc "$cmd" </dev/null >/dev/null 2>&1 &
        ;;
esac
exit 0
