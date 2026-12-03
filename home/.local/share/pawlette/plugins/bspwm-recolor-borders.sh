#!/bin/bash
# pawlette plugin: bspwm-recolor-borders
#
# Sets the focused window border to the palette accent. bspwm is optional:
# the script is also run on Hyprland and Niri, where bspc must not fail the
# whole theme apply.

if ! command -v bspc >/dev/null 2>&1; then
    exit 0
fi

if ! pgrep -x bspwm >/dev/null 2>&1; then
    exit 0
fi

bspc config focused_border_color "$PAWLETTE_COLOR_PRIMARY" || exit 0
