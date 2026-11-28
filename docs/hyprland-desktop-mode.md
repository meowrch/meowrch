# Hyprland Desktop Mode (experimental)

**On Meowrch 4.2**, answer **Yes** to **Build the optional Meowrch Hyprbars plugin** when installing Hyprland. The default is **No**. The installer asks the helper shipped by `mewline-qs` to build as your desktop user; it does not load a plugin into the current session. At the next Hyprland login, Meowrch loads the staged plugin if its ABI matches. You still start in tiling mode.

Meowrch only supplies two adapters. By default they use `desktop-mode.lua` and `mewline-hyprbars` from `/usr/share/mewline-qs/hyprland/`. If an older Mewline package lacks these files, startup skips the integration. An explicit build reports what is missing; the optional failure does not abort installation or trigger a system upgrade.

For a development build, set `MEWLINE_QS_DIR` to the **absolute path to `mewline-qs/config/quickshell`** in the environment that launches the installer, Hyprland and Mewline. The adapters use the sibling `config/hyprland` directory instead of mixing packaged and checkout versions. Exporting the variable in a terminal affects commands there, not an already running Hyprland session.

**Without Meowrch**, use the [Mewline standalone setup](https://github.com/meowrch/mewline-qs/blob/HEAD/docs/hyprland-desktop-mode.md), also installed at `/usr/share/doc/mewline-qs/docs/hyprland-desktop-mode.md`. It includes the build command, `hyprland.lua` snippet and shortcut. Do **not** also add that snippet to the Meowrch config: the adapters already load it.

## Using the mode

- Press **Super+F11** or click **Desktop** in the Mewline bar to switch modes.
- Drag a window by its title bar and resize it by its edges. The title bar buttons minimize, maximize and close the window. Double-clicking the title bar toggles maximize.
- Click an icon in the bottom dock to focus or restore its window, even on another workspace. Maximize keeps the dock visible; fullscreen does not.
- Switching back restores minimized windows and retiles windows the mode made floating. It does not reconstruct the original split tree. Pinned, grouped, special-workspace and true fullscreen windows are not converted.

## Building again or opting out

The helper is pinned to the tested **Hyprland 0.57.2 ABI**. To opt in after installation, run `~/.local/bin/meowrch-hyprbars build`, then log in again (or run `~/.local/bin/meowrch-hyprbars load` if no Hyprbars is loaded yet). You need Python, Lua headers, matching Hyprland headers, Git, a C++ compiler, Make and pkg-config. Do not load stock Hyprbars alongside this build.

A staged `1.0-meowrch` plugin on the matching ABI still supports basic Desktop Mode. With `1.1-mewline`, releasing a title bar at the left or right edge snaps the window to half width; the top edge maximizes it. For stable-ID or edge snapping patch changes, **rebuild with the new helper and log in again**, even on the same Hyprland version. After an ABI-changing Hyprland update, wait for a compatible helper rather than force-loading an old `.so`.

To recover the tiled layout if Mewline is not running, use `hyprctl eval 'MewlineDesktop.set_enabled(false)'` before removing the controller. To opt out of plugin loading at future logins, disable the mode, move aside `${XDG_CACHE_HOME:-$HOME/.cache}/meowrch/hyprbars` (the directory containing `manifest.json`), then log in again.
