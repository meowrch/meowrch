#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

WM="${XDG_SESSION_DESKTOP,,}"
case "$WM" in
    hyprland*) WM="hyprland" ;;
    bspwm*)    WM="bspwm" ;;
    niri*)     WM="niri" ;;
    *) exit 0 ;;
esac

TOGGLE_CMD="sh ${XDG_BIN_HOME:-$HOME/bin}/toggle-bar.sh --toggle --wm $WM"
NEXT_CMD="sh ${XDG_BIN_HOME:-$HOME/bin}/toggle-bar.sh --next --wm $WM"
CURRENT_BAR=$(cat "$HOME/.cache/meowrch/current_bar_${WM}" 2>/dev/null || echo "quickshell")

choice=$(printf "  Toggle bar (current: %s)\n  Switch to next bar" "$CURRENT_BAR" | rofi -dmenu -p "Status bar")

case "$choice" in
  *"Toggle bar"*) exec $TOGGLE_CMD ;;
  *"Switch to next bar"*) exec $NEXT_CMD ;;
esac
