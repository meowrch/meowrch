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

BIN="${XDG_BIN_HOME:-$HOME/bin}"

declare -A WIDGET    # mewline-qs widget id

# Menus available in both worlds
WIDGET["launcher"]="launcher"
WIDGET["clipboard"]="clipboard"
WIDGET["wallpaper"]="wallpaper"
WIDGET["theme"]="pawlette"
WIDGET["power"]="powerMenu"
WIDGET["control-center"]="controlCenter"
WIDGET["notify"]="notificationsCenter"
WIDGET["wifi"]="wifiMenu"
WIDGET["emoji"]="emoji"
WIDGET["bluetooth"]="bluetoothMenu"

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
    echo "Actions: launcher clipboard wallpaper theme power control-center notify wifi bluetooth calendar music usage dashboard settings emoji"
    exit 1
fi

widget="${WIDGET[$ACTION]:-}"

if [[ -z "$widget" ]]; then
    echo "Unknown action: $ACTION"
    exit 1
fi

# ---------- Dispatch ----------
if [[ -n "$widget" ]] && pgrep -x quickshell >/dev/null 2>&1; then
    # Toggle through the widget socket: it is path-independent, so the
    # dispatch works for a dev checkout, an AUR install or a ~/.config copy.
    # A socket file proves nothing on its own — a crashed or test instance
    # leaves it behind and connecting then fails — so a refused connection
    # removes it and falls through to the rofi menu instead of exiting.
    if [[ -S "/tmp/quickshell_$widget" ]]; then
        if socat - UNIX-CONNECT:"/tmp/quickshell_$widget"; then
            exit 0
        fi
        rm -f "/tmp/quickshell_$widget"
    fi
fi

# In the Rofi control center, reuse the Wi-Fi and Bluetooth fallback routes.
if [[ "$ACTION" == control-center ]]; then
    choice=$(printf '%s\n' Wi-Fi Bluetooth Sound | rofi -dmenu -p "Control center" -no-custom) || exit 0
    case "$choice" in
        Wi-Fi) ACTION=wifi ;;
        Bluetooth) ACTION=bluetooth ;;
        Sound) ACTION=sound ;;
        *) exit 0 ;;
    esac
fi

case "$ACTION" in
    launcher) exec rofi -show drun ;;
    clipboard) exec bash "$BIN/rofi-menus/clipboard-manager.sh" ;;
    wallpaper) exec bash "$BIN/rofi-menus/wallpaper-selector.sh" ;;
    theme) exec bash "$BIN/rofi-menus/theme-selector.sh" ;;
    power) exec bash "$BIN/rofi-menus/powermenu.sh" ;;
    notify) exec swaync-client -t ;;
    wifi) exec bash "$BIN/rofi-menus/network-manager.sh" ;;
    emoji) exec bash "$BIN/rofi-menus/rofimoji.sh" ;;
    bluetooth)
        if command -v blueman-manager >/dev/null 2>&1; then exec blueman-manager; fi
        if command -v overskride >/dev/null 2>&1; then exec overskride; fi
        ;;
    sound)
        if command -v pwvucontrol >/dev/null 2>&1; then exec pwvucontrol; fi
        if command -v pavucontrol >/dev/null 2>&1; then exec pavucontrol; fi
        ;;
esac

exit 0
