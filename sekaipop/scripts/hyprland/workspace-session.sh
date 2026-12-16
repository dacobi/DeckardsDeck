#!/usr/bin/env bash
# Saves and restores Hyprland workspaces and full sessions via forked hyprflow.
# Prefers ~/.local/bin/hyprflow (installed by install-hyprflow.sh) over $PATH.
#
# Usage:
#   workspace-session.sh save-workspace         [--label <text>] [ws_id ...]
#   workspace-session.sh restore-workspace      [--label <text>] [ws_id ...]
#   workspace-session.sh auto-restore-workspace [--label <text>] [ws_id ...]
#   workspace-session.sh mark-seen              [ws_id ...]
#   workspace-session.sh list-seen
#   workspace-session.sh save-session           [name]
#   workspace-session.sh restore-session        [name]
#
# Environment overrides (used by automated tests):
#   HYPRFLOW_BIN          explicit path to hyprflow binary
#   HYPRFLOW_SESSIONS_DIR explicit path to hyprflow sessions directory
#   HYPRCTL_BIN           explicit path to hyprctl binary
#   NOTIFY_BIN            explicit path to notify-send binary
#   SEKAIPOP_SEEN_FILE    explicit path to per-session seen-workspaces file

set -u

ACTION="${1:-}"
[ -n "$ACTION" ] || { echo "usage: $0 save-workspace|restore-workspace|auto-restore-workspace|mark-seen|list-seen|save-session|restore-session [...]" >&2; exit 2; }
shift

HYPRCTL="${HYPRCTL_BIN:-hyprctl}"
NOTIFY="${NOTIFY_BIN:-notify-send}"
SESSIONS_DIR="${HYPRFLOW_SESSIONS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/hyprflow/sessions}"
SESSION_SIG="${HYPRLAND_INSTANCE_SIGNATURE:-default}"
SEEN_FILE="${SEKAIPOP_SEEN_FILE:-${XDG_RUNTIME_DIR:-/tmp}/sekaipop-ws-recreated-${SESSION_SIG}}"

seen_has() {
    local id=$1
    [ -f "$SEEN_FILE" ] || return 1
    grep -Fxq "$id" "$SEEN_FILE" 2>/dev/null
}

seen_add() {
    local id=$1
    mkdir -p "$(dirname "$SEEN_FILE")" >/dev/null 2>&1 || true
    if ! seen_has "$id"; then
        printf '%s\n' "$id" >> "$SEEN_FILE"
    fi
}

case "$ACTION" in
    list-seen)
        [ -f "$SEEN_FILE" ] && cat "$SEEN_FILE"
        exit 0
        ;;
    mark-seen)
        for id in "$@"; do
            case "$id" in
                ''|*[!0-9-]*) ;;
                *) seen_add "$id" ;;
            esac
        done
        exit 0
        ;;
esac

# Ensure ~/.local/bin is on PATH so hyprflow finds user-local wrappers like herdr-gui.
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH"; export PATH ;;
esac

notify() {
    local icon=$1 title=$2 body=${3:-}
    if command -v "$NOTIFY" >/dev/null 2>&1; then
        "$NOTIFY" -a "Deckard's Deck" -r 94831 -t 2800 -i "$icon" "$title" "$body" >/dev/null 2>&1 || true
    fi
}

find_hyprflow() {
    if [ -n "${HYPRFLOW_BIN:-}" ] && [ -x "$HYPRFLOW_BIN" ]; then
        printf '%s' "$HYPRFLOW_BIN"
        return 0
    fi
    if [ -x "$HOME/.local/bin/hyprflow" ]; then
        printf '%s' "$HOME/.local/bin/hyprflow"
        return 0
    fi
    command -v hyprflow 2>/dev/null || return 1
}

active_workspace_id() {
    local json id=""
    json=$("$HYPRCTL" activeworkspace -j 2>/dev/null || true)
    [ -n "$json" ] || return 1
    if command -v jq >/dev/null 2>&1; then
        id=$(printf '%s' "$json" | jq -r '.id // empty' 2>/dev/null || true)
    elif command -v python3 >/dev/null 2>&1; then
        id=$(printf '%s' "$json" | python3 -c 'import sys, json; d = json.load(sys.stdin); print(d.get("id", ""))' 2>/dev/null || true)
    fi
    case "$id" in
        ''|*[!0-9-]*) return 1 ;;
    esac
    printf '%s' "$id"
}

HYPRFLOW=$(find_hyprflow || true)
if [ -z "$HYPRFLOW" ]; then
    msg="hyprflow not found in ~/.local/bin or PATH. Run install-hyprflow.sh to install it."
    notify "material:error" "hyprflow not installed" "$msg"
    echo "$msg" >&2
    exit 1
fi

require_fork_workspace() {
    if ! "$HYPRFLOW" save --help 2>&1 | grep -q -- '--workspace'; then
        local msg="Found $HYPRFLOW, but it does not support --workspace. Re-run install-hyprflow.sh to install the Deckard's Deck fork."
        notify "material:error" "Forked hyprflow required" "$msg"
        echo "$msg" >&2
        exit 1
    fi
}

parse_ws_args() {
    LABEL=""
    WS_IDS=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --label)
                shift
                LABEL="${1:-}"
                ;;
            *)
                case "$1" in
                    ''|*[!0-9-]*) ;;
                    *) WS_IDS+=("$1") ;;
                esac
                ;;
        esac
        shift
    done
    if [ "${#WS_IDS[@]}" -eq 0 ]; then
        local cur
        if ! cur=$(active_workspace_id); then
            notify "material:error" "Workspace action failed" "Could not read active workspace ID from hyprctl."
            echo "could not read active workspace ID from hyprctl" >&2
            exit 1
        fi
        WS_IDS=("$cur")
    fi
    if [ -z "$LABEL" ]; then
        if [ "${#WS_IDS[@]}" -eq 1 ]; then
            LABEL="Workspace ${WS_IDS[0]}"
        else
            LABEL="Workspaces ${WS_IDS[*]}"
        fi
    fi
}

case "$ACTION" in
    save-workspace)
        require_fork_workspace
        parse_ws_args "$@"
        saved=()
        failed=0
        last_err=""
        for id in "${WS_IDS[@]}"; do
            sname="ws-${id}"
            if out=$("$HYPRFLOW" save -w "$id" --force "$sname" 2>&1); then
                saved+=("$sname")
            else
                failed=$((failed + 1))
                last_err="$out"
            fi
        done
        if [ "$failed" -eq 0 ]; then
            if [ "${#saved[@]}" -eq 1 ]; then
                notify "material:bookmark_added" "$LABEL saved" "Snapshot stored as ${saved[0]}"
            else
                notify "material:bookmark_added" "$LABEL saved" "Saved ${#saved[@]} monitor slices (${saved[*]})"
            fi
            exit 0
        fi
        notify "material:error" "Failed to save $LABEL" "$(printf '%s' "$last_err" | head -c 240)"
        echo "$last_err" >&2
        exit 1
        ;;

    restore-workspace)
        require_fork_workspace
        parse_ws_args "$@"
        restored=()
        missing=0
        failed=0
        last_err=""
        for id in "${WS_IDS[@]}"; do
            sname="ws-${id}"
            if out=$("$HYPRFLOW" restore "$sname" 2>&1); then
                restored+=("$sname")
            else
                case "$out" in
                    *"not found"*|*"No such"*|*"does not exist"*)
                        missing=$((missing + 1))
                        ;;
                    *)
                        failed=$((failed + 1))
                        last_err="$out"
                        ;;
                esac
            fi
        done
        if [ "${#restored[@]}" -gt 0 ] && [ "$failed" -eq 0 ]; then
            if [ "${#restored[@]}" -eq 1 ]; then
                notify "material:history" "$LABEL restored" "Restored ${restored[0]}"
            else
                notify "material:history" "$LABEL restored" "Restored ${#restored[@]} monitor slices (${restored[*]})"
            fi
            exit 0
        elif [ "$failed" -eq 0 ] && [ "$missing" -gt 0 ]; then
            notify "material:info" "No saved snapshot for $LABEL" "Save it first with Save workspace."
            echo "no saved snapshot for $LABEL" >&2
            exit 1
        fi
        notify "material:error" "Failed to restore $LABEL" "$(printf '%s' "$last_err" | head -c 240)"
        echo "$last_err" >&2
        exit 1
        ;;

    auto-restore-workspace)
        parse_ws_args "$@"
        pending=()
        for id in "${WS_IDS[@]}"; do
            if seen_has "$id"; then
                continue
            fi
            seen_add "$id"
            if [ -f "$SESSIONS_DIR/ws-${id}.json" ]; then
                pending+=("$id")
            fi
        done
        if [ "${#pending[@]}" -eq 0 ]; then
            exit 0
        fi
        require_fork_workspace
        restored=()
        failed=0
        last_err=""
        for id in "${pending[@]}"; do
            sname="ws-${id}"
            if out=$("$HYPRFLOW" restore "$sname" 2>&1); then
                restored+=("$sname")
            else
                failed=$((failed + 1))
                last_err="$out"
            fi
        done
        if [ "${#restored[@]}" -gt 0 ] && [ "$failed" -eq 0 ]; then
            if [ "${#restored[@]}" -eq 1 ]; then
                notify "material:history" "$LABEL auto-restored" "Restored ${restored[0]}"
            else
                notify "material:history" "$LABEL auto-restored" "Restored ${#restored[@]} monitor slices (${restored[*]})"
            fi
            exit 0
        fi
        if [ "$failed" -gt 0 ]; then
            notify "material:error" "Failed to auto-restore $LABEL" "$(printf '%s' "$last_err" | head -c 240)"
            echo "$last_err" >&2
            exit 1
        fi
        exit 0
        ;;

    save-session)
        name="${1:-latest}"
        if out=$("$HYPRFLOW" save --force "$name" 2>&1); then
            notify "material:save" "Full session saved" "Saved all workspaces as '$name'"
            exit 0
        fi
        notify "material:error" "Failed to save session" "$(printf '%s' "$out" | head -c 240)"
        echo "$out" >&2
        exit 1
        ;;

    restore-session)
        name="${1:-latest}"
        if out=$("$HYPRFLOW" restore "$name" 2>&1); then
            notify "material:settings_backup_restore" "Full session restored" "Restored session '$name'"
            exit 0
        fi
        case "$out" in
            *"not found"*|*"No such"*|*"does not exist"*)
                notify "material:info" "No saved session '$name'" "Save a full session first."
                ;;
            *)
                notify "material:error" "Failed to restore session" "$(printf '%s' "$out" | head -c 240)"
                ;;
        esac
        echo "$out" >&2
        exit 1
        ;;

    *)
        echo "unknown action: $ACTION (expected save-workspace|restore-workspace|save-session|restore-session)" >&2
        exit 2
        ;;
esac
