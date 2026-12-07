#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# ---------- Configuration ----------
declare -A BAR_CMD
declare -A BAR_PROCESS

# Use the same shell as the Hyprland integration and bspwm autostart.
QS_DIR=$(sh "$HOME/.local/bin/mewline-qs-dir.sh") || exit 1

# hyprland / niri / bspwm
BAR_CMD["quickshell"]="quickshell"
BAR_PROCESS["quickshell"]="quickshell"

BAR_CMD["waybar"]="${XDG_BIN_HOME:-$HOME/bin}/uwsm-launcher.sh -t service -s s waybar"
BAR_PROCESS["waybar"]="waybar"

# bspwm
BAR_CMD["polybar"]="$HOME/.config/polybar/launch.sh"
BAR_PROCESS["polybar"]="polybar"

# Add new bars in the same way:
# BAR_CMD["mybar"]="$HOME/.config/mybar/start.sh"
# BAR_PROCESS["mybar"]="mybar"

# Available bars per window manager
declare -A WM_BARS
WM_BARS["hyprland"]="quickshell waybar"
WM_BARS["bspwm"]="quickshell polybar"
WM_BARS["niri"]="quickshell waybar"

# ---------- Initial setup ----------
STATE_DIR="$HOME/.cache/meowrch"
mkdir -p "$STATE_DIR"

# ---------- Argument parsing ----------
ACTION="toggle"
FORCE_WM=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --start)  ACTION="start" ;;
        --stop)   ACTION="stop" ;;
        --toggle) ACTION="toggle" ;;
        --next)   ACTION="next" ;;
        --wm)
            if [[ -z "$2" ]]; then
                echo "Error: --wm requires an argument" >&2
                exit 1
            fi
            FORCE_WM="${2,,}"
            shift
            ;;
        *)
            echo "Unknown argument: $1"
            echo "Usage: $0 [--start|--stop|--toggle|--next] [--wm <wm_name>]"
            exit 1
            ;;
    esac
    shift
done

# ---------- WM detection ----------
if [[ -n "$FORCE_WM" ]]; then
    WM="$FORCE_WM"
else
    XDG_DESKTOP="${XDG_SESSION_DESKTOP,,}"
    case "$XDG_DESKTOP" in
        hyprland|hyprland*) WM="hyprland" ;;
        bspwm|bspwm*)       WM="bspwm" ;;
        niri|niri*)         WM="niri" ;;
        *)
            echo "Unsupported window manager: $XDG_DESKTOP"
            exit 1
            ;;
    esac
fi

if [[ -z "${WM_BARS[$WM]+x}" ]]; then
    echo "Unsupported window manager: $WM"
    exit 1
fi

FLAG_FILE="$STATE_DIR/current_bar_${WM}"

# ---------- Helper functions ----------
is_bar_installed() {
    local bar_name="$1"
    local cmd="${BAR_CMD[$bar_name]}"
    [[ -z "$cmd" ]] && return 1
    case "$bar_name" in
        quickshell) [[ -r "$QS_DIR/shell.qml" ]] && command -v quickshell >/dev/null; return $? ;;
        waybar) command -v waybar >/dev/null || return 1 ;;
        polybar) command -v polybar >/dev/null || return 1 ;;
    esac

    local exe
    exe=$(echo "$cmd" | awk '{print $1}')

    if [[ "$exe" == /* ]]; then
        [[ -x "$exe" ]]
    else
        command -v "$exe" >/dev/null 2>&1
    fi
}

launch_bar() {
    local bar_name="$1"
    local cmd="${BAR_CMD[$bar_name]}"
    if [[ -z "$cmd" ]]; then
        echo "Error: no command defined for bar '$bar_name'" >&2
        exit 1
    fi

    if [[ "$bar_name" == quickshell ]]; then
        nohup quickshell -p "$QS_DIR" >/dev/null 2>&1 &
    else
        nohup sh -c "$cmd" >/dev/null 2>&1 &
    fi
    disown
}

ensure_bar_running() {
    local bar_name="$1"
    local process_name="${BAR_PROCESS[$bar_name]:-$bar_name}"

    if pgrep -x "$process_name" >/dev/null; then
        return 0
    fi

    launch_bar "$bar_name"
    sleep 2
    pgrep -x "$process_name" >/dev/null
}

needs_top_padding() {
    # quickshell reserves space through EWMH struts; polybar needs a manual
    # bspwm padding.
    [[ "$1" != "quickshell" ]]
}

stop_bar() {
    local bar_name="$1"
    local process_name="${BAR_PROCESS[$bar_name]:-$bar_name}"

    if pgrep -x "$process_name" >/dev/null; then
        pkill -x "$process_name"

        if [[ "$WM" == "bspwm" ]]; then
            bspc config -m focused top_padding 0 2>/dev/null
        fi
    fi
}


get_next_bar() {
    local current="$1"
    local -a bars=(${WM_BARS[$WM]})
    local len=${#bars[@]}
    if [[ $len -eq 0 ]]; then
        echo ""
        return 1
    fi

    local idx=-1
    for i in "${!bars[@]}"; do
        if [[ "${bars[$i]}" == "$current" ]]; then
            idx=$i
            break
        fi
    done

    if [[ $idx -eq -1 ]]; then
        echo "${bars[0]}"
    else
        echo "${bars[$(( (idx + 1) % len ))]}"
    fi
}

get_current_bar() {
    if [[ -f "$FLAG_FILE" ]]; then
        local cached
        cached=$(cat "$FLAG_FILE")
        # A cached name from an older Meowrch may no longer exist (4.1.1 stored
        # "mewline"/"mewline-bspwm"). Fall back to the WM's default bar instead
        # of failing every login until the user finds the toggle keybind.
        if [[ -n "${BAR_CMD[$cached]+x}" ]]; then
            echo "$cached"
            return 0
        fi
        rm -f "$FLAG_FILE"
    fi

    local first_bar
    first_bar=$(echo "${WM_BARS[$WM]}" | awk '{print $1}')
    echo "$first_bar" > "$FLAG_FILE"
    echo "$first_bar"
}

# ---------- Core actions ----------
case "$ACTION" in
"start")
    current_bar=$(get_current_bar)

    if ! is_bar_installed "$current_bar"; then
        echo "Error: bar '$current_bar' is not installed or command not found." >&2
        exit 1
    fi

    launch_bar "$current_bar"

    if [[ "$WM" == "bspwm" ]] && needs_top_padding "$current_bar"; then
        bspc config -m focused top_padding 31 2>/dev/null
    fi
    ;;

"stop")
    current_bar=$(get_current_bar)
    stop_bar "$current_bar"
    ;;

"toggle")
    current_bar=$(get_current_bar)
    process_name="${BAR_PROCESS[$current_bar]:-$current_bar}"

    if pgrep -x "$process_name" >/dev/null; then
        stop_bar "$current_bar"
    else
        if ! is_bar_installed "$current_bar"; then
            echo "Error: bar '$current_bar' is not installed or command not found." >&2
            exit 1
        fi
        if ! ensure_bar_running "$current_bar"; then
            echo "Error: failed to start '$current_bar'." >&2
            exit 1
        fi
        if [[ "$WM" == "bspwm" ]] && needs_top_padding "$current_bar"; then
            bspc config -m focused top_padding 31 2>/dev/null
        fi
    fi
    ;;

"next")
    current_bar=$(get_current_bar)
    next_bar=$(get_next_bar "$current_bar")
    if ! is_bar_installed "$next_bar"; then
        echo "Error: next bar '$next_bar' is not installed or command not found." >&2
        exit 1
    fi

    echo "Switching from $current_bar to $next_bar"
    was_running=false
    if pgrep -x "${BAR_PROCESS[$current_bar]:-$current_bar}" >/dev/null; then
        was_running=true
    fi
    stop_bar "$current_bar"
    if ! ensure_bar_running "$next_bar"; then
        echo "Error: failed to start '$next_bar'." >&2
        if $was_running && ensure_bar_running "$current_bar" && [[ "$WM" == "bspwm" ]] && needs_top_padding "$current_bar"; then
            bspc config -m focused top_padding 31 2>/dev/null
        fi
        exit 1
    fi
    echo "$next_bar" > "$FLAG_FILE"
    if [[ "$WM" == "bspwm" ]] && needs_top_padding "$next_bar"; then
        bspc config -m focused top_padding 31 2>/dev/null
    fi
    ;;
esac

exit 0