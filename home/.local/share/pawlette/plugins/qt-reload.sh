#!/usr/bin/env bash
# pawlette plugin: qt-reload
#
# qt5ct / qt6ct have no live-reload API: a Qt app reads the palette once, when
# it starts. This plugin does what is possible without them:
#   * broadcast a KDE colour-change notification, which repaints KDE/Qt apps
#     that listen to it (Dolphin, Kate, KDialog, ...);
#   * switch open Konsole sessions to the generated scheme via konsoleprofile;
#   * restart xsettingsd so GTK/xsettings consumers re-read the palette.
#
# Everything is guarded: a missing binary or a stopped app is not an error.

set -o pipefail

have() { command -v "$1" >/dev/null 2>&1; }

# --- KDE apps --------------------------------------------------------------
# org.kde.KGlobalSettings.notifyChange asks running KDE apps to reload their
# palette. Only the dbus daemon is required; apps that are not running ignore
# the broadcast.
if have qdbus6 || have qdbus; then
    QDBUS="qdbus6"
    have "$QDBUS" || QDBUS="qdbus"
    # 0 = PaletteChanged, 0 = no extra info
    "$QDBUS" org.kde.KGlobalSettings /KGlobalSettings \
        org.kde.KGlobalSettings.notifyChange 0 0 >/dev/null 2>&1 || true
fi

# --- Konsole ---------------------------------------------------------------
# konsoleprofile talks to the *current* Konsole session over DBus; each
# session must be told separately, so enumerate them first.
if pgrep -x konsole >/dev/null 2>&1; then
    if have konsoleprofile; then
        konsoleprofile colors=Meowrch >/dev/null 2>&1 || true
    fi
    if have qdbus6; then
        for session in $(qdbus6 org.kde.konsole 2>/dev/null | grep -E '^/Sessions/[0-9]+$'); do
            qdbus6 org.kde.konsole "$session" setProfile Meowrch.profile >/dev/null 2>&1 || true
        done
    elif have qdbus; then
        for session in $(qdbus org.kde.konsole 2>/dev/null | grep -E '^/Sessions/[0-9]+$'); do
            qdbus org.kde.konsole "$session" setProfile Meowrch.profile >/dev/null 2>&1 || true
        done
    fi
fi

# --- GTK / xsettings -------------------------------------------------------
# adw-gtk3-recolor.sh and tela-folder.py already rewrite the configs; this
# makes xsettingsd consumers (Firefox chrome, some Java apps) re-read them.
if pgrep -x xsettingsd >/dev/null 2>&1; then
    pkill -HUP -x xsettingsd >/dev/null 2>&1 || true
fi

exit 0
