#!/usr/bin/env bash
# install.sh: one command to turn a minimal Hyprland system into the Deckard's Deck desktop.
#
# What it does:
#   1. dependencies   packages, fonts, services, groups     (runs install-deps.sh)
#   2. the rice       copied to ~/.config/quickshell/sekaipop
#   3. Hyprland       a ready configuration in ~/.config/hypr (keybinds, rules, autostart),
#                     so after a re-login the shell simply starts. monitors.lua is not shipped:
#                     your own is kept, otherwise one is made for the screens connected now.
# Your old Hyprland config is never deleted: it is moved to ~/.config/hypr.sekaipop-backup-<time>
# and  ./install.sh --restore  puts it back.
#
# Usage:  ./install.sh [options] [-- options for install-deps.sh]
#   --dry-run           show what would happen, change nothing
#   --yes               no questions
#   --rice DIR          the sekaipop folder (default: ./sekaipop next to this script)
#   --hypr MODE         full   = install the preconfigured Hyprland config (default for a new setup)
#                       merge  = keep YOUR config, only add a small sekaipop_session file to it
#                       skip   = do not touch Hyprland at all
#   --kitty MODE        keep   = keep the current Kitty theme choice
#                       enable = opt in to Deckard's Deck Kitty colours after validation
#   --restore-kitty     remove only Deckard's Deck Kitty colour integration and exit
#   --nvidia-no-atomic MODE
#                       keep    = keep current AQ_NO_ATOMIC setting (default in --yes mode)
#                       enable  = write ~/.config/environment.d/90-deckardsdeck-nvidia.conf (AQ_NO_ATOMIC=1)
#                       disable = remove 90-deckardsdeck-nvidia.conf (re-enable atomic KMS)
#   --no-deps           do not install packages / services (only copy files)
#   --skip-hyprflow     do not download/update the forked hyprflow binary
#   --herdr MODE        auto    = prompt to install herdr-bin (or install desktop entry if already present)
#                       install = install herdr-bin (AUR) + per-user herdr.desktop & icon
#                       skip    = skip herdr and its desktop entry
#   --ytdlp MODE        auto    = prompt to opt in to yt-dlp streaming in EOX
#                       install = download latest yt-dlp to ~/.local/bin/yt-dlp & enable eox.ytdlpEnabled
#                       skip    = skip yt-dlp opt-in
#   --with-tests        also copy the developer tests folder
#   --restore           put back the Hyprland config that was backed up by the last run
#   -h, --help
#
# Run as your normal user (it uses sudo where needed). Needs Arch / CachyOS / EndeavourOS for the packages.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)

REPLACED=0; DRY=0; YES=0; RICE=""; HYPR=auto; KITTY=auto; NV_NO_ATOMIC=auto; NODEPS=0; SKIP_HYPRFLOW=0; HERDR=auto; YTDLP=auto; WITH_TESTS=0; RESTORE=0; RESTORE_KITTY=0; DEPS_ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY=1 ;;
        --yes|-y) YES=1 ;;
        --rice) shift; RICE=${1:-} ;;
        --hypr) shift; HYPR=${1:-}; case "$HYPR" in full|merge|skip) ;; *) echo "--hypr needs full|merge|skip" >&2; exit 2 ;; esac ;;
        --kitty) shift; KITTY=${1:-}; case "$KITTY" in keep|enable) ;; *) echo "--kitty needs keep|enable" >&2; exit 2 ;; esac ;;
        --restore-kitty) RESTORE_KITTY=1 ;;
        --nvidia-no-atomic) shift; NV_NO_ATOMIC=${1:-}; case "$NV_NO_ATOMIC" in keep|enable|disable) ;; *) echo "--nvidia-no-atomic needs keep|enable|disable" >&2; exit 2 ;; esac ;;
        --no-deps) NODEPS=1 ;;
        --skip-hyprflow) SKIP_HYPRFLOW=1 ;;
        --herdr) shift; HERDR=${1:-}; case "$HERDR" in auto|install|skip) ;; *) echo "--herdr needs auto|install|skip" >&2; exit 2 ;; esac ;;
        --ytdlp) shift; YTDLP=${1:-}; case "$YTDLP" in auto|install|skip) ;; *) echo "--ytdlp needs auto|install|skip" >&2; exit 2 ;; esac ;;
        --with-tests) WITH_TESTS=1 ;;
        --restore) RESTORE=1 ;;
        -h|--help) sed -n '2,39p' "$0"; exit 0 ;;
        --) shift; DEPS_ARGS=("$@"); break ;;
        *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
    esac
    shift
done

# ---- look: the same style in install.sh, install-deps.sh, check-deps.sh and get.sh -------------
# Colours only on a terminal (NO_COLOR turns them off). On the bare Linux console (TERM=linux) or a
# non-UTF-8 locale the symbols fall back to plain ASCII, because a TTY font often can't draw them.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    B=$'\e[1m'; D=$'\e[2m'; Z=$'\e[0m'
    C=$'\e[38;5;80m'; PK=$'\e[38;5;211m'; Y=$'\e[38;5;221m'; R=$'\e[38;5;203m'; GR=$'\e[38;5;114m'
else B=; D=; Z=; C=; PK=; Y=; R=; GR=; fi
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) UI_UTF=1 ;; *) UI_UTF=0 ;; esac
[ "${TERM:-}" = linux ] && UI_UTF=0
if [ "$UI_UTF" = 1 ]; then
    G_OK='✔'; G_BAD='✘'; G_DOT='•'; G_ARR='›'; G_HR='─'; G_TL='╭'; G_TR='╮'; G_BL='╰'; G_BR='╯'; G_V='│'; G_NOTE='♪'
else
    G_OK='+'; G_BAD='x'; G_DOT='-'; G_ARR='>'; G_HR='-'; G_TL='+'; G_TR='+'; G_BL='+'; G_BR='+'; G_V='|'; G_NOTE='*'
fi
UI_W=$(tput cols 2>/dev/null || echo 72); case "$UI_W" in ''|*[!0-9]*) UI_W=72 ;; esac
[ "$UI_W" -gt 76 ] && UI_W=76; [ "$UI_W" -lt 56 ] && UI_W=56
UI_BW=50
rep() { local i s=""; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
step() { local n=$((UI_W - ${#1} - 5)); [ "$n" -lt 3 ] && n=3
    printf '\n%s%s%s %s%s%s %s%s%s\n' "$C" "$G_HR$G_HR" "$Z" "$B" "$1" "$Z" "$D" "$(rep "$G_HR" "$n")" "$Z"; }
info() { printf '  %s%s%s %s\n' "$D" "$G_DOT" "$Z" "$1"; }
ok()   { printf '  %s%s%s %s\n' "$GR" "$G_OK" "$Z" "$1"; }
warn() { printf '  %s!%s %s%s%s\n' "$Y" "$Z" "$Y" "$1" "$Z"; }
FAILED=()
fail() { printf '  %s%s%s %s%s%s\n' "$R" "$G_BAD" "$Z" "$R" "$1" "$Z"; FAILED+=("$1"); }
boxrow() { local t=$1 col=${2:-} plain=${1//"$G_NOTE"/x} pad; pad=$((UI_BW - ${#plain})); [ "$pad" -lt 0 ] && pad=0
    printf '  %s%s%s%s%s%s%*s%s%s%s\n' "$PK" "$G_V" "$Z" "$col" "$t" "$Z" "$pad" "" "$PK" "$G_V" "$Z"; }
banner() { # banner <title> <subtitle>
    printf '\n  %s%s%s%s\n' "$PK" "$G_TL" "$(rep "$G_HR" "$UI_BW")" "$G_TR$Z"
    boxrow "  $G_NOTE  $1" "$B"
    boxrow "     $2" "$D"
    printf '  %s%s%s%s\n' "$PK" "$G_BL" "$(rep "$G_HR" "$UI_BW")" "$G_BR$Z"
}
result() { # result ok|bad <text>
    local col=$GR sym=$G_OK; [ "$1" = bad ] && { col=$R; sym=$G_BAD; }
    printf '\n  %s%s %s%s\n' "$col$B" "$sym" "$2" "$Z"
}
nx() { printf '  %s%s%s %s\n' "$PK" "$G_ARR" "$Z" "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
run() {
    if [ "$DRY" = 1 ]; then printf '  %s%s%s %swould run%s' "$PK" "$G_ARR" "$Z" "$D" "$Z"; printf ' %q' "$@"; printf '\n'; return 0; fi
    "$@"
}
ask() { # ask <question>: yes by default; always yes with --yes / --dry-run
    { [ "$YES" = 1 ] || [ "$DRY" = 1 ]; } && return 0
    local a; read -r -p "  ${PK}?${Z} $1 ${D}[Y/n]${Z} " a; case "$a" in n|N|no|No) return 1 ;; *) return 0 ;; esac
}
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }   # ver_ge A B: A >= B

CFG=${XDG_CONFIG_HOME:-$HOME/.config}
HYPR_DEST="$CFG/hypr"
QS_DEST="$CFG/quickshell/sekaipop"
TS=$(date +%Y%m%d-%H%M%S)
hypr_running() { [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && have hyprctl && hyprctl version >/dev/null 2>&1; }

banner "Deckard's Deck installer" "Quickshell + Hyprland cyberdeck desktop"

if [ "$RESTORE_KITTY" = 1 ]; then
    step "Restoring Kitty colours"
    KITTY_THEME="$HERE/sekaipop/scripts/theming/app-theme.sh"
    if [ ! -f "$KITTY_THEME" ] || [ ! -f "$HERE/sekaipop/scripts/theming/kitty-theme.py" ]; then
        echo "The bundled Kitty helper is missing. Run --restore-kitty from a complete current SekaiPop checkout." >&2
        exit 1
    fi
    KITTY_FLAGS=()
    [ "$DRY" = 1 ] && KITTY_FLAGS+=(--dry-run)
    sh "$KITTY_THEME" revert kitty "${KITTY_FLAGS[@]}" || exit $?
    exit 0
fi

if [ "$RESTORE" = 1 ] && [ "$HYPR" = skip ]; then
    echo "--restore cannot be combined with --hypr skip." >&2
    exit 2
fi

# Anything left from when SekaiPop was called pjsekai (settings, presets, app-colour blocks, the
# Hyprland overrides file and backups) is moved to the new name first, respecting --hypr skip.
if [ -f "$HERE/sekaipop/scripts/system/migrate-from-pjsekai.sh" ]; then
    MIGRATE_FLAGS=()
    [ "$DRY" = 1 ] && MIGRATE_FLAGS+=(--dry-run)
    [ "$HYPR" = skip ] && MIGRATE_FLAGS+=(--skip-hypr)
    sh "$HERE/sekaipop/scripts/system/migrate-from-pjsekai.sh" "${MIGRATE_FLAGS[@]}"
fi

# ------------------------------------------------------------------ --restore
if [ "$RESTORE" = 1 ]; then
    step "Restoring your previous Hyprland config"
    last=$(ls -d "$CFG"/hypr.sekaipop-backup-* 2>/dev/null | sort | tail -1)
    [ -n "$last" ] || { echo "No backup of your own config found (looked for $CFG/hypr.sekaipop-backup-*)." >&2
        [ -d "$CFG/hypr.sekaipop-previous" ] && echo "There is $CFG/hypr.sekaipop-previous: the sekaipop config from before the last update." >&2
        exit 1; }
    info "backup: $last"
    ask "Put it back as $HYPR_DEST (the current one is kept as hypr.sekaipop-replaced-$TS)?" || exit 0
    [ -e "$HYPR_DEST" ] && run mv "$HYPR_DEST" "$CFG/hypr.sekaipop-replaced-$TS"
    run cp -a "$last" "$HYPR_DEST"
    ok "done. Reload Hyprland (or log out and in) to use it."
    exit 0
fi

# ------------------------------------------------------------------ checks
step "Checking the system"
[ "$(id -u)" = 0 ] && { echo "Run this as your normal user, not root (it calls sudo itself)." >&2; exit 1; }
[ "$DRY" = 1 ] && info "DRY RUN: nothing will be changed."

# the rice
if [ -z "$RICE" ]; then
    for c in "$HERE/sekaipop" "$HERE/../sekaipop" "$HERE"; do
        [ -f "$c/shell.qml" ] && { RICE=$c; break; }
    done
fi
if [ -z "$RICE" ] || [ ! -f "$RICE/shell.qml" ]; then
    echo "Could not find the sekaipop folder (the one with shell.qml)." >&2
    echo "Put it next to install.sh, or pass:  --rice /path/to/sekaipop" >&2
    exit 1
fi
RICE=$(cd "$RICE" && pwd)
FIRST_INSTALL=0; [ -f "$QS_DEST/shell.qml" ] || FIRST_INSTALL=1
VERSION=$(cat "$RICE/VERSION" 2>/dev/null || echo unknown)
ok "rice: $RICE ${D}(version $VERSION)${Z}"

# Hyprland config: Lua needs Hyprland 0.55+
HV=""
if have hyprctl && hypr_running; then HV=$(hyprctl version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1)
elif have Hyprland; then HV=$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1); fi
if [ -n "$HV" ]; then ok "Hyprland $HV"; else info "Hyprland: not found / version unknown"; fi
HAVE_CFG=0; [ -f "$HYPR_DEST/hyprland.lua" ] || [ -f "$HYPR_DEST/hyprland.conf" ] && HAVE_CFG=1
SRC_HYPR="$HERE/hypr"
[ -d "$SRC_HYPR" ] || { [ "$HYPR" = skip ] || [ "$HYPR" = merge ] || { echo "The preconfigured Hyprland files are missing ($SRC_HYPR)." >&2; exit 1; }; }

if [ "$HYPR" = auto ]; then
    HYPR=full
    if [ "$HAVE_CFG" = 1 ]; then
        if grep -qsE 'SekaiPop( \(pjsekai\))?: Hyprland configuration' "$HYPR_DEST/hyprland.lua" 2>/dev/null; then
            info "your Hyprland config is already the sekaipop one: it will be updated (your custom/ folder is kept)"
        else
            warn "you already have a Hyprland config in $HYPR_DEST."
            info "'full' replaces it with the sekaipop one (keybinds, rules, autostart). Yours is moved to"
            info "$CFG/hypr.sekaipop-backup-$TS and  ./install.sh --restore  puts it back."
            ask "Replace it? (n = keep yours and only add the small sekaipop_session file)" || HYPR=merge
        fi
    fi
fi
if [ "$HYPR" = full ] && [ -n "$HV" ] && ! ver_ge "$HV" 0.55; then
    warn "Hyprland $HV is older than 0.55, which is the first with the Lua config this installer writes."
    warn "Falling back to 'merge' (your hyprlang config stays; a small sekaipop_session.conf is added)."
    HYPR=merge
fi
info "Hyprland config mode: $HYPR"

# ------------------------------------------------------------------ 1. dependencies
if [ "$NODEPS" = 0 ]; then
    step "1. Dependencies, fonts, services"
    FLAGS=()
    [ "$DRY" = 1 ] && FLAGS+=(--dry-run)
    [ "$YES" = 1 ] && FLAGS+=(--yes)
    [ "$HYPR" != merge ] && FLAGS+=(--no-session)    # full/skip handle the session themselves
    SEKAIPOP_FULL_INSTALL=1 bash "$HERE/install-deps.sh" "${FLAGS[@]}" "${DEPS_ARGS[@]}" || fail "install-deps.sh reported problems (see above)"

    if [ "$HYPR" = full ] && have pacman; then
        # used by the keybinds / autostart of the preconfigured config
        EXTRA=()
        for p in playerctl hypridle; do pacman -T "$p" >/dev/null 2>&1 || EXTRA+=("$p"); done
        if [ "${#EXTRA[@]}" -gt 0 ]; then
            info "for the keybinds and idle lock: ${EXTRA[*]}"
            PF=(--needed); [ "$YES" = 1 ] && PF+=(--noconfirm)
            run sudo pacman -S "${PF[@]}" "${EXTRA[@]}" || fail "could not install ${EXTRA[*]}"
        fi
    fi
else
    step "1. Dependencies"; info "skipped (--no-deps)"
fi

# ------------------------------------------------------------------ forked hyprflow
step "Session manager (hyprflow)"
HYPRFLOW_INSTALLER="$HERE/sekaipop/scripts/system/install-hyprflow.sh"
if [ "$NODEPS" = 1 ]; then
    info "skipped (--no-deps)"
elif [ "$SKIP_HYPRFLOW" = 1 ]; then
    info "skipped (--skip-hyprflow)"
elif [ ! -f "$HYPRFLOW_INSTALLER" ]; then
    warn "install-hyprflow.sh is missing; skipped forked hyprflow install"
else
    HF_FLAGS=()
    [ "$DRY" = 1 ] && HF_FLAGS+=(--dry-run)
    if ! bash "$HYPRFLOW_INSTALLER" "${HF_FLAGS[@]}"; then
        warn "could not install forked hyprflow from GitHub Releases (re-run later with: bash \"$HYPRFLOW_INSTALLER\")"
    fi
fi

# ------------------------------------------------------------------ optional herdr
step "AI agent workspace manager (herdr, optional)"
HERDR_ASSETS="$HERE/assets/desktop"
USER_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
if [ "$HERDR" = skip ]; then
    info "skipped (--herdr skip)"
else
    want_herdr_pkg=0
    want_herdr_desktop=0
    if have herdr; then
        ok "herdr is already installed ($(command -v herdr))"
        want_herdr_desktop=1
    elif [ "$HERDR" = install ]; then
        want_herdr_pkg=1
        want_herdr_desktop=1
    elif [ "$NODEPS" = 0 ] && [ "$YES" = 0 ] && [ "$DRY" = 0 ] && [ -t 0 ]; then
        info "herdr supervises multiple AI coding agents in one terminal (AUR: herdr-bin)."
        read -r -p "  ${PK}?${Z} Install herdr-bin and its desktop entry? ${D}[y/N]${Z} " herdr_ans
        case "$herdr_ans" in
            y|Y|yes|YES) want_herdr_pkg=1; want_herdr_desktop=1 ;;
            *) info "skipped herdr (opt in anytime with: ./install.sh --herdr install)" ;;
        esac
    else
        info "herdr not installed (opt in anytime with: ./install.sh --herdr install)"
    fi

    if [ "$want_herdr_pkg" = 1 ]; then
        if [ "$NODEPS" = 1 ]; then
            warn "skipped herdr-bin package install (--no-deps)"
        else
            aur_helper=""
            have yay && aur_helper=yay
            [ -z "$aur_helper" ] && have paru && aur_helper=paru
            if [ -n "$aur_helper" ]; then
                HF_AUR=(-S --needed); [ "$YES" = 1 ] && HF_AUR+=(--noconfirm)
                if ! run "$aur_helper" "${HF_AUR[@]}" herdr-bin; then
                    warn "could not install herdr-bin via $aur_helper"
                fi
            else
                warn "no AUR helper (yay/paru) found; install herdr-bin manually from the AUR"
            fi
        fi
    fi

    if [ "$want_herdr_desktop" = 1 ] && [ -f "$HERDR_ASSETS/herdr.desktop" ]; then
        HF_CFG="$CFG/hyprflow/config.toml"
        if [ "$DRY" = 1 ]; then
            info "would install herdr.desktop -> $USER_DATA_DIR/applications/herdr.desktop"
            info "would install herdr-gui -> $HOME/.local/bin/herdr-gui"
            info "would ensure [apps.herdr] binary = \"herdr-gui\" in $HF_CFG"
            info "would install herdr icons -> $USER_DATA_DIR/icons/hicolor/{scalable,256x256}/apps/"
        else
            install -Dm644 "$HERDR_ASSETS/herdr.desktop" "$USER_DATA_DIR/applications/herdr.desktop" \
                && ok "installed $USER_DATA_DIR/applications/herdr.desktop" \
                || warn "could not install herdr.desktop"
            if [ -f "$HERDR_ASSETS/herdr-gui" ]; then
                install -Dm755 "$HERDR_ASSETS/herdr-gui" "$HOME/.local/bin/herdr-gui" \
                    && ok "installed $HOME/.local/bin/herdr-gui" \
                    || warn "could not install herdr-gui"
            fi
            if ! grep -qsE '^[[:space:]]*\[apps\.herdr\]' "$HF_CFG" 2>/dev/null; then
                mkdir -p "$(dirname "$HF_CFG")"
                if [ -s "$HF_CFG" ]; then
                    printf '\n[apps.herdr]\nbinary = "herdr-gui"\n' >> "$HF_CFG"
                else
                    printf '[apps.herdr]\nbinary = "herdr-gui"\n' > "$HF_CFG"
                fi
                ok "configured [apps.herdr] -> herdr-gui in $HF_CFG"
            fi
            if [ -f "$HERDR_ASSETS/icons/herdr.svg" ]; then
                install -Dm644 "$HERDR_ASSETS/icons/herdr.svg" "$USER_DATA_DIR/icons/hicolor/scalable/apps/herdr.svg" || true
            fi
            if [ -f "$HERDR_ASSETS/icons/herdr.png" ]; then
                install -Dm644 "$HERDR_ASSETS/icons/herdr.png" "$USER_DATA_DIR/icons/hicolor/256x256/apps/herdr.png" || true
            fi
            have gtk-update-icon-cache && gtk-update-icon-cache -f -t "$USER_DATA_DIR/icons/hicolor" >/dev/null 2>&1 || true
            have update-desktop-database && update-desktop-database "$USER_DATA_DIR/applications" >/dev/null 2>&1 || true
        fi
    fi
fi

# ------------------------------------------------------------------ optional yt-dlp for EOX
step "EOX audio streaming (yt-dlp, optional)"
YTDLP_INSTALLER="$HERE/sekaipop/scripts/system/install-ytdlp.sh"
if [ "$YTDLP" = skip ]; then
    info "skipped (--ytdlp skip)"
elif [ ! -f "$YTDLP_INSTALLER" ]; then
    warn "install-ytdlp.sh is missing; skipped yt-dlp opt-in"
else
    want_ytdlp=0
    if [ "$YTDLP" = install ]; then
        want_ytdlp=1
    elif [ "$YES" = 0 ] && [ "$DRY" = 0 ] && [ -t 0 ]; then
        info "Opt in to yt-dlp streaming in EOX (+ADD -> +URL for YouTube, SoundCloud, Bandcamp, etc.)."
        info "Downloads the latest standalone yt-dlp binary from GitHub into ~/.local/bin/yt-dlp."
        read -r -p "  ${PK}?${Z} Enable yt-dlp streaming in EOX and install yt-dlp? ${D}[y/N]${Z} " ytdlp_ans
        case "$ytdlp_ans" in
            y|Y|yes|YES) want_ytdlp=1 ;;
            *) info "skipped yt-dlp (opt in anytime in Edit Desktop -> EOX or ./install.sh --ytdlp install)" ;;
        esac
    else
        info "yt-dlp streaming is opt-in (enable anytime in Edit Desktop -> EOX or ./install.sh --ytdlp install)"
    fi

    if [ "$want_ytdlp" = 1 ]; then
        YT_FLAGS=()
        [ "$DRY" = 1 ] && YT_FLAGS+=(--dry-run)
        if bash "$YTDLP_INSTALLER" "${YT_FLAGS[@]}"; then
            SETTINGS_JSON="$CFG/sekaipop/settings.json"
            if [ "$DRY" = 1 ]; then
                info "would enable \"eox.ytdlpEnabled\": true in $SETTINGS_JSON"
            elif have python3; then
                mkdir -p "$(dirname "$SETTINGS_JSON")"
                python3 - "$SETTINGS_JSON" <<'PY' \
                    && ok "enabled eox.ytdlpEnabled in $SETTINGS_JSON" \
                    || warn "could not update $SETTINGS_JSON"
import json, os, sys
path = sys.argv[1]
data = {}
if os.path.exists(path):
    try:
        with open(path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                data = loaded
    except Exception:
        pass
data["eox.ytdlpEnabled"] = True
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.replace(tmp, path)
PY
            else
                warn "python3 not found; enable YT-DLP in Edit Desktop -> EOX after login"
            fi
        else
            warn "could not install yt-dlp from GitHub Releases (re-run later with: bash \"$YTDLP_INSTALLER\")"
        fi
    fi
fi

# ------------------------------------------------------------------ 2. the rice
step "2. The rice -> $QS_DEST"
if [ -d "$QS_DEST" ] && [ "$(realpath "$QS_DEST")" = "$RICE" ]; then
    ok "the rice is already in place (installing from the same folder)"
elif [ -d "$QS_DEST" ] && diff -rq --exclude=tests --exclude=.git --exclude=.source "$RICE" "$QS_DEST" >/dev/null 2>&1; then
    ok "the installed copy is already identical to this one"
else
    if [ -e "$QS_DEST" ]; then
        info "an existing copy is there: it is kept as $QS_DEST.bak-$TS"
        ask "Replace it with version $VERSION?" || { echo "Stopped by you."; exit 0; }
        run mv "$QS_DEST" "$QS_DEST.bak-$TS" || fail "could not back up the old rice"
    fi
    run mkdir -p "$(dirname "$QS_DEST")"
    run cp -a "$RICE" "$QS_DEST" && REPLACED=1 || fail "could not copy the rice"
    if [ "$DRY" != 1 ] && [ -d "$HERE/assets" ] && [ -d "$QS_DEST/assets/images" ]; then
        for jpg in "$HERE/assets"/*.jpg; do
            [ -f "$jpg" ] && cp -a "$jpg" "$QS_DEST/assets/images/" 2>/dev/null || true
        done
    fi
    run rm -rf "$QS_DEST/.git"
    [ "$WITH_TESTS" = 1 ] || run rm -rf "$QS_DEST/tests"
    [ "$DRY" = 1 ] || ok "copied (tests folder $([ "$WITH_TESTS" = 1 ] && echo kept || echo left out))"
fi

# Remember which commit these files came from, so About / Update -> "Update now" can tell what is newer.
# (Only when installing from a git checkout, which is what get.sh does; a zip has no commit to record.)
if [ "$DRY" != 1 ] && [ -d "$HERE/.git" ] && have git && [ -d "$QS_DEST" ] && [ "$(realpath "$QS_DEST")" != "$RICE" ]; then
    {
        echo "commit=$(git -c safe.directory="$HERE" -C "$HERE" rev-parse HEAD)"
        echo "repo=$(git -c safe.directory="$HERE" -C "$HERE" config --get remote.origin.url)"
        echo "ref=$(git -c safe.directory="$HERE" -C "$HERE" rev-parse --abbrev-ref HEAD)"
    } > "$QS_DEST/.source" 2>/dev/null || true
fi

# shaders: .qsb files are built with Qt 6.12 and older Qt cannot read them
QTV=$(pacman -Q qt6-base 2>/dev/null | awk '{print $2}' | grep -oE '^[0-9]+\.[0-9]+')
if [ -n "$QTV" ] && ! ver_ge "$QTV" 6.12; then
    info "Qt $QTV is older than 6.12: rebuilding the shaders once"
    if [ -f "$QS_DEST/shaders/compile-shaders.sh" ]; then
        run bash "$QS_DEST/shaders/compile-shaders.sh" || fail "shader build failed (needs qt6-shadertools)"
    fi
elif [ -n "$QTV" ]; then
    ok "Qt $QTV: the shipped shaders work as they are"
fi

# ------------------------------------------------------------------ optional Kitty colours
step "Kitty colours"
KITTY_THEME="$RICE/scripts/theming/app-theme.sh"
if [ ! -f "$RICE/scripts/theming/kitty-theme.py" ]; then
    if [ "$KITTY" = enable ]; then
        fail "This rice does not include the Kitty configuration checker."
    else
        warn "This rice does not include the Kitty configuration checker."
    fi
else
    # Detect the choice before asking. Only enable requests the helper's audit;
    # unrelated errors must not prevent the prompt or a routine reinstall.
    kitty_status=$(sh "$KITTY_THEME" status kitty) || kitty_status=conflict
    if [ "$KITTY" = auto ] && [ "$FIRST_INSTALL" = 1 ] && [ "$kitty_status" = off ] &&
        [ "$YES" = 0 ] && [ "$DRY" = 0 ] && [ -t 0 ]; then
        read -r -p "  Enable SekaiPop's dynamic Kitty colours? [y/N] " answer
        case "$answer" in y|Y|yes|YES) KITTY=enable ;; esac
    fi
    if [ "$KITTY" = enable ]; then
        KITTY_FLAGS=()
        [ "$DRY" = 1 ] && KITTY_FLAGS+=(--dry-run)
        if sh "$KITTY_THEME" enable kitty "${KITTY_FLAGS[@]}"; then
            if [ "$DRY" = 0 ]; then
                ok "Kitty hook is ready; palette sync is not yet confirmed."
                info "Start or restart SekaiPop with the same KITTY_CONFIG_DIRECTORY to supply the palette."
            fi
        else
            fail "Kitty colour sync could not be enabled (see above)"
        fi
    else
        info "Keeping the current Kitty colour choice."
        case "$kitty_status" in
            off|missing|on) ;;
            pending) info "Kitty integration is waiting for the current palette; start or restart SekaiPop." ;;
            blocked|conflict)
                warn "Kitty integration needs review; no Kitty configuration was changed."
                info "Inspect it with: sh \"$KITTY_THEME\" check kitty"
                ;;
            *) warn "Could not determine Kitty integration status; no Kitty configuration was changed." ;;
        esac
    fi
fi

# Seed the Cyberpunk Rofi theme if rofi is present (AppThemeService keeps its palette live).
ROFI_THEME_SRC="$QS_DEST/scripts/theming/rofi-cyberpunk.rasi"
[ -f "$ROFI_THEME_SRC" ] || ROFI_THEME_SRC="$HERE/sekaipop/scripts/theming/rofi-cyberpunk.rasi"
if have rofi && [ -f "$ROFI_THEME_SRC" ]; then
    ROFI_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rofi"
    if [ "$DRY" = 1 ]; then
        info "would copy Cyberpunk Rofi theme to $ROFI_DIR/sekaipop-cyberpunk.rasi"
    else
        mkdir -p "$ROFI_DIR"
        cp "$ROFI_THEME_SRC" "$ROFI_DIR/sekaipop-cyberpunk.rasi" 2>/dev/null || true
    fi
fi

# Seed the default EasyEffects output preset ('deckards-deck.json') and EQ state
# (eq_enabled=false) without starting EasyEffects, so toggling Equalizer ON in
# Settings > Hyprland > Sound works out of the box while defaulting to OFF.
EQ_SCRIPT="$QS_DEST/scripts/eq/equalizer.sh"
[ -f "$EQ_SCRIPT" ] || EQ_SCRIPT="$HERE/sekaipop/scripts/eq/equalizer.sh"
EQ_STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/sekaipop/eq"
if [ -f "$EQ_SCRIPT" ]; then
    if [ "$DRY" = 1 ]; then
        info "would seed default EasyEffects preset 'deckards-deck' in ${XDG_DATA_HOME:-$HOME/.local/share}/easyeffects/output (EQ defaults to Off; EasyEffects not started)"
    else
        if bash "$EQ_SCRIPT" "$EQ_STATE_DIR" init_default; then
            ok "seeded default EasyEffects preset 'deckards-deck' (EQ defaults to Off; enable in Settings > Hyprland > Sound)"
        else
            warn "could not seed default EasyEffects preset (run Settings > Hyprland > Sound to create one)"
        fi
    fi
fi

# monitors.lua is made for THIS machine, never shipped: a file written for someone else's screens
# (a disabled laptop panel, an output that does not exist here) is what gives a black screen.
# Reads the connected outputs from the kernel (works on a TTY and inside Hyprland), writes one rule
# per output in the same layout nwg-displays uses, so the shell's Settings > Displays can edit it.
# Resolution is the panel's preferred one. The kernel's mode list has no refresh rates, and a rule
# with only WIDTHxHEIGHT can leave a 144 Hz screen on 60 Hz, so when Hyprland is already running
# (best_mode below) the highest refresh rate it offers at that resolution is written too.
# Nothing is disabled and nothing is placed by hand (position = "auto").
best_mode() { # best_mode <output> <WxH>  ->  prints WxH@Hz (highest Hz offered at that size), or nothing
    command -v hyprctl >/dev/null 2>&1 || return 1
    hyprctl monitors all 2>/dev/null | awk -v out="$1" -v res="$2" '
        /^Monitor /   { cur = $2 }
        /availableModes:/ && cur == out {
            for (i = 2; i <= NF; i++) {
                split($i, a, "@")
                if (a[1] == res) { hz = a[2]; sub(/Hz$/, "", hz); if (hz + 0 > best) { best = hz + 0; bs = hz } }
            }
        }
        END { if (bs != "") printf "%s@%s", res, bs }'
}

gen_monitors_lua() { # gen_monitors_lua <file>
    local out=$1 dir=${SEKAIPOP_DRM_DIR:-/sys/class/drm} d n st m b names=()
    for d in "$dir"/card*-*; do
        [ -e "$d/status" ] || continue
        st=$(cat "$d/status" 2>/dev/null)
        [ "$st" = connected ] || continue
        n=${d##*/}; n=${n#card*-}
        names+=("$n")
    done
    {
        printf '%s\n' '-- Made by the sekaipop installer for the screens found at install time.'
        printf '%s\n' "-- Change it in the shell's Settings > Hyprland > Displays, or with nwg-displays."
        printf '%s\n' '-- Outputs that are not listed here are set up by Hyprland itself (preferred mode, auto position).'
        if [ "${#names[@]}" -eq 0 ]; then
            printf '%s\n' '-- No connected output was found while installing, so there are no rules: Hyprland uses its defaults.'
        else
            while IFS= read -r n; do
                [ -n "$n" ] || continue
                set -- "$dir"/card*-"$n"/modes
                m=$(head -n1 "$1" 2>/dev/null | sed 's/[^0-9x].*//')
                b=$(best_mode "$n" "$m") && [ -n "$b" ] && m=$b
                printf '\nhl.monitor({\n    output = "%s",\n    mode = "%s",\n    position = "auto",\n    scale = 1,\n    vrr = 0\n})\n' \
                    "$n" "${m:-preferred}"
            done < <(printf '%s\n' "${names[@]}" | sort -u)
        fi
    } > "$out"
}

# ------------------------------------------------------------------ 3. Hyprland
step "3. Hyprland"
# Your own config is saved under a time-stamped name (and kept for good: --restore uses it).
# Re-running the installer on a config that is already ours only keeps one rolling "previous" copy,
# so it can never push your original out of reach.
OURS=0; grep -qsE 'SekaiPop( \(pjsekai\))?: Hyprland configuration' "$HYPR_DEST/hyprland.lua" 2>/dev/null && OURS=1
if [ "$OURS" = 1 ]; then BACKUP_TO="$CFG/hypr.sekaipop-previous"; else BACKUP_TO="$CFG/hypr.sekaipop-backup-$TS"; fi
case "$HYPR" in
  skip) info "left alone (--hypr skip). Start the shell yourself with:  qs -c sekaipop" ;;
  merge)
    if [ "$NODEPS" = 1 ]; then
        info "your config was kept. No session file was written because of --no-deps; add it with:"
        info "  ./install-deps.sh --no-update --core-only"
    else
        info "your config was kept; install-deps.sh added sekaipop_session.* to it (see above)"
    fi ;;
  full)
    if [ "$DRY" = 1 ]; then
        info "would build the new config from $SRC_HYPR"
        [ -e "$HYPR_DEST" ] && info "would move $HYPR_DEST to $BACKUP_TO"
        info "would keep your monitors.lua, workspaces.lua, sekaipop_overrides.lua and custom/ folder"
        [ -f "$HYPR_DEST/monitors.lua" ] || info "would make a monitors.lua for the screens connected to this machine"
    else
        mkdir -p "$CFG"
        NEW=$(mktemp -d "$CFG/.hypr-sekaipop-new.XXXXXX") || { fail "could not create a temporary folder in $CFG"; NEW=""; }
        if [ -n "$NEW" ]; then
            cp -a "$SRC_HYPR/." "$NEW/"
            for f in monitors.lua workspaces.lua sekaipop_overrides.lua; do
                [ -f "$HYPR_DEST/$f" ] && cp -a "$HYPR_DEST/$f" "$NEW/$f"
            done
            if [ -d "$HYPR_DEST/custom" ]; then mkdir -p "$NEW/custom"; cp -a "$HYPR_DEST/custom/." "$NEW/custom/"; fi
            if [ ! -f "$NEW/monitors.lua" ]; then
                if gen_monitors_lua "$NEW/monitors.lua"; then
                    ok "monitors.lua made for the screens connected now: $(grep -o 'output = "[^"]*"' "$NEW/monitors.lua" | cut -d'"' -f2 | paste -sd' ' -)"
                else
                    rm -f "$NEW/monitors.lua"; warn "could not make monitors.lua: Hyprland will use its defaults"
                fi
            fi
            find "$NEW" -name '*.sh' -exec chmod +x {} +
            if [ -e "$HYPR_DEST" ]; then
                [ "$OURS" = 1 ] && rm -rf "$BACKUP_TO"      # only one rolling copy of a previous sekaipop config
                mv "$HYPR_DEST" "$BACKUP_TO" || fail "could not back up $HYPR_DEST"
                info "old config kept as $BACKUP_TO"
            fi
            if mv "$NEW" "$HYPR_DEST"; then
                ok "installed $HYPR_DEST ${D}(put your own changes in $HYPR_DEST/custom/)${Z}"
                # hypridle.conf takes its idle times from the shell's own file (Settings > General >
                # Idle & sleep). Make it with the out-of-the-box times if there is none yet, and
                # restart hypridle, which reads its config only when it starts.
                IDLE_SH="$HERE/sekaipop/scripts/system/idle-config.sh"
                if [ ! -f "$CFG/sekaipop/idle.conf" ]; then
                    XDG_CONFIG_HOME="$CFG" sh "$IDLE_SH" write 300 600 900 suspend >/dev/null || warn "could not write $CFG/sekaipop/idle.conf"
                else
                    XDG_CONFIG_HOME="$CFG" sh "$IDLE_SH" restart || warn "could not restart hypridle: log in again for the idle times"
                fi
            else
                fail "could not move the new config into place"
                [ -e "$BACKUP_TO" ] && [ ! -e "$HYPR_DEST" ] && mv "$BACKUP_TO" "$HYPR_DEST"
            fi
        fi
    fi
    ;;
esac

# Optional NVIDIA Hyprland workaround (opt-in): upstream aquamarine 0.16.x can
# SIGSEGV in CDRMAtomicRequest::restateConnectors on NVIDIA multi-monitor suspend
# + VT switches, especially when another desktop session (e.g. GNOME) has HDR on.
has_nvidia=0
for v in /sys/class/drm/card*/device/vendor; do
    [ -r "$v" ] || continue
    if [ "$(cat "$v" 2>/dev/null)" = "0x10de" ]; then
        has_nvidia=1
        break
    fi
done
if [ "$has_nvidia" = 1 ] || [ "$NV_NO_ATOMIC" = enable ] || [ "$NV_NO_ATOMIC" = disable ]; then
    step "NVIDIA Hyprland workaround (optional)"
    NV_ENV_DIR="$CFG/environment.d"
    NV_ENV_FILE="$NV_ENV_DIR/90-deckardsdeck-nvidia.conf"
    nv_enabled=0
    [ -f "$NV_ENV_FILE" ] && grep -q '^AQ_NO_ATOMIC=1$' "$NV_ENV_FILE" 2>/dev/null && nv_enabled=1

    if [ "$NV_NO_ATOMIC" = auto ] && [ "$nv_enabled" = 1 ]; then
        ok "$NV_ENV_FILE already sets AQ_NO_ATOMIC=1 (legacy KMS active; disable with --nvidia-no-atomic disable)"
    else
        if [ "$NV_NO_ATOMIC" = auto ]; then
            info "${B}Problem:${Z} upstream aquamarine 0.16.x can crash Hyprland (restarting in safe-mode lock)"
            info "  on NVIDIA multi-monitor setups when returning from suspend + GDM/another user—especially"
            info "  if another session (such as GNOME) has HDR enabled (forcing full CRTC modesets)."
            info "${B}Without AQ_NO_ATOMIC=1 (default — atomic KMS):${Z}"
            info "  - HDR off in other sessions: simultaneous multi-monitor flips + VRR/HDR/direct scanout."
            info "  - HDR on in other sessions:  returning to Hyprland after suspend may crash Hyprland."
            info "${B}With AQ_NO_ATOMIC=1 enabled${Z} (${D}$NV_ENV_FILE${Z}):"
            info "  - HDR on in other sessions:  prevents the aquamarine atomic-commit crash on wake/switch."
            info "  - Trade-off (HDR on or off): legacy sequential KMS (slower panels like QD-OLED may briefly"
            info "    flash a stale greeter frame on VT switch) and atomic-only Hyprland features (VRR, HDR,"
            info "    direct scanout) are disabled. GNOME/Mutter ignores AQ_*."
            if [ "$YES" = 0 ] && [ "$DRY" = 0 ] && [ -t 0 ]; then
                read -r -p "  ${PK}?${Z} Enable AQ_NO_ATOMIC=1 workaround for NVIDIA Hyprland? ${D}[y/N]${Z} " nv_ans
                case "$nv_ans" in y|Y|yes|YES) NV_NO_ATOMIC=enable ;; *) NV_NO_ATOMIC=keep ;; esac
            else
                NV_NO_ATOMIC=keep
            fi
        fi

        case "$NV_NO_ATOMIC" in
            enable)
                if [ "$DRY" = 1 ]; then
                    info "would write $NV_ENV_FILE (AQ_NO_ATOMIC=1 for NVIDIA Hyprland)"
                else
                    mkdir -p "$NV_ENV_DIR" && cat > "$NV_ENV_FILE" <<'EOF'
# Deckard's Deck optional NVIDIA workaround for upstream aquamarine 0.16.x SIGSEGV
# in CDRMAtomicRequest::restateConnectors on multi-monitor suspend / VT switch
# (especially when another session such as GNOME has HDR enabled).
# Remove this file (or run ./install.sh --nvidia-no-atomic disable) to restore atomic KMS.
AQ_NO_ATOMIC=1
EOF
                    if [ $? -eq 0 ]; then
                        ok "wrote $NV_ENV_FILE (AQ_NO_ATOMIC=1; takes effect on next login)"
                    else
                        warn "could not write $NV_ENV_FILE"
                    fi
                fi
                ;;
            disable)
                if [ "$DRY" = 1 ]; then
                    [ -f "$NV_ENV_FILE" ] && info "would remove $NV_ENV_FILE" || info "$NV_ENV_FILE is already absent"
                elif [ -f "$NV_ENV_FILE" ]; then
                    rm -f "$NV_ENV_FILE" && ok "removed $NV_ENV_FILE (atomic KMS restored on next login)" || warn "could not remove $NV_ENV_FILE"
                else
                    ok "$NV_ENV_FILE is already absent (using default atomic KMS)"
                fi
                ;;
            keep)
                info "Keeping default atomic KMS for Hyprland (opt in anytime with --nvidia-no-atomic enable)."
                ;;
        esac
    fi
fi

# login session
if [ -f /usr/share/wayland-sessions/hyprland.desktop ]; then
    ok "login session 'Hyprland' is installed (pick it, not the 'uwsm' one, in your login screen)"
else
    warn "no Hyprland session file found in /usr/share/wayland-sessions: is the hyprland package installed?"
fi

# ------------------------------------------------------------------ done
step "Done"
if [ "${#FAILED[@]}" -gt 0 ]; then
    printf '  %s%d problem(s):%s\n' "$R" "${#FAILED[@]}" "$Z"
    for m in "${FAILED[@]}"; do printf '    %s%s%s %s\n' "$R" "$G_BAD" "$Z" "$m"; done
fi
if [ "$DRY" = 0 ] && [ -f "$HERE/check-deps.sh" ]; then
    printf '\n'; SEKAIPOP_DIR="$QS_DEST" bash "$HERE/check-deps.sh" --core
fi

# A shell that is already running keeps the old files: the folder it watches was moved
# aside, and a reload inside the same process can fail on Qt state left from them
# ("FaceKey is not a type", issue #79). So it is restarted, as a new process.
# Skip mode leaves the restart to the user because startup can write Hyprland overrides.
shell_running() { have qs && ! qs list -p "$QS_DEST" 2>/dev/null | grep -q "No running instances"; }
restart_shell() {
    setsid -f sh "$QS_DEST/scripts/system/restart-shell.sh" "$QS_DEST" >/dev/null 2>&1 && ok "shell restarted on the new files"
}
if [ "$DRY" = 0 ] && [ "$HYPR" = full ] && hypr_running; then
    printf '\n'
    if ask "You are inside Hyprland now. Reload it and start the shell right away?"; then
        hyprctl reload >/dev/null 2>&1
        if [ "$REPLACED" = 1 ] && shell_running; then
            restart_shell
        elif ! pgrep -u "$(id -u)" -x qs >/dev/null && ! pgrep -u "$(id -u)" -x quickshell >/dev/null; then
            (
                unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_BIN_PATH HERDR_STARTUP_CWD TERM_PROGRAM TERM_PROGRAM_VERSION TMUX TMUX_PANE STY
                setsid -f qs -c sekaipop >/dev/null 2>&1
            ) && ok "shell started"
        fi
        if have hypridle && ! pgrep -u "$(id -u)" -x hypridle >/dev/null 2>&1; then
            setsid -f hypridle >/dev/null 2>&1 </dev/null
        fi
    fi
elif [ "$DRY" = 0 ] && [ "$HYPR" = skip ] && [ "$REPLACED" = 1 ]; then
    warn "Restart SekaiPop to load the installed shell if it is already running."
elif [ "$DRY" = 0 ] && [ "$HYPR" != skip ] && [ "$REPLACED" = 1 ] && shell_running; then
    printf '\n'
    ask "The shell is running on the old files. Restart it now?" && restart_shell
fi
if [ "${#FAILED[@]}" -eq 0 ]; then
    [ "$DRY" = 1 ] && result ok "Dry run finished, nothing was changed" || result ok "Deckard's Deck is installed"
else
    result bad "Finished with ${#FAILED[@]} problem(s), see above"
fi
printf '\n  %sNext%s\n' "$B" "$Z"
nx "If you did not reload above: log out and back in (pick the plain Hyprland session)."
printf '      %sThe shell starts by itself. By hand:%s  %sqs -c sekaipop%s\n' "$D" "$Z" "$B" "$Z"
nx "Keybinds: ${B}Super + /${Z} opens the cheat sheet.  ${B}Super${Z} (tap) = apps.  ${B}Super + I${Z} = settings."
nx "Config mistakes are written to ${B}~/.cache/sekaipop/hypr-errors.log${Z} (the rest still loads)."
nx "Undo the Hyprland part:  ${B}./install.sh --restore${Z}"
printf '\n'
[ "${#FAILED[@]}" -eq 0 ]
