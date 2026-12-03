"""pawlette plugin: keepassxc

Points KeePassXC at the palette-rendered Qt colour scheme.

KeePassXC only has three built-in themes (``auto``, ``light``, ``dark``) with
hard-coded palettes, plus ``classic`` which follows the active Qt palette.
The plugin therefore:

* sets ``[GUI] ApplicationTheme=classic`` in ``keepassxc.ini`` so the window
  uses the Qt palette instead of a fixed light/dark one;
* if ``qt5ct``/``qt6ct`` colour schemes rendered by pawlette exist, makes
  them the active scheme (``color_scheme_path`` + ``custom_palette=true``).

Only the changed keys are rewritten; the rest of the INI keeps its layout.
Changes apply on the next KeePassXC start.
"""

from __future__ import annotations

import configparser
import logging
import os
import sys
from pathlib import Path

logging.basicConfig(format="%(levelname)-8s %(message)s", level=logging.INFO)
log = logging.getLogger("keepassxc")

QT_THEME = "classic"


# ---------------------------------------------------------------------------
# INI helpers
# ---------------------------------------------------------------------------


def _xdg_config_home() -> Path:
    return Path(
        os.environ.get("XDG_CONFIG_HOME", Path(os.path.expanduser("~")) / ".config")
    )


def _set_ini_value(path: Path, section: str, key: str, value: str) -> bool:
    """Set ``section/key`` in an INI file using a line-based patch.

    Returns True when the file was changed. A missing file is created with the
    single key; comments and the order of unrelated keys are preserved.
    """
    if path.is_file():
        lines = path.read_text(encoding="utf-8").splitlines()
    else:
        lines = [f"[{section}]"]

    current = None
    last_section_line = -1
    done = False

    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            current = stripped[1:-1]
            if current == section:
                last_section_line = index
            continue
        if current != section:
            continue
        if stripped.startswith(f"{key}=") or stripped.startswith(f"{key} ="):
            if stripped.replace(" ", "") == f"{key}={value}".replace(" ", ""):
                done = True
                break
            lines[index] = f"{key}={value}"
            done = True
            break

    if not done:
        if last_section_line < 0:
            if lines and lines[-1].strip():
                lines.append("")
            lines.append(f"[{section}]")
            lines.append(f"{key}={value}")
        else:
            lines.insert(last_section_line + 1, f"{key}={value}")

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return True


def _qt_scheme(qt_dir: Path) -> Path | None:
    """Return the pawlette-rendered colour scheme for a qtNct config dir."""
    candidates = [
        qt_dir / "colors" / "meowrch.conf",
        qt_dir / "colors" / "quickshell.conf",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def _point_qt_at_scheme(qt_dir: Path, scheme: Path) -> bool:
    conf = qt_dir / "qt6ct.conf" if qt_dir.name == "qt6ct" else qt_dir / "qt5ct.conf"
    if not conf.is_file():
        return False

    parser = configparser.RawConfigParser()
    parser.optionxform = str
    try:
        parser.read(conf, encoding="utf-8")
    except (configparser.Error, OSError) as exc:
        log.debug("Could not read %s: %s", conf, exc)
        return False

    if not parser.has_section("Appearance"):
        parser.add_section("Appearance")
    parser.set("Appearance", "color_scheme_path", str(scheme))
    parser.set("Appearance", "custom_palette", "true")

    try:
        with conf.open("w", encoding="utf-8") as handle:
            parser.write(handle)
    except OSError as exc:
        log.debug("Could not write %s: %s", conf, exc)
        return False
    log.info("Pointed %s at %s", conf, scheme)
    return True


def main() -> int:
    config_home = _xdg_config_home()

    # KeePassXC: use the Qt palette instead of its fixed light/dark themes.
    keepassxc_ini = config_home / "keepassxc" / "keepassxc.ini"
    try:
        _set_ini_value(keepassxc_ini, "GUI", "ApplicationTheme", QT_THEME)
        log.info("Set KeePassXC ApplicationTheme=%s", QT_THEME)
    except OSError as exc:
        log.warning("Could not update %s: %s", keepassxc_ini, exc)

    # Qt: activate the scheme pawlette renders, replacing stale schemes left
    # behind by older mewline/minflair pipelines.
    for name in ("qt6ct", "qt5ct"):
        qt_dir = config_home / name
        scheme = _qt_scheme(qt_dir)
        if scheme is None:
            continue
        _point_qt_at_scheme(qt_dir, scheme)

    return 0


if __name__ == "__main__":
    sys.exit(main())
