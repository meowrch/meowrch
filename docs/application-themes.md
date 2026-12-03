# Application themes

Meowrch themes third-party applications through pawlette. Two mechanisms
exist, and most apps use both:

1. **Templates** — a `~/.config/<app>/config.pawlette` file is rendered into
   `config` on every `pawlette apply`. Use this when the app reads its colours
   from a file inside `~/.config`.
2. **Plugins** — executables in `~/.local/share/pawlette/plugins/` run after
   the templates. Each receives the palette as `PAWLETTE_*` environment
   variables and per-plugin settings as `PAWLETTE_PLUGIN_*`. Use a plugin when
   the target file lives outside `~/.config` (Konsole, Steam) or when the
   application needs to be told to reload.

Both run on every `pawlette apply` and `pawlette render`, so every plugin must
be idempotent: writing the same output twice must not change anything.

## Supported applications

| Application | Mechanism | Applies |
|---|---|---|
| VS Code and forks | `vscode.py` installs `meowrch-code-theme` into every detected editor; the extension syncs the palette and selects itself | window start / file change |
| Zed | `zed.py` writes `~/.config/zed/themes/meowrch.json` (schema v0.2.0) and selects it in `settings.json` | immediately (Zed watches the themes dir) |
| Obsidian | `obsidian.py` writes a CSS snippet into every vault and enables it in `appearance.json` | immediately (Obsidian watches snippets) |
| GTK 3 / GTK 4 / libadwaita | `~/.config/gtk-{3,4}.0/gtk.css.pawlette` defines the palette; `adw-gtk3-recolor.sh` builds and activates the adw-gtk3 variant | app start |
| Qt (qt5ct/qt6ct) | `~/.config/qt{5,6}ct/colors/meowrch.conf.pawlette`; `qt-reload.sh` nudges KDE apps | KDE apps live, others on app start |
| Konsole | `konsole.py` writes a colour scheme and profile, and switches open sessions with `konsoleprofile` | open sessions live |
| Fuzzel | `~/.config/fuzzel/fuzzel.ini.pawlette` | next launch |
| Foot | `~/.config/foot/foot.ini.pawlette` | applies on SIGUSR1 / next launch |
| Kitty / Alacritty / WezTerm-style terminals | existing terminal templates and reload plugins | reload plugin sends the signal |
| Hyprlock | `hyprlock.conf.pawlette` | next lock |
| KeePassXC | `keepassxc.py` selects the Qt palette (`ApplicationTheme=classic`) and points qt5ct/qt6ct at the pawlette scheme | next app start |
| Steam | `steam.py` writes a Millennium theme, only when Millennium is installed | next Steam UI reload |
| Rofi / Waybar / Dunst / SwayNC / btop / yazi / lsd / micro / tmux / starship / fish / zsh | existing templates | reload plugin where supported |

Not themed:

* **ZCode** — only `system`/dark/light modes, palette compiled into
  `app.asar`; no user stylesheet, theme folder or extension API.
* **Firefox / Zen** — a fixed palette fights the page colours and a
  `userChrome.css` override with `!important` breaks extensions such as
  Adaptive Tab Bar Colour, so browsers are deliberately left alone.
* **Chrome / Chromium** — only via the GTK theme in its own appearance
  settings, not from pawlette.

## Qt hot reload

qt5ct/qt6ct have no live-reload API: a Qt app reads the palette when it starts.
`qt-reload.sh` does what is possible:

* broadcasts `org.kde.KGlobalSettings.notifyChange` so KDE apps repaint with
  the new palette immediately;
* runs `konsoleprofile colors=Meowrch` so open Konsole sessions switch colour
  scheme without restarting;
* other Qt apps pick the palette up on their next start.

## Konsole

Konsole only reads schemes from `~/.local/share/konsole/`, which pawlette does
not scan, so `konsole.py` writes:

* `Meowrch.colorscheme` — background, foreground and all 16 ANSI colours;
* `Meowrch.profile` — a profile that selects the scheme;
* `~/.config/konsolerc` — `DefaultProfile=Meowrch.profile`, patched line by
  line so other Konsole settings survive.

Files are written even when Konsole is not installed; they start working as
soon as the package is added.

## VS Code and forks

`vscode.py` finds the latest VSIX under `~/.local/share/meowrch/vscode/` and
installs it into every editor it detects:

`Code`, `Code - Insiders`, `VSCodium`, `Code - OSS`, `Cursor`,
`Antigravity`, `Windsurf`.

It compares the installed `dimflix-official.meowrch-theme-<version>` directory
with the VSIX version and only calls the editor CLI when an install or upgrade
is needed. The extension itself then keeps
`~/.config/meowrch-code-theme/theme.json` synced into its bundled theme and
selects `Meowrch Theme` on startup, so every fork gets the same deep theme.

## Renderer guarantees

`pawlette apply`:

* never writes the active palette in `--dry-run`;
* renders each template through a temp file + rename, so a running application
  never sees a half-written config, and keeps the file mode of the target;
* exits non-zero when a plugin fails, so callers can keep the previous theme
  and tell the user.

`pawlette render` re-renders from the cached palette, so a UI that only lost a
config file can be repaired without re-extracting colours.

## Template filters and hyprlock

Available filters: `alpha N`, `lighten N`, `darken N`, `strip`, `rgb`,
`rgba [N]`, `uppercase`.

Hyprland and hyprlock treat `#` as a comment and reject 8-digit hex, so colours
with transparency are written as `rgba({{role | rgb}}, 0.75)` rather than
`{{role | alpha 75}}`. Use the `rgba` filter only on a pawlette version that
ships it; `rgba({{role | rgb}}, a)` works on older installs too.

Fuzzel wants `RRGGBBAA` without `#`, so its template uses
`{{role | alpha 100 | strip}}`.

## Plugin contract

A plugin is an executable file in `~/.local/share/pawlette/plugins/`. Python
files are invoked with the current interpreter; anything else must have a
shebang and the executable bit.

Environment:

- `PAWLETTE_COLOR_*` — UI roles: `BG`, `BG_ALT`, `SURFACE`, `SURFACE_ALT`,
  `TEXT`, `TEXT_MUTED`, `TEXT_SUBTLE`, `PRIMARY`, `SECONDARY`,
  `BORDER_ACTIVE`, `BORDER_INACTIVE`, `CURSOR`, `SELECTION_BG`
- `PAWLETTE_ANSI_COLOR0..15` — the terminal palette
- `PAWLETTE_COLOR_RED/GREEN/YELLOW/BLUE/CYAN/MAGENTA` — semantic hues
- `PAWLETTE_PLUGIN_<KEY>` — every key from `[plugins.<name>]` in
  `~/.config/pawlette/pawlette.toml`

Rules:

- exit 0 and log a warning when the target application is not installed;
- never fail the whole apply because one app is missing;
- keep edits to foreign config files surgical — preserve comments, key order
  and unrelated sections;
- use managed blocks for files that are not valid JSON/INI.

## Per-application notes

### Zed

Zed hot-reloads themes from `~/.config/zed/themes` but does not watch
`settings.json`, so the plugin rewrites only the top-level `"theme"` value and
keeps every comment. Syntax colours mirror `meowrch-code-theme` so both editors
read the same.

### KeePassXC

KeePassXC's own light/dark themes use hard-coded palettes. `classic` is the only
mode that follows the Qt palette, so the plugin selects it and makes qt5ct /
qt6ct point at the scheme pawlette renders (`colors/meowrch.conf`). This also
replaces stale schemes left behind by the old mewline theme pipeline.

### Steam

The current Steam UI can only be skinned through a loader. The plugin targets
[Millennium](https://steambrew.app): it writes a local theme to
`~/.steam/steam/millennium/themes/pawlette/` and selects it in
`~/.config/millennium/config.json`. Without Millennium the plugin does nothing.
