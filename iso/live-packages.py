#!/usr/bin/env python3
"""Print the package list for the Meowrch live ISO.

The list is derived from the regular installer's package definitions so the
live image covers the same desktops and apps as an installed Meowrch. Only
heavy or boot-time-only pieces are left out: the live session does not
partition disks, does not run GRUB/Plymouth and should stay small enough to
fit on a USB stick and under GitHub's 2 GiB release asset limit.
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "Builder"))

from packages import BASE  # noqa: E402

# Not installed into the live image.
EXCLUDE = {
    # Heavy, and the live session is meant for trying the desktop, not IDEs.
    "visual-studio-code-bin",
    # 1.1 GiB font family that the desktop does not actually use.
    "ttf-iosevka-nerd",
    # Build toolchain and kernel headers are only needed for compiling
    # optional plugins; they add ~0.8 GiB to the live image.
    "base-devel",
    "linux-headers",
    # Heavy media suite; ffmpeg stays, and the desktop is the point here.
    "vlc",
    # KDE/Qt style packages pull a large chunk of the KDE Frameworks.
    "breeze",
    "breeze5",
    # Qt5 configuration tools are not needed by the live session (the shell
    # and Meowrch apps use Qt6/GTK); they pull the whole Qt5 stack.
    "qt5ct",
    "qt5-wayland",
    "qt5-multimedia",
    "qt5-svg",
    "qt5-quickcontrols2",
    "qt5-graphicaleffects",
    # Extra font families; JetBrains Mono Nerd (used by the configs) stays.
    "ttf-hack-nerd",
    "ttf-fira-code",
    "ttf-jetbrains-mono",
    # Replaced by the smaller per-vendor firmware set below.
    "linux-firmware",
    # Huge font packs; the base Noto set already covers Latin and Cyrillic.
    "noto-fonts-cjk",
    "noto-fonts-extra",
    # Live image does not install a bootloader or a graphical boot splash.
    "plymouth",
    "update-grub",
    # Not resolvable from the configured repositories right now.
    "hyprprop",
    # The old AUR package is gone; LIVE_EXTRA pulls the Chaotic provider
    # (pokemon-colorscripts-git) instead.
    "pokemon-colorscripts",
    # Optional GUI; not necessary for trying the desktop.
    "hotkeyhub-bin",
}

# Extra packages the live environment needs on top of the installer's list.
LIVE_EXTRA = [
    # Base system and kernel (the installer assumes Arch is already installed).
    "base",
    "linux",
    "intel-ucode",
    "amd-ucode",
    # Firmware needed for common x86 GPUs, Wi-Fi and audio; the linux-firmware
    # meta package would also pull Atheros/Broadcom/Cirrus/TI blobs (~100 MiB)
    # that the live session can live without.
    "linux-firmware-amd",
    "linux-firmware-amdgpu",
    "linux-firmware-intel",
    "linux-firmware-mediatek",
    "linux-firmware-nvidia",
    "linux-firmware-radeon",
    "linux-firmware-realtek",
    "mkinitcpio-archiso",
    "syslinux",
    # Desktop helpers.
    "xdg-utils",
    "xdg-user-dirs",
    "iw",
    "wpa_supplicant",
    # Useful when testing inside QEMU/VirtualBox/VMware/SPICE.
    "qemu-guest-agent",
    "spice-vdagent",
    # GPU userspace stacks for the live session.
    "nvidia-open",
    "nvidia-utils",
    "mesa",
    "vulkan-intel",
    "vulkan-radeon",
    "intel-media-driver",
    "xf86-video-amdgpu",
    # Wallpaper shader backend. Built from AUR (see iso/aur-packages.txt).
    "neowall-bin",
    # Shell greeting; Chaotic AUR provides the old `pokemon-colorscripts` name.
    "pokemon-colorscripts-git",
    # Live rescue and disk-repair toolkit.
    "gparted",
    "testdisk",
    "ddrescue",
    "smartmontools",
    "gsmartcontrol",
    "nvme-cli",
    "hdparm",
    "hwinfo",
    "lshw",
    "pciutils",
    "usbutils",
    "dmidecode",
    "parted",
    "gptfdisk",
    "dosfstools",
    "btrfs-progs",
    "xfsprogs",
    "exfatprogs",
    "ntfs-3g",
    "f2fs-tools",
    "fsarchiver",
    "partclone",
    "gpart",
    "cryptsetup",
    "lvm2",
    "mdadm",
    "efibootmgr",
    "nfs-utils",
    "cifs-utils",
    "rsync",
    "arch-install-scripts",
    "squashfs-tools",
]


def collect() -> list[str]:
    packages = [
        *BASE.pacman.common,
        *BASE.pacman.bspwm_packages,
        *BASE.pacman.hyprland_packages,
        *BASE.pacman.niri_packages,
        *BASE.aur.common,
        *BASE.aur.bspwm_packages,
        *BASE.aur.hyprland_packages,
        *BASE.aur.niri_packages,
        *LIVE_EXTRA,
    ]
    return sorted({pkg for pkg in packages if pkg not in EXCLUDE})


if __name__ == "__main__":
    for package in collect():
        print(package)
