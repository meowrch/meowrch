# Wallpaper manager

`meowrch-wallpaper` is a thin orchestrator in front of the tools that actually
draw the desktop background. It does not render anything itself:

| Kind | Wayland | X11 |
|------|---------|-----|
| Photo | `awww img` | `feh --no-fehbg --bg-fill` |
| Video | `mpvpaper` | `xwinwrap` + `mpv` |
| Wallpaper Engine | `linux-wallpaperengine` | `linux-wallpaperengine` |
| Shader | `neowall` | `neowall` |

Its own work is the part those tools cannot do together: exactly one renderer
owns the background, the choice survives a restart, and a still frame stays
available for the lockscreen and the themed menus.

## Why a manager and not another engine

Every live backend draws its own layer-shell surface (or its own `picom`-backed
X11 window). Two of them at once means the top one wins and the other keeps
burning GPU on invisible frames. `meowrch-wallpaper` serializes them: it stops
the previous backend before starting the next one, under a lock, and records
which one is alive.

`awww-daemon` keeps running for photos and is stopped while a live renderer
owns the background, then started again through `uwsm-launcher.sh` when a photo
comes back.

## Commands

```bash
meowrch-wallpaper apply ~/Pictures/wall.png          # kind detected from the path
meowrch-wallpaper apply --kind video ~/Videos/clip.mp4
meowrch-wallpaper apply --kind engine 1845706469     # Steam workshop id or folder
meowrch-wallpaper apply --kind shader tokyo_night    # bare name is resolved
meowrch-wallpaper apply --outputs eDP-1,HDMI-A-1 --kind engine 1845706469

meowrch-wallpaper current --json
meowrch-wallpaper list --kind video --json --with-thumbs
meowrch-wallpaper random [--kind shader]
meowrch-wallpaper restore        # what set-wallpaper.sh --current calls
meowrch-wallpaper stop           # kill live renderers, leave the compositor background
meowrch-wallpaper poster         # re-render the still frame of the active wallpaper
meowrch-wallpaper doctor --json
```

`--dry-run` prints the exact commands without touching the desktop; together
with `--json` it is what the tests assert on.

`set-wallpaper.sh` stays as a compatibility wrapper, so the session starters,
the mewline bar and the quickshell widgets keep working unchanged.

## Where wallpapers are found

Defaults in `~/.config/meowrch/wallpaper.conf`:

| Kind | Location |
|------|----------|
| Photos | `~/.local/share/wallpapers` (extensions: png, jpg, jpeg, webp, gif, bmp, avif) |
| Videos | `~/.local/share/wallpapers` (mp4, mkv, webm, mov, m4v, avi) |
| Wallpaper Engine | Steam workshop `431960` in the usual library paths, plus any folder holding a `project.json` |
| Shaders | `~/.config/neowall/shaders`, `~/.local/share/neowall/shaders` |

One folder holds photos and videos because the extension tells them apart; a
subdirectory with `project.json` is a Wallpaper Engine project. Add more
folders by editing the `WALLPAPER_*_DIRS` arrays.

`/usr/share/neowall/shaders` is not searched by default. The `neowall` package
installs about twenty demo shaders there, and listing them buried Meowrch's own
wallpapers in the picker. The files stay on disk untouched, so package upgrades
keep working; add the path to `WALLPAPER_SHADER_DIRS` to see them again.

### Adding wallpapers

**Photos.** Drop the files into `~/.local/share/wallpapers` (or any folder in
`WALLPAPER_IMAGE_DIRS`). Nested folders one level deep are scanned too.

**Videos.** Drop `.mp4` / `.mkv` / `.webm` files into the same folder or into a
folder listed in `WALLPAPER_VIDEO_DIRS`. The first time the picker opens it
extracts a frame per video with ffmpeg; after that the preview comes from the
cache. Peek at frame two seconds in, which avoids the fade-in most loops start
with.

**Wallpaper Engine.** Subscribe to scenes in the Wallpaper Engine Workshop in
Steam; they download to
`~/.steam/steam/steamapps/workshop/content/431960/<id>/`, which the manager
scans automatically. Steering a scene also needs the engine itself:

```bash
yay -S linux-wallpaperengine-git
```

To use a scene you made yourself, point `WALLPAPER_ENGINE_DIRS` at the folder
that contains its `project.json`. In the picker you can also pass a bare
workshop id: `meowrch-wallpaper apply --kind engine 1845706469`.

**Shaders.** Install `neowall`:

```bash
yay -S neowall-bin
```

Meowrch's own shaders are installed into `~/.config/neowall/shaders/`; your
own go there too, and `neowall new <name>` scaffolds one. Shadertoy exports
convert with `neowall import export.json <name>`. The manager lists whatever is
in `WALLPAPER_SHADER_DIRS` and never edits the user's own
`~/.config/neowall/config.vibe`.

## State

| Path | Contents |
|------|----------|
| `$XDG_STATE_HOME/meowrch/wallpaper/state.json` | kind, source, backend, outputs, poster, timestamp |
| `$XDG_STATE_HOME/meowrch/wallpaper/poster.png` | still frame of the active live wallpaper |
| `$XDG_STATE_HOME/meowrch/wallpaper/neowall.vibe` | neowall config written by the manager |
| `$XDG_STATE_HOME/meowrch/wallpaper/renderer.log` | stdout/stderr of the live renderers |
| `$XDG_STATE_HOME/meowrch/wallpaper/procs/*.pid` | pids of the spawned renderers |
| `$XDG_CACHE_HOME/mewline/thumbs/<kind>/<hash>.png` | previews for the rofi picker and the shell |
| `~/.local/share/wallpapers/.current.wall` | symlink to the still frame (or the photo itself) |

Everything that reads `.current.wall` — hyprlock, the rofi background, the
screen locker and pawlette — therefore keeps working with live wallpapers, and
the dynamic theme is recoloured from the still frame.

## Backend notes

**neowall** is never started against the user's own
`~/.config/neowall/config.vibe`: the manager writes its own config under the
state directory and passes it with `-c`, so a hand-tuned config is never
overwritten. The managed config only sets `shader`, an optional `shader_fps`
and `pause_on_fullscreen`.

**linux-wallpaperengine** needs an explicit screen list: layer surfaces are
created only for outputs named on the command line. The manager enumerates
outputs with `hyprctl`, `niri msg`, `wlr-randr` or `xrandr` depending on the
session and passes one `--screen-root NAME --bg PATH` pair per monitor.

**Videos on X11** use `xwinwrap` + `mpv` and are the most fragile path: they
need the compositor (picom on bspwm here) to keep drawing, and a wallpaper
video is a fullscreen override-redirect window. Expect it to be marked
experimental. One `xwinwrap` runs per monitor, each recorded separately so a
switch stops all of them; `mpvpaper` is not involved — it is a Wayland-only
client.

## bspwm (X11)

Everything works on the X11 fallback, with one extra package: videos need
`xwinwrap-git`. Photos use `feh`, Wallpaper Engine and shaders use the same
binaries as on Wayland, and `.current.wall` is kept up to date just as well,
so `betterlockscreen` and the rofi background follow along.

The bspwm autostart calls `sh set-wallpaper.sh --current`, and that script is
written to POSIX sh (it uses `$0`, not `BASH_SOURCE`) so it works when `sh` is
dash or bash in POSIX mode.

## Requirements

Installed through the installer's optional `wallpapers` package category, or
by hand:

```bash
sudo pacman -S mpv
yay -S mpvpaper neowall-bin linux-wallpaperengine-git xwinwrap-git
```

`mpvpaper` is only used on Wayland and `xwinwrap-git` only on X11; installing
both keeps a dual-session setup working.

The manager degrades cleanly: without `mpvpaper` the video menu entry explains
which package is missing, without `neowall` the shader entry disappears, and
photos always work.

## Troubleshooting

`meowrch-wallpaper doctor` reports the session, compositor, outputs, the kinds
that have entries and which backends are installed.

`$XDG_STATE_HOME/meowrch/wallpaper/renderer.log` holds what the live renderers
printed. For a black screen with a shader, `neowall render <shader> --check`
prints the compiler error; for Wallpaper Engine, run the same
`linux-wallpaperengine` command that `--dry-run` printed.

If the wallpaper did not change at all, check for a leftover process from a
previous session (`pgrep -a neowall mpvpaper linux-wallpaperengine`):
`meowrch-wallpaper stop` is the safe way to clear them.
