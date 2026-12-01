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
STOP_ICON="${DATA_HOME}/meowrch/assets/dynamic-theme-off-logo.png"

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

# Every theme named on an index.theme's Inherits= line, in order.
#
# The whole list matters: pawlette writes "Inherits=Tela-pawlette,Adwaita" —
# the theme names itself first and only then the real parent. Taking just the
# first entry (as this used to) walked straight back into the theme itself and
# stopped, so anything pawlette does not ship — applications-graphics and
# preferences-desktop-theme — resolved to nothing, while the two mimetype
# icons survived through Adwaita.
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

# Count entries per kind and note which backends this session actually has.
# Every group stays visible: an empty one explains itself (missing package or
# empty folder) instead of silently disappearing, which used to read as "the
# grouped selector is gone".
#
# One `list` run covers all four kinds: the previous per-kind loop paid the
# scan cost four times, which is most of the menu's startup delay.
declare -A KIND_COUNT
declare -A KIND_BACKEND
for kind in "${KIND_KEYS[@]}"; do
    KIND_COUNT[$kind]=0
done

while IFS=$'\t' read -r listed_kind listed_count; do
    [[ -n "$listed_kind" ]] || continue
    KIND_COUNT[$listed_kind]=$listed_count
done < <("$MANAGER" list --json 2>/dev/null |
    jq -r 'group_by(.kind)[] | [.[0].kind, (length | tostring)] | @tsv' 2>/dev/null)

while IFS=$'\t' read -r backend_name backend_ok; do
    [[ -n "$backend_name" ]] || continue
    KIND_BACKEND[$backend_name]="$backend_ok"
done < <("$MANAGER" doctor --json 2>/dev/null | jq -r '.backends[] | [.name, (.available | tostring)] | @tsv' 2>/dev/null)

total=0
for kind in "${KIND_KEYS[@]}"; do
    total=$((total + KIND_COUNT[$kind]))
done

if ((total == 0)); then
    rofi -dmenu -p "Wallpaper" \
        -mesg "No wallpapers found. Add images to ~/.local/share/wallpapers or configure ~/.config/meowrch/wallpaper.conf" \
        </dev/null >/dev/null
    exit 0
fi

# Why a group is empty: a missing renderer is actionable, an empty folder is
# not, and the two must not look the same in the menu.
kind_suffix() {
    local kind="$1"
    if ((KIND_COUNT[$kind] > 0)); then
        printf '(%s)' "${KIND_COUNT[$kind]}"
        return
    fi
    if [[ "${KIND_BACKEND[$kind]:-true}" == "false" ]]; then
        printf '— not installed'
    else
        printf '— no wallpapers'
    fi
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

choose_source() {
    local entries=""
    local kind path label
    for kind in "${KIND_KEYS[@]}"; do
        label="$(kind_label "$kind") $(kind_suffix "$kind")"
        path="${KIND_ICON_PATH[$kind]}"
        if [[ -n "$path" ]]; then
            entries+="$label\x00icon\x1f$path\n"
        else
            entries+="$label\n"
        fi
    done

    # Random and Stop only make sense next to real entries.
    entries+="Random wallpaper\x00icon\x1f$RANDOM_ICON\n"
    entries+="Stop live wallpaper\x00icon\x1f$STOP_ICON\n"

    local selection
    selection=$(printf '%b' "$entries" | rofi -dmenu -i -p "Wallpaper" -theme "$ROFI_THEME")
    [[ -n "$selection" ]] || return 1
    selection="${selection%% —*}"
    selection="${selection%% (*}"

    case "$selection" in
        "Random wallpaper")
            printf 'random\n'
            ;;
        "Stop live wallpaper")
            printf 'stop\n'
            ;;
        *)
            for kind in "${KIND_KEYS[@]}"; do
                if [[ "$(kind_label "$kind")" == "$selection" ]]; then
                    # An empty group still explains itself: selecting it shows
                    # the install command or points at the folder setting.
                    if ((KIND_COUNT[$kind] == 0)); then
                        if [[ "${KIND_BACKEND[$kind]:-true}" == "false" ]]; then
                            notify "Backend not installed" "$(kind_label "$kind") needs: $(kind_install_hint "$kind")"
                        else
                            notify "$(kind_label "$kind"): no wallpapers" \
                                "Add files to the folders in ~/.config/meowrch/wallpaper.conf"
                        fi
                        return 1
                    fi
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
    local entries selection
    entries=$("$MANAGER" list --kind "$kind" --json --with-thumbs 2>/dev/null)
    [[ -n "$entries" ]] || return 1

    local count
    count=$(printf '%s' "$entries" | jq 'length')
    ((count > 0)) || return 1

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
    done < <(printf '%s' "$entries" | jq -r '.[] | [.title, .path, .thumb] | @tsv')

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
        stop)
            exec "$MANAGER" stop
            ;;
        *)
            wallpaper_menu "$choice"
            ;;
    esac
}

main "$@"
