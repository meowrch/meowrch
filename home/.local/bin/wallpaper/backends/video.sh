#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Video backend: mpvpaper on Wayland, xwinwrap + mpv on X11.

wp_backend_video_available() {
    case "$1" in
        wayland) wp_have mpvpaper ;;
        x11)     wp_have xwinwrap && wp_have mpv ;;
        *)       wp_have mpvpaper || { wp_have xwinwrap && wp_have mpv; } ;;
    esac
}

# xwinwrap-git uses %WID, the launchpad original uses a bare WID.
wp_xwinwrap_wid_placeholder() {
    # -h prints to stderr and exits non-zero, so capture it first.
    local help
    help=$(xwinwrap -h 2>&1 || true)
    if [[ "$help" == *"-sub"* ]]; then
        printf '%%WID\n'
    else
        printf 'WID\n'
    fi
}

wp_backend_video_plan() {
    local path="$1" session="$2" outputs="$3"
    local -a plans=()

    case "$session" in
        wayland)
            local -a argv=(mpvpaper -p -a FULL)
            [[ -n "$WALLPAPER_MPV_OPTIONS" ]] && argv+=(-o "$WALLPAPER_MPV_OPTIONS")
            argv+=(ALL "$path")
            jq -cn --argjson argv "$(wp_json_cmd "${argv[@]}")" \
                '[{argv: $argv, mode: "spawn"}]'
            return 0
            ;;
        x11)
            wp_have xwinwrap || { wp_err "xwinwrap is not installed (needed for video on X11)"; return 1; }
            wp_have mpv || { wp_err "mpv is not installed (needed for video on X11)"; return 1; }

            local -a names=()
            local name
            if [[ -n "$outputs" ]]; then
                IFS=',' read -r -a names <<<"$outputs"
            else
                while IFS= read -r name; do
                    [[ -n "$name" ]] && names+=("$name")
                done < <(wp_outputs_x11)
            fi
            ((${#names[@]})) || { wp_err "no X11 outputs found with xrandr"; return 1; }

            local geometry wid
            wid=$(wp_xwinwrap_wid_placeholder)
            for name in "${names[@]}"; do
                geometry=$(wp_outputs_geometry_x11 | awk -v n="$name" '$1 == n {print $2; exit}')
                [[ -n "$geometry" ]] || { wp_err "unknown X11 output: $name"; return 1; }

                local -a mpv_args=("${WALLPAPER_X11_MPV_ARGS[@]}")
                mpv_args+=("--input-ipc-server=$WP_STATE_DIR/mpv-video.sock")
                # The fork wants the placeholder inside the option value
                # (--wid=%WID) and -fdt to make the window a desktop type;
                # the original takes it as a separate argument (-wid WID).
                local -a argv=(xwinwrap -g "$geometry" -ni -s -nf -b -un -fdt --
                    mpv --wid="$wid" "${mpv_args[@]}" "$path")
                plans+=("$(jq -cn --argjson argv "$(wp_json_cmd "${argv[@]}")" \
                    '{argv: $argv, mode: "spawn"}')")
            done
            printf '[%s]\n' "$(IFS=,; printf '%s' "${plans[*]}")"
            return 0
            ;;
        *)
            wp_err "cannot choose a video backend for session '$session'"
            return 1
            ;;
    esac
}
