#!/usr/bin/env bash
sleep 1
killall xdg-desktop-portal-hyprland
killall xdg-desktop-portal-gnome
killall xdg-desktop-portal-kde
killall xdg-desktop-portal-lxqt
killall xdg-desktop-portal-wlr
killall xdg-desktop-portal
sleep 1

# Use different directory on NixOS
if [ -d /run/current-system/sw/libexec ]; then
    libDir=/run/current-system/sw/libexec
else
    libDir=/usr/lib
fi

# niri screencasting goes through xdg-desktop-portal-gnome (niri implements
# the org.gnome.Mutter.ScreenCast backend); Hyprland uses its own portal.
case "$XDG_CURRENT_DESKTOP" in
    niri)
        $libDir/xdg-desktop-portal-gnome &
        ;;
    *)
        $libDir/xdg-desktop-portal-hyprland &
        ;;
esac
sleep 2
$libDir/xdg-desktop-portal &
