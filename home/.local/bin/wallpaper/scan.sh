#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Source discovery: which wallpaper kinds exist, where they live and how a
# path is turned into a menu entry.

wp_kind_valid() {
    local kind="$1" known
    for known in "${WP_KINDS[@]}"; do
        [[ "$known" == "$kind" ]] && return 0
    done
    return 1
}

wp_ext_matches() {
    local ext="${1,,}" list="$2" candidate
    for candidate in $list; do
        [[ "$ext" == "$candidate" ]] && return 0
    done
    return 1
}

# Directory that holds Wallpaper Engine projects (a directory with project.json).
wp_is_engine_dir() {
    local dir="$1"
    [[ -d "$dir" && -f "$dir/project.json" ]]
}

wp_is_shader_file() {
    local file="$1"
    case "${file,,}" in
        *.glsl|*.neowall) return 0 ;;
    esac
    return 1
}

# Every wallpaper project has a "type". The workshop folder also receives
# things that are not wallpapers:
#
#   * assets (category "Asset") such as "Basic Visualizer" — effect files that
#     other wallpapers depend on;
#   * presets ("Abstract Colours" and friends) — a "preset" block plus a
#     "dependency" pointing at the wallpaper they recolour, with no type.
#
# linux-wallpaperengine refuses both with "Project type missing", so they must
# not show up as selectable wallpapers.
#
# The engine also crashes on "web" wallpapers (an index.html scene): "close
# symbol missing" and a core dump. Only the types it really renders are
# accepted.
WP_ENGINE_TYPES="scene video application"

wp_engine_is_playable() {
    local dir="$1"
    local project="$dir/project.json"
    [[ -r "$project" ]] || return 1

    # Two separate jq calls: a single `read` from a process substitution
    # silently leaves the variables empty when the subshell exits early.
    local type category
    type=$(jq -r '.type // empty' "$project" 2>/dev/null)
    category=$(jq -r '.category // empty' "$project" 2>/dev/null)

    [[ -n "$type" ]] || return 1
    [[ "${category,,}" == "asset" ]] && return 1

    local known
    for known in $WP_ENGINE_TYPES; do
        [[ "${type,,}" == "$known" ]] && return 0
    done
    return 1
}

wp_detect_kind() {
    local path="$1"
    local base="${path##*/}"

    if [[ -d "$path" ]]; then
        if wp_is_engine_dir "$path"; then
            printf 'engine\n'
        elif [[ -f "$path/shader.json" || -f "$path/manifest.json" ]]; then
            printf 'shader\n'
        else
            local child
            for child in "$path"/*; do
                [[ -e "$child" ]] || continue
                if wp_is_engine_dir "$child"; then
                    printf 'engine\n'
                    return 0
                fi
            done
            printf 'unknown\n'
        fi
        return 0
    fi

    if [[ ! -f "$path" ]]; then
        printf 'unknown\n'
        return 0
    fi

    local ext="${base##*.}"
    if wp_ext_matches "$ext" "$WALLPAPER_IMAGE_EXTS"; then
        printf 'image\n'
    elif wp_ext_matches "$ext" "$WALLPAPER_VIDEO_EXTS"; then
        printf 'video\n'
    elif wp_is_shader_file "$path"; then
        printf 'shader\n'
    else
        printf 'unknown\n'
    fi
}

# Print every wallpaper of one kind, one path per line.
# Directories that do not exist are skipped silently: the defaults mention
# paths such as the Steam workshop that only exist after Wallpaper Engine ran.
wp_scan_kind() {
    local kind="$1"
    local dir child

    case "$kind" in
        image|video)
            local exts="$WALLPAPER_IMAGE_EXTS"
            [[ "$kind" == "video" ]] && exts="$WALLPAPER_VIDEO_EXTS"
            local dirs=("${WALLPAPER_IMAGE_DIRS[@]}")
            [[ "$kind" == "video" ]] && dirs=("${WALLPAPER_VIDEO_DIRS[@]}")
            local -a find_args=()
            for dir in "${dirs[@]}"; do
                dir=$(wp_expand_path "$dir")
                [[ -d "$dir" ]] || continue
                find_args+=("$dir")
            done
            ((${#find_args[@]})) || return 0
            find -L "${find_args[@]}" -maxdepth 2 -type f -print0 2>/dev/null |
                while IFS= read -r -d '' child; do
                    local ext="${child##*.}"
                    wp_ext_matches "$ext" "$exts" && printf '%s\n' "$child"
                done
            ;;
        engine)
            # ~/.steam/steam is a symlink to ~/.local/share/Steam, so both
            # default paths feed the same folder. Resolve each root and keep a
            # list of seen project directories, otherwise every scene shows up
            # twice in the picker.
            local -A seen_engine=()
            local project
            for dir in "${WALLPAPER_ENGINE_DIRS[@]}"; do
                dir=$(wp_realpath "$(wp_expand_path "$dir")")
                [[ -d "$dir" ]] || continue
                if wp_is_engine_dir "$dir"; then
                    if [[ -z "${seen_engine[$dir]:-}" ]]; then
                        seen_engine[$dir]=1
                        printf '%s\n' "$dir"
                    fi
                    continue
                fi
                for child in "$dir"/*/; do
                    child=$(wp_realpath "${child%/}")
                    [[ -d "$child" ]] || continue
                    wp_is_engine_dir "$child" || continue
                    wp_engine_is_playable "$child" || continue
                    [[ -n "${seen_engine[$child]:-}" ]] && continue
                    seen_engine[$child]=1
                    printf '%s\n' "$child"
                done
            done
            ;;
        shader)
            for dir in "${WALLPAPER_SHADER_DIRS[@]}"; do
                dir=$(wp_expand_path "$dir")
                [[ -d "$dir" ]] || continue
                while IFS= read -r -d '' child; do
                    if [[ -d "$child" ]]; then
                        if [[ -f "$child/shader.json" || -f "$child/manifest.json" ]]; then
                            printf '%s\n' "$child"
                        fi
                        continue
                    fi
                    # Only shader files count: a README or a stray text file in
                    # the shader folder must not become a selectable entry.
                    case "${child,,}" in
                        *.glsl|*.neowall)
                            ;;
                        *)
                            continue
                            ;;
                    esac
                    # Prefer the plain .glsl twin: a packaged .neowall next to
                    # it is the same wallpaper with extra passes.
                    local twin="${child%.neowall}.glsl"
                    if [[ "${child,,}" == *.neowall && -f "$twin" ]]; then
                        continue
                    fi
                    printf '%s\n' "$child"
                done < <(find -L "$dir" -maxdepth 2 -print0 2>/dev/null)
            done
            ;;
        *)
            return 1
            ;;
    esac
}

# Human title for an entry: the file stem, the workshop project title or the
# shader name.
wp_entry_title() {
    local kind="$1" path="$2"
    local base="${path##*/}"

    case "$kind" in
        engine)
            local title=""
            if [[ -f "$path/project.json" ]]; then
                title=$(jq -r '.title // empty' "$path/project.json" 2>/dev/null)
            fi
            [[ -n "$title" ]] || title="$base"
            printf '%s\n' "$title"
            ;;
        shader)
            printf '%s\n' "${base%.glsl}" | sed 's/\.neowall$//'
            ;;
        *)
            printf '%s\n' "$base"
            ;;
    esac
}

# Stable identifier used by state.json and the QML model: the workshop folder
# name for Wallpaper Engine projects, the path itself everywhere else (the
# selector works with paths, so no realpath round-trip per entry is needed).
wp_entry_id() {
    local kind="$1" path="$2"
    if [[ "$kind" == "engine" ]]; then
        printf '%s\n' "${path##*/}"
        return 0
    fi
    printf '%s\n' "$path"
}

# wp_scan_json <kind> [with-thumbs]
# Emits [{kind,id,title,path,thumb}] for the selectors.
wp_scan_json() {
    local kind="$1" with_thumbs="${2:-0}"
    local path title thumb entry_json entries=""

    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        title=$(wp_entry_title "$kind" "$path")
        thumb=""
        if [[ "$with_thumbs" == "1" ]] && declare -F wp_thumb_for >/dev/null; then
            thumb=$(wp_thumb_for "$kind" "$path" 2>/dev/null)
        fi
        entry_json=$(jq -cn \
            --arg kind "$kind" \
            --arg id "$(wp_entry_id "$kind" "$path")" \
            --arg title "$title" \
            --arg path "$path" \
            --arg thumb "$thumb" \
            '{kind:$kind, id:$id, title:$title, path:$path, thumb:$thumb}')
        entries+="$entry_json"$'\n'
    done < <(wp_scan_kind "$kind")

    if [[ -z "$entries" ]]; then
        printf '[]\n'
        return 0
    fi
    printf '%s' "$entries" | jq -s 'sort_by(.title | ascii_downcase)'
}

# Random entry of a kind. Prefers nothing: an empty result tells the caller
# that the source directories hold no files.
wp_random_path() {
    local kind="$1"
    local -a candidates=()
    local path
    while IFS= read -r path; do
        [[ -n "$path" ]] && candidates+=("$path")
    done < <(wp_scan_kind "$kind")
    ((${#candidates[@]})) || return 1
    printf '%s\n' "${candidates[RANDOM % ${#candidates[@]}]}"
}

# All kinds that currently have at least one entry (newline separated).
wp_available_kinds() {
    local kind
    for kind in "${WP_KINDS[@]}"; do
        if [[ -n "$(wp_scan_kind "$kind" | head -n1)" ]]; then
            printf '%s\n' "$kind"
        fi
    done
}

# Accept a workshop id, a folder name or a full path; print the project
# directory when it can be found, otherwise the original argument so
# linux-wallpaperengine can still look the id up on its own.
wp_resolve_engine_source() {
    local src="$1" dir
    if [[ -d "$src" ]]; then
        printf '%s\n' "$(wp_realpath "$src")"
        return 0
    fi
    for dir in "${WALLPAPER_ENGINE_DIRS[@]}"; do
        dir=$(wp_expand_path "$dir")
        [[ -d "$dir/$src" ]] || continue
        if wp_is_engine_dir "$dir/$src"; then
            printf '%s\n' "$dir/$src"
            return 0
        fi
    done
    printf '%s\n' "$src"
}

# Accept a bare shader name; print a readable file when one exists.
wp_resolve_shader_source() {
    local src="$1" dir candidate
    if [[ -f "$src" ]]; then
        wp_realpath "$src"
        return 0
    fi
    for dir in "${WALLPAPER_SHADER_DIRS[@]}"; do
        dir=$(wp_expand_path "$dir")
        [[ -d "$dir" ]] || continue
        for candidate in "$dir/$src" "$dir/$src.glsl" "$dir/$src.neowall"; do
            if [[ -f "$candidate" ]]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
    done
    printf '%s\n' "$src"
}
