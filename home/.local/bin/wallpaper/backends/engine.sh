#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Wallpaper Engine backend (linux-wallpaperengine). One process drives every
# screen: the binary accepts repeated --screen-root/--bg pairs, so a single
# pid covers all monitors.

wp_backend_engine_available() {
    wp_have linux-wallpaperengine
}

wp_backend_engine_plan() {
    local path="$1" session="$2" outputs="$3"
    local -a argv=(linux-wallpaperengine --silent --fps "$WALLPAPER_ENGINE_FPS")

    if [[ "$WALLPAPER_ENGINE_SCALING" == "fill" ]]; then
        argv+=(--scaling fill)
    else
        argv+=(--scaling "$WALLPAPER_ENGINE_SCALING")
    fi
    [[ "$WALLPAPER_ENGINE_VOLUME" != "0" ]] && argv+=(--volume "$WALLPAPER_ENGINE_VOLUME")

    local -a names=()
    local name
    if [[ -n "$outputs" ]]; then
        IFS=',' read -r -a names <<<"$outputs"
    else
        case "$session" in
            x11)     while IFS= read -r name; do [[ -n "$name" ]] && names+=("$name"); done < <(wp_outputs_x11) ;;
            wayland) while IFS= read -r name; do [[ -n "$name" ]] && names+=("$name"); done < <(wp_outputs_wayland) ;;
            *)       while IFS= read -r name; do [[ -n "$name" ]] && names+=("$name"); done < <(wp_outputs) ;;
        esac
    fi

    # On Wayland layer surfaces are only created for screens named on the
    # command line, so an empty list would leave the desktop untouched.
    if [[ ${#names[@]} -eq 0 ]]; then
        wp_err "no outputs found; linux-wallpaperengine needs at least one screen"
        return 1
    fi

    for name in "${names[@]}"; do
        argv+=(--screen-root "$name" --bg "$path")
    done

    jq -cn --argjson argv "$(wp_json_cmd "${argv[@]}")" \
        '[{argv: $argv, mode: "spawn"}]'
}
