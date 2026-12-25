#!/usr/bin/env bash
# shellcheck disable=SC2034

iso_name="meowrch"
iso_label="MEOWRCH_LIVE"
iso_publisher="Meowrch <https://meowrch.github.io>"
iso_application="Meowrch Live"
iso_version="${MEOWRCH_VERSION:-$(date +%Y.%m.%d)}"
install_dir="meowrch"

bootmodes=('bios.syslinux'
           'uefi.systemd-boot')

pacman_conf="pacman.conf"

airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')

kernel_params_x86_64="systemd.firstboot=off"

file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/root/customize_airootfs.sh"]="0:0:755"
)
