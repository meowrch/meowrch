#!/bin/bash
# Runs inside the live root filesystem after packages are installed.
# Creates the live user, installs Meowrch dotfiles and prepares the desktop.
set -euo pipefail

LIVE_USER="meowrch"
LIVE_HOME="/home/meowrch"
LIVE_PASSWORD="meowrch"
MEOWRCH_VERSION="$(cat /version 2>/dev/null || echo unknown)"

# ---------------------------------------------------------------------------
# Live user
# ---------------------------------------------------------------------------
extra_groups=()
for group in wheel video render audio input storage optical lp rfkill network bluetooth power games; do
    if getent group "$group" >/dev/null; then
        extra_groups+=("$group")
    fi
done
group_list="$(IFS=,; echo "${extra_groups[*]}")"

useradd -m -U -u 1000 -G "$group_list" -s /usr/bin/fish "$LIVE_USER"
echo "${LIVE_USER}:${LIVE_PASSWORD}" | chpasswd

install -d -m 0755 /etc/sudoers.d
printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$LIVE_USER" > /etc/sudoers.d/10-meowrch-live
chmod 0440 /etc/sudoers.d/10-meowrch-live

# ---------------------------------------------------------------------------
# Meowrch dotfiles staged at /root/meowrch-home by iso/build-in-container.sh
# ---------------------------------------------------------------------------
if [ -d /root/meowrch-home ]; then
    cp -a /root/meowrch-home/. "$LIVE_HOME/"
    rm -rf /root/meowrch-home
fi

chown -R "$LIVE_USER:$LIVE_USER" "$LIVE_HOME"
chmod 0755 "$LIVE_HOME"
chmod -R 700 "$LIVE_HOME/.config" "$LIVE_HOME/.local/bin"
chmod 0644 "$LIVE_HOME/.face.icon" 2>/dev/null || true

# Make sure the default wallpaper symlink exists even when the checkout came
# from a filesystem that does not preserve symlinks.
wallpapers="$LIVE_HOME/.local/share/wallpapers"
if [ -f "$wallpapers/lofi-girl-sunset-bus.png" ] && [ ! -e "$wallpapers/.current.wall" ]; then
    ln -sfn lofi-girl-sunset-bus.png "$wallpapers/.current.wall"
    chown -h "$LIVE_USER:$LIVE_USER" "$wallpapers/.current.wall"
fi

# Keep the live image small: drop documentation, translations the live
# session does not need, unused Bibata cursor variants and JetBrains Mono
# NL/Propo font families.
rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/help /usr/share/gtk-doc /usr/include
# OptiX denoiser blob (66 MiB) is only useful for CUDA rendering.
rm -f /usr/share/nvidia/nvoptix.bin
if [ -d /usr/share/locale ]; then
    find /usr/share/locale -mindepth 1 -maxdepth 1 -type d \
        ! -name 'en*' ! -name 'ru*' ! -name 'C' ! -name 'C.*' \
        -exec rm -rf {} +
fi
if [ -d /usr/share/icons ]; then
    for dir in /usr/share/icons/Bibata-*; do
        [ -d "$dir" ] || continue
        [ "$(basename "$dir")" = "Bibata-Modern-Classic" ] || rm -rf "$dir"
    done
fi
rm -f /usr/share/fonts/TTF/JetBrainsMonoNLNerdFont*.ttf \
      /usr/share/fonts/TTF/JetBrainsMonoNerdFontPropo*.ttf

# kitty.desktop uses $HOME; the installer resolves it for the real user.
kitty_desktop="$LIVE_HOME/.local/share/applications/kitty.desktop"
if [ -f "$kitty_desktop" ]; then
    sed -i "s|\$HOME|$LIVE_HOME|g" "$kitty_desktop"
fi

ln -sfn "$LIVE_HOME/.xinitrc" "$LIVE_HOME/.xsession"

# Render the default Meowrch theme templates (Waybar, Polybar, Dunst, Niri,
# Rofi, Kitty, ...). Hyprland's appearance.lua is tracked in git, but the
# other desktops need the generated files to be usable out of the box.
if command -v pawlette >/dev/null 2>&1; then
    runuser -u "$LIVE_USER" -- env HOME="$LIVE_HOME" \
        pawlette apply theme catppuccin-mocha --skip-plugins >/dev/null 2>&1 || \
        echo "warning: pawlette default theme rendering failed" >&2
fi

# User systemd units (the installer enables them with systemctl --user).
user_wants="$LIVE_HOME/.config/systemd/user/default.target.wants"
install -d -m 0755 -o "$LIVE_USER" -g "$LIVE_USER" "$user_wants"
for unit in battery-monitor.timer betterlockscreen-watch.path; do
    if [ -f "$LIVE_HOME/.config/systemd/user/$unit" ]; then
        ln -sfn "../$unit" "$user_wants/$unit"
        chown -h "$LIVE_USER:$LIVE_USER" "$user_wants/$unit"
    fi
done

# systemd-firstboot would otherwise ask for timezone/hostname on every boot
# because archiso leaves /etc/machine-id uninitialized.
ln -sfn /usr/share/zoneinfo/UTC /etc/localtime

# ---------------------------------------------------------------------------
# Locales
# ---------------------------------------------------------------------------
if [ -f /etc/locale.gen ]; then
    sed -i \
        -e 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' \
        -e 's/^#ru_RU.UTF-8 UTF-8/ru_RU.UTF-8 UTF-8/' \
        /etc/locale.gen
    locale-gen
fi

# ---------------------------------------------------------------------------
# Branding
# ---------------------------------------------------------------------------
cat > /etc/os-release <<EOF
NAME="Meowrch Live"
PRETTY_NAME="Meowrch Live ${MEOWRCH_VERSION}"
ID=meowrch
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;203;166;247"
HOME_URL="https://meowrch.github.io/"
DOCUMENTATION_URL="https://meowrch.github.io/"
SUPPORT_URL="https://t.me/meowrch"
BUG_REPORT_URL="https://github.com/meowrch/meowrch/issues"
LOGO=meowrch-logo
IMAGE_ID=meowrch
IMAGE_VERSION=${MEOWRCH_VERSION}
EOF

# ---------------------------------------------------------------------------
# Meowrch component manifest and per-user state
# ---------------------------------------------------------------------------
if [ -f /root/meowrch-components.json ]; then
    install -d -m 0755 /usr/local/share/meowrch
    install -m 0444 /root/meowrch-components.json /usr/local/share/meowrch/components.json
    rm -f /root/meowrch-components.json
fi

state_dir="/usr/local/share/meowrch/users/${LIVE_USER}"
install -d -m 0755 "$state_dir"
stamp="$(date -u +%Y-%m-%dT%H:%M:%S+00:00)"
cat > "$state_dir/components.json" <<EOF
{
  "schema": 1,
  "wm": {
    "bspwm": {
      "installed_at": "${stamp}"
    },
    "hyprland": {
      "installed_at": "${stamp}"
    },
    "niri": {
      "installed_at": "${stamp}"
    }
  }
}
EOF
chmod 0444 "$state_dir/components.json"
printf '%s\n' "$MEOWRCH_VERSION" > "$state_dir/version"
chmod 0444 "$state_dir/version"

# ---------------------------------------------------------------------------
# X11 session file for BSPWM (the package does not ship one everywhere)
# ---------------------------------------------------------------------------
if [ ! -f /usr/share/xsessions/bspwm.desktop ]; then
    install -d -m 0755 /usr/share/xsessions
    cat > /usr/share/xsessions/bspwm.desktop <<'EOF'
[Desktop Entry]
Name=BSPWM
Comment=Meowrch BSPWM session
Exec=bspwm
Type=Application
EOF
fi

# ---------------------------------------------------------------------------
# SDDM: autologin into Hyprland; logging out shows sessions (BSPWM, Niri).
# ---------------------------------------------------------------------------
session="hyprland-uwsm.desktop"
if [ ! -f "/usr/share/wayland-sessions/$session" ]; then
    for f in /usr/share/wayland-sessions/*hyprland*.desktop; do
        if [ -e "$f" ]; then
            session="$(basename "$f")"
            break
        fi
    done
fi

install -d -m 0755 /etc/sddm.conf.d
if [ -f "/usr/share/wayland-sessions/$session" ]; then
    cat > /etc/sddm.conf.d/10-meowrch-live.conf <<EOF
[Autologin]
User=$LIVE_USER
Session=$session
Relogin=true
EOF
fi

# ---------------------------------------------------------------------------
# Services
# ---------------------------------------------------------------------------
for unit in NetworkManager.service bluetooth.service sddm.service; do
    systemctl enable "$unit" >/dev/null 2>&1 || true
done

# Make sure SDDM is picked up as the display manager even if systemctl enable
# could not follow the alias in the chroot.
if [ -f /usr/lib/systemd/system/sddm.service ]; then
    ln -sfn /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
fi

# Services enabled by meowrch-settings' post_install hook on a normal install.
for unit in \
    meowrch-optimizations.service \
    pci-latency.service \
    meowrch-iw-set-regdomain.path \
    earlyoom.service \
    ananicy-cpp.service; do
    systemctl enable "$unit" >/dev/null 2>&1 || true
done

echo "Meowrch Live root filesystem prepared (version ${MEOWRCH_VERSION})."
