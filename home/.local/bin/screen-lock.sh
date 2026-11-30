#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

SESSION_TYPE=$XDG_SESSION_TYPE

case "$SESSION_TYPE" in
    "wayland")
        if [[ "$1" == "--suspend" ]]; then
            systemctl suspend
        fi
        if [[ "$XDG_CURRENT_DESKTOP" == "niri" || -n "$NIRI_SOCKET" ]]; then
            # Only one locker per Wayland display, including while it starts.
            if [[ -n "$XDG_RUNTIME_DIR" && -n "$WAYLAND_DISPLAY" ]]; then
                exec 9>"$XDG_RUNTIME_DIR/meowrch-lock-${WAYLAND_DISPLAY##*/}.lock" || exit 1
                flock -n 9 || exit 0
            fi

            CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprlock.conf"
            if command -v hyprlock >/dev/null 2>&1 && [[ -r "$CONFIG" ]]; then
                hyprlock --config "$CONFIG" --grace 0 9>&-
                exit $?
            fi

            WALL="${XDG_DATA_HOME:-$HOME/.local/share}/wallpapers/.current.wall"
            args=(--ignore-empty-password)
            [[ -r "$WALL" ]] && args+=(--image "$WALL")
            if swaylock --help 2>&1 | grep -q -- "--effect-blur"; then
                args+=(--effect-blur 4x3)
            fi
            swaylock "${args[@]}" 9>&-
            exit $?
        fi
        hyprlock
        ;;
    "x11")
        if [[ "$1" == "--suspend" ]]; then
            systemctl suspend
        fi
        betterlockscreen -l dim
        ;;
    *)
        echo "The session type is not defined or is not Wayland/X11."
esac
