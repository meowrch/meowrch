"""pawlette plugin: steam

Applies the active palette to the Steam client through Millennium.

Steam's current (React/CEF) UI cannot be skinned without a loader, so this
plugin only does anything when Millennium is installed. It then:

* writes a local theme to ``<steam>/millennium/themes/pawlette/`` with
  ``skin.json`` (default patches + root colours), ``colors.css`` for
  Millennium's colour editor and the ``*.custom.css`` files Millennium
  injects into the client;
* selects the theme in ``~/.config/millennium/config.json``
  (``themes.activeTheme``) when that config already exists.

Theme changes are picked up after Steam/Millennium reloads its UI (next
start or the "reload" button in Millennium settings).
"""

from __future__ import annotations

import json
import logging
import os
import sys
from pathlib import Path

logging.basicConfig(format="%(levelname)-8s %(message)s", level=logging.INFO)
log = logging.getLogger("steam")

THEME_ID = "pawlette"
THEME_NAME = "Meowrch Pawlette"

STEAM_ROOTS = (
    Path(".steam") / "steam",
    Path(".local") / "share" / "Steam",
    Path(".var") / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam",
)

# Token names used by the Steam client (sp.css) and Millennium themes.
DULL_STEPS = 12
ACCENT_STEPS = 12


# ---------------------------------------------------------------------------
# Colour helpers
# ---------------------------------------------------------------------------


def _clean(value: str) -> str:
    s = str(value).strip()
    if s.startswith("#") and len(s) > 7:
        return "#" + s[-6:]
    return s


def _rgb(value: str) -> tuple[int, int, int]:
    s = _clean(value).lstrip("#")
    if len(s) == 3:
        s = "".join(c * 2 for c in s)
    if len(s) != 6:
        return (0, 0, 0)
    try:
        return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)
    except ValueError:
        return (0, 0, 0)


def _hex(r: int, g: int, b: int) -> str:
    clamp = lambda v: max(0, min(255, int(v)))  # noqa: E731
    return f"#{clamp(r):02x}{clamp(g):02x}{clamp(b):02x}"


def _blend(fg: str, bg: str, weight: float) -> str:
    rf, gf, bf = _rgb(fg)
    rb, gb, bb = _rgb(bg)
    return _hex(
        rf * weight + rb * (1 - weight),
        gf * weight + gb * (1 - weight),
        bf * weight + bb * (1 - weight),
    )


def _rgba(color: str, alpha: float) -> str:
    r, g, b = _rgb(color)
    return f"rgba({r}, {g}, {b}, {alpha:g})"


def _brightness(value: str) -> float:
    r, g, b = _rgb(value)
    return (r * 0.299 + g * 0.587 + b * 0.114) / 255.0


def _palette() -> dict[str, str]:
    return {
        k.removeprefix("PAWLETTE_").lower(): v
        for k, v in os.environ.items()
        if k.startswith("PAWLETTE_") and not k.startswith("PAWLETTE_PLUGIN_")
    }


# ---------------------------------------------------------------------------
# Discovery
# ---------------------------------------------------------------------------


def find_steam_dir(home: Path) -> Path | None:
    for root in STEAM_ROOTS:
        candidate = home / root
        if candidate.is_dir():
            return candidate
    return None


def millennium_installed(steam_dir: Path) -> bool:
    return (steam_dir / "millennium").is_dir() or Path(
        "/usr/lib/millennium"
    ).exists()


# ---------------------------------------------------------------------------
# Generated files
# ---------------------------------------------------------------------------


def _accent_ramp(primary: str) -> list[tuple[int, str]]:
    """--color-accent-1..12; step 4 is the client's main accent."""
    ramp = []
    for step in range(1, ACCENT_STEPS + 1):
        if step == 4:
            color = primary
        elif step < 4:
            color = _blend("#000000", primary, (4 - step) * 0.18)
        else:
            color = _blend("#ffffff", primary, (step - 4) * 0.12)
        ramp.append((step, color))
    return ramp


def build_root_colors(p: dict[str, str]) -> str:
    """The ``:root`` block Millennium parses into ``themes.themeColors``."""
    bg = _clean(p.get("color_bg", "#1b2838"))
    text = _clean(p.get("color_text", "#c7d5e0"))
    primary = _clean(p.get("color_primary", "#66c0f4"))
    lines = [":root {"]
    # Dull ramp: darkest is the window background, the brightest the text.
    for step in range(1, DULL_STEPS + 1):
        weight = (step - 1) / (DULL_STEPS - 1)
        lines.append(f"  --color-dull-{step}: {_blend(text, bg, weight * 0.85):s};")
    for step, color in _accent_ramp(primary):
        lines.append(f"  --color-accent-{step}: {color};")
    lines.extend(
        [
            f"  --color-text-body-title: {text};",
            f"  --color-text-body-subtitle: {text};",
            f"  --color-text-body-body: {text};",
            f"  --color-text-body-description: {_blend(text, bg, 0.75)};",
            f"  --color-text-body-note: {_blend(text, bg, 0.60)};",
            "}",
        ]
    )
    return "\n".join(lines) + "\n"


def build_client_css(p: dict[str, str]) -> str:
    bg = _clean(p.get("color_bg", "#1b2838"))
    bg_alt = _clean(p.get("color_bg_alt", _blend("#ffffff", bg, 0.06)))
    surface = _clean(p.get("color_surface", _blend("#ffffff", bg, 0.12)))
    text = _clean(p.get("color_text", "#c7d5e0"))
    text_muted = _clean(p.get("color_text_muted", _blend(text, bg, 0.75)))
    primary = _clean(p.get("color_primary", "#66c0f4"))
    border = _clean(p.get("color_border_inactive", _blend(text, bg, 0.18)))
    hover = _rgba(text, 0.10)
    active = _rgba(text, 0.18)
    accent_lines = "\n".join(
        f"  --color-accent-{step}: {color} !important;"
        for step, color in _accent_ramp(primary)
    )

    return f"""\
/* Generated by Pawlette — edit ~/.config/pawlette/pawlette.toml or the
   palette source, not this file. */

:root {{
  --pawlette-bg: {bg};
  --pawlette-bg-alt: {bg_alt};
  --pawlette-surface: {surface};
  --pawlette-text: {text};
  --pawlette-text-muted: {text_muted};
  --pawlette-accent: {primary};
  --pawlette-border: {border};
}}

/* Steam's own scoped tokens: overriding them at the root recolours the
   library, downloads page, friends list and most panels. */
:root,
:where(._2Z-Zr4UW8-jHrU5olM_rpn),
:where(.xqG5GdDEeYauX2ots2DLl) {{
  --color-dull-1: {bg} !important;
  --color-dull-2: {bg_alt} !important;
  --color-dull-3: {_blend(text, bg, 0.08)} !important;
  --color-dull-4: {_blend(text, bg, 0.12)} !important;
  --color-dull-5: {_blend(text, bg, 0.16)} !important;
  --color-dull-6: {_blend(text, bg, 0.22)} !important;
  --color-dull-7: {_blend(text, bg, 0.30)} !important;
  --color-dull-8: {_blend(text, bg, 0.40)} !important;
  --color-dull-9: {_blend(text, bg, 0.52)} !important;
  --color-dull-10: {_blend(text, bg, 0.66)} !important;
  --color-dull-11: {_blend(text, bg, 0.82)} !important;
  --color-dull-12: {text} !important;

{accent_lines}

  --color-text-body-title: {text} !important;
  --color-text-body-subtitle: {text} !important;
  --color-text-body-body: {text} !important;
  --color-text-body-description: {text_muted} !important;
  --color-text-body-note: {text_muted} !important;

  --SystemAccentColor: {primary} !important;
  --SystemAccentColorLight1: {_blend("#ffffff", primary, 0.12)} !important;
  --SystemAccentColorLight2: {_blend("#ffffff", primary, 0.24)} !important;
  --SystemAccentColorLight3: {_blend("#ffffff", primary, 0.36)} !important;
  --SystemAccentColorDark1: {_blend("#000000", primary, 0.12)} !important;
  --SystemAccentColorDark2: {_blend("#000000", primary, 0.24)} !important;
  --SystemAccentColorDark3: {_blend("#000000", primary, 0.36)} !important;
}}

body, ._1n7Wmee2nyJKrP6z2JEn5W {{
  background-color: {bg} !important;
  color: {text} !important;
}}

a, ._3ydigb6pPPR7NJG3kS3Fb5 {{
  color: {primary} !important;
}}

::selection {{
  background-color: {_rgba(primary, 0.35)} !important;
  color: {text} !important;
}}

::-webkit-scrollbar-thumb {{
  background-color: {_rgba(primary, 0.35)} !important;
}}

::-webkit-scrollbar-thumb:hover {{
  background-color: {_rgba(primary, 0.55)} !important;
}}

::-webkit-scrollbar-track {{
  background-color: {bg_alt} !important;
}}
"""


def build_skin_json(p: dict[str, str]) -> dict:
    return {
        "name": THEME_NAME,
        "author": "Meowrch",
        "description": "Pawlette palette for the Steam client",
        "version": "1.0.0",
        "header_image": "header.png",
        "splash_image": "splash.png",
        "github": {"owner": "meowrch", "repo_name": "meowrch"},
        "tags": ["dark"],
        "UseDefaultPatches": True,
        "RootColors": "colors.css",
    }


def _png_placeholder(color: str = "#1b2838") -> bytes:
    """Tiny solid-colour PNG, so Millennium always finds its images."""
    import struct
    import zlib

    size = 8
    r, g, b = _rgb(color)

    def chunk(name: bytes, data: bytes) -> bytes:
        body = struct.pack(">I", len(data)) + name + data
        return body + struct.pack(">I", zlib.crc32(name + data) & 0xFFFFFFFF)

    ihdr = chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
    raw = (b"\x00" + bytes([r, g, b] * size)) * size
    idat = chunk(b"IDAT", zlib.compress(raw, 1))
    return b"\x89PNG\r\n\x1a\n" + ihdr + idat + chunk(b"IEND", b"")


# ---------------------------------------------------------------------------
# Activation
# ---------------------------------------------------------------------------


def activate(config_path: Path) -> None:
    if not config_path.is_file():
        log.info(
            "Millennium config %s does not exist yet — theme written but not "
            "activated; enable it in Millennium settings",
            config_path,
        )
        return

    try:
        data = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        log.warning("Could not read %s: %s", config_path, exc)
        return

    if not isinstance(data, dict):
        return

    themes = data.setdefault("themes", {})
    if not isinstance(themes, dict):
        themes = {}
        data["themes"] = themes
    if themes.get("activeTheme") == THEME_ID:
        return
    themes["activeTheme"] = THEME_ID

    try:
        config_path.write_text(
            json.dumps(data, indent=2) + "\n", encoding="utf-8"
        )
    except OSError as exc:
        log.warning("Could not update %s: %s", config_path, exc)
        return
    log.info("Activated Millennium theme %r (applies on next UI reload)", THEME_ID)


def main() -> int:
    palette = _palette()
    if not palette.get("color_bg"):
        log.warning("No PAWLETTE_* palette in the environment; skipping")
        return 0

    home = Path(os.path.expanduser("~"))
    steam_dir = find_steam_dir(home)
    if steam_dir is None:
        log.info("Steam is not installed; skipping")
        return 0
    if not millennium_installed(steam_dir):
        log.info("Millennium is not installed; skipping Steam theme")
        return 0

    theme_dir = steam_dir / "millennium" / "themes" / THEME_ID
    try:
        theme_dir.mkdir(parents=True, exist_ok=True)
        (theme_dir / "skin.json").write_text(
            json.dumps(build_skin_json(palette), indent=2) + "\n",
            encoding="utf-8",
        )
        root_colors = build_root_colors(palette)
        (theme_dir / "colors.css").write_text(root_colors, encoding="utf-8")
        client_css = build_client_css(palette)
        for name in (
            "libraryroot.custom.css",
            "bigpicture.custom.css",
            "friends.custom.css",
        ):
            (theme_dir / name).write_text(client_css, encoding="utf-8")
        image = _png_placeholder(palette.get("color_primary", "#1b2838"))
        for name in ("header.png", "splash.png"):
            (theme_dir / name).write_bytes(image)
    except OSError as exc:
        log.warning("Could not write the Millennium theme: %s", exc)
        return 0
    log.info("Wrote Millennium theme to %s", theme_dir)

    config_home = Path(
        os.environ.get("XDG_CONFIG_HOME", home / ".config")
    )
    activate(config_home / "millennium" / "config.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
