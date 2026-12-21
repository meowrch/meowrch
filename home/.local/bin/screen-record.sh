#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Screen recording with a start/stop toggle.
#
#   Wayland: wf-recorder
#   X11:     ffmpeg -f x11grab
#
# Files land in ~/Videos/Recordings (XDG_VIDEOS_DIR aware). The recorder writes
# its PID to a runtime file, which is the authoritative "is recording" signal:
# matching process names would also catch a recorder started by hand.
#
# Usage:
#   screen-record.sh           toggle: start if idle, stop if recording
#   screen-record.sh start     start (whole screen)
#   screen-record.sh region    start after selecting a region
#   screen-record.sh stop      stop
#   screen-record.sh status    print "idle" or "recording <seconds>"

DIR="${XDG_VIDEOS_DIR:-$HOME/Videos}/Recordings"
PID_FILE="${XDG_RUNTIME_DIR:-/tmp}/meowrch-screen-record.pid"
RUNTIME_FILE="${XDG_RUNTIME_DIR:-/tmp}/meowrch-screen-record.start"
LOG="${XDG_RUNTIME_DIR:-/tmp}/meowrch-screen-record.log"

SESSION_TYPE="${XDG_SESSION_TYPE:-}"
if [[ -z "$SESSION_TYPE" ]]; then
    if [[ -n "$WAYLAND_DISPLAY" ]]; then
        SESSION_TYPE="wayland"
    elif [[ -n "$DISPLAY" ]]; then
        SESSION_TYPE="x11"
    fi
fi

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2" 2>/dev/null
    return 0
}

fail() {
    echo "screen-record: $1" >&2
    notify "Screen record" "$1"
    exit 1
}

recorder_pid() {
    [[ -r "$PID_FILE" ]] || return 1
    local pid
    pid=$(tr -dc '0-9' <"$PID_FILE" 2>/dev/null)
    [[ -n "$pid" ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    printf '%s\n' "$pid"
}

stop_recording() {
    local pid
    pid=$(recorder_pid) || { rm -f "$PID_FILE" "$RUNTIME_FILE"; return 0; }
    # SIGINT lets the muxer write the file trailer; SIGTERM/SIGKILL leave a
    # truncated, unplayable recording. Escalate only when the recorder ignores
    # the interrupt (background jobs of a non-interactive shell inherit SIG_IGN).
    kill -INT "$pid" 2>/dev/null
    local waited=0
    while kill -0 "$pid" 2>/dev/null && ((waited < 50)); do
        sleep 0.1
        waited=$((waited + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null
        waited=0
        while kill -0 "$pid" 2>/dev/null && ((waited < 20)); do
            sleep 0.1
            waited=$((waited + 1))
        done
    fi
    if kill -0 "$pid" 2>/dev/null; then
        kill -KILL "$pid" 2>/dev/null
        sleep 0.2
    fi
    if kill -0 "$pid" 2>/dev/null; then
        fail "recorder $pid did not stop"
    fi
    rm -f "$PID_FILE" "$RUNTIME_FILE"
    notify "Screen record" "Saved to ${DIR##*/}"
}

elapsed() {
    [[ -r "$RUNTIME_FILE" ]] || { echo 0; return; }
    local start now
    start=$(tr -dc '0-9' <"$RUNTIME_FILE" 2>/dev/null)
    [[ -n "$start" ]] || { echo 0; return; }
    now=$(date +%s)
    echo $((now - start))
}

start_recording() {
    local mode="$1"
    command -v mkdir >/dev/null 2>&1 && mkdir -p "$DIR" || fail "cannot create $DIR"

    local region=""
    if [[ "$mode" == "region" ]]; then
        if [[ "$SESSION_TYPE" == "x11" ]]; then
            region=$(slop -f '%wx%h+%x+%y' -c "0.71,0.75,1,0.7" -l -b 3 2>/dev/null) || exit 0
        else
            region=$(slurp 2>/dev/null) || exit 0
        fi
        [[ -n "$region" ]] || exit 0
    fi

    local stamp file
    stamp=$(date +%Y-%m-%d-%H%M%S)
    file="$DIR/Recording-${stamp}.mkv"

    local cmd=()
    if [[ "$SESSION_TYPE" == "x11" ]]; then
        command -v ffmpeg >/dev/null 2>&1 || fail "install ffmpeg first"
        local size offset x y
        if [[ -n "$region" ]]; then
            # slop prints WxH+X+Y; x11grab wants :display+X,Y (comma, not plus).
            size="${region%%+*}"
            offset="${region#*+}"
            x="${offset%%+*}"
            y="${offset##*+}"
            cmd=(ffmpeg -y -f x11grab -framerate 30 -video_size "$size"
                 -i "${DISPLAY:-:0}+${x},${y}")
        else
            local dims
            dims=$(xdpyinfo 2>/dev/null | awk '/dimensions:/ {print $2; exit}')
            cmd=(ffmpeg -y -f x11grab -framerate 30 -video_size "${dims:-1920x1080}"
                 -i "${DISPLAY:-:0}")
        fi
        cmd+=(-c:v libx264 -preset veryfast -pix_fmt yuv420p "$file")
    else
        command -v wf-recorder >/dev/null 2>&1 || fail "install wf-recorder first"
        cmd=(wf-recorder -f "$file")
        [[ -n "$region" ]] && cmd+=(-g "$region")
    fi

    "${cmd[@]}" >>"$LOG" 2>&1 &
    local pid=$!
    printf '%s\n' "$pid" >"$PID_FILE"
    date +%s >"$RUNTIME_FILE"

    # A recorder that dies immediately (bad output path, missing codec) must
    # not leave the tile reporting "recording" forever.
    sleep 0.4
    if ! kill -0 "$pid" 2>/dev/null; then
        rm -f "$PID_FILE" "$RUNTIME_FILE"
        fail "recorder exited immediately, see $LOG"
    fi
    notify "Screen record" "Recording started"
}

case "${1:-toggle}" in
    status)
        if pid=$(recorder_pid); then
            echo "recording $(elapsed)"
        else
            echo idle
        fi
        ;;
    start)
        pid=$(recorder_pid) && fail "already recording"
        start_recording screen
        ;;
    region)
        pid=$(recorder_pid) && fail "already recording"
        start_recording region
        ;;
    stop)
        stop_recording
        ;;
    toggle|"")
        if pid=$(recorder_pid); then
            stop_recording
        else
            start_recording screen
        fi
        ;;
    *)
        echo "Usage: $0 [start|region|stop|status|toggle]" >&2
        exit 1
        ;;
esac
