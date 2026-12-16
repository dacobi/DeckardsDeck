#!/usr/bin/env bash
# Launches single-instance browsers with `--new-window` (and `--profile-directory=<last_used>`
# for Chromium-family browsers) so normal launches open directly into the previously logged-in
# profile and can open multiple windows of the same user across workspaces without getting
# trapped in Chrome's Profile Picker.
#
# Also supports `--profile-picker` to intentionally open Chrome's native Profile Picker on
# demand (without `--new-window` or `--profile-directory`), and `--auto` to launch the first
# installed browser in Deckard's Deck's default priority order.
#
# Usage:
#   launch-browser.sh [--dry-run] <cmd> [args...]
#   launch-browser.sh [--dry-run] --profile-picker [cmd] [args...]
#   launch-browser.sh [--dry-run] --auto

set -u

DRY_RUN=0
MODE="launch"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --profile-picker)
            MODE="picker"
            shift
            ;;
        --auto)
            MODE="auto"
            shift
            ;;
        --)
            shift
            break
            ;;
        *)
            break
            ;;
    esac
done

CFG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

chromium_config_dir() {
    case "$(basename "$1" | tr '[:upper:]' '[:lower:]')" in
        google-chrome|google-chrome-stable) echo "$CFG_HOME/google-chrome" ;;
        google-chrome-beta)                 echo "$CFG_HOME/google-chrome-beta" ;;
        google-chrome-unstable)             echo "$CFG_HOME/google-chrome-unstable" ;;
        chromium|chromium-browser|ungoogled-chromium) echo "$CFG_HOME/chromium" ;;
        brave|brave-browser|brave-browser-stable)     echo "$CFG_HOME/BraveSoftware/Brave-Browser" ;;
        microsoft-edge|microsoft-edge-stable)         echo "$CFG_HOME/microsoft-edge" ;;
        microsoft-edge-beta)                echo "$CFG_HOME/microsoft-edge-beta" ;;
        microsoft-edge-dev)                 echo "$CFG_HOME/microsoft-edge-dev" ;;
        vivaldi|vivaldi-stable)             echo "$CFG_HOME/vivaldi" ;;
        vivaldi-snapshot)                   echo "$CFG_HOME/vivaldi-snapshot" ;;
        opera)                              echo "$CFG_HOME/opera" ;;
        opera-beta)                         echo "$CFG_HOME/opera-beta" ;;
        opera-developer)                    echo "$CFG_HOME/opera-developer" ;;
        thorium-browser)                    echo "$CFG_HOME/thorium" ;;
        *)                                  echo "" ;;
    esac
}

browser_family() {
    case "$(basename "$1" | tr '[:upper:]' '[:lower:]')" in
        google-chrome|google-chrome-stable|google-chrome-beta|google-chrome-unstable|\
        chromium|chromium-browser|ungoogled-chromium|\
        brave|brave-browser|brave-browser-stable|\
        microsoft-edge|microsoft-edge-stable|microsoft-edge-beta|microsoft-edge-dev|\
        vivaldi|vivaldi-stable|vivaldi-snapshot|\
        opera|opera-beta|opera-developer|thorium-browser)
            echo "chromium"
            ;;
        firefox|firefox-esr|firefox-developer-edition|firefox-nightly|\
        zen-browser|zen|librewolf|waterfox|floorp)
            echo "gecko"
            ;;
        *)
            echo ""
            ;;
    esac
}

read_last_used_profile() {
    local state_file="$1/Local State"
    [ -f "$state_file" ] || return 0
    python3 - "$state_file" 2>/dev/null <<'PY'
import json, sys

try:
    with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
        data = json.load(f)
except Exception:
    sys.exit(0)

prof = data.get("profile")
if not isinstance(prof, dict):
    sys.exit(0)

info = prof.get("info_cache")
valid = set(info.keys()) if isinstance(info, dict) and info else None

last_used = prof.get("last_used")
if isinstance(last_used, str) and last_used.strip():
    if valid is None or last_used in valid:
        print(last_used)
        sys.exit(0)

last_active = prof.get("last_active_profiles")
if isinstance(last_active, list):
    for item in last_active:
        if isinstance(item, str) and item.strip() and (valid is None or item in valid):
            print(item)
            sys.exit(0)

if valid:
    if "Default" in valid:
        print("Default")
    else:
        print(sorted(valid)[0])
PY
}

emit_or_exec() {
    if [ "$DRY_RUN" = "1" ]; then
        python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$@"
        exit 0
    fi
    exec "$@"
}

first_installed() {
    local cand
    for cand in "$@"; do
        if command -v "$cand" >/dev/null 2>&1; then
            echo "$cand"
            return 0
        fi
    done
    return 1
}

if [ "$MODE" = "auto" ]; then
    auto_bin="$(first_installed \
        google-chrome-stable google-chrome zen-browser firefox brave brave-browser \
        chromium chromium-browser microsoft-edge-stable vivaldi-stable opera librewolf || true)"
    [ -n "$auto_bin" ] || exit 1
    set -- "$auto_bin" "$@"
    MODE="launch"
fi

if [ "$MODE" = "picker" ]; then
    picker_cmd=""
    if [ "$#" -gt 0 ] && [ "$(browser_family "$1")" = "chromium" ]; then
        picker_cmd="$1"
        shift
    else
        picker_cmd="$(first_installed \
            google-chrome-stable google-chrome chromium chromium-browser \
            brave brave-browser microsoft-edge-stable vivaldi-stable || true)"
        [ -n "$picker_cmd" ] || exit 1
        # Drop non-chromium first arg if one was passed (e.g. default browser is firefox).
        if [ "$#" -gt 0 ] && [ "$(browser_family "$1")" != "" ]; then
            shift
        fi
    fi

    cleaned=("$picker_cmd")
    skip_next=0
    for arg in "$@"; do
        if [ "$skip_next" = "1" ]; then
            skip_next=0
            continue
        fi
        case "$arg" in
            --new-window|--profile-directory=*)
                continue
                ;;
            --profile-directory)
                skip_next=1
                continue
                ;;
            *)
                cleaned+=("$arg")
                ;;
        esac
    done
    emit_or_exec "${cleaned[@]}"
fi

[ "$#" -gt 0 ] || { echo "usage: $0 [--dry-run] [--auto | --profile-picker | <cmd> [args...]]" >&2; exit 2; }

CMD="$1"
shift
ARGS=("$@")
FAMILY="$(browser_family "$CMD")"

if [ "$FAMILY" = "chromium" ]; then
    passthrough=0
    has_new_window=0
    has_profile_dir=0
    for arg in "${ARGS[@]}"; do
        case "$arg" in
            --incognito|--guest|--temp-profile|--app|--app=*|--app-id|--app-id=*|--user-data-dir|--user-data-dir=*)
                passthrough=1
                ;;
            --new-window)
                has_new_window=1
                ;;
            --profile-directory|--profile-directory=*)
                has_profile_dir=1
                ;;
        esac
    done

    if [ "$passthrough" = "1" ]; then
        emit_or_exec "$CMD" "${ARGS[@]}"
    fi

    EXTRA=()
    if [ "$has_new_window" = "0" ]; then
        EXTRA+=("--new-window")
    fi
    if [ "$has_profile_dir" = "0" ]; then
        cfg_dir="$(chromium_config_dir "$CMD")"
        if [ -n "$cfg_dir" ]; then
            profile_dir="$(read_last_used_profile "$cfg_dir")"
            if [ -n "$profile_dir" ]; then
                EXTRA+=("--profile-directory=$profile_dir")
            fi
        fi
    fi
    emit_or_exec "$CMD" "${EXTRA[@]}" "${ARGS[@]}"
fi

if [ "$FAMILY" = "gecko" ]; then
    has_window_flag=0
    for arg in "${ARGS[@]}"; do
        case "$arg" in
            --new-window|-new-window|--private-window|-private-window|-P|--ProfileManager|-ProfileManager)
                has_window_flag=1
                ;;
        esac
    done
    if [ "$has_window_flag" = "1" ]; then
        emit_or_exec "$CMD" "${ARGS[@]}"
    fi
    emit_or_exec "$CMD" "--new-window" "${ARGS[@]}"
fi

emit_or_exec "$CMD" "${ARGS[@]}"
