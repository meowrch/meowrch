#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Single menu dispatcher: one keybinding per menu for every status bar.
# While mewline-qs (quickshell) is running, the corresponding widget is
# toggled through its IPC; otherwise the rofi menu opens instead.
# Actions without a rofi fallback (mewline-only widgets) exit silently.

# ---------- Configuration ----------
# MEWLINE_QS_DIR redirects the shell to a dev checkout — same override
# toggle-bar.sh and the bspwm autostart module use.
QS_PATH="${MEWLINE_QS_DIR:-/usr/share/mewline-qs/quickshell}"
BIN="${XDG_BIN_HOME:-$HOME/bin}"

declare -A WIDGET    # mewline-qs widget id (quickshell ipc `widgets toggle`)
declare -A ROFI_CMD  # command for polybar/waybar sessions

# Menus available in both worlds
WIDGET["launcher"]="launcher";          ROFI_CMD["launcher"]="rofi -show drun"
WIDGET["clipboard"]="clipboard";        ROFI_CMD["clipboard"]="sh $BIN/rofi-menus/clipboard-manager.sh"
WIDGET["wallpaper"]="wallpaper";        ROFI_CMD["wallpaper"]="sh $BIN/rofi-menus/wallpaper-selector.sh"
WIDGET["theme"]="pawlette";             ROFI_CMD["theme"]="sh $BIN/rofi-menus/theme-selector.sh"
WIDGET["power"]="powerMenu";            ROFI_CMD["power"]="sh $BIN/rofi-menus/powermenu.sh"
WIDGET["notify"]="notificationsCenter"; ROFI_CMD["notify"]="swaync-client -t"
WIDGET["wifi"]="wifiMenu";              ROFI_CMD["wifi"]="sh $BIN/rofi-menus/network-manager.sh"
WIDGET["emoji"]="emoji";                ROFI_CMD["emoji"]="sh $BIN/rofi-menus/rofimoji.sh"
# Bluetooth: blueman / overskride when mewline-qs is not running
WIDGET["bluetooth"]="bluetoothMenu";    ROFI_CMD["bluetooth"]="command -v blueman-manager >/dev/null 2>&1 && exec blueman-manager; command -v overskride >/dev/null 2>&1 && exec overskride; true"

# Mewline-only widgets (nothing to open without mewline-qs)
WIDGET["calendar"]="calendar"
WIDGET["music"]="music"
WIDGET["usage"]="systemUsage"
WIDGET["dashboard"]="dashboard"
WIDGET["settings"]="mewline_settings"

# ---------- Argument parsing ----------
ACTION="${1:-}"

if [[ -z "$ACTION" ]]; then
    echo "Usage: $0 <action>"
    echo "Actions: launcher clipboard wallpaper theme power notify wifi bluetooth calendar music usage dashboard settings emoji"
    exit 1
fi

widget="${WIDGET[$ACTION]:-}"
rofi_cmd="${ROFI_CMD[$ACTION]:-}"

if [[ -z "$widget" ]] && [[ -z "$rofi_cmd" ]]; then
    echo "Unknown action: $ACTION"
    exit 1
fi

# ---------- Dispatch ----------
if [[ -n "$widget" ]] && pgrep -x quickshell >/dev/null 2>&1; then
    # Toggle through the widget socket: it is path-independent, so the
    # dispatch works for a dev checkout, an AUR install or a ~/.config copy.
    if [[ -S "/tmp/quickshell_$widget" ]]; then
        exec socat - UNIX-CONNECT:"/tmp/quickshell_$widget"
    fi
fi

if [[ -n "$rofi_cmd" ]]; then
    exec sh -c "$rofi_cmd"
fi

exit 0
