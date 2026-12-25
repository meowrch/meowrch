FROM archlinux:latest

# Use a clean pacman.conf: the stock container image one has non-standard
# options that interfere with building.
COPY pacman.conf /etc/pacman.conf

RUN pacman-key --init \
 && pacman-key --populate archlinux \
 && pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com \
 && pacman-key --lsign-key 3056513887B78AEB \
 && pacman -U --noconfirm \
      https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst \
      https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst \
 && printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' >> /etc/pacman.conf \
 && pacman -Syu --noconfirm --needed \
      archiso base-devel git sudo python \
      squashfs-tools libisoburn dosfstools mtools yay \
 && useradd -m -G wheel builder \
 && printf 'builder ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/builder \
 && chmod 0440 /etc/sudoers.d/builder \
 && pacman -Scc --noconfirm
