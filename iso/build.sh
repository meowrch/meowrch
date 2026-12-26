#!/usr/bin/env bash
# Build the Meowrch live ISO.
#
# Runs the whole build inside an Arch Linux Docker container so the host only
# needs Docker (no Arch setup, no root). The resulting ISO is written to
# ./out/ together with its .sha256 file.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

IMAGE="${MEOWRCH_ISO_IMAGE:-meowrch-iso-builder:latest}"
VERSION="$(cat VERSION)"

if ! command -v docker >/dev/null 2>&1; then
    echo "error: docker is required to build the live ISO" >&2
    exit 1
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "==> Building builder image $IMAGE"
    docker build -t "$IMAGE" -f iso/builder/Dockerfile iso/builder
fi

mkdir -p out .iso-cache

# On Linux filesystems use a directory directly. On NTFS/exFAT/FAT the build
# can neither store permissions/symlinks nor ':' in package names, so let
# build-in-container.sh create and mount an ext4 image instead.
DOCKER_ARGS=()
# findmnt knows the real filesystem type (ntfs3, ntfs, vfat, exfat, ...);
# `stat -f -c %T` reports "UNKNOWN (0x...)" for ntfs3, so it cannot be used.
FS_TYPE="$(findmnt -T "$ROOT" -o FSTYPE -n 2>/dev/null | head -n1 || true)"
case "$FS_TYPE" in
    ntfs*|fuseblk|vfat|msdos|exfat)
        ;;
    *)
        mkdir -p .iso-cache/buildroot
        DOCKER_ARGS+=(-v "$ROOT/.iso-cache/buildroot:/build")
        ;;
esac

echo "==> Building Meowrch Live $VERSION"
docker run --rm --privileged \
    -e MEOWRCH_VERSION="$VERSION" \
    -v "$ROOT:/work" \
    -w /work \
    ${DOCKER_ARGS[@]+"${DOCKER_ARGS[@]}"} \
    "$IMAGE" \
    /bin/bash /work/iso/builder/build-in-container.sh

echo
echo "ISO: $(ls -1 out/meowrch-*.iso | tail -n1)"
cat out/meowrch-*.iso.sha256
