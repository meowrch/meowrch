#!/usr/bin/env bash

colors_plugin="${XDG_DATA_HOME:-$HOME/.local/share}/pawlette/plugins/polybar-colors.py"
if [[ -x "$colors_plugin" ]]; then
  "$colors_plugin" || true
fi

killall -q polybar

while pgrep -x polybar >/dev/null; do sleep 1; done

if type "xrandr"; then
  for m in $(xrandr --query | grep " connected" | cut -d" " -f1); do
    MONITOR=$m polybar --reload &
  done
else
  polybar --reload &
fi

echo "Polybar запущен..."
