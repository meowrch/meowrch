"""pawlette plugin: zed

Generates a complete Zed theme (schema v0.2.0) from the active palette and
points ``~/.config/zed/settings.json`` at it.

The theme file is written to ``~/.config/zed/themes/meowrch.json``. Zed
watches that directory and hot-reloads changed themes, so no restart is
needed. ``settings.json`` is edited in place: comments and formatting of the
rest of the file are preserved, only the top-level ``"theme"`` value is
replaced (or inserted when missing).

Configuration (pawlette.toml)::

    [plugins.zed]
    theme_name = "Meowrch"     # theme name shown in Zed
"""

from __future__ import annotations

import json
import logging
import os
import sys
from pathlib import Path

logging.basicConfig(format="%(levelname)-8s %(message)s", level=logging.INFO)
log = logging.getLogger("zed")

THEME_NAME = os.environ.get("PAWLETTE_PLUGIN_THEME_NAME", "Meowrch")
THEME_FILE = "meowrch.json"

# Hues for the seven accent chips Zed shows in its picker.
ACCENT_ROLES = (
    "color_primary",
    "color_blue",
    "color_cyan",
    "color_green",
    "color_yellow",
    "color_red",
    "color_magenta",
)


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
    """Mix *fg* over *bg*; ``weight=1`` is pure foreground."""
    rf, gf, bf = _rgb(fg)
    rb, gb, bb = _rgb(bg)
    return _hex(
        rf * weight + rb * (1 - weight),
        gf * weight + gb * (1 - weight),
        bf * weight + bb * (1 - weight),
    )


def _alpha(color: str, alpha: int) -> str:
    return _clean(color)[:7] + f"{max(0, min(255, alpha)):02x}"


def _brightness(value: str) -> float:
    r, g, b = _rgb(value)
    return (r * 0.299 + g * 0.587 + b * 0.114) / 255.0


def _palette() -> dict[str, str]:
    return {
        k.removeprefix("PAWLETTE_").lower(): v
        for k, v in os.environ.items()
        if k.startswith("PAWLETTE_") and not k.startswith("PAWLETTE_PLUGIN_")
    }


def _role(p: dict[str, str], name: str, fallback: str) -> str:
    return _clean(p.get(name, fallback))


# ---------------------------------------------------------------------------
# Theme generation
# ---------------------------------------------------------------------------


def build_theme(p: dict[str, str]) -> dict:
    bg = _role(p, "color_bg", "#1e1e2e")
    bg_alt = _role(p, "color_bg_alt", _blend("#ffffff", bg, 0.06))
    surface = _role(p, "color_surface", bg_alt)
    surface_alt = _role(p, "color_surface_alt", _blend("#ffffff", bg, 0.12))
    text = _role(p, "color_text", "#cdd6f4")
    text_muted = _role(p, "color_text_muted", _blend(text, bg, 0.75))
    text_subtle = _role(p, "color_text_subtle", _blend(text, bg, 0.55))
    primary = _role(p, "color_primary", "#cba6f7")
    secondary = _role(p, "color_secondary", primary)
    border = _role(p, "color_border_inactive", _blend(text, bg, 0.18))
    border_active = _role(p, "color_border_active", primary)
    cursor = _role(p, "color_cursor", primary)
    selection = _role(p, "color_selection_bg", _alpha(primary, 0x4D))

    red = _role(p, "color_red", "#f38ba8")
    green = _role(p, "color_green", "#a6e3a1")
    yellow = _role(p, "color_yellow", "#f9e2af")
    blue = _role(p, "color_blue", "#89b4fa")
    cyan = _role(p, "color_cyan", "#94e2d5")
    magenta = _role(p, "color_magenta", "#f5c2e7")

    ansi = [p.get(f"ansi_color{i}", "") for i in range(16)]
    ansi = [a if a else fallback for a, fallback in zip(
        ansi,
        [
            _blend(text, bg, 0.30), red, green, yellow, blue, magenta, cyan,
            text, _blend(text, bg, 0.42), red, green, yellow, blue, magenta,
            cyan, text,
        ],
    )]

    dark = _brightness(bg) <= 0.5
    dim = 0.30 if dark else 0.34

    style: dict[str, object] = {
        "background.appearance": "opaque",
        "background": bg,
        "surface.background": bg_alt,
        "elevated_surface.background": bg_alt,
        "panel.background": bg_alt,
        "border": border,
        "border.variant": _blend(text, bg, 0.30),
        "border.focused": border_active,
        "border.selected": primary,
        "border.transparent": bg,
        "border.disabled": _blend(text, bg, 0.25),
        "drop_target.background": _alpha(primary, 0x40),
        "search.match_background": _alpha(yellow, 0x33),
        "status_bar.background": bg,
        "title_bar.background": bg,
        "title_bar.inactive_background": _alpha(bg, 0xD9),
        "toolbar.background": bg_alt,
        "tab_bar.background": bg,
        "tab.inactive_background": _blend("#000000", bg, 0.10),
        "tab.active_background": bg_alt,
        "panel.focused_border": text,
        "panel.indent_guide": _alpha(border, 0x99),
        "panel.indent_guide_active": _blend(text, bg, dim),
        "panel.indent_guide_hover": primary,
        "pane.focused_border": text,
        "pane_group.border": border,
        "element.background": _blend("#000000", bg, 0.15),
        "element.hover": _alpha(_blend(text, bg, 0.25), 0x4D),
        "element.active": _alpha(_blend(text, bg, 0.35), 0x4D),
        "element.selected": _alpha(border, 0x4D),
        "element.disabled": _blend(text, bg, 0.28),
        "ghost_element.background": "#00000000",
        "ghost_element.hover": _alpha(_blend(text, bg, 0.25), 0x4D),
        "ghost_element.active": _alpha(_blend(text, bg, 0.35), 0x99),
        "ghost_element.selected": _alpha(_blend(text, bg, 0.45), 0x66),
        "ghost_element.disabled": _blend(text, bg, 0.28),
        "text": text,
        "text.muted": text_muted,
        "text.placeholder": _blend(text, bg, dim),
        "text.disabled": _blend(text, bg, 0.22),
        "text.accent": primary,
        "icon": text,
        "icon.muted": text_muted,
        "icon.disabled": _blend(text, bg, 0.28),
        "icon.placeholder": _blend(text, bg, dim),
        "icon.accent": primary,
        "scrollbar.thumb.background": _alpha(primary, 0x33),
        "scrollbar.thumb.hover_background": _blend(text, bg, 0.40),
        "scrollbar.thumb.border": primary,
        "scrollbar.track.background": None,
        "scrollbar.track.border": _alpha(text, 0x12),
        "editor.foreground": text,
        "editor.background": bg_alt,
        "editor.gutter.background": bg_alt,
        "editor.subheader.background": bg_alt,
        "editor.active_line.background": _alpha(text, 0x0F),
        "editor.highlighted_line.background": None,
        "editor.line_number": text_muted,
        "editor.active_line_number": primary,
        "editor.invisible": _alpha(text_subtle, 0x66),
        "editor.wrap_guide": _blend(text, bg, dim),
        "editor.active_wrap_guide": _blend(text, bg, dim),
        "editor.document_highlight.bracket_background": _alpha(primary, 0x17),
        "editor.document_highlight.read_background": _alpha(text_subtle, 0x29),
        "editor.document_highlight.write_background": _alpha(text_subtle, 0x29),
        "editor.indent_guide": _alpha(border, 0x99),
        "editor.indent_guide_active": _blend(text, bg, dim),
        "terminal.background": bg_alt,
        "terminal.ansi.background": bg_alt,
        "terminal.foreground": text,
        "terminal.dim_foreground": text_muted,
        "terminal.bright_foreground": text,
        "link_text.hover": cyan,
        "version_control.added": green,
        "version_control.added_background": _alpha(green, 0x26),
        "version_control.deleted": red,
        "version_control.deleted_background": _alpha(red, 0x26),
        "version_control.modified": yellow,
        "version_control.modified_background": _alpha(yellow, 0x26),
        "version_control.renamed": blue,
        "version_control.conflict": yellow,
        "version_control.conflict_background": _alpha(yellow, 0x26),
        "version_control.ignored": text_subtle,
    }

    ansi_names = ("black", "red", "green", "yellow", "blue", "magenta", "cyan", "white")
    for i, name in enumerate(ansi_names):
        style[f"terminal.ansi.{name}"] = _clean(ansi[i])
        style[f"terminal.ansi.bright_{name}"] = _clean(ansi[i + 8])
        style[f"terminal.ansi.dim_{name}"] = _clean(ansi[i])

    # VCS status families: base, border and a translucent background.
    families = {
        "conflict": yellow,
        "created": green,
        "deleted": red,
        "hidden": text_subtle,
        "hint": text_muted,
        "ignored": text_subtle,
        "info": cyan,
        "modified": yellow,
        "predictive": text_subtle,
        "renamed": blue,
        "error": red,
        "success": green,
        "unreachable": red,
        "warning": yellow,
    }
    for name, color in families.items():
        style[name] = color
        style[f"{name}.border"] = color
        style[f"{name}.background"] = _alpha(color, 0x26)

    style["hint.background"] = bg_alt
    style["hidden.background"] = bg_alt
    style["predictive.background"] = bg_alt

    style["accents"] = [_alpha(_role(p, role, primary), 0x66) for role in ACCENT_ROLES]
    style["players"] = [
        {
            "cursor": cursor,
            "selection": _alpha(accent, 0x80),
            "background": _alpha(accent, 0x1F),
        }
        for accent in (_role(p, role, primary) for role in ACCENT_ROLES)
    ]
    style["syntax"] = _syntax(
        text=text,
        text_muted=text_muted,
        text_subtle=text_subtle,
        red=red,
        green=green,
        yellow=yellow,
        blue=blue,
        cyan=cyan,
        magenta=magenta,
    )

    return {
        "$schema": "https://zed.dev/schema/themes/v0.2.0.json",
        "name": "Meowrch",
        "author": "Meowrch",
        "themes": [
            {
                "name": THEME_NAME,
                "appearance": "dark" if dark else "light",
                "style": style,
            }
        ],
    }


def _syntax(
    *,
    text: str,
    text_muted: str,
    text_subtle: str,
    red: str,
    green: str,
    yellow: str,
    blue: str,
    cyan: str,
    magenta: str,
) -> dict[str, dict]:
    """Build the tree-sitter highlight section.

    Colours follow the VS Code theme in meowrch-code-theme so both editors
    read the same: strings yellow, numbers magenta, keywords red, functions
    green, types cyan, classes blue, comments subtle.
    """

    def h(color: str, style: str | None = None, weight: int | None = None):
        return {"color": color, "font_style": style, "font_weight": weight}

    italic = h(text_subtle, "italic")
    return {
        "variable": h(text),
        "variable.builtin": h(red),
        "variable.parameter": h(yellow, "italic"),
        "variable.member": h(blue),
        "variable.special": h(red, "italic"),
        "constant": h(magenta),
        "constant.builtin": h(magenta),
        "constant.macro": h(magenta),
        "module": h(blue, "italic"),
        "label": h(blue),
        "string": h(yellow),
        "string.documentation": h(yellow, "italic"),
        "string.regexp": h(cyan),
        "string.regex": h(cyan),
        "string.escape": h(cyan),
        "string.special": h(cyan),
        "string.special.path": h(cyan),
        "string.special.symbol": h(cyan),
        "string.special.url": h(cyan, "italic"),
        "string.doc": h(yellow, "italic"),
        "character": h(yellow),
        "character.special": h(cyan),
        "boolean": h(magenta),
        "number": h(magenta),
        "number.float": h(magenta),
        "float": h(magenta),
        "type": h(cyan),
        "type.builtin": h(cyan, "italic"),
        "type.definition": h(cyan),
        "type.interface": h(cyan, "italic"),
        "type.super": h(cyan, "italic"),
        "type.class.definition": h(cyan, None, 700),
        "attribute": h(green),
        "property": h(blue),
        "function": h(green),
        "function.builtin": h(green),
        "function.call": h(green),
        "function.macro": h(green),
        "function.method": h(green),
        "function.method.call": h(green),
        "function.decorator": h(green),
        "constructor": h(cyan),
        "operator": h(red),
        "keyword": h(red),
        "keyword.modifier": h(red),
        "keyword.type": h(red),
        "keyword.coroutine": h(red),
        "keyword.function": h(red),
        "keyword.operator": h(red),
        "keyword.import": h(red),
        "keyword.repeat": h(red),
        "keyword.return": h(red),
        "keyword.debug": h(red),
        "keyword.exception": h(red),
        "keyword.conditional": h(red),
        "keyword.conditional.ternary": h(red),
        "keyword.directive": h(red),
        "keyword.directive.define": h(red),
        "keyword.export": h(red),
        "punctuation": h(text_muted),
        "punctuation.delimiter": h(text_muted),
        "punctuation.bracket": h(text_muted),
        "punctuation.special": h(cyan),
        "punctuation.special.symbol": h(cyan),
        "punctuation.list_marker": h(cyan),
        "comment": italic,
        "comment.doc": italic,
        "comment.documentation": italic,
        "comment.error": h(red, "italic"),
        "comment.warning": h(yellow, "italic"),
        "comment.hint": h(blue, "italic"),
        "comment.todo": h(cyan, "italic"),
        "comment.note": h(green, "italic"),
        "diff.plus": h(green),
        "diff.minus": h(red),
        "tag": h(red),
        "tag.attribute": h(green, "italic"),
        "tag.delimiter": h(text_muted),
        "tag.doctype": h(red),
        "parameter": h(yellow, "italic"),
        "field": h(blue),
        "namespace": h(blue, "italic"),
        "symbol": h(cyan),
        "text": h(text),
        "text.literal": h(yellow),
        "emphasis.strong": h(yellow, None, 700),
        "emphasis": h(yellow, "italic"),
        "embedded": h(text),
        "concept": h(cyan),
        "enum": h(cyan, None, 700),
        "hint": h(text_subtle, "italic"),
        "link_text": h(blue),
        "link_uri": h(cyan, "italic"),
        "parent": h(green),
        "predictive": h(text_subtle),
        "predoc": h(red),
        "primary": h(text),
        "title": h(text, None, 800),
        "variant": h(red),
    }


# ---------------------------------------------------------------------------
# settings.json (JSONC) patching
# ---------------------------------------------------------------------------


def _strip_jsonc(text: str) -> str:
    """Remove comments and trailing commas so ``json`` can parse the result."""
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"':
            out.append(ch)
            i += 1
            while i < n:
                out.append(text[i])
                if text[i] == "\\" and i + 1 < n:
                    out.append(text[i + 1])
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
            continue
        out.append(ch)
        i += 1
    cleaned = "".join(out)
    # Drop trailing commas before } or ] (outside strings, which are gone from
    # the simple regex's perspective only in value position — acceptable here
    # because the settings file has no such literals).
    import re

    return re.sub(r",(\s*[}\]])", r"\1", cleaned)


def _find_theme_value(text: str) -> tuple[int, int] | None:
    """Return the (start, end) span of the top-level ``"theme"`` value."""
    i = 0
    n = len(text)
    depth = 0
    while i < n:
        ch = text[i]
        if ch == '"':
            start = i
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            if depth == 1:
                try:
                    name = json.loads(text[start:i])
                except ValueError:
                    name = None
                if name == "theme":
                    j = i
                    while j < n and text[j] in " \t\r\n":
                        j += 1
                    if j < n and text[j] == ":":
                        j += 1
                        while j < n and text[j] in " \t\r\n":
                            j += 1
                        return _value_span(text, j)
            continue
        if ch in "{[":
            depth += 1
        elif ch in "}]":
            depth -= 1
        i += 1
    return None


def _value_span(text: str, start: int) -> tuple[int, int]:
    n = len(text)
    if start >= n:
        return start, start
    ch = text[start]
    if ch == '"':
        i = start + 1
        while i < n:
            if text[i] == "\\":
                i += 2
                continue
            if text[i] == '"':
                return start, i + 1
            i += 1
        return start, n
    if ch in "{[":
        close = "}" if ch == "{" else "]"
        i = start
        depth = 0
        while i < n:
            c = text[i]
            if c == '"':
                i += 1
                while i < n:
                    if text[i] == "\\":
                        i += 2
                        continue
                    if text[i] == '"':
                        i += 1
                        break
                    i += 1
                continue
            if c == ch:
                depth += 1
            elif c == close:
                depth -= 1
                if depth == 0:
                    return start, i + 1
            i += 1
        return start, n
    i = start
    while i < n and text[i] not in ",}\n":
        i += 1
    return start, i


def patch_settings(settings_path: Path, theme_name: str) -> None:
    if settings_path.is_file():
        text = settings_path.read_text(encoding="utf-8")
    else:
        settings_path.parent.mkdir(parents=True, exist_ok=True)
        text = "{}\n"

    span = _find_theme_value(text)
    if span is not None:
        new_text = text[: span[0]] + json.dumps(theme_name) + text[span[1] :]
    else:
        brace = text.find("{")
        if brace < 0:
            new_text = "{\n  \"theme\": " + json.dumps(theme_name) + "\n}\n"
        else:
            body = _strip_jsonc(text[brace + 1 :]).strip()
            if body in ("", "}"):
                new_text = text[: brace + 1] + "\n  \"theme\": " + json.dumps(
                    theme_name
                ) + "\n" + text[brace + 1 :]
            else:
                separator = "," if body.startswith('"') or body.startswith("{") else ""
                insertion = '\n  "theme": ' + json.dumps(theme_name) + separator
                new_text = text[: brace + 1] + insertion + text[brace + 1 :]

    json.loads(_strip_jsonc(new_text))  # fail loudly rather than corrupt config
    settings_path.write_text(new_text, encoding="utf-8")


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------


def main() -> int:
    palette = _palette()
    if not palette.get("color_bg"):
        log.warning("No PAWLETTE_* palette in the environment; skipping")
        return 0

    config_home = Path(
        os.environ.get("XDG_CONFIG_HOME", Path(os.path.expanduser("~")) / ".config")
    )
    zed_dir = config_home / "zed"
    themes_dir = zed_dir / "themes"

    theme = build_theme(palette)
    try:
        themes_dir.mkdir(parents=True, exist_ok=True)
        (themes_dir / THEME_FILE).write_text(
            json.dumps(theme, indent=2) + "\n", encoding="utf-8"
        )
    except OSError as exc:
        log.warning("Could not write the Zed theme: %s", exc)
        return 0
    log.info("Wrote %s", themes_dir / THEME_FILE)

    try:
        patch_settings(zed_dir / "settings.json", THEME_NAME)
    except (OSError, ValueError) as exc:
        log.warning(
            "Could not update %s — theme generated but not selected: %s",
            zed_dir / "settings.json",
            exc,
        )
        return 0
    log.info("Selected Zed theme %r", THEME_NAME)
    return 0


if __name__ == "__main__":
    sys.exit(main())
