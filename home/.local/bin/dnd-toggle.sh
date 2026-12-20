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
# The daemon differs per session, so the backend is probed rather than
# assumed: swaync on Wayland, dunst on X11. Whichever answers wins.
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

set_state() {
    if [[ "$BACKEND" == "swaync" ]]; then
        if [[ "$1" == "on" ]]; then
            timeout "$PROBE_TIMEOUT" swaync-client -dn >/dev/null 2>&1
        else
            timeout "$PROBE_TIMEOUT" swaync-client -df >/dev/null 2>&1
        fi
    else
        timeout "$PROBE_TIMEOUT" dunstctl set-paused \
            "$([[ "$1" == "on" ]] && echo true || echo false)" >/dev/null 2>&1
    fi
}

case "${1:-toggle}" in
    status)
        translate "$state"
        ;;
    on)
        set_state on
        notify "Do Not Disturb" "On"
        ;;
    off)
        set_state off
        notify "Do Not Disturb" "Off"
        ;;
    toggle|"")
        if [[ "$state" == "true" ]]; then
            set_state off
            notify "Do Not Disturb" "Off"
        else
            set_state on
            notify "Do Not Disturb" "On"
        fi
        ;;
    *)
        echo "Usage: $0 [on|off|status|toggle]" >&2
        exit 1
        ;;
esac
