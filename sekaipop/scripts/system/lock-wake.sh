#!/bin/sh
# Nudges Hyprland to damage and composite the active WlSessionLockSurface across
# all monitors right after returning from a VT/user switch (e.g. GDM), where DRM
# outputs can otherwise keep displaying a stale pre-switch desktop frame until
# pointer motion occurs. The 1px cursor nudge stays strictly below
# LockMatrixSurface's 6px wake threshold so pure Matrix rain remains cleanly up.

command -v hyprctl >/dev/null 2>&1 || exit 0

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
