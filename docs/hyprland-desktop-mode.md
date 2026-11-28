# Hyprland Desktop Mode (experimental)

Answer **Yes** to **Build the optional Meowrch Hyprbars plugin** when installing Hyprland with Meowrch, and use a Mewline QS build that includes Desktop Mode. The installer stages the plugin as your user; it does not load it or change the current session. At the next Hyprland login, Meowrch loads the staged plugin if its ABI matches. The session still starts in tiling mode.

- Press **Super+F11** or click **Desktop** in the top bar to switch modes.
- Drag a window by its title bar and resize it by its edges. The title bar buttons minimize, maximize, and close the window. Double-clicking the title bar toggles maximize.
- Click an icon in the bottom dock to focus or restore its window, even on another workspace. Maximize keeps the dock visible; fullscreen does not.
- Switching back restores minimized windows and retiles windows the mode made floating. It does not reconstruct the original split tree. Pinned, grouped, special-workspace, and true fullscreen windows are not converted.

The plugin build is pinned to the tested **Hyprland 0.57.2 ABI**. On an existing matching installation, run `~/.local/bin/meowrch-hyprbars build`, then log in again or run `~/.local/bin/meowrch-hyprbars load` in the current session. The build needs the matching Hyprland headers, Git, a C++ compiler, Make, and pkg-config. After updating Hyprland, the helper refuses to load an incompatible build; do not copy an old `.so` over a new one.

To recover the tiled layout if Mewline QS is not running, use `hyprctl eval 'MewlineDesktop.set_enabled(false)'` before removing the controller. To opt out of plugin loading at future logins, move aside the `meowrch/hyprbars` directory under `${XDG_CACHE_HOME:-$HOME/.cache}` after disabling the mode, then log in again.
