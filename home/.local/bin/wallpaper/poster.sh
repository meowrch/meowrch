#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Preview and poster generation. Live wallpapers cannot be rendered by
# awww/feh/hyprlock, so the manager keeps one still frame ("poster") and
# points ~/.local/share/wallpapers/.current.wall at it.

WP_THUMB_SIZE=500
WP_THUMB_RADIUS=15
WP_SHADER_THUMB_SIZE=480x270

wp_hash_path() {
    local path="$1"
    wp_realpath "$path" | tr -d '\n' | md5sum | awk '{print $1}'
}

# project.json "preview" is relative to the project directory.
wp_engine_preview() {
    local dir="$1"
    local preview=""
    if [[ -f "$dir/project.json" ]]; then
        preview=$(jq -r '.preview // empty' "$dir/project.json" 2>/dev/null)
    fi
    if [[ -n "$preview" && -f "$dir/$preview" ]]; then
        printf '%s\n' "$dir/$preview"
        return 0
    fi
    local candidate
    for candidate in preview.jpg preview.png preview.jpeg preview.gif; do
        if [[ -f "$dir/$candidate" ]]; then
            printf '%s\n' "$dir/$candidate"
            return 0
        fi
    done
    return 1
}

# Rounds the corners of a 500x500 PNG in place, when ImageMagick is there.
wp_round_png() {
    local file="$1"
    wp_have magick || return 0
    local tmp="${file%.png}.rounded.png"
    if magick "$file" \
        \( +clone -alpha extract \
            \( -size "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}" xc:black \
                -draw "fill white roundrectangle 0,0 $((WP_THUMB_SIZE - 1)),$((WP_THUMB_SIZE - 1)) $WP_THUMB_RADIUS,$WP_THUMB_RADIUS" \
            \) -compose multiply -composite \
        \) -alpha off -compose copyopacity -composite "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$file"
    else
        rm -f "$tmp"
    fi
}

# wp_generate_thumbnail <kind> <path> <out.png>
wp_generate_thumbnail() {
    local kind="$1" path="$2" out="$3"
    local raw="${out%.png}.raw.png"
    local preview

    case "$kind" in
        image)
            wp_have magick || { wp_warn "ImageMagick is required for image thumbnails"; return 1; }
            magick "$path" -resize "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}^" \
                -gravity center -extent "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}" \
                -format png "$raw" 2>/dev/null || return 1
            ;;
        video)
            wp_have ffmpeg || { wp_warn "ffmpeg is required for video thumbnails"; return 1; }
            rm -f "$raw"
            ffmpeg -hide_banner -loglevel error -y -ss 2 -i "$path" -frames:v 1 \
                -vf "scale=$WP_THUMB_SIZE:$WP_THUMB_SIZE:force_original_aspect_ratio=increase,crop=$WP_THUMB_SIZE:$WP_THUMB_SIZE" \
                "$raw" 2>/dev/null || true
            if [[ ! -s "$raw" ]]; then
                # Short clips have no frame two seconds in; take the first one.
                ffmpeg -hide_banner -loglevel error -y -i "$path" -frames:v 1 \
                    -vf "scale=$WP_THUMB_SIZE:$WP_THUMB_SIZE:force_original_aspect_ratio=increase,crop=$WP_THUMB_SIZE:$WP_THUMB_SIZE" \
                    "$raw" 2>/dev/null || true
            fi
            [[ -s "$raw" ]] || return 1
            ;;
        engine)
            preview=$(wp_engine_preview "$path") || return 1
            case "${preview,,}" in
                *.gif)
                    wp_have ffmpeg || return 1
                    ffmpeg -hide_banner -loglevel error -y -i "$preview" -frames:v 1 \
                        -vf "scale=$WP_THUMB_SIZE:$WP_THUMB_SIZE:force_original_aspect_ratio=increase,crop=$WP_THUMB_SIZE:$WP_THUMB_SIZE" \
                        "$raw" 2>/dev/null || return 1
                    ;;
                *)
                    wp_have magick || return 1
                    magick "$preview" -resize "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}^" \
                        -gravity center -extent "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}" \
                        -format png "$raw" 2>/dev/null || return 1
                    ;;
            esac
            ;;
        shader)
            wp_have neowall || { wp_warn "neowall is required for shader previews"; return 1; }
            # Same reasoning as the poster: render a moment in, and treat an
            # all-black frame as a miss so the preview is never a black square.
            local thumb_time rendered=0
            for thumb_time in "${WALLPAPER_SHADER_POSTER_TIME:-2}" 0 5; do
                neowall render "$path" --size "$WP_SHADER_THUMB_SIZE" --time "$thumb_time" \
                    -o "$raw" >/dev/null 2>&1 || continue
                if [[ -s "$raw" ]] && ! wp_is_black_image "$raw"; then
                    rendered=1
                    break
                fi
            done
            ((rendered)) || return 1
            if wp_have magick; then
                local scaled="${raw%.png}.scaled.png"
                magick "$raw" -resize "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}^" \
                    -gravity center -extent "${WP_THUMB_SIZE}x${WP_THUMB_SIZE}" \
                    -format png "$scaled" 2>/dev/null && mv -f "$scaled" "$raw"
            fi
            ;;
        *)
            return 1
            ;;
    esac

    [[ -f "$raw" ]] || return 1
    mv -f "$raw" "$out"
    wp_round_png "$out"
    return 0
}

# wp_thumb_path <out-var> <kind> <path> — share the canonical cache key
# without an extra command substitution for each list entry.
wp_thumb_path() {
    printf -v "$1" '%s/%s/%s.png' "$WP_THUMB_DIR" "$2" "$(wp_hash_path "$3")"
}

wp_thumb_is_fresh() {
    local path="$1" thumb="$2"
    [[ -s "$thumb" ]] || return 1
    if [[ -d "$path" ]]; then
        # A project preview tracks edits to project.json, not the directory mtime.
        [[ ! -f "$path/project.json" || "$thumb" -nt "$path/project.json" ]]
    else
        [[ "$thumb" -nt "$path" ]]
    fi
}

# wp_thumb_for <kind> <path> — cached preview, empty on failure.
wp_thumb_for() {
    local kind="$1" path="$2" thumb
    wp_thumb_path thumb "$kind" "$path"
    if wp_thumb_is_fresh "$path" "$thumb"; then
        printf '%s\n' "$thumb"
        return 0
    fi
    mkdir -p "${thumb%/*}" 2>/dev/null || return 1

    local tmp="$thumb.$$.tmp.png"
    if wp_generate_thumbnail "$kind" "$path" "$tmp"; then
        mv -f "$tmp" "$thumb"
        printf '%s\n' "$thumb"
    else
        rm -f "$tmp" "$thumb"
        return 1
    fi
}

# A fully black render means the shader had nothing to draw at that moment.
# ImageMagick's mean is the cheap check; without it the file size is a rough
# proxy (a real 1080p frame never compresses to a kilobyte).
wp_is_black_image() {
    local file="$1"
    if wp_have magick; then
        local mean
        mean=$(magick "$file" -format '%[fx:mean]' info: 2>/dev/null)
        [[ -n "$mean" ]] && awk -v m="$mean" 'BEGIN { exit !(m < 0.0005) }'
        return
    fi
    [[ $(stat -c%s "$file" 2>/dev/null || echo 1) -lt 20000 ]]
}

# wp_make_poster <kind> <path> — prints the still frame to point
# .current.wall at: the source itself for images, a generated PNG otherwise.
wp_make_poster() {
    local kind="$1" path="$2"
    local out="$WP_STATE_DIR/poster.png"
    local preview

    case "$kind" in
        image)
            # Never copy: hyprlock, rofi and pawlette can read the original.
            printf '%s\n' "$path"
            return 0
            ;;
        video)
            wp_have ffmpeg || return 1
            rm -f "$out"
            # -ss 2 skips the first frames, but a video shorter than that
            # still exits 0 with no file written: the file has to be checked,
            # not the exit status, before giving up on the seek.
            ffmpeg -hide_banner -loglevel error -y -ss 2 -i "$path" -frames:v 1 \
                -vf "scale='min($WALLPAPER_POSTER_WIDTH,iw)':-2" "$out" 2>/dev/null || true
            if [[ ! -s "$out" ]]; then
                ffmpeg -hide_banner -loglevel error -y -i "$path" -frames:v 1 \
                    -vf "scale='min($WALLPAPER_POSTER_WIDTH,iw)':-2" "$out" 2>/dev/null || true
            fi
            [[ -s "$out" ]] || return 1
            ;;
        engine)
            preview=$(wp_engine_preview "$path") || return 1
            rm -f "$out"
            case "${preview,,}" in
                *.gif)
                    wp_have ffmpeg || return 1
                    ffmpeg -hide_banner -loglevel error -y -i "$preview" -frames:v 1 "$out" 2>/dev/null || return 1
                    ;;
                *)
                    if wp_have magick; then
                        magick "$preview" "png:$out" 2>/dev/null || return 1
                    else
                        out="$WP_STATE_DIR/poster.${preview##*.}"
                        rm -f "$WP_STATE_DIR"/poster.*
                        cp -f "$preview" "$out" 2>/dev/null || return 1
                    fi
                    ;;
            esac
            ;;
        shader)
            wp_have neowall || return 1
            rm -f "$out"
            # --time matters: at the default moment some shaders have not
            # produced a frame yet and the PNG comes out fully black. A
            # couple of seconds in, most animations are past their fade-in.
            local render_time
            for render_time in "${WALLPAPER_SHADER_POSTER_TIME:-2}" 0 5; do
                neowall render "$path" --size "${WALLPAPER_POSTER_WIDTH}x${WALLPAPER_POSTER_HEIGHT}" \
                    --time "$render_time" -o "$out" >/dev/null 2>&1 || continue
                # A black frame is a failed poster, not a valid one.
                if [[ -s "$out" ]] && ! wp_is_black_image "$out"; then
                    printf '%s\n' "$out"
                    return 0
                fi
            done
            return 1
            ;;
        *)
            return 1
            ;;
    esac

    [[ -s "$out" ]] || return 1
    printf '%s\n' "$out"
}

# Dynamic theme: recolour the desktop from the still frame, because pawlette
# cannot extract a palette from a running renderer.
wp_pawlette_hook() {
    local image="$1"
    local state_file="$HOME/.local/state/meowrch/dynamic_theme"
    [[ -r "$state_file" ]] || return 0
    [[ "$(tr -d '[:space:]' <"$state_file")" == "1" ]] || return 0
    wp_have pawlette || return 0
    pawlette apply image "$image" >/dev/null 2>&1 &
}
