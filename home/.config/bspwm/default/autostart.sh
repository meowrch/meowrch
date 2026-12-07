#!/bin/sh

# Generated from Xresources.pawlette; absent until a palette has been applied.
[ -r "$HOME/.config/X11/Xresources" ] && xrdb merge "$HOME/.config/X11/Xresources"
xsettingsd &
# dunst is NOT started here: mewline-qs owns org.freedesktop.Notifications
# when it runs. For polybar sessions dunst is dbus-activated on demand at
# the first notification (org.knopwob.dunst.service).

##==> Picom 
##########################################################
GPU_PROFILE="${XDG_BIN_HOME:-$HOME/.local/bin}/gpu-detect-profile.sh"
[ -x "$GPU_PROFILE" ] && GPU_SETUP="$("$GPU_PROFILE")" || GPU_SETUP="unknown"

case "$GPU_SETUP" in
  nvidia-only|hybrid-intel-nvidia)
    # NVIDIA: full optimization with sync-fence
    picom -b --backend glx --vsync \
      --use-damage \
      --glx-no-rebind-pixmap\
      --config $HOME/.config/bspwm/picom.conf &
    ;;
  amd-only|hybrid-amd-intel)
    # AMD/Mesa: no sync-fence, no rebind-pixmap (glitches on AMDGPU)
    picom -b --backend glx --vsync \
      --use-damage \
      --config $HOME/.config/bspwm/picom.conf &
    ;;
  intel-only)
    # Intel iGPU: aggressive flags for modern GPUs (Gen 9+)
    # WARNING: If you see artifacts/transparency bugs on older Intel:
    #   - Remove --glx-no-rebind-pixmap
    #   - Or switch to: --backend xrender
    picom -b --backend glx --vsync \
      --use-damage \
      --glx-no-rebind-pixmap \
      --config $HOME/.config/bspwm/picom.conf &
    ;;
  nouveau-only|hybrid-intel-nouveau)
    # Nouveau: glx + damage, no extras
    picom -b --backend glx --vsync \
      --use-damage \
      --config $HOME/.config/bspwm/picom.conf &
    ;;
  *)
    # Fallback: safe xrender backend
    picom -b --backend xrender --vsync \
    	--config $HOME/.config/bspwm/picom.conf &
    ;;
esac
##########################################################

sh ${XDG_BIN_HOME:-$HOME/bin}/toggle-bar.sh --start --wm bspwm &
sh ${XDG_BIN_HOME:-$HOME/bin}/polkitkdeauth.sh & # authentication dialogue for GUI apps
# Restores whatever was last chosen — photo, video, Wallpaper Engine scene or
# shader. meowrch-wallpaper picks the X11 backend itself (feh, xwinwrap+mpv,
# linux-wallpaperengine or neowall); video is the only one that needs an
# extra package on X11: xwinwrap-git.
sh ${XDG_BIN_HOME:-$HOME/bin}/set-wallpaper.sh --current & # set current wallpaper