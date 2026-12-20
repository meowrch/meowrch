#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# OCR: select a screen region, recognise its text and copy it to the clipboard.
#
#   Wayland: slurp -> grim  -> tesseract -> wl-copy
#   X11:     slop  -> maim  -> tesseract -> xclip
#
# tesseract is the only heavy dependency; the screen capture tools are already
# installed for screenshots. Languages default to eng+rus and can be changed
# with OCR_LANGS.

# The colour comes from the Pawlette palette so the selection matches the
# screenshot tool; a cancelled selection must stay silent.
PALETTE_FILE="$HOME/.local/state/pawlette/active_palette.json"
if [[ -r "$PALETTE_FILE" ]]; then
    HEX_COLOR=$(jq -r '.color_primary' "$PALETTE_FILE" 2>/dev/null | tr -d '#[:space:]')
fi
HEX_COLOR="${HEX_COLOR:-b4befe}"

OCR_LANGS="${OCR_LANGS:-eng+rus}"
TEMP_IMAGE="/tmp/ocr-region-$$.png"
trap 'rm -f "$TEMP_IMAGE"' EXIT

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2" 2>/dev/null
    return 0
}

fail() {
    echo "ocr: $1" >&2
    notify "OCR" "$1"
    exit 1
}

# Wayland vs X11 exactly like screenshot.sh: WAYLAND_DISPLAY is the reliable
# signal on a Hyprland session, DISPLAY alone means a plain X11 one.
if [[ -n "$WAYLAND_DISPLAY" ]]; then
    SELECT_TOOL="slurp"
    CAPTURE_TOOL="grim"
    COPY_TOOL="wl-copy"
else
    SELECT_TOOL="slop"
    CAPTURE_TOOL="maim"
    COPY_TOOL="xclip"
fi

missing=""
for tool in "$SELECT_TOOL" "$CAPTURE_TOOL" tesseract "$COPY_TOOL"; do
    command -v "$tool" >/dev/null 2>&1 || missing="${missing}${missing:+, }$tool"
done
[[ -z "$missing" ]] || fail "missing required tool(s): $missing"

# An optional geometry argument skips the interactive selection, which makes
# the pipeline testable without a compositor.
GEOMETRY="${1:-}"
if [[ -z "$GEOMETRY" ]]; then
    if [[ "$SELECT_TOOL" == "slurp" ]]; then
        COLOR_BACKGROUND="${HEX_COLOR}1a"
        COLOR_BORDER="${HEX_COLOR}ff"
        # Esc makes slurp exit non-zero and print nothing: treat as cancel.
        GEOMETRY=$(slurp -b "$COLOR_BACKGROUND" -c "$COLOR_BORDER" -w 3) || exit 0
    else
        GEOMETRY=$(slop -f '%wx%h+%x+%y' -c "0.71,0.75,1,0.7" -l -b 3) || exit 0
    fi
    [[ -n "$GEOMETRY" ]] || exit 0
fi

# Give the compositor a frame to hide the selection overlay before capturing,
# otherwise the dashed border ends up inside the recognised text.
sleep 0.2

if [[ "$CAPTURE_TOOL" == "grim" ]]; then
    grim -g "$GEOMETRY" "$TEMP_IMAGE" || exit 0
else
    maim -g "$GEOMETRY" "$TEMP_IMAGE" || exit 0
fi
[[ -s "$TEMP_IMAGE" ]] || exit 0

TEXT=$(tesseract "$TEMP_IMAGE" - -l "$OCR_LANGS" 2>/dev/null)
# tesseract appends a trailing newline; trim both ends before checking.
TEXT=$(printf '%s' "$TEXT" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
[[ -n "$TEXT" ]] || fail "no text found in the selected region"

if [[ "$COPY_TOOL" == "wl-copy" ]]; then
    printf '%s' "$TEXT" | wl-copy
else
    printf '%s' "$TEXT" | xclip -selection clipboard
fi

notify "OCR" "Extracted $(printf '%s' "$TEXT" | wc -c) characters, copied to clipboard"
