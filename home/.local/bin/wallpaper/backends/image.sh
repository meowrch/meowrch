#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Image backend: awww on Wayland, feh on X11. The plan is a single foreground
# command that returns as soon as the frame is committed.

# Environment read by the caller before building the plan:
#   WP_RESIZE, WP_CROP_GRAVITY, WP_TRANSITION (none/grow/...), WP_TRANSITION_POS,
#   WP_TRANSITION_STEP, WP_TRANSITION_ANGLE, WP_TRANSITION_FPS.

wp_backend_image_available() {
    case "$1" in
        wayland) wp_have awww ;;
        x11)     wp_have feh ;;
        *)       wp_have awww || wp_have feh ;;
    esac
}

wp_backend_image_plan() {
    local path="$1" session="$2"
    local -a argv

    case "$session" in
        wayland)
            argv=(awww img "$path")
            [[ -n "$WP_RESIZE" ]] && argv+=(--resize "$WP_RESIZE")
            if [[ "$WP_RESIZE" == "crop" && -n "$WP_CROP_GRAVITY" ]]; then
                argv+=(--crop-gravity "$WP_CROP_GRAVITY")
            fi
            if [[ -n "$WP_TRANSITION" && "$WP_TRANSITION" != "none" ]]; then
                argv+=(--transition-type "$WP_TRANSITION")
                [[ -n "$WP_TRANSITION_POS" ]] && argv+=(--transition-pos "$WP_TRANSITION_POS")
                [[ -n "$WP_TRANSITION_STEP" ]] && argv+=(--transition-step "$WP_TRANSITION_STEP")
                [[ -n "$WP_TRANSITION_ANGLE" ]] && argv+=(--transition-angle "$WP_TRANSITION_ANGLE")
                [[ -n "$WP_TRANSITION_FPS" ]] && argv+=(--transition-fps "$WP_TRANSITION_FPS")
            else
                argv+=(--transition-type none)
            fi
            ;;
        x11)
            argv=(feh --no-fehbg --bg-fill "$path")
            ;;
        *)
            if wp_have awww; then
                argv=(awww img "$path" --transition-type none)
            else
                argv=(feh --no-fehbg --bg-fill "$path")
            fi
            ;;
    esac

    jq -cn --argjson argv "$(wp_json_cmd "${argv[@]}")" \
        '[{argv: $argv, mode: "run"}]'
}

# The awww daemon is started by the caller; this only waits for it to answer.
wp_backend_image_prepare() {
    local session="$1"
    [[ "$session" == "wayland" ]] || return 0
    wp_start_awww_daemon
}
