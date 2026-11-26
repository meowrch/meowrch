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

# Niri sessions use swaylock(-effects): hyprlock talks to Hyprland's own
# IPC, waybar/layer-shell lock clients need ext-session-lock-v1 which niri
# implements.
case "$SESSION_TYPE" in
    "wayland")
        if [[ "$1" == "--suspend" ]]; then
            systemctl suspend
        fi
        if [[ "$XDG_CURRENT_DESKTOP" == "niri" ]] && command -v swaylock >/dev/null 2>&1; then
            # Wallpaper parity with the hyprlock config
            # (background = .current.wall); blur comes from swaylock-effects
            # when it is the installed swaylock build.
            WALL="$HOME/.local/share/wallpapers/.current.wall"
            if swaylock --help 2>&1 | grep -q -- "--effect-blur"; then
                exec swaylock --image "$WALL" --effect-blur 4x3 \
                    --daemonize --ignore-empty-password
            fi
            exec swaylock --image "$WALL" --daemonize --ignore-empty-password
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
