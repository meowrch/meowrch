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
# The daemon differs per session, so the backend is detected rather than
# assumed: swaync on Wayland (and when mewline-qs runs), dunst on X11.
#
# Usage:
#   dnd-toggle.sh           toggle
#   dnd-toggle.sh on|off    force a state
#   dnd-toggle.sh status    print "on" or "off"

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2" 2>/dev/null
    return 0
}

fail() {
    echo "dnd: $1" >&2
    notify "Do Not Disturb" "$1"
    exit 1
}

# swaync is the notification server on Wayland sessions, dunst on X11. Prefer
# whichever is actually answering: a stale binary must not decide the backend.
if command -v swaync-client >/dev/null 2>&1 && swaync-client -D >/dev/null 2>&1; then
    BACKEND="swaync"
elif command -v dunstctl >/dev/null 2>&1; then
    BACKEND="dunst"
elif command -v swaync-client >/dev/null 2>&1; then
    BACKEND="swaync"
else
    fail "install swaync or dunst first"
fi

case "$BACKEND" in
    swaync)
        # -D prints "true"/"false"; -d toggles and prints the new state.
        state=$(swaync-client -D 2>/dev/null)
        translate() { [[ "$1" == "true" ]] && echo on || echo off; }
        set_state() {
            if [[ "$1" == "on" ]]; then
                swaync-client -dn >/dev/null 2>&1
            else
                swaync-client -df >/dev/null 2>&1
            fi
        }
        ;;
    dunst)
        # is-paused prints "true"/"false" when paused state is readable.
        state=$(dunstctl is-paused 2>/dev/null)
        translate() { [[ "$1" == "true" ]] && echo on || echo off; }
        set_state() {
            dunstctl set-paused "$([[ "$1" == "on" ]] && echo true || echo false)" >/dev/null 2>&1
        }
        ;;
esac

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
