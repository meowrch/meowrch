#!/bin/bash

# niri watches its config file AND every included file (theme.kdl is
# rendered by pawlette from theme.kdl.pawlette) and live-reloads on any
# change — there is no "reload" action to call, so this plugin only makes
# sure a running session gets a smooth screen transition feedback.
if pgrep -x "niri" > /dev/null; then
    if command -v niri &> /dev/null; then
        niri msg action do-screen-transition --delay-ms 200 2>/dev/null
    fi
fi
