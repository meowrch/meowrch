#!/bin/sh
# Keep the shell and its Hyprland integration on the same release.
if [ -n "${MEWLINE_QS_DIR:-}" ]; then
    printf '%s\n' "$MEWLINE_QS_DIR"
    exit
fi

package=/usr/share/mewline-qs
case "${XDG_DATA_HOME:-}" in
    /*) data_home=$XDG_DATA_HOME ;;
    *) data_home=$HOME/.local/share ;;
esac
checkout=$data_home/meowrch/mewline-qs/config

has_integration() {
    [ -r "$1/quickshell/shell.qml" ] && [ -r "$1/hyprland/desktop-mode.lua" ] &&
        [ -x "$1/hyprland/mewline-hyprbars" ]
}

if ! has_integration "$package" && has_integration "$checkout"; then
    printf '%s\n' "$checkout/quickshell"
else
    printf '%s\n' "$package/quickshell"
fi
