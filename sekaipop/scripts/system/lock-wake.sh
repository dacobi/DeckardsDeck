#!/bin/sh
# Nudges Hyprland to damage and composite the active WlSessionLockSurface across
# all monitors right after returning from a VT/user switch (e.g. GDM), where DRM
# outputs can otherwise keep displaying a stale pre-switch desktop frame until
# pointer motion occurs. The 1px cursor nudge stays strictly below
# LockMatrixSurface's 6px wake threshold so pure Matrix rain remains cleanly up.

command -v hyprctl >/dev/null 2>&1 || exit 0

# Never poke DPMS or move the cursor while our VT is inactive (e.g. GDM or another user owns DRM master).
if [ -n "${XDG_SESSION_ID:-}" ] && command -v busctl >/dev/null 2>&1; then
    sid=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 \
        org.freedesktop.login1.Manager GetSession s "$XDG_SESSION_ID" 2>/dev/null \
        | sed -n 's/^o "\(.*\)"$/\1/p')
    if [ -n "$sid" ]; then
        active=$(busctl --system get-property org.freedesktop.login1 "$sid" \
            org.freedesktop.login1.Session Active 2>/dev/null || true)
        case "$active" in
            *false*) exit 0 ;;
        esac
    fi
fi

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
use_lua=0
[ -f "$cfg/hyprland.lua" ] && use_lua=1

if [ "$use_lua" -eq 1 ]; then
    hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })' >/dev/null 2>&1
else
    hyprctl dispatch dpms on >/dev/null 2>&1
fi

pos=$(hyprctl cursorpos 2>/dev/null)
x=$(printf '%s' "$pos" | awk -F',' 'NF>=2 {gsub(/[^0-9-]/,"",$1); print $1+0}')
y=$(printf '%s' "$pos" | awk -F',' 'NF>=2 {gsub(/[^0-9-]/,"",$2); print $2+0}')
[ -n "$x" ] && [ -n "$y" ] || exit 0

nx=$((x + 1))
if [ "$use_lua" -eq 1 ]; then
    hyprctl dispatch "hl.dsp.cursor.move({ x = $nx, y = $y })" >/dev/null 2>&1
    hyprctl dispatch "hl.dsp.cursor.move({ x = $x, y = $y })" >/dev/null 2>&1
else
    hyprctl dispatch movecursor "$nx" "$y" >/dev/null 2>&1
    hyprctl dispatch movecursor "$x" "$y" >/dev/null 2>&1
fi
