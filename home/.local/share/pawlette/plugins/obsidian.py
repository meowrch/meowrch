"""pawlette plugin: obsidian

Keeps every Obsidian vault in sync with the active pawlette palette.

The plugin writes a CSS snippet with Obsidian's own custom properties into
``<vault>/.obsidian/snippets/pawlette.css`` and enables it in
``appearance.json``. The snippet is moved to the end of the enabled list so
it wins over older generated snippets (``minflair.css``/``mewline.css``).

Vaults are discovered through ``obsidian.json`` in the usual config roots
(native, Flatpak and Snap installations).

Configuration (pawlette.toml)::

    [plugins.obsidian]
    snippet_name = "pawlette"   # snippet file stem
"""

from __future__ import annotations

import json
import logging
import os
import sys
from pathlib import Path

logging.basicConfig(format="%(levelname)-8s %(message)s", level=logging.INFO)
log = logging.getLogger("obsidian")

SNIPPET_NAME = os.environ.get("PAWLETTE_PLUGIN_SNIPPET_NAME", "pawlette")

CONFIG_CANDIDATES = (
    Path(".config") / "obsidian",
    Path(".var") / "app" / "md.obsidian.Obsidian" / ".config" / "obsidian",
    Path("snap") / "obsidian" / "current" / ".config" / "obsidian",
)

# Hues used for the semantic colors, harmonized with the active accent.
HUES = {
    "red": 0,
    "orange": 28,
    "yellow": 48,
    "green": 142,
    "cyan": 188,
    "blue": 214,
    "purple": 270,
    "pink": 330,
}


# ---------------------------------------------------------------------------
# Colour helpers
# ---------------------------------------------------------------------------


def sanitize_color(value: str) -> str:
    s = str(value)
    if s.startswith("#") and len(s) > 7:
        return "#" + s[-6:]
    return s


def get_brightness(value: str) -> float:
    s = str(value)
    r = g = b = 0.0
    if s.startswith("#"):
        if len(s) == 7:
            r, g, b = (int(s[1:3], 16), int(s[3:5], 16), int(s[5:7], 16))
        elif len(s) == 9:
            r, g, b = (int(s[3:5], 16), int(s[5:7], 16), int(s[7:9], 16))
        elif len(s) == 4:
            r, g, b = (int(s[1] * 2, 16), int(s[2] * 2, 16), int(s[3] * 2, 16))
    return (r * 0.299 + g * 0.587 + b * 0.114) / 255.0


def hex_to_rgb(value: str) -> tuple[int, int, int]:
    s = sanitize_color(value).lstrip("#")
    if len(s) == 3:
        s = "".join(c * 2 for c in s)
    if len(s) != 6:
        return (0, 0, 0)
    try:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    except ValueError:
        return (0, 0, 0)


def to_hex(r: int, g: int, b: int) -> str:
    clamp = lambda v: max(0, min(255, int(v)))  # noqa: E731
    return f"#{clamp(r):02x}{clamp(g):02x}{clamp(b):02x}"


def blend_hex(f_hex: str, b_hex: str, w: float) -> str:
    """Mix *f_hex* over *b_hex*; ``w=1`` is pure foreground."""
    f = sanitize_color(f_hex).lstrip("#")
    b = sanitize_color(b_hex).lstrip("#")
    if len(f) == 3:
        f = "".join(c * 2 for c in f)
    if len(b) == 3:
        b = "".join(c * 2 for c in b)
    if len(f) != 6 or len(b) != 6:
        return b_hex
    rf, gf, bf = int(f[0:2], 16), int(f[2:4], 16), int(f[4:6], 16)
    rb, gb, bb = int(b[0:2], 16), int(b[2:4], 16), int(b[4:6], 16)
    return (
        f"#{int(rf * w + rb * (1 - w)):02x}"
        f"{int(gf * w + gb * (1 - w)):02x}"
        f"{int(bf * w + bb * (1 - w)):02x}"
    )


def rgb_to_hsl(r: int, g: int, b: int) -> tuple[float, float, float]:
    r_pct, g_pct, b_pct = r / 255.0, g / 255.0, b / 255.0
    max_c = max(r_pct, g_pct, b_pct)
    min_c = min(r_pct, g_pct, b_pct)
    lightness = (max_c + min_c) / 2.0
    if max_c == min_c:
        return 0.0, 0.0, lightness
    delta = max_c - min_c
    if lightness > 0.5:
        saturation = delta / (2.0 - max_c - min_c)
    else:
        saturation = delta / (max_c + min_c)
    if max_c == r_pct:
        hue = (g_pct - b_pct) / delta + (6.0 if g_pct < b_pct else 0.0)
    elif max_c == g_pct:
        hue = (b_pct - r_pct) / delta + 2.0
    else:
        hue = (r_pct - g_pct) / delta + 4.0
    return hue * 60.0, saturation, lightness


def force_hsl(h: float, s: float, lightness: float, min_sat: float) -> str:
    s = max(min_sat, s)
    c = (1.0 - abs(2.0 * lightness - 1.0)) * s
    x = c * (1.0 - abs((h / 60.0) % 2.0 - 1.0))
    m = lightness - c / 2.0
    if 0 <= h < 60:
        r, g, b = c, x, 0
    elif 60 <= h < 120:
        r, g, b = x, c, 0
    elif 120 <= h < 180:
        r, g, b = 0, c, x
    elif 180 <= h < 240:
        r, g, b = 0, x, c
    elif 240 <= h < 300:
        r, g, b = x, 0, c
    else:
        r, g, b = c, 0, x
    return to_hex((r + m) * 255, (g + m) * 255, (b + m) * 255)


def tone(base_hex: str, hue: float, lightness: float, min_sat: float = 0.45) -> str:
    r, g, b = hex_to_rgb(base_hex)
    _, s, _ = rgb_to_hsl(r, g, b)
    return force_hsl(hue, s, lightness, min_sat)


def rgb_triple(value: str) -> str:
    r, g, b = hex_to_rgb(value)
    return f"{r}, {g}, {b}"


# ---------------------------------------------------------------------------
# Palette
# ---------------------------------------------------------------------------


def _palette() -> dict[str, str]:
    return {
        k.removeprefix("PAWLETTE_").lower(): v
        for k, v in os.environ.items()
        if k.startswith("PAWLETTE_") and not k.startswith("PAWLETTE_PLUGIN_")
    }


def colors_from_palette(p: dict[str, str]) -> dict[str, str | bool]:
    """Translate pawlette roles into the colour dict used by the CSS builder."""
    bg = sanitize_color(p.get("color_bg", "#000000"))
    fg = sanitize_color(p.get("color_text", "#ffffff"))
    accent = sanitize_color(p.get("color_primary", fg))
    accent_comp = sanitize_color(p.get("color_secondary", accent))
    bg_secondary = sanitize_color(p.get("color_bg_alt", bg))
    bg_tertiary = sanitize_color(p.get("color_surface", bg_secondary))
    selection = sanitize_color(p.get("color_selection_bg", accent))
    muted = sanitize_color(p.get("color_text_muted", blend_hex(fg, bg, 0.6)))
    border = sanitize_color(
        p.get("color_border_inactive", blend_hex(fg, bg, 0.18))
    )
    return {
        "bg": bg,
        "opaqueBg": bg,
        "fg": fg,
        "bgSecondary": bg_secondary,
        "bgTertiary": bg_tertiary,
        "bgAccent": selection,
        "bgAccentComplementary": blend_hex(accent_comp, bg, 0.35),
        "muted": muted,
        "border": border,
        "accent": accent,
        "accentComplementary": accent_comp,
        "shadow": bg,
        "is_dark": get_brightness(bg) <= 0.5,
    }


# ---------------------------------------------------------------------------
# Vault discovery
# ---------------------------------------------------------------------------


def config_roots(home: Path) -> list[Path]:
    xdg = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
    roots = [xdg / "obsidian"]
    for candidate in CONFIG_CANDIDATES[1:]:
        roots.append(home / candidate)
    return roots


def find_vaults(home: Path) -> list[Path]:
    vaults: list[Path] = []
    for config_dir in config_roots(home):
        config_json = config_dir / "obsidian.json"
        if not config_json.is_file():
            continue
        try:
            data = json.loads(config_json.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for vault in (data.get("vaults") or {}).values():
            path = vault.get("path") if isinstance(vault, dict) else None
            if not path:
                continue
            vault_path = Path(path)
            if not (vault_path / ".obsidian").is_dir():
                continue
            real = vault_path.resolve()
            if real not in vaults:
                vaults.append(real)
    return vaults


def enable_snippet(vault: Path) -> None:
    appearance = vault / ".obsidian" / "appearance.json"
    data: dict = {}
    if appearance.is_file():
        try:
            loaded = json.loads(appearance.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                data = loaded
        except (OSError, ValueError):
            data = {}

    enabled = data.get("enabledCssSnippets")
    if not isinstance(enabled, list):
        enabled = []
    # Keep one entry and move it last: later snippets win on equal specificity.
    enabled = [name for name in enabled if name != SNIPPET_NAME]
    enabled.append(SNIPPET_NAME)
    data["enabledCssSnippets"] = enabled

    try:
        appearance.parent.mkdir(parents=True, exist_ok=True)
        appearance.write_text(
            json.dumps(data, indent=2) + "\n", encoding="utf-8"
        )
    except OSError as exc:
        log.warning("Could not update %s: %s", appearance, exc)


# ---------------------------------------------------------------------------
# CSS generation
# ---------------------------------------------------------------------------


def build_css(colors: dict) -> str:
    bg = sanitize_color(colors["bg"])
    opaque_bg = sanitize_color(colors.get("opaqueBg", bg))
    fg = sanitize_color(colors["fg"])
    bg_secondary = sanitize_color(colors["bgSecondary"])
    bg_tertiary = sanitize_color(colors.get("bgTertiary", bg_secondary))
    bg_accent = sanitize_color(colors.get("bgAccent", colors["accent"]))
    bg_accent_comp = sanitize_color(
        colors.get("bgAccentComplementary", colors["accentComplementary"])
    )
    accent = sanitize_color(colors["accent"])
    accent_comp = sanitize_color(colors["accentComplementary"])
    muted = sanitize_color(colors["muted"])
    border = sanitize_color(colors.get("border", muted))
    shadow = sanitize_color(colors.get("shadow", bg))
    is_dark = bool(colors.get("is_dark", True))

    # Semantic colors follow the accent's saturation, so they stay in-palette.
    light = 0.64 if is_dark else 0.44
    semantic = {name: tone(accent, hue, light) for name, hue in HUES.items()}

    # Neutral ramp from the background to the foreground.
    ramp = {
        "00": bg,
        "05": blend_hex(fg, bg, 0.03),
        "10": bg_secondary,
        "20": blend_hex(fg, bg, 0.10),
        "25": blend_hex(fg, bg, 0.13),
        "30": blend_hex(fg, bg, 0.16),
        "40": blend_hex(fg, bg, 0.24),
        "50": blend_hex(fg, bg, 0.34),
        "60": blend_hex(fg, bg, 0.44),
        "70": blend_hex(fg, bg, 0.60),
        "80": blend_hex(fg, bg, 0.72),
        "90": blend_hex(fg, bg, 0.85),
        "100": fg,
    }

    ar, ag, ab = hex_to_rgb(accent)
    accent_h, accent_s, accent_l = rgb_to_hsl(ar, ag, ab)
    accent_hover = blend_hex(fg if is_dark else bg, accent, 0.18)
    accent_light = blend_hex(fg, accent, 0.20)
    accent_dark = blend_hex(bg, accent, 0.20)

    headings = [
        accent,
        accent_comp,
        blend_hex(accent, accent_comp, 0.35),
        blend_hex(accent, accent_comp, 0.65),
        blend_hex(accent, bg, 0.80),
        blend_hex(accent_comp, bg, 0.80),
    ]

    vars: dict[str, str] = {}

    # --- Base neutral scale ---------------------------------------------
    for key, value in ramp.items():
        vars[f"--color-base-{key}"] = value
    vars["--mono-rgb-0"] = rgb_triple(bg)
    vars["--mono-rgb-100"] = rgb_triple(fg)

    # --- Semantic colors -------------------------------------------------
    for name, value in semantic.items():
        vars[f"--color-{name}"] = value
        vars[f"--color-{name}-rgb"] = rgb_triple(value)

    # --- Backgrounds -----------------------------------------------------
    vars["--background-primary"] = opaque_bg
    vars["--background-primary-alt"] = bg_secondary
    vars["--background-secondary"] = bg_secondary
    vars["--background-secondary-alt"] = bg_tertiary
    vars["--background-modifier-border"] = border
    vars["--background-modifier-border-hover"] = blend_hex(
        fg, bg, 0.22 if is_dark else 0.32
    )
    vars["--background-modifier-border-focus"] = accent
    vars["--background-modifier-hover"] = bg_secondary
    vars["--background-modifier-active-hover"] = bg_accent
    vars["--background-modifier-form-field"] = bg_tertiary
    vars["--background-modifier-box-shadow"] = shadow
    vars["--background-modifier-cover"] = shadow
    vars["--background-modifier-message"] = bg_secondary
    vars["--background-modifier-success"] = semantic["green"]
    vars["--background-modifier-success-rgb"] = rgb_triple(semantic["green"])
    vars["--background-modifier-error"] = semantic["red"]
    vars["--background-modifier-error-hover"] = blend_hex(
        fg, semantic["red"], 0.15
    )
    vars["--background-modifier-error-rgb"] = rgb_triple(semantic["red"])

    # --- Text ------------------------------------------------------------
    vars["--text-normal"] = fg
    vars["--text-muted"] = muted
    vars["--text-faint"] = blend_hex(fg, bg, 0.28)
    vars["--text-on-accent"] = opaque_bg
    vars["--text-on-accent-inverted"] = fg
    vars["--text-success"] = semantic["green"]
    vars["--text-warning"] = semantic["orange"]
    vars["--text-error"] = semantic["red"]
    vars["--text-accent"] = accent
    vars["--text-accent-hover"] = accent_comp
    vars["--text-selection"] = bg_accent
    vars["--text-highlight-bg"] = bg_accent
    vars["--text-highlight-bg-active"] = bg_accent_comp
    vars["--bold-color"] = accent
    vars["--italic-color"] = accent_comp

    # --- Accent & interactive -------------------------------------------
    vars["--accent-h"] = str(round(accent_h))
    vars["--accent-s"] = f"{round(accent_s * 100)}%"
    vars["--accent-l"] = f"{round(accent_l * 100)}%"
    vars["--color-accent-hsl"] = "var(--accent-h), var(--accent-s), var(--accent-l)"
    vars["--color-accent"] = accent
    vars["--color-accent-1"] = accent_light
    vars["--color-accent-2"] = accent_dark
    vars["--color-accent-rgb"] = rgb_triple(accent)
    vars["--interactive-accent"] = accent
    vars["--interactive-accent-hover"] = accent_hover
    vars["--interactive-accent-rgb"] = rgb_triple(accent)
    vars["--interactive-normal"] = bg_secondary
    vars["--interactive-hover"] = bg_accent
    vars["--checkbox-color"] = accent
    vars["--checkbox-color-hover"] = accent_hover
    vars["--checkbox-border-color"] = border
    vars["--checkbox-border-color-hover"] = accent
    vars["--checkbox-marker-color"] = opaque_bg
    vars["--slider-thumb-bg"] = accent
    vars["--toggle-thumb-color"] = opaque_bg
    vars["--toggle-thumb-enabled-color"] = opaque_bg
    vars["--toggle-background-color-hover"] = bg_accent

    # --- Links -----------------------------------------------------------
    vars["--link-color"] = accent
    vars["--link-color-hover"] = accent_comp
    vars["--link-external-color"] = accent_comp
    vars["--link-external-color-hover"] = accent
    vars["--link-unresolved-color"] = muted
    vars["--link-unresolved-decoration-color"] = border

    # --- Markdown --------------------------------------------------------
    vars["--inline-title-color"] = accent
    for index, color in enumerate(headings, start=1):
        vars[f"--h{index}-color"] = color
    vars["--heading-formatting"] = muted
    vars["--blockquote-border-color"] = accent
    vars["--blockquote-color"] = muted
    vars["--blockquote-background-color"] = bg_tertiary
    vars["--hr-color"] = border
    vars["--tag-background"] = bg_accent
    vars["--tag-background-hover"] = bg_accent_comp
    vars["--tag-color"] = accent
    vars["--tag-color-hover"] = accent_comp
    vars["--tag-border-color"] = border

    # --- Code ------------------------------------------------------------
    vars["--code-background"] = bg_tertiary
    vars["--code-normal"] = fg
    vars["--code-comment"] = muted
    vars["--code-function"] = accent
    vars["--code-important"] = accent_comp
    vars["--code-keyword"] = accent_comp
    vars["--code-operator"] = muted
    vars["--code-property"] = semantic["orange"]
    vars["--code-punctuation"] = muted
    vars["--code-string"] = semantic["green"]
    vars["--code-tag"] = semantic["red"]
    vars["--code-value"] = semantic["yellow"]

    # --- Window chrome ---------------------------------------------------
    vars["--titlebar-background"] = opaque_bg
    vars["--titlebar-background-focused"] = bg_secondary
    vars["--titlebar-text-color"] = muted
    vars["--titlebar-text-color-focused"] = fg
    vars["--ribbon-background"] = opaque_bg
    vars["--ribbon-background-collapsed"] = bg_secondary
    vars["--status-bar-background"] = opaque_bg
    vars["--status-bar-border-color"] = border
    vars["--status-bar-text-color"] = muted
    vars["--tab-background-active"] = opaque_bg
    vars["--tab-text-color"] = muted
    vars["--tab-text-color-active"] = fg
    vars["--tab-text-color-focused"] = muted
    vars["--tab-text-color-focused-active"] = fg
    vars["--tab-text-color-focused-active-current"] = accent
    vars["--tab-outline-color"] = border
    vars["--divider-color"] = border
    vars["--scrollbar-bg"] = bg
    vars["--scrollbar-thumb-bg"] = border
    vars["--scrollbar-active-thumb-bg"] = accent
    vars["--nav-item-color"] = muted
    vars["--nav-item-color-hover"] = fg
    vars["--nav-item-color-active"] = accent
    vars["--nav-item-color-selected"] = fg
    vars["--nav-item-background-hover"] = bg_secondary
    vars["--nav-item-background-active"] = bg_accent
    vars["--nav-item-background-selected"] = bg_accent
    vars["--nav-collapse-icon-color"] = muted
    vars["--nav-collapse-icon-color-collapsed"] = muted
    vars["--nav-indentation-guide-color"] = border
    vars["--nav-heading-color"] = fg
    vars["--search-result-background"] = bg_accent

    # --- Graph -----------------------------------------------------------
    vars["--graph-node"] = accent
    vars["--graph-node-focused"] = accent_comp
    vars["--graph-node-tag"] = semantic["green"]
    vars["--graph-node-attachment"] = semantic["orange"]
    vars["--graph-node-unresolved"] = muted
    vars["--graph-line"] = border
    vars["--graph-text"] = fg

    # --- Canvas ----------------------------------------------------------
    vars["--canvas-background"] = bg
    vars["--canvas-dot-pattern"] = border

    lines = [
        "/* Generated by Pawlette — edit ~/.config/pawlette/pawlette.toml "
        "or the palette source, not this file. */",
        "body.theme-dark,",
        "body.theme-light {",
    ]
    for name, value in vars.items():
        lines.append(f"  {name}: {value};")
    lines.append("}")
    lines.append("")
    lines.append("body.theme-dark,")
    lines.append("body.theme-light {")
    lines.append("  background-color: var(--background-primary);")
    lines.append("  color: var(--text-normal);")
    lines.append("}")
    lines.append("")
    lines.append(".workspace,")
    lines.append(".workspace-split.mod-root,")
    lines.append(".workspace-leaf-content,")
    lines.append(".markdown-source-view.mod-cm6 .cm-scroller,")
    lines.append(".markdown-reading-view {")
    lines.append("  background-color: var(--background-primary);")
    lines.append("}")
    lines.append("")
    lines.append("::selection {")
    lines.append("  background-color: var(--text-selection);")
    lines.append("  color: var(--text-normal);")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    palette = _palette()
    if not palette.get("color_bg"):
        log.warning("No PAWLETTE_* palette in the environment; skipping")
        return 0

    home = Path(os.path.expanduser("~"))
    vaults = find_vaults(home)
    if not vaults:
        log.info("No Obsidian vaults found; skipping")
        return 0

    css = build_css(colors_from_palette(palette))
    for vault in vaults:
        snippets_dir = vault / ".obsidian" / "snippets"
        try:
            snippets_dir.mkdir(parents=True, exist_ok=True)
            (snippets_dir / f"{SNIPPET_NAME}.css").write_text(
                css, encoding="utf-8"
            )
        except OSError as exc:
            log.warning("Could not write the snippet for %s: %s", vault, exc)
            continue
        enable_snippet(vault)
        log.info("Themed Obsidian vault %s", vault)
    return 0


if __name__ == "__main__":
    sys.exit(main())
