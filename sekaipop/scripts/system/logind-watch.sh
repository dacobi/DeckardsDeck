#!/bin/sh
# Watches systemd-logind for session lock, suspend/resume, and VT/user-switch
# Active transitions for THIS login session, emitting single-line events:
#   INIT_ACTIVE=true|false
#   LOCK
#   SLEEP_START
#   SLEEP_END
#   ACTIVE=false
#   ACTIVE=true
#
# Why a dedicated script instead of parsing raw dbus-monitor in QML:
# systemd-logind declares org.freedesktop.login1.Session.Active with
# EMITS_INVALIDATION (PropertiesChanged only includes `string "Active"` in
# invalidated_properties with NO boolean value). Whenever Active or
# Seat.ActiveSession invalidates, this script explicitly queries
# `busctl get-property ... Session Active` and emits ACTIVE=true/false on
# real state transitions.

set -u

resolve_session() {
    sid=""
    if [ -n "${XDG_SESSION_ID:-}" ]; then
        sid=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 \
            org.freedesktop.login1.Manager GetSession s "$XDG_SESSION_ID" 2>/dev/null \
            | sed -n 's/^o "\(.*\)"$/\1/p')
    fi
    if [ -z "$sid" ]; then
        sid=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 \
            org.freedesktop.login1.Manager GetSessionByPID u "$$" 2>/dev/null \
            | sed -n 's/^o "\(.*\)"$/\1/p')
    fi
    if [ -z "$sid" ] && command -v loginctl >/dev/null 2>&1; then
        id=$(loginctl list-sessions --no-legend 2>/dev/null \
            | awk -v u="${USER:-}" '$3==u && $4!="" {print $1; exit}')
        if [ -n "$id" ]; then
            sid=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 \
                org.freedesktop.login1.Manager GetSession s "$id" 2>/dev/null \
                | sed -n 's/^o "\(.*\)"$/\1/p')
        fi
    fi
    printf '%s' "$sid"
}

query_active() {
    [ -n "$SID" ] || return 1
    out=$(busctl --system get-property org.freedesktop.login1 "$SID" \
        org.freedesktop.login1.Session Active 2>/dev/null) || return 1
    case "$out" in
        *true*)  printf 'true' ;;
        *false*) printf 'false' ;;
        *) return 1 ;;
    esac
}

SID=$(resolve_session)
SEAT="${XDG_SEAT:-seat0}"
SEAT_PATH="/org/freedesktop/login1/seat/$SEAT"

last_active=""
if [ -n "$SID" ]; then
    last_active=$(query_active || true)
    if [ -n "$last_active" ]; then
        printf 'INIT_ACTIVE=%s\n' "$last_active"
    fi
fi

check_active() {
    [ -n "$SID" ] || return 0
    cur=$(query_active || true)
    [ -n "$cur" ] || return 0
    if [ "$cur" != "$last_active" ]; then
        last_active="$cur"
        printf 'ACTIVE=%s\n' "$cur"
    fi
}

run_monitor() {
    if [ -n "$SID" ]; then
        exec setpriv --pdeathsig TERM dbus-monitor --system \
            "type='signal',sender='org.freedesktop.login1',path='$SID',interface='org.freedesktop.login1.Session',member='Lock'" \
            "type='signal',sender='org.freedesktop.login1',path='$SID',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'" \
            "type='signal',sender='org.freedesktop.login1',path='$SEAT_PATH',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'" \
            "type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"
    else
        exec setpriv --pdeathsig TERM dbus-monitor --system \
            "type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Session',member='Lock'" \
            "type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"
    fi
}

awaiting_sleep=0

run_monitor | while IFS= read -r line; do
    case "$line" in
        signal\ *member=Lock*)
            printf 'LOCK\n'
            continue
            ;;
        signal\ *member=PrepareForSleep*)
            awaiting_sleep=1
            continue
            ;;
    esac

    if [ "$awaiting_sleep" -eq 1 ]; then
        case "$line" in
            *"boolean true"*)
                awaiting_sleep=0
                printf 'SLEEP_START\n'
                continue
                ;;
            *"boolean false"*)
                awaiting_sleep=0
                printf 'SLEEP_END\n'
                continue
                ;;
            signal\ *)
                awaiting_sleep=0
                ;;
        esac
    fi

    case "$line" in
        *'string "Active"'*|*'string "ActiveSession"'*)
            check_active
            ;;
    esac
done
