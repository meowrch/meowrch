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
# While mewline-qs (quickshell) is running it owns the night light state. The
# script then goes through its IPC handler so the bar widget, the prefs file
# and the rofi control center always agree. Without quickshell the backend
# depends on the session, because no single tool covers all three:
#   Hyprland -> hyprsunset (the native gamma control, no daemon needed)
#   niri     -> gammastep (wlr-gamma-control, redshift-compatible CLI)
#   X11      -> redshift -P one-shot (bspwm)
#
# Usage:
#   night-light.sh           toggle the current state
#   night-light.sh on|off    force a state
#   night-light.sh status    print "on" or "off" and exit 0
#
# The temperature can be overridden with NIGHT_LIGHT_TEMP. Otherwise it is
# taken from mewline-qs' saved setting (default 4500 K, same as the widget).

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

# Mewline's persisted state. The same file is what SettingsService reads on
# its next start, so mirroring the state here keeps a waybar/polybar session
# and the quickshell one on the same page.
PREFS_FILE="$HOME/.cache/quickshell/settings_prefs.json"

prefs_get() {
    [[ -r "$PREFS_FILE" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    local value
    value=$(jq -r --arg key "$1" '.[$key] // empty' "$PREFS_FILE" 2>/dev/null) || return 1
    [[ -n "$value" ]] || return 1
    printf '%s\n' "$value"
}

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

# Ask the running mewline-qs instance. Prints "on" or "off" on success and
# fails when quickshell is absent or the handler is not there yet.
quickshell_ipc() {
    command -v qs >/dev/null 2>&1 || return 1
    local pid out
    pid=$(pgrep -x quickshell 2>/dev/null | head -n1)
    [[ -n "$pid" ]] || return 1
    out=$(timeout 2 qs ipc --pid "$pid" call controlcenter nightLight "$1" 2>/dev/null) || return 1
    out="${out//$'\r'/}"
    out="${out//$'\n'/}"
    [[ "$out" == "on" || "$out" == "off" ]] || return 1
    printf '%s\n' "$out"
}

ACTION="${1:-toggle}"

# While mewline-qs runs, let it do the work: it changes its own widget state,
# starts/stops the gamma tool and saves the setting.
if state=$(quickshell_ipc "$ACTION"); then
    case "$ACTION" in
        on|off|toggle|"")
            if [[ "$state" == "on" ]]; then
                notify "Night light" "On"
            else
                notify "Night light" "Off"
            fi
            ;;
    esac
    echo "$state"
    exit 0
fi

# Keep the widget preview correct at startup: only the prefs or an explicit
# env override decide the temperature, so both modes use the same value.
TEMP="${NIGHT_LIGHT_TEMP:-}"
if [[ -z "$TEMP" ]]; then
    TEMP=$(prefs_get nightLightTemperature 2>/dev/null) || TEMP=""
    [[ -n "$TEMP" ]] || TEMP=4500
fi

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

mirror_prefs() {
    # $1 is "on"/"off"; the settings file stores a boolean.
    prefs_set_if_changed nightLightActive "$([[ "$1" == "on" ]] && echo true || echo false)"
}

case "${ACTION}" in
    status)
        if enabled; then
            echo on
            mirror_prefs on
        else
            echo off
            mirror_prefs off
        fi
        ;;
    on)
        turn_on || fail "could not enable night light"
        mirror_prefs on
        notify "Night light" "On (${TEMP}K)"
        ;;
    off)
        turn_off
        mirror_prefs off
        notify "Night light" "Off"
        ;;
    toggle|"")
        if enabled; then
            turn_off
            mirror_prefs off
            notify "Night light" "Off"
        else
            turn_on || fail "could not enable night light"
            mirror_prefs on
            notify "Night light" "On (${TEMP}K)"
        fi
        ;;
    *)
        echo "Usage: $0 [on|off|status|toggle]" >&2
        exit 1
        ;;
esac
