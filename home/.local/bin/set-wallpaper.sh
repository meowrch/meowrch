#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Compatibility wrapper. Every session starter, the mewline bar and the
# quickshell widgets keep calling this script; the actual work (choosing the
# awww/feh/mpvpaper/linux-wallpaperengine/neowall backend, keeping exactly one
# renderer alive and updating .current.wall) lives in meowrch-wallpaper.

# The manager lives next to this wrapper in the repo and after installation,
# so look there first: XDG_BIN_HOME may point somewhere else on a dev checkout.
#
# The bspwm autostart runs this script as `sh set-wallpaper.sh`, and dash-like
# shells (or bash in POSIX mode) do not define BASH_SOURCE. $0 is correct in
# both cases because the script is always invoked by path, never sourced.
SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
MANAGER="$SELF_DIR/meowrch-wallpaper"
if [ ! -x "$MANAGER" ]; then
    MANAGER="${XDG_BIN_HOME:-$HOME/bin}/meowrch-wallpaper"
fi

if [ ! -x "$MANAGER" ]; then
    echo "meowrch-wallpaper is missing at $MANAGER" >&2
    exit 1
fi

case "${1:-}" in
    --current|--restore|"")
        # No argument used to be an error; treating it as "restore" lets the
        # old call sites keep working either way.
        exec "$MANAGER" restore
        ;;
    --stop)
        exec "$MANAGER" stop
        ;;
    *)
        exec "$MANAGER" apply -- "$@"
        ;;
esac
