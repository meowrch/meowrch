#!/usr/bin/env bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX

# Rofi wallpaper picker. The manager (meowrch-wallpaper) owns discovery,
# thumbnails and applying; this script only builds the two-level menu:
# source (photos/videos/Wallpaper Engine/shaders) -> wallpaper grid.

BIN="${XDG_BIN_HOME:-$HOME/bin}"
SELF_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
MANAGER="$SELF_DIR/../meowrch-wallpaper"
[[ -x "$MANAGER" ]] || MANAGER="$BIN/meowrch-wallpaper"

ROFI_THEME="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/selecting.rasi"

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/mewline/thumbs"
RANDOM_ICON="${DATA_HOME}/meowrch/assets/random.png"

KIND_LABELS=(photos videos "Wallpaper Engine" shaders)
KIND_KEYS=(image video engine shader)
KIND_ICONS=(image-x-generic video-x-generic applications-graphics preferences-desktop-theme)

declare -A KIND_ICON_PATH

# The GTK settings file is authoritative for the shell's own theme; gsettings
# is the fallback for GTK4 setups. Resolved once, because both cost ~50 ms.
detect_icon_theme() {
    local theme=""
    if [[ -r "$HOME/.config/gtk-3.0/settings.ini" ]]; then
        theme=$(sed -n 's/^gtk-icon-theme-name=//p' "$HOME/.config/gtk-3.0/settings.ini" | head -n1)
    fi
    if [[ -z "$theme" ]] && command -v gsettings >/dev/null 2>&1; then
        theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'")
    fi
    printf '%s\n' "$theme"
}

ICON_THEME=$(detect_icon_theme)

# All names on Inherits=, in order: pawlette's theme lists itself first.
icon_parent_themes() {
    local dir="$1"
    [[ -r "$dir/index.theme" ]] || return 0
    sed -n 's/^Inherits=//p' "$dir/index.theme" | head -n1 | tr ',' '\n' | tr -d ' '
}

# Look the icon up in the active theme and its whole inheritance chain, then
# in hicolor/Adwaita. Walking every theme under /usr/share/icons with find
# costs seconds and once made the menu feel hung; probing known paths is
# instant.
resolve_icon() {
    local name="$1"
    local dir size category ext candidate
    local data_dirs="${XDG_DATA_DIRS:-/usr/share}"
    local -a themes=()
    local -a roots=("$DATA_HOME/icons")
    local root

    for root in ${data_dirs//:/ }; do
        roots+=("$root/icons")
    done

    # Breadth-first through the inheritance chain, so a theme that declares
    # itself as its own parent cannot loop forever and the real parents are
    # still reached.
    local -a queue=("$ICON_THEME")
    local visited=" "
    local theme parent
    while ((${#queue[@]})); do
        theme="${queue[0]}"
        queue=("${queue[@]:1}")
        [[ -n "$theme" ]] || continue
        [[ "$visited" == *" $theme "* ]] && continue
        visited+="$theme "
        themes+=("$theme")

        for root in "${roots[@]}"; do
            [[ -d "$root/$theme" ]] || continue
            while IFS= read -r parent; do
                [[ -n "$parent" ]] && queue+=("$parent")
            done < <(icon_parent_themes "$root/$theme")
        done
    done
    themes+=(hicolor Adwaita AdwaitaLegacy)

    for theme in "${themes[@]}"; do
        for root in "${roots[@]}"; do
            dir="$root/$theme"
            [[ -d "$dir" ]] || continue
            for size in scalable 256 128 64 48 32 24 16; do
                for category in mimetypes apps categories places legacy; do
                    for ext in svg png; do
                        candidate="$dir/$size/$category/$name.$ext"
                        if [[ -f "$candidate" ]]; then
                            printf '%s\n' "$candidate"
                            return 0
                        fi
                    done
                done
            done
        done
    done
    return 0
}

for i in "${!KIND_KEYS[@]}"; do
    KIND_ICON_PATH[${KIND_KEYS[i]}]=$(resolve_icon "${KIND_ICONS[i]}")
done

kind_label() {
    case "$1" in
        image)  printf 'Photos' ;;
        video)  printf 'Videos' ;;
        engine) printf 'Wallpaper Engine' ;;
        shader) printf 'Shaders' ;;
        *)      printf '%s' "$1" ;;
    esac
}

# Manager must exist; without it the selector cannot discover live sources.
if [[ ! -x "$MANAGER" ]]; then
    rofi -dmenu -p "Wallpaper" -mesg "meowrch-wallpaper not found" </dev/null
    exit 1
fi

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Wallpaper Selector" "$@"
}

kind_install_hint() {
    case "$1" in
        video)  printf 'yay -S mpvpaper' ;;
        engine) printf 'yay -S linux-wallpaperengine-git' ;;
        shader) printf 'yay -S neowall-bin' ;;
        image)  printf 'sudo pacman -S awww feh' ;;
        *)      printf 'run: meowrch-wallpaper doctor' ;;
    esac
}

# Only diagnose an empty or failed list for the selected category.
report_kind_unavailable() {
    local kind="$1" reason="$2"
    local label doctor
    label=$(kind_label "$kind")
    if doctor=$("$MANAGER" doctor --json 2>/dev/null) &&
        jq -e --arg kind "$kind" \
            'any(.backends[]?; .name == $kind and .available == false)' \
            >/dev/null 2>&1 <<<"$doctor"; then
        notify "Backend not installed" "$label needs: $(kind_install_hint "$kind")"
    elif [[ "$reason" == "error" ]]; then
        notify "$label: could not list wallpapers" \
            "Run: meowrch-wallpaper list --kind $kind --json --with-thumbs"
    else
        notify "$label: no wallpapers" \
            "Add files to the folders in ~/.config/meowrch/wallpaper.conf"
    fi
}

# Show every category without scanning any wallpaper sources.
choose_source() {
    local entries=""
    local kind path label
    for kind in "${KIND_KEYS[@]}"; do
        label=$(kind_label "$kind")
        path="${KIND_ICON_PATH[$kind]}"
        if [[ -n "$path" ]]; then
            entries+="$label\x00icon\x1f$path\n"
        else
            entries+="$label\n"
        fi
    done

    # Random sits after the sources; picking a photo from a tab is the natural
    # way to leave a live wallpaper, so there is no "stop" entry here.
    entries+="Random wallpaper\x00icon\x1f$RANDOM_ICON\n"

    local selection
    selection=$(printf '%b' "$entries" | rofi -dmenu -i -p "Wallpaper" -theme "$ROFI_THEME")
    [[ -n "$selection" ]] || return 1

    case "$selection" in
        "Random wallpaper")
            printf 'random\n'
            ;;
        *)
            for kind in "${KIND_KEYS[@]}"; do
                if [[ "$(kind_label "$kind")" == "$selection" ]]; then
                    printf '%s\n' "$kind"
                    return 0
                fi
            done
            return 1
            ;;
    esac
}

# Entries of one kind with an icon per row. Icons are generated by the
# manager on demand; a row without a thumbnail is still selectable.
wallpaper_menu() {
    local kind="$1"
    local entries rows selection
    if ! entries=$("$MANAGER" list --kind "$kind" --json --with-thumbs 2>/dev/null) ||
        ! rows=$(jq -rs '
            if length == 1 and (.[0] | type) == "array" then
                .[0][] | [.title, .path, .thumb] | @tsv
            else
                error("expected a wallpaper list")
            end
        ' <<<"$entries" 2>/dev/null); then
        report_kind_unavailable "$kind" error
        return 1
    fi
    if [[ -z "$rows" ]]; then
        report_kind_unavailable "$kind" empty
        return 1
    fi

    local -a titles paths
    local i=0 title path thumb
    local list=""
    while IFS=$'\t' read -r title path thumb; do
        titles[i]="$title"
        paths[i]="$path"
        if [[ -n "$thumb" && -f "$thumb" ]]; then
            list+="$title\x00icon\x1f$thumb\n"
        else
            list+="$title\n"
        fi
        i=$((i + 1))
    done <<<"$rows"

    selection=$(printf '%b' "$list" | rofi -dmenu -i -p "$(kind_label "$kind")" -theme "$ROFI_THEME")
    [[ -n "$selection" ]] || return 1

    local selected_idx=-1
    for i in "${!titles[@]}"; do
        if [[ "${titles[i]}" == "$selection" ]]; then
            selected_idx=$i
            break
        fi
    done
    ((selected_idx >= 0)) || return 1

    "$MANAGER" apply --kind "$kind" "${paths[selected_idx]}"
}

main() {
    command -v rofi >/dev/null || { echo "Install rofi"; exit 1; }
    command -v jq >/dev/null || { echo "Install jq"; exit 1; }

    if [[ "${1:-}" == "--random" ]]; then
        exec "$MANAGER" random
    fi

    local choice
    choice=$(choose_source) || exit 0
    [[ -n "$choice" ]] || exit 0

    case "$choice" in
        random)
            exec "$MANAGER" random
            ;;
        *)
            wallpaper_menu "$choice"
            ;;
    esac
}

main "$@"
