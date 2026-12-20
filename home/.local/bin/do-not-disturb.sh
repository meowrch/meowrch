#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Status/toggle front-end used by the waybar and polybar DND modules.
#
# The actual state and backend handling live in dnd-toggle.sh, which also
# syncs mewline-qs and the other notification daemons. This wrapper keeps the
# icon contract the bars expect (a coloured span for waybar, %{F..} for
# polybar) and delegates every action, so both bars show the same state as
# the rofi control center.

BIN="${XDG_BIN_HOME:-$HOME/bin}"
SESSION_TYPE="${XDG_SESSION_TYPE:-}"
ENABLED_COLOR="#A3BE8C"
DISABLED_COLOR="#d35f5e"

status=false
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --status) status=true ;;
        --enabled-color)
            ENABLED_COLOR="$2"
            shift
            ;;
        --disabled-color)
            DISABLED_COLOR="$2"
            shift
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
    shift
done

if [[ "$status" == true ]]; then
    state=$(bash "$BIN/dnd-toggle.sh" status 2>/dev/null)
    if [[ "$state" == "on" ]]; then
        icon="󱏧 "
        color="$DISABLED_COLOR"
    else
        icon="󱅫 "
        color="$ENABLED_COLOR"
    fi

    if [[ "$SESSION_TYPE" == "wayland" ]]; then
        echo "<span color=\"$color\">$icon</span>"
    elif [[ "$SESSION_TYPE" == "x11" ]]; then
        echo "%{F$color}$icon%{F-}"
    else
        echo "$icon"
    fi
else
    bash "$BIN/dnd-toggle.sh" toggle
fi
