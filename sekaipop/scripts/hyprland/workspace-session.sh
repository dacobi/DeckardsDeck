#!/usr/bin/env bash
# Saves and restores Hyprland workspaces and full sessions via forked hyprflow.
# Prefers ~/.local/bin/hyprflow (installed by install-hyprflow.sh) over $PATH.
#
# All workspace actions use monitor-qualified specs so workspaces with the same
# logical number on different monitors (e.g. DP-2:1, DP-3:1, HDMI-A-1:1) are
# stored independently and remapped onto the monitor's current physical ID on
# restore.
#
# Usage:
#   workspace-session.sh save-workspace         [--label <text>] [MONITOR:PHYS[:LOGICAL] ...]
#   workspace-session.sh restore-workspace      [--label <text>] [MONITOR:PHYS[:LOGICAL] ...]
#   workspace-session.sh auto-restore-workspace [--label <text>] [MONITOR:PHYS[:LOGICAL] ...]
#   workspace-session.sh mark-seen              [MONITOR:LOGICAL ...]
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
#   SEKAIPOP_RESTORE_LOCK explicit path to flock file serializing restores

set -u

ACTION="${1:-}"
[ -n "$ACTION" ] || { echo "usage: $0 save-workspace|restore-workspace|auto-restore-workspace|mark-seen|list-seen|save-session|restore-session [...]" >&2; exit 2; }
shift

HYPRCTL="${HYPRCTL_BIN:-hyprctl}"
NOTIFY="${NOTIFY_BIN:-notify-send}"
SESSIONS_DIR="${HYPRFLOW_SESSIONS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/hyprflow/sessions}"
SESSION_SIG="${HYPRLAND_INSTANCE_SIGNATURE:-default}"
SEEN_FILE="${SEKAIPOP_SEEN_FILE:-${XDG_RUNTIME_DIR:-/tmp}/sekaipop-ws-recreated-${SESSION_SIG}}"
RESTORE_LOCK_FILE="${SEKAIPOP_RESTORE_LOCK:-${XDG_RUNTIME_DIR:-/tmp}/sekaipop-ws-restore-${SESSION_SIG}.lock}"

# Serialize concurrent hyprflow restores (e.g. multi-monitor startup auto-recreate)
# so multiple hyprflow processes never race on Chromium's startup singleton,
# Hyprland focus/preselect state, or before/after window snapshots.
acquire_restore_lock() {
    command -v flock >/dev/null 2>&1 || return 0
    mkdir -p "$(dirname "$RESTORE_LOCK_FILE")" >/dev/null 2>&1 || true
    exec 9>"$RESTORE_LOCK_FILE" || return 0
    trap 'flock -u 9 2>/dev/null || true; exec 9>&- 2>/dev/null || true' EXIT
    flock -w 60 9 || true
}

# Close FD 9 before spawning hyprflow so detached GUI apps (kgx, chrome, herdr, etc.)
# never inherit the flock file descriptor and hold the restore lock indefinitely.
run_hyprflow() {
    "$HYPRFLOW" "$@" 9>&-
}

seen_has() {
    local key=$1
    [ -f "$SEEN_FILE" ] || return 1
    grep -Fxq "$key" "$SEEN_FILE" 2>/dev/null
}

seen_add() {
    local key=$1
    mkdir -p "$(dirname "$SEEN_FILE")" >/dev/null 2>&1 || true
    if ! seen_has "$key"; then
        printf '%s\n' "$key" >> "$SEEN_FILE"
    fi
}

is_int() {
    case "$1" in
        ''|'-') return 1 ;;
        -*|*[!0-9]*)
            case "$1" in
                -[0-9]*)
                    local tail="${1#-}"
                    case "$tail" in
                        ''|*[!0-9]*) return 1 ;;
                        *) return 0 ;;
                    esac
                    ;;
                *) return 1 ;;
            esac
            ;;
        *) return 0 ;;
    esac
}

case "$ACTION" in
    list-seen)
        [ -f "$SEEN_FILE" ] && cat "$SEEN_FILE"
        exit 0
        ;;
    mark-seen)
        for key in "$@"; do
            case "$key" in
                *:*)
                    mon="${key%:*}"
                    ws="${key##*:}"
                    if [ -n "$mon" ] && is_int "$ws"; then
                        seen_add "${mon}:${ws}"
                    fi
                    ;;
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
        "$NOTIFY" -a "Deckard's Deck" -r 94831 -t 2800 -i "$icon" "$title" "$body" >/dev/null 2>&1 9>&- || true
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

active_workspace_spec() {
    local json mon="" id=""
    json=$("$HYPRCTL" activeworkspace -j 2>/dev/null || true)
    [ -n "$json" ] || return 1
    if command -v jq >/dev/null 2>&1; then
        mon=$(printf '%s' "$json" | jq -r '.monitor // empty' 2>/dev/null || true)
        id=$(printf '%s' "$json" | jq -r '.id // empty' 2>/dev/null || true)
    elif command -v python3 >/dev/null 2>&1; then
        mon=$(printf '%s' "$json" | python3 -c 'import sys, json; d = json.load(sys.stdin); print(d.get("monitor", ""))' 2>/dev/null || true)
        id=$(printf '%s' "$json" | python3 -c 'import sys, json; d = json.load(sys.stdin); print(d.get("id", ""))' 2>/dev/null || true)
    fi
    [ -n "$mon" ] || return 1
    is_int "$id" || return 1
    printf '%s:%s:%s' "$mon" "$id" "$id"
}

HYPRFLOW=$(find_hyprflow || true)
if [ -z "$HYPRFLOW" ]; then
    msg="hyprflow not found in ~/.local/bin or PATH. Run install-hyprflow.sh to install it."
    notify "material:error" "hyprflow not installed" "$msg"
    echo "$msg" >&2
    exit 1
fi

require_fork_workspace() {
    if ! "$HYPRFLOW" save --help 2>&1 | grep -q -- '--workspace' \
        || ! "$HYPRFLOW" restore --help 2>&1 | grep -q -- '--workspace'; then
        local msg="Found $HYPRFLOW, but it does not support monitor-qualified --workspace on save & restore. Re-run install-hyprflow.sh --force."
        notify "material:error" "Updated hyprflow fork required" "$msg"
        echo "$msg" >&2
        exit 1
    fi
}

parse_ws_spec() {
    local raw=$1
    local mon="" phys="" logical=""
    case "$raw" in
        *:*:*)
            logical="${raw##*:}"
            local rest="${raw%:*}"
            phys="${rest##*:}"
            mon="${rest%:*}"
            ;;
        *:*)
            phys="${raw##*:}"
            mon="${raw%:*}"
            logical="$phys"
            ;;
        *)
            return 1
            ;;
    esac
    [ -n "$mon" ] || return 1
    is_int "$phys" || return 1
    is_int "$logical" || return 1
    WS_MONS+=("$mon")
    WS_PHYS+=("$phys")
    WS_LOGICAL+=("$logical")
    return 0
}

parse_ws_args() {
    LABEL=""
    WS_MONS=()
    WS_PHYS=()
    WS_LOGICAL=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --label)
                shift
                LABEL="${1:-}"
                ;;
            *)
                parse_ws_spec "$1" || true
                ;;
        esac
        shift
    done
    if [ "${#WS_MONS[@]}" -eq 0 ]; then
        local cur
        if ! cur=$(active_workspace_spec); then
            notify "material:error" "Workspace action failed" "Could not read active monitor & workspace ID from hyprctl."
            echo "could not read active monitor & workspace ID from hyprctl" >&2
            exit 1
        fi
        parse_ws_spec "$cur" || {
            echo "invalid active workspace spec: $cur" >&2
            exit 1
        }
    fi
    if [ -z "$LABEL" ]; then
        if [ "${#WS_MONS[@]}" -eq 1 ]; then
            LABEL="Workspace ${WS_LOGICAL[0]} (${WS_MONS[0]})"
        else
            LABEL="Workspaces (${WS_MONS[*]})"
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
        for i in "${!WS_MONS[@]}"; do
            mon="${WS_MONS[$i]}"
            phys="${WS_PHYS[$i]}"
            logical="${WS_LOGICAL[$i]}"
            sname="ws-${mon}-${logical}"
            if out=$("$HYPRFLOW" save -w "${mon}:${phys}" --force "$sname" 2>&1); then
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
        acquire_restore_lock
        restored=()
        missing=0
        failed=0
        last_err=""
        for i in "${!WS_MONS[@]}"; do
            mon="${WS_MONS[$i]}"
            phys="${WS_PHYS[$i]}"
            logical="${WS_LOGICAL[$i]}"
            sname="ws-${mon}-${logical}"
            if out=$(run_hyprflow restore -w "${mon}:${phys}" "$sname" 2>&1); then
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
        acquire_restore_lock
        pending_idx=()
        for i in "${!WS_MONS[@]}"; do
            mon="${WS_MONS[$i]}"
            logical="${WS_LOGICAL[$i]}"
            skey="${mon}:${logical}"
            sname="ws-${mon}-${logical}"
            if seen_has "$skey"; then
                continue
            fi
            seen_add "$skey"
            if [ -f "$SESSIONS_DIR/${sname}.json" ]; then
                pending_idx+=("$i")
            fi
        done
        if [ "${#pending_idx[@]}" -eq 0 ]; then
            exit 0
        fi
        require_fork_workspace
        restored=()
        failed=0
        last_err=""
        for i in "${pending_idx[@]}"; do
            mon="${WS_MONS[$i]}"
            phys="${WS_PHYS[$i]}"
            logical="${WS_LOGICAL[$i]}"
            sname="ws-${mon}-${logical}"
            if out=$(run_hyprflow restore -w "${mon}:${phys}" "$sname" 2>&1); then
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
        acquire_restore_lock
        if out=$(run_hyprflow restore "$name" 2>&1); then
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
        echo "unknown action: $ACTION (expected save-workspace|restore-workspace|auto-restore-workspace|mark-seen|list-seen|save-session|restore-session)" >&2
        exit 2
        ;;
esac
