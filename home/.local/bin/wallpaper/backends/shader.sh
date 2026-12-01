#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Shader backend: neowall renders GLSL wallpapers to the root window/layer
# shell on both Wayland and X11. Its daemon owns one config file, so the
# manager writes its own under the state directory instead of editing the
# user's ~/.config/neowall/config.vibe.

wp_backend_shader_available() {
    wp_have neowall
}

# Quote a value for the VIBE config only when it needs it.
wp_vibe_quote() {
    local value="$1"
    if [[ "$value" =~ [[:space:]] ]]; then
        printf '"%s"\n' "$value"
    else
        printf '%s\n' "$value"
    fi
}

# Only keys from the shader block are written: neowall rejects a config with
# an unknown key as a whole and keeps the previous one running.
wp_shader_config_write() {
    local shader="$1" fps="$2"
    local tmp="$WP_NEOWALL_CONFIG.tmp.$$"

    {
        printf '# Managed by meowrch-wallpaper. Edits are overwritten on every apply.\n'
        printf 'default {\n'
        printf '  shader %s\n' "$(wp_vibe_quote "$shader")"
        if [[ -n "$fps" ]]; then
            printf '  shader_fps %s\n' "$fps"
        fi
        printf '  pause_on_fullscreen true\n'
        printf '}\n'
    } >"$tmp" || return 1
    mv -f "$tmp" "$WP_NEOWALL_CONFIG"
}

wp_backend_shader_plan() {
    local path="$1"
    wp_have neowall || { wp_err "neowall is not installed"; return 1; }
    wp_shader_config_write "$path" "$WALLPAPER_NEOWALL_FPS" || return 1

    # neowall daemonizes on its own and keeps its pid in XDG_RUNTIME_DIR; the
    # manager stops it through `neowall kill` instead of a pid file.
    jq -cn --argjson argv "$(wp_json_cmd neowall -c "$WP_NEOWALL_CONFIG")" \
        '[{argv: $argv, mode: "spawn"}]'
}

# neowall is a singleton: starting it while a daemon runs just prints
# "already running" and exits, so switching shaders has to go through
# `neowall reload` against the config the running daemon was started with.
# Returns 0 when the switch is already done and nothing has to be spawned.
wp_backend_shader_takeover() {
    local shader="$1"
    wp_have neowall || return 1
    neowall ping >/dev/null 2>&1 || return 1

    # neowall keeps its pid in XDG_RUNTIME_DIR; that is more reliable than a
    # name match when several binaries could share the name. `read` fails on
    # a file without a trailing newline, so the value is taken with cat and
    # only the emptiness is checked.
    local pid="" cmdline=""
    local pidfile="${XDG_RUNTIME_DIR:-/tmp}/neowall.pid"
    [[ -r "$pidfile" ]] && pid=$(tr -dc '0-9' <"$pidfile" 2>/dev/null)
    if [[ -z "$pid" ]] || ! wp_pid_alive "$pid"; then
        pid=$(pgrep -x neowall 2>/dev/null | head -n1)
    fi
    if [[ -n "$pid" && -r "/proc/$pid/cmdline" ]]; then
        cmdline=$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null)
    fi

    if [[ "$cmdline" == *"$WP_NEOWALL_CONFIG"* ]]; then
        # Ours: rewrite the managed config and let the daemon re-read it.
        wp_shader_config_write "$shader" "$WALLPAPER_NEOWALL_FPS" || return 1
        if neowall reload >/dev/null 2>&1; then
            wp_log info "shader switched via neowall reload: $shader"
            return 0
        fi
        wp_warn "neowall reload failed; restarting the daemon"
    else
        # A daemon started with the user's own config: it cannot see the
        # managed file, so it is replaced.
        wp_log info "replacing a neowall daemon started with another config"
    fi

    neowall kill >/dev/null 2>&1 || true
    local waited=0
    while neowall ping >/dev/null 2>&1 && ((waited < 30)); do
        sleep 0.1
        waited=$((waited + 1))
    done
    return 1
}
