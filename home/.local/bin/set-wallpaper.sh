#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Compatibility wrapper for call sites that still use set-wallpaper.sh.
# The work happens in meowrch-wallpaper.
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
        # No argument means restore.
        exec "$MANAGER" restore
        ;;
    --stop)
        exec "$MANAGER" stop
        ;;
    *)
        exec "$MANAGER" apply -- "$@"
        ;;
esac
