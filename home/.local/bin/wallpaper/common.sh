#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Shared helpers for meowrch-wallpaper. Sourced by the CLI, the scan/poster
# modules and the backend adapters; it never runs anything on its own.

WP_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
WP_STATE_DIR="$WP_STATE_HOME/meowrch/wallpaper"
WP_STATE_FILE="$WP_STATE_DIR/state.json"
WP_LOCK_FILE="$WP_STATE_DIR/lock"
WP_LOG_FILE="$WP_STATE_DIR/wallpaper.log"
WP_PID_DIR="$WP_STATE_DIR/procs"
WP_NEOWALL_CONFIG="$WP_STATE_DIR/neowall.vibe"
WP_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
WP_THUMB_DIR="$WP_CACHE_HOME/mewline/thumbs"
WP_WALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/wallpapers"
WP_CURRENT_LINK="$WP_WALL_DIR/.current.wall"
WP_BIN_DIR="${XDG_BIN_HOME:-$HOME/bin}"
WP_CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/meowrch/wallpaper.conf"

WP_KINDS=(image video engine shader)

# Defaults; ~/.config/meowrch/wallpaper.conf may override any of them.
# One folder holds every kind: the extension tells images from videos, and a
# subdirectory with project.json is a Wallpaper Engine project. That keeps the
# folder the user already has (~/.local/share/wallpapers) meaningful.
WALLPAPER_IMAGE_DIRS=("$WP_WALL_DIR")
WALLPAPER_VIDEO_DIRS=("$WP_WALL_DIR")
WALLPAPER_ENGINE_DIRS=(
    "$HOME/.steam/steam/steamapps/workshop/content/431960"
    "$HOME/.local/share/Steam/steamapps/workshop/content/431960"
    "$HOME/.local/share/wallpaperengine/projects"
    "$WP_WALL_DIR"
)
WALLPAPER_SHADER_DIRS=(
    "${XDG_CONFIG_HOME:-$HOME/.config}/neowall/shaders"
    "${XDG_DATA_HOME:-$HOME/.local/share}/neowall/shaders"
    /usr/share/neowall/shaders
)
# Shell-style globs without a directory prefix, used by the rofi selector
# when the user passes extra files on the command line.
WALLPAPER_IMAGE_EXTS="png jpg jpeg webp gif bmp avif"
WALLPAPER_VIDEO_EXTS="mp4 mkv webm mov m4v avi"
WALLPAPER_ENGINE_FPS=30
WALLPAPER_ENGINE_VOLUME=0
WALLPAPER_ENGINE_SCALING=fill
WALLPAPER_MPV_OPTIONS="no-audio loop-playlist hwdec=auto"
WALLPAPER_X11_MPV_ARGS=(--loop --no-audio --no-osc --no-input-default-bindings --panscan=1.0)
WALLPAPER_NEOWALL_FPS=""
WALLPAPER_IMAGE_MODE=fill
WALLPAPER_POSTER_WIDTH=1920
WALLPAPER_POSTER_HEIGHT=1080

wp_config_load() {
    if [[ -r "$WP_CONFIG_FILE" ]]; then
        # The config is plain shell: arrays and scalars only.
        # shellcheck source=/dev/null
        source "$WP_CONFIG_FILE"
    fi
}

wp_expand_path() {
    local path="$1"
    case "$path" in
        "~")   printf '%s\n' "$HOME" ;;
        "~/"*) printf '%s\n' "$HOME/${path#\~/}" ;;
        *)     printf '%s\n' "$path" ;;
    esac
}

wp_log() {
    local level="$1"
    shift
    mkdir -p "$WP_STATE_DIR" 2>/dev/null || true
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$*" >>"$WP_LOG_FILE" 2>/dev/null || true
}

wp_err() {
    printf 'meowrch-wallpaper: %s\n' "$*" >&2
    wp_log error "$*"
}

wp_warn() {
    printf 'meowrch-wallpaper: %s\n' "$*" >&2
    wp_log warn "$*"
}

wp_have() {
    command -v "$1" >/dev/null 2>&1
}

wp_require() {
    local tool="$1" hint="$2"
    if ! wp_have "$tool"; then
        wp_err "'$tool' is not installed. $hint"
        return 1
    fi
}

wp_init() {
    mkdir -p "$WP_STATE_DIR" "$WP_PID_DIR" "$WP_THUMB_DIR" "$WP_WALL_DIR" || {
        wp_err "cannot create state directories under $WP_STATE_DIR"
        return 1
    }
    touch "$WP_LOG_FILE" 2>/dev/null || true
}

wp_session() {
    local session="${XDG_SESSION_TYPE:-}"
    if [[ -z "$session" ]]; then
        if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
            session="wayland"
        elif [[ -n "${DISPLAY:-}" ]]; then
            session="x11"
        else
            session="unknown"
        fi
    fi
    case "$session" in
        wayland|x11) printf '%s\n' "$session" ;;
        *)           printf 'unknown\n' ;;
    esac
}

wp_desktop() {
    local desktop="${XDG_CURRENT_DESKTOP:-}"
    printf '%s\n' "${desktop,,}"
}

# ---------------------------------------------------------------------------
# Locking and state
# ---------------------------------------------------------------------------

wp_lock() {
    wp_init || return 1
    exec 9>"$WP_LOCK_FILE" || return 1
    if ! flock -w 30 9; then
        wp_err "another wallpaper operation is still running"
        exec 9>&-
        return 1
    fi
}

wp_unlock() {
    [[ -e /proc/self/fd/9 ]] && flock -u 9 2>/dev/null
    exec 9>&- 2>/dev/null
    return 0
}

wp_state_read() {
    local filter="${1:-.}"
    shift || true
    if [[ ! -s "$WP_STATE_FILE" ]] || ! jq -e . "$WP_STATE_FILE" >/dev/null 2>&1; then
        printf '{}\n' | jq "$filter" "$@" 2>/dev/null
        return 0
    fi
    jq "$filter" "$@" "$WP_STATE_FILE" 2>/dev/null
}

wp_state_get() {
    local key="$1"
    # -r is required: without it a string comes back as "\"image\"" and every
    # comparison against a plain value fails.
    wp_state_read -r '.[$k] // empty' --arg k "$key" | tr -d '\n'
}

# wp_state_write <json object>
wp_state_write() {
    local payload="$1" tmp
    tmp=$(mktemp "$WP_STATE_DIR/state.XXXXXX") || return 1
    if ! printf '%s\n' "$payload" | jq -e . >"$tmp" 2>/dev/null; then
        wp_err "refusing to write invalid state JSON"
        rm -f "$tmp"
        return 1
    fi
    mv -f "$tmp" "$WP_STATE_FILE"
}

# wp_state_set key value [key value ...] — merges string/boolean/number values.
wp_state_set() {
    local payload
    payload=$(wp_state_read .)
    while (($# >= 2)); do
        payload=$(printf '%s' "$payload" | jq --arg k "$1" --arg v "$2" '. + {($k): $v}')
        shift 2
    done
    wp_state_write "$payload"
}

wp_state_clear() {
    rm -f "$WP_STATE_FILE"
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------

wp_outputs_wayland() {
    local names=""
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && wp_have hyprctl; then
        names=$(hyprctl -j monitors 2>/dev/null | jq -r '.[].name' 2>/dev/null)
    fi
    if [[ -z "$names" ]] && [[ -n "${NIRI_SOCKET:-}" ]] && wp_have niri; then
        names=$(niri msg -j outputs 2>/dev/null | jq -r 'keys[]' 2>/dev/null)
    fi
    if [[ -z "$names" ]] && wp_have wlr-randr; then
        names=$(wlr-randr --json 2>/dev/null | jq -r '.[].name' 2>/dev/null)
    fi
    printf '%s\n' "$names" | sed '/^$/d'
}

wp_outputs_x11() {
    if ! wp_have xrandr; then
        return 0
    fi
    xrandr --query 2>/dev/null | awk '/ connected/ {print $1}' | sed '/^$/d'
}

# Outputs for the current session; empty means "let the backend decide".
wp_outputs() {
    case "$(wp_session)" in
        x11)     wp_outputs_x11 ;;
        wayland) wp_outputs_wayland ;;
        *)       wp_outputs_wayland; wp_outputs_x11 ;;
    esac
}

# Geometry of X11 outputs: "NAME WxH+X+Y" per line.
wp_outputs_geometry_x11() {
    wp_have xrandr || return 0
    xrandr --query 2>/dev/null | awk '
        / connected/ {
            name = $1
            for (i = 1; i <= NF; i++)
                if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) {
                    print name, $i
                    break
                }
        }'
}

# ---------------------------------------------------------------------------
# Renderer lifecycle
# ---------------------------------------------------------------------------

wp_pid_alive() {
    local pid="$1"
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

# /proc/<pid>/stat field 5 is the process group id.
wp_proc_pgid() {
    local pid="$1"
    local stat
    stat=$(cat "/proc/$pid/stat" 2>/dev/null) || return 1
    # The command name is in parentheses and may contain spaces, so split on
    # the last ")" before reading the fixed fields.
    stat="${stat##*) }"
    printf '%s\n' "$stat" | awk '{print $3}'
}

wp_proc_comm() {
    cat "/proc/$1/comm" 2>/dev/null || true
}

# Killing -PGID reaches the whole renderer tree (mpv under mpvpaper, the
# handler under xwinwrap). That is only safe when the recorded pid really is
# a group leader: a reused pid could otherwise take an unrelated group down,
# so the pgid and the command name are verified first.
wp_kill_group() {
    local pid="$1" expected_pgid="$2" expected_comm="$3" signal="${4:-TERM}"

    wp_pid_alive "$pid" || return 0

    local comm pgid
    comm=$(wp_proc_comm "$pid")
    if [[ -n "$expected_comm" && "$comm" != "$expected_comm" ]]; then
        wp_warn "pid $pid is '$comm', expected '$expected_comm'; leaving it alone"
        return 0
    fi

    pgid=$(wp_proc_pgid "$pid" 2>/dev/null || true)
    if [[ -n "$pgid" && "$pgid" == "$pid" && ( -z "$expected_pgid" || "$pgid" == "$expected_pgid" ) ]]; then
        kill "-$signal" -- "-$pid" 2>/dev/null || true
    else
        kill "-$signal" "$pid" 2>/dev/null || true
    fi
}

# The pid file records "pid pgid comm": the group is what gets signalled, the
# name guards against a stale pid having been reused by another program.
wp_pid_record() {
    local backend="$1" pid="$2"
    local pgid comm
    pgid=$(wp_proc_pgid "$pid" 2>/dev/null || printf '%s' "$pid")
    comm=$(wp_proc_comm "$pid")
    mkdir -p "$WP_PID_DIR"
    printf '%s %s %s\n' "$pid" "$pgid" "$comm" >"$WP_PID_DIR/$backend.pid"
}

wp_pid_forget() {
    rm -f "$WP_PID_DIR/$1.pid"
}

# An older manager version could leave a renderer running while losing its
# pid file (it overwrote the record instead of stopping the process first).
# Those orphans sit on the background forever and keep the newest wallpaper
# from being visible.
#
# Matching is done on the full command line because /proc/<pid>/comm is cut to
# 15 characters ("linux-wallpaper" for linux-wallpaperengine), which made
# `pgrep -x linux-wallpaperengine` silently match nothing.
wp_sweep_orphans() {
    local backend="$1"
    local pattern
    case "$backend" in
        engine) pattern="linux-wallpaperengine" ;;
        video)  pattern="mpvpaper" ;;
        *)      return 0 ;;
    esac

    local pid cmdline
    while IFS= read -r pid; do
        [[ -n "$pid" ]] || continue
        cmdline=$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null) || continue
        # Only the manager's own invocation carries these flags.
        [[ "$cmdline" == *"--silent --fps"* || "$cmdline" == *"no-audio loop-playlist"* ]] || continue
        wp_log warn "stopping orphaned $backend renderer (pid $pid)"
        wp_kill_group "$pid" "" "" TERM
    done < <(pgrep -f "$pattern" 2>/dev/null)
}

# Stop one renderer. Every backend the manager starts is recorded with its
# pid, group id and command name, so this never has to guess by process name:
# a preview the user opened by hand keeps running.
#
# A plan may spawn several processes (X11 video starts one xwinwrap per
# monitor) and they are stored as "<backend>.pid", "<backend>.2.pid", ...
# Every record for the backend is drained.
wp_stop_backend() {
    local backend="$1"
    local pidfile pid pgid comm

    for pidfile in "$WP_PID_DIR/$backend.pid" "$WP_PID_DIR/$backend".*.pid; do
        [[ -r "$pidfile" ]] || continue
        read -r pid pgid comm <"$pidfile" || true
        if wp_pid_alive "$pid"; then
            wp_kill_group "$pid" "$pgid" "$comm" TERM
            local waited=0
            while wp_pid_alive "$pid" && ((waited < 20)); do
                sleep 0.1
                waited=$((waited + 1))
            done
            wp_pid_alive "$pid" && wp_kill_group "$pid" "$pgid" "$comm" KILL
        fi
        rm -f "$pidfile"
    done

    # neowall is a singleton with its own pid file; `neowall kill` is the only
    # way it releases the daemon state, and it can only ever stop neowall.
    if [[ "$backend" == "shader" ]] && wp_have neowall; then
        neowall kill >/dev/null 2>&1 || true
    fi
    return 0
}
wp_stop_all_live() {
    wp_stop_backend video
    wp_stop_backend engine
    wp_stop_backend shader
}

wp_awww_running() {
    wp_have awww && awww query >/dev/null 2>&1
}

# Only a daemon this manager started is ours to stop. The pid is recorded when
# the daemon is launched, exactly like every other backend; a `pgrep -x
# awww-daemon` here would also match a daemon started by hand — or by anything
# else on the machine, which is how a test run could take down the live
# wallpaper.
WP_AWWW_PID_FILE="$WP_PID_DIR/awww.pid"

wp_awww_daemon_pid() {
    [[ -r "$WP_AWWW_PID_FILE" ]] || return 0
    local pid pgid comm
    read -r pid pgid comm <"$WP_AWWW_PID_FILE" || true
    [[ -n "$pid" ]] || return 0
    wp_pid_alive "$pid" || return 0
    # A recycled pid must not be mistaken for the daemon.
    [[ -n "$comm" && "$(wp_proc_comm "$pid")" != "$comm" ]] && return 0
    printf '%s\n' "$pid"
}

wp_record_awww_daemon() {
    local pid pgid comm
    pid=$(pgrep -x awww-daemon 2>/dev/null | head -n1)
    [[ -n "$pid" ]] || return 0
    pgid=$(wp_proc_pgid "$pid")
    comm=$(wp_proc_comm "$pid")
    printf '%s %s %s\n' "$pid" "${pgid:-$pid}" "${comm:-awww-daemon}" \
        >"$WP_AWWW_PID_FILE"
}

wp_stop_awww_daemon() {
    local pid
    pid=$(wp_awww_daemon_pid)
    [[ -z "$pid" ]] && return 0
    wp_log info "stopping awww-daemon (pid $pid) while a live renderer owns the background"
    kill "$pid" 2>/dev/null || true
    local waited=0
    while wp_pid_alive "$pid" && ((waited < 20)); do
        sleep 0.1
        waited=$((waited + 1))
    done
    wp_pid_alive "$pid" && kill -9 "$pid" 2>/dev/null || true
    rm -f "$WP_AWWW_PID_FILE"
    return 0
}

wp_start_awww_daemon() {
    # Already answering: reuse it. It is not ours, so it is not recorded and
    # never stopped by this manager.
    wp_awww_running && return 0
    wp_have awww-daemon || return 1
    local launcher="$WP_BIN_DIR/uwsm-launcher.sh"
    if [[ -x "$launcher" ]] && command -v uwsm >/dev/null 2>&1; then
        sh "$launcher" -t service -s s awww-daemon >/dev/null 2>&1 &
    else
        awww-daemon >/dev/null 2>&1 &
    fi

    local waited=0
    while ((waited < 40)); do
        if wp_awww_running; then
            wp_record_awww_daemon
            return 0
        fi
        sleep 0.15
        waited=$((waited + 1))
    done
    return 1
}

# Spawn a long-running renderer detached from the caller, with its output in
# the manager log. The child writes its own pid before exec'ing, so the record
# stays correct even when setsid forks.
wp_spawn() {
    local pidfile="$1"
    shift
    local log="$WP_STATE_DIR/renderer.log"
    rm -f "$pidfile"
    setsid sh -c 'printf "%s\n" "$$" >"$1"; shift; exec "$@"' _ "$pidfile" "$@" \
        >>"$log" 2>&1 &

    # Give the child a moment to publish the pid; the caller reads it from the
    # file, not from $!.
    local waited=0
    while [[ ! -s "$pidfile" ]] && ((waited < 20)); do
        sleep 0.05
        waited=$((waited + 1))
    done
    [[ -s "$pidfile" ]] && cat "$pidfile"
}

# ---------------------------------------------------------------------------
# Small JSON helpers
# ---------------------------------------------------------------------------

# wp_json_cmd a b c -> ["a","b","c"]
# The "--" matters: without it jq parses an argument such as --resize as its
# own option and the whole array is lost.
wp_json_cmd() {
    jq -cn --args '$ARGS.positional' -- "$@"
}

wp_realpath() {
    local path="$1"
    if wp_have realpath; then
        realpath -- "$path" 2>/dev/null || printf '%s\n' "$path"
    else
        printf '%s\n' "$path"
    fi
}
