# Meowrch Live ISO

Bootable live image for trying Meowrch without installing it: the entire
desktop runs from the USB stick/RAM and **never touches your disks**.

## What you get

- Arch Linux + Meowrch packages and dotfiles, based on the same package list
  as `install.sh` (Hyprland, BSPWM and Niri included).
- SDDM autologin into **Hyprland** as user `meowrch` (password `meowrch`,
  passwordless `sudo`). Log out to pick **BSPWM** or **Niri** in SDDM.
- NetworkManager, Bluetooth, sound, brightness, Mewline, Pawlette, the
  Meowrch theme/wallpaper manager and hotkeys work as on an installed system.
- GPU drivers: Mesa (Intel/AMD), `nvidia-open` (NVIDIA Turing+), plus
  Intel/AMD VA-API packages. Microcode for Intel and AMD CPUs.
- GLSL shader wallpapers via `neowall`, including the bundled Meowrch shaders.
- Live rescue toolkit: GParted, TestDisk, ddrescue, smartmontools/gsmartcontrol,
  nvme-cli, hdparm, hwinfo, lshw, pciutils, usbutils, dmidecode, parted,
  gptfdisk, dosfstools, btrfs-progs, xfsprogs, exfatprogs, ntfs-3g,
  f2fs-tools, fsarchiver, partclone, gpart, cryptsetup, lvm2, mdadm,
  efibootmgr, nfs-utils, cifs-utils, rsync, arch-install-scripts.
- Everything runs in RAM via archiso's overlay; changed files disappear after
  reboot.

## Build

Requirements: Docker (and ~12 GB of free disk inside the build filesystem).

```bash
bash iso/build.sh
```

The script runs the build in an Arch Linux container. On Linux filesystems it
uses `.iso-cache/` directly; on NTFS/exFAT it creates `.iso-cache/build.img`
(an ext4 image) and mounts it inside the container.

Result:

```
out/meowrch-<VERSION>-x86_64.iso
out/meowrch-<VERSION>-x86_64.iso.sha256
```

The first build also builds the `meowrch-iso-builder` Docker image and compiles
the AUR packages from `aur-packages.txt` into a local pacman repository
(`.iso-cache` / `/build`); later builds reuse that cache.

## Write to USB and boot

```bash
# Linux (destroys /dev/sdX)
sudo dd if=out/meowrch-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

On Windows use Rufus; on macOS/Linux `balenaEtcher` or `caligula` also work.
Disable Secure Boot in firmware before booting the stick.

The boot menu offers:

- **Meowrch Live (run from USB)** — boots the squashfs straight from the
  stick; only changed files live in RAM. Needs less RAM, the stick must stay
  plugged in.
- **Meowrch Live (copy to RAM)** — copies the whole image into RAM first
  (4 GB+ RAM recommended), after which the USB stick can be removed.

## Test in QEMU

```bash
# BIOS boot
qemu-system-x86_64 -enable-kvm -m 4096 -boot d \
    -cdrom out/meowrch-*.iso

# UEFI boot (OVMF)
qemu-system-x86_64 -enable-kvm -m 4096 -boot d \
    -bios /usr/share/ovmf/x64/OVMF.fd \
    -cdrom out/meowrch-*.iso

# Hyprland needs a GPU-capable display
qemu-system-x86_64 -enable-kvm -m 4096 \
    -device virtio-vga-gl -display gtk,gl=on \
    -cdrom out/meowrch-*.iso
```

## Layout

```
iso/
├── build.sh                 # host entrypoint (Docker)
├── builder/
│   ├── Dockerfile           # Arch container with archiso + yay + Chaotic AUR
│   ├── pacman.conf          # clean pacman.conf for the builder image
│   └── build-in-container.sh# AUR repo -> stage profile -> mkarchiso
├── aur-packages.txt         # AUR packages built into the local repo
├── live-packages.py         # derives the live package list from Builder/packages.py
└── profile/                 # archiso profile (boot menus, airootfs, live setup)
```

## Notes

- `iso/live-packages.py` imports `Builder/packages.py`, so new desktop
  packages added to the regular installer automatically land in the live ISO.
  Heavy/boot-only items are filtered in `EXCLUDE`; live-only additions are in
  `LIVE_EXTRA`.
- `iso/aur-packages.txt` must be kept in sync with the AUR packages in
  `Builder/packages.py` that are not available in official/Chaotic repos.
- The live user is created at build time by
  `profile/airootfs/root/customize_airootfs.sh`.
- The image is not signed yet; publish it on GitHub Releases (<2 GiB per
  asset) or split larger builds into parts.

## Publishing on GitHub

GitHub Releases allows assets up to **2 GiB per file** — enough for this ISO
with the current package set (and no S3 bucket needed). The ISO lives in the
main repository and is never committed to git.

When a GitHub release is published, `.github/workflows/live-iso.yml`:

1. checks that `VERSION` matches the release tag (`vX.Y.Z`);
2. builds the ISO on a GitHub runner;
3. checks the 2 GiB asset limit;
4. uploads the ISO and its `.sha256` to that same release.

Manual workflow runs also upload the ISO as a workflow artifact (kept for 14
days). The ISO is built from the same commit as the release, so
`Builder/packages.py`, `home/` dotfiles and `VERSION` cannot drift apart as
they could with a separate ISO repository.

If a future build goes over 2 GiB, trim `iso/live-packages.py` (the heavy
candidates are listed in its `EXCLUDE` set), split the ISO into parts, or
publish a separate image variant.
