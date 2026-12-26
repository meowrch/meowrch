#!/usr/bin/env bash
# Builds the Meowrch live ISO inside an Arch Linux container.
#
# Heavy build data (pacman cache, AUR builds, mkarchiso workdir) lives on an
# ext4 image mounted at /build, because the repository itself may be on a
# filesystem that cannot hold Linux permissions/symlinks or ':' in package
# filenames (e.g. NTFS). The image is sparse and persists between runs.
set -euo pipefail

WORK="${WORK:-/work}"
BUILD="${BUILD:-/build}"
BUILD_IMAGE_SIZE="${BUILD_IMAGE_SIZE:-11G}"
ISO_CACHE="${ISO_CACHE:-$WORK/.iso-cache}"
ARCHISO_WORK="$BUILD/archiso-work"
LOCALREPO="$BUILD/localrepo"
STAGE="$BUILD/profile"

log() { printf '\033[1;35m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

_MOUNTED_LOOP=""

unmount_tree() {
    local root="$1" target
    [ -d "$root" ] || return 0
    while IFS= read -r target; do
        [ -n "$target" ] && umount "$target" 2>/dev/null || true
    done < <(findmnt -R -o TARGET -n "$root" 2>/dev/null | tac)
}

cleanup() {
    # Never leave bind mounts from an interrupted arch-chroot behind.
    unmount_tree "$ARCHISO_WORK"
    if [ -n "$_MOUNTED_LOOP" ]; then
        umount "$BUILD" 2>/dev/null || true
        losetup -d "$_MOUNTED_LOOP" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

ensure_dev_nodes() {
    [ -e /dev/loop-control ] || mknod /dev/loop-control c 10 237 2>/dev/null || true
    for i in $(seq 0 15); do
        [ -e "/dev/loop$i" ] || mknod "/dev/loop$i" b 7 "$i" 2>/dev/null || true
    done
}

setup_build_root() {
    if mountpoint -q "$BUILD"; then
        return 0
    fi

    mkdir -p "$ISO_CACHE"
    local img="$ISO_CACHE/build.img"
    if [ ! -f "$img" ]; then
        log "Creating ${BUILD_IMAGE_SIZE} build image at $img"
        truncate -s "$BUILD_IMAGE_SIZE" "$img"
    fi

    ensure_dev_nodes
    local loopdev
    loopdev="$(losetup -f --show "$img" 2>/dev/null)" || die "could not attach loop device to $img"
    _MOUNTED_LOOP="$loopdev"

    if ! blkid "$loopdev" >/dev/null 2>&1; then
        log "Formatting $loopdev as ext4"
        mkfs.ext4 -q -F -L meowrch-build "$loopdev"
    fi

    mkdir -p "$BUILD"
    mount "$loopdev" "$BUILD"
    log "Build root mounted at $BUILD ($loopdev)"
}

configure_pacman() {
    mkdir -p "$BUILD/pacman/pkg"
    # The builder image ships a two-mirror list; Fastly is fast in bursts but
    # sometimes stalls, which makes pacman wait indefinitely. Prefer a few
    # reliable mirrors so downloads stay steady.
    cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
Server = https://mirror.leaseweb.net/archlinux/$repo/os/$arch
Server = https://archlinux.mirror.liteserver.nl/$repo/os/$arch
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
Server = https://mirror.fcix.net/archlinux/$repo/os/$arch
EOF
    if ! grep -q '^CacheDir' /etc/pacman.conf; then
        sed -i "/^\[options\]/a CacheDir = $BUILD/pacman/pkg" /etc/pacman.conf
    fi
    # Keep the container's own pacman.conf in sync across reused builders.
    sed -i "s|^CacheDir = .*|CacheDir = $BUILD/pacman/pkg|" /etc/pacman.conf
    pacman -Sy --noconfirm >/dev/null
}

build_aur_packages() {
    local -a packages=()
    while IFS= read -r line; do
        line="${line%%#*}"
        line="$(echo "$line" | xargs)"
        [ -n "$line" ] && packages+=("$line")
    done < "$WORK/iso/aur-packages.txt"

    if [ "${#packages[@]}" -eq 0 ]; then
        return 0
    fi

    log "Building AUR packages: ${packages[*]}"
    mkdir -p "$BUILD/yay"
    chown -R builder:builder "$BUILD/yay"

    local logfile="$BUILD/yay.log"
    if ! runuser -u builder -- env HOME=/home/builder \
        yay -S --noconfirm --needed --builddir "$BUILD/yay" "${packages[@]}" \
        >"$logfile" 2>&1; then
        tail -n 60 "$logfile" >&2 || true
        die "building AUR packages failed (see $logfile)"
    fi
    tail -n 5 "$logfile"
}

collect_local_repo() {
    log "Collecting locally built AUR packages into $LOCALREPO"
    mkdir -p "$LOCALREPO"
    rm -f "$LOCALREPO"/meowrch-live.*

    local -a foreign=()
    mapfile -t foreign < <(pacman -Qqm)

    local pkg ver candidate found count=0
    for pkg in "${foreign[@]}"; do
        case "$pkg" in *-debug) continue ;; esac
        ver="$(pacman -Q "$pkg" | awk '{print $2}')"
        found=""
        for candidate in \
            "$BUILD/pacman/pkg/${pkg}"-*.pkg.tar.zst \
            "$BUILD/yay/${pkg}"/*.pkg.tar.zst \
            "$LOCALREPO/${pkg}"-*.pkg.tar.zst; do
            [ -e "$candidate" ] || continue
            if pacman -Qp "$candidate" 2>/dev/null | grep -qxF "$pkg $ver"; then
                found="$candidate"
                break
            fi
        done

        if [ -n "$found" ]; then
            if [ "$(dirname "$found")" != "$LOCALREPO" ]; then
                cp -f "$found" "$LOCALREPO/"
            fi
            count=$((count + 1))
        else
            echo "warning: no package file found for foreign package $pkg $ver" >&2
        fi
    done

    if [ "$count" -eq 0 ]; then
        die "local repository is empty"
    fi

    (cd "$LOCALREPO" && repo-add meowrch-live.db.tar.gz ./*.pkg.tar.zst >/dev/null)
    log "Local repository contains $count package(s)"

    # Keep the build image free for the rootfs + squashfs + ISO.
    rm -rf "$BUILD/yay"
}

stage_profile() {
    log "Staging archiso profile"
    rm -rf "$STAGE"
    cp -a "$WORK/iso/profile" "$STAGE"

    # Meowrch dotfiles.
    local home_stage="$STAGE/airootfs/root/meowrch-home"
    mkdir -p "$home_stage"
    cp -a "$WORK/home/." "$home_stage/"

    # Wallpaper symlink may be lost on filesystems without symlink support.
    local wallpapers="$home_stage/.local/share/wallpapers"
    if [ -f "$wallpapers/lofi-girl-sunset-bus.png" ]; then
        ln -sfn lofi-girl-sunset-bus.png "$wallpapers/.current.wall"
    fi

    # VS Code theme bundle consumed by pawlette.
    mkdir -p "$home_stage/.local/share/meowrch/vscode"
    for f in "$WORK"/misc/meowrch-theme-*.vsix; do
        [ -e "$f" ] && cp -a "$f" "$home_stage/.local/share/meowrch/vscode/"
    done

    # Component manifest for `meowrch wm`.
    cp "$WORK/misc/components.json" "$STAGE/airootfs/root/meowrch-components.json"

    # Generate the live package list from Builder/packages.py.
    PYTHONPATH="$WORK/Builder" PYTHONDONTWRITEBYTECODE=1 python3 "$WORK/iso/live-packages.py" \
        > "$STAGE/packages.x86_64"
    log "Live package list: $(wc -l < "$STAGE/packages.x86_64") packages"

    # syslinux needs a background only if referenced; nothing to copy here.
}

build_iso() {
    local version
    version="$(cat "$WORK/VERSION")"
    export MEOWRCH_VERSION="$version"

    unmount_tree "$ARCHISO_WORK"
    rm -rf "$ARCHISO_WORK"
    mkdir -p "$WORK/out"
    log "Building Meowrch Live ${version} with mkarchiso"
    mkarchiso -v -r -w "$ARCHISO_WORK" -o "$WORK/out" "$STAGE"

    local iso="$WORK/out/meowrch-${version}-x86_64.iso"
    [ -f "$iso" ] || die "expected ISO not found: $iso"

    (cd "$WORK/out" && sha256sum "$(basename "$iso")" > "$(basename "$iso").sha256")

    log "Done: $iso"
    ls -lh "$iso"
}

main() {
    [ -d "$WORK/iso" ] || die "run this inside the repo with /work mounted"
    setup_build_root
    configure_pacman
    build_aur_packages
    collect_local_repo
    stage_profile
    build_iso
    rm -rf "$STAGE"
}

main "$@"
