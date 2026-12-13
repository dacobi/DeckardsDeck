#!/bin/sh
# Switches the active seat to the display manager's login greeter (GDM / LightDM)
# without logging out the current Hyprland session.
# Invoked ~350ms after LockState.beginSwitchUser() commits the static
# SWITCHING USER HUD into Hyprland's DRM framebuffer.

if command -v busctl >/dev/null 2>&1; then
    busctl --system call org.gnome.DisplayManager \
        /org/gnome/DisplayManager/LocalDisplayFactory \
        org.gnome.DisplayManager.LocalDisplayFactory \
        CreateTransientDisplay >/dev/null 2>&1 && exit 0
fi

if command -v gdmflexiserver >/dev/null 2>&1; then
    gdmflexiserver --startnew >/dev/null 2>&1 && exit 0
    gdmflexiserver >/dev/null 2>&1 && exit 0
fi

if command -v dm-tool >/dev/null 2>&1; then
    dm-tool switch-to-greeter >/dev/null 2>&1 && exit 0
fi

exit 1
