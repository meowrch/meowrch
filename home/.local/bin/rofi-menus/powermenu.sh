#!/bin/env bash

choice=$(printf "  Lock\n󰍃  Logout\n󰒲  Suspend\n  Reboot\n  Shutdown" | rofi -dmenu)

case "$choice" in
  "  Lock") bash "${XDG_BIN_HOME:-$HOME/bin}/screen-lock.sh" ;;
  "󰍃  Logout") 
    if [[ "$XDG_CURRENT_DESKTOP" == "bspwm" ]]; then
      bspc quit
    elif [[ "$XDG_CURRENT_DESKTOP" == "niri" ]]; then
      # uwsm only manages the session if its wayland-wm@ unit is active —
      # "uwsm check is-active" reports any running compositor and would
      # silently fail on a plain niri-session launch.
      if systemctl --user list-units 'wayland-wm@*.service' --state=active --no-legend 2>/dev/null | grep -q .; then
        uwsm stop
      elif pgrep -x niri >/dev/null; then
        # niri msg exits 1 when niri closes the socket before replying;
        # loginctl terminate-user here kills the SDDM helper and leaves a
        # black screen instead of the greeter.
        niri msg action quit --skip-confirmation >/dev/null 2>&1 || true
      else
        loginctl terminate-user "$USER"
      fi
    elif [[ "$XDG_CURRENT_DESKTOP" == "hyprland" ]]; then
      if systemctl --user list-units 'wayland-wm@*.service' --state=active --no-legend 2>/dev/null | grep -q .; then
        uwsm stop
      else
        hyprctl dispatch exit 2>/dev/null || loginctl terminate-user "$USER"
      fi
    else
      pkill -KILL -u "$USER"
    fi
    ;;
  "󰒲  Suspend") bash "${XDG_BIN_HOME:-$HOME/bin}/screen-lock.sh" --suspend ;;
  "  Reboot") systemctl reboot ;;
  "  Shutdown") systemctl poweroff ;;
esac
