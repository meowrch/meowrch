#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Night light: warm the screen for the evening.
#
# The backend depends on the session, because no single tool covers all three:
#   Hyprland -> hyprsunset (the native gamma control, no daemon needed)
#   niri     -> gammastep (wlr-gamma-control, redshift-compatible CLI)
#   X11      -> redshift -P one-shot (bspwm)
#
# Usage:
#   night-light.sh           toggle the current state
#   night-light.sh on|off    force a state
#   night-light.sh status    print "on" or "off" and exit 0
#
# The temperature can be overridden with NIGHT_LIGHT_TEMP (default 3500 K).

TEMP="${NIGHT_LIGHT_TEMP:-3500}"

SESSION_TYPE="${XDG_SESSION_TYPE:-}"
if [[ -z "$SESSION_TYPE" ]]; then
    if [[ -n "$WAYLAND_DISPLAY" ]]; then
        SESSION_TYPE="wayland"
    elif [[ -n "$DISPLAY" ]]; then
        SESSION_TYPE="x11"
    fi
fi

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2" 2>/dev/null
    return 0
}

fail() {
    echo "night-light: $1" >&2
    notify "Night light" "$1"
    exit 1
}

# Pick the tool once so status, on and off all agree on what is running.
DEST=""
TOOL=""
if [[ -n "$NIRI_SOCKET" ]] && command -v gammastep >/dev/null 2>&1; then
    DEST="niri"
    TOOL="gammastep"
elif [[ "$XDG_CURRENT_DESKTOP" == *[Hh]yprland* ]] && command -v hyprsunset >/dev/null 2>&1; then
    DEST="hyprland"
    TOOL="hyprsunset"
elif [[ "$SESSION_TYPE" == "x11" ]] && command -v redshift >/dev/null 2>&1; then
    DEST="x11"
    TOOL="redshift"
elif command -v hyprsunset >/dev/null 2>&1; then
    # Wayland session without a recognised desktop: hyprsunset still speaks
    # the gamma protocol on wlroots compositors.
    DEST="wayland"
    TOOL="hyprsunset"
elif command -v gammastep >/dev/null 2>&1; then
    DEST="wayland"
    TOOL="gammastep"
fi

[[ -n "$TOOL" ]] || fail "install hyprsunset, gammastep or redshift first"

enabled() {
    case "$DEST" in
        hyprland|wayland|niri)
            # hyprsunset/gammastep run as a persistent process; the process is
            # the state, so a stale pid cannot report a wrong answer.
            pgrep -x "$TOOL" >/dev/null 2>&1
            ;;
        x11)
            # `redshift -P` applies the gamma and exits, so the state has to be
            # remembered. A marker file is enough and survives a WM restart.
            [[ -f "${XDG_RUNTIME_DIR:-/tmp}/meowrch-night-light.on" ]]
            ;;
    esac
}

turn_on() {
    case "$DEST" in
        hyprland|wayland|niri)
            # The tool has to outlive this script, so it is detached from the
            # session: a plain `&` gets SIGHUP when the launcher's shell exits
            # and the light silently never warms up.
            local cmd
            if [[ "$TOOL" == "hyprsunset" ]]; then
                cmd=(hyprsunset -t "$TEMP")
            else
                cmd=(gammastep -O "$TEMP")
            fi
            if [[ -x /usr/bin/setsid ]]; then
                /usr/bin/setsid "${cmd[@]}" </dev/null >/dev/null 2>&1 &
            else
                nohup "${cmd[@]}" </dev/null >/dev/null 2>&1 &
            fi
            ;;
        x11)
            redshift -P -O "$TEMP" >/dev/null 2>&1 || return 1
            : >"${XDG_RUNTIME_DIR:-/tmp}/meowrch-night-light.on"
            ;;
    esac
}

turn_off() {
    case "$DEST" in
        hyprland|wayland|niri)
            pkill -x "$TOOL" >/dev/null 2>&1
            ;;
        x11)
            redshift -x >/dev/null 2>&1
            rm -f "${XDG_RUNTIME_DIR:-/tmp}/meowrch-night-light.on"
            ;;
    esac
}

case "${1:-toggle}" in
    status)
        enabled && echo on || echo off
        ;;
    on)
        turn_on || fail "could not enable night light"
        notify "Night light" "On (${TEMP}K)"
        ;;
    off)
        turn_off
        notify "Night light" "Off"
        ;;
    toggle|"")
        if enabled; then
            turn_off
            notify "Night light" "Off"
        else
            turn_on || fail "could not enable night light"
            notify "Night light" "On (${TEMP}K)"
        fi
        ;;
    *)
        echo "Usage: $0 [on|off|status|toggle]" >&2
        exit 1
        ;;
esac
