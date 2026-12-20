#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Do Not Disturb: silence notification popups without stopping the daemon.
#
# While mewline-qs (quickshell) is running it owns the state; the script goes
# through its IPC handler, so the bar icon, the notification list and the
# rofi control center agree, and mewline mirrors the bit to swaync/dunst
# itself. Without quickshell the backend is probed: swaync on Wayland, dunst
# on X11, and the result is mirrored into mewline's saved settings.
#
# Usage:
#   dnd-toggle.sh           toggle
#   dnd-toggle.sh on|off    force a state
#   dnd-toggle.sh status    print "on" or "off"

# swaync-client waits forever for a CC service that is not running ("Will wait
# for connection..."), which used to hang the control center menu on sessions
# without swaync. Every call is bounded, and -sw returns at once when swaync is
# absent.
PROBE_TIMEOUT=2

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2" 2>/dev/null
    return 0
}

fail() {
    echo "dnd: $1" >&2
    notify "Do Not Disturb" "$1"
    exit 1
}

PREFS_FILE="$HOME/.cache/quickshell/settings_prefs.json"

prefs_set_if_changed() {
    command -v jq >/dev/null 2>&1 || return 0
    local key="$1" want="$2" current tmp
    mkdir -p "$(dirname "$PREFS_FILE")" 2>/dev/null || return 0
    if [[ -r "$PREFS_FILE" ]]; then
        current=$(jq -r --arg key "$key" '.[$key] // empty' "$PREFS_FILE" 2>/dev/null)
        [[ "$current" == "$want" ]] && return 0
        tmp="$PREFS_FILE.tmp.$$"
        if jq --arg key "$key" --argjson value "$want" '.[$key] = $value' \
            "$PREFS_FILE" >"$tmp" 2>/dev/null; then
            chmod 600 "$tmp" 2>/dev/null || true
            mv -f "$tmp" "$PREFS_FILE"
        else
            rm -f "$tmp"
        fi
        return 0
    fi
    # First run before quickshell ever wrote its settings: create the file with
    # just this key so the next mewline-qs start picks the state up.
    tmp="$PREFS_FILE.tmp.$$"
    if jq -n --arg key "$key" --argjson value "$want" '{($key): $value}' >"$tmp" 2>/dev/null; then
        chmod 600 "$tmp" 2>/dev/null || true
        mv -f "$tmp" "$PREFS_FILE" 2>/dev/null || rm -f "$tmp"
    else
        rm -f "$tmp"
    fi
}

# Ask the running mewline-qs instance. Prints "on"/"off" and succeeds only when
# the controlcenter handler answered.
quickshell_ipc() {
    command -v qs >/dev/null 2>&1 || return 1
    local pid out
    pid=$(pgrep -x quickshell 2>/dev/null | head -n1)
    [[ -n "$pid" ]] || return 1
    out=$(timeout 2 qs ipc --pid "$pid" call controlcenter dnd "$1" 2>/dev/null) || return 1
    out="${out//$'\r'/}"
    out="${out//$'\n'/}"
    [[ "$out" == "on" || "$out" == "off" ]] || return 1
    printf '%s\n' "$out"
}

ACTION="${1:-toggle}"

if state=$(quickshell_ipc "$ACTION"); then
    case "$ACTION" in
        on|off|toggle|"")
            notify "Do Not Disturb" "$([[ "$state" == "on" ]] && echo On || echo Off)"
            ;;
    esac
    echo "$state"
    exit 0
fi

BACKEND=""
state=""

if command -v swaync-client >/dev/null 2>&1; then
    state=$(timeout "$PROBE_TIMEOUT" swaync-client -sw -D 2>/dev/null) && BACKEND="swaync"
fi
if [[ -z "$BACKEND" ]] && command -v dunstctl >/dev/null 2>&1; then
    state=$(timeout "$PROBE_TIMEOUT" dunstctl is-paused 2>/dev/null) && BACKEND="dunst"
fi
[[ -n "$BACKEND" ]] || fail "no notification daemon is answering (swaync or dunst)"

translate() { [[ "$1" == "true" ]] && echo on || echo off; }

mirror_prefs() {
    prefs_set_if_changed dndEnabled "$([[ "$1" == "true" ]] && echo true || echo false)"
}

set_state() {
    local want="$1" # "true" (silenced) or "false"
    if [[ "$BACKEND" == "swaync" ]]; then
        if [[ "$want" == "true" ]]; then
            timeout "$PROBE_TIMEOUT" swaync-client -dn >/dev/null 2>&1
        else
            timeout "$PROBE_TIMEOUT" swaync-client -df >/dev/null 2>&1
        fi
    else
        timeout "$PROBE_TIMEOUT" dunstctl set-paused "$want" >/dev/null 2>&1
    fi
    state="$want"
    mirror_prefs "$state"
}

case "${ACTION}" in
    status)
        translate "$state"
        mirror_prefs "$state"
        ;;
    on)
        set_state true
        notify "Do Not Disturb" "On"
        ;;
    off)
        set_state false
        notify "Do Not Disturb" "Off"
        ;;
    toggle|"")
        if [[ "$state" == "true" ]]; then
            set_state false
            notify "Do Not Disturb" "Off"
        else
            set_state true
            notify "Do Not Disturb" "On"
        fi
        ;;
    *)
        echo "Usage: $0 [on|off|status|toggle]" >&2
        exit 1
        ;;
esac
