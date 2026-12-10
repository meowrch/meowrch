#!/usr/bin/env python3
"""Apply Waybar's GTK color roles to Pawlette's rendered Polybar config."""

import argparse
import colorsys
import os
from pathlib import Path
import re
import stat
import sys
import tempfile

ACCENTS = {
    "accent-metrics": "primary",
    "accent-utility": "ansi-color2",
    "accent-audio": "secondary",
}
STATUSES = {
    "status-success": "#287d30",
    "status-warning": "#8c650f",
    "status-error": "#b94b32",
    "status-info": "#355fb4",
}
ROLES = ACCENTS.keys() | STATUSES.keys()
PALETTE_KEYS = {"text", *ACCENTS.values()} | ROLES
HEX = re.compile(r"#[0-9a-fA-F]{6}")
COLOR_LINE = re.compile(rf"([ \t]*[a-z0-9-]+[ \t]*=[ \t]*)({HEX.pattern})([ \t]*(?:\r\n|\n|\r)?)")
COMMAND_COLOR = re.compile(r"(\$\{MEOWRCH_PB_([A-Z_]+):-)([^}\r\n]*)\}")
COMMAND_ROLES = {role.upper().replace("-", "_"): role for role in ROLES}


def rgb(color: str) -> tuple[float, ...]:
    return tuple(int(color[i:i + 2], 16) / 255 for i in (1, 3, 5))


def shade(color: str) -> tuple[float, ...]:
    # GTK shade multiplies both lightness and saturation, not RGB channels.
    hue, lightness, saturation = colorsys.rgb_to_hls(*rgb(color))
    return colorsys.hls_to_rgb(hue, lightness * 0.78, saturation * 0.78)


def mix(text: tuple[float, ...], color: tuple[float, ...]) -> str:
    # Quantize only the final mix, keeping the shade in floating point.
    channels = (int((0.55 * t + 0.45 * c) * 255 + 0.5) for t, c in zip(text, color))
    return "#" + "".join(f"{channel:02x}" for channel in channels)


def recolor(lines: list[str]) -> list[str] | None:
    palette = {}
    commands = []
    in_colors = seen_colors = False
    for index, line in enumerate(lines):
        if line.lstrip().startswith("["):
            in_colors = line.strip() == "[colors]"
            if in_colors and seen_colors:
                return None
            seen_colors |= in_colors
            continue
        if not in_colors:
            continue
        key = line.partition("=")[0].strip()
        if key in PALETTE_KEYS:
            match = COLOR_LINE.fullmatch(line)
            if match is None or key in palette:
                return None
            palette[key] = index, match
        elif key.startswith("exec-"):
            commands.append(index)

    if palette.keys() != PALETTE_KEYS:
        return None
    values = {key: match[2] for key, (_, match) in palette.items()}
    text = rgb(values["text"])
    colors = {role: mix(text, shade(values[key])) for role, key in ACCENTS.items()}
    colors.update({role: mix(text, rgb(base)) for role, base in STATUSES.items()})

    def command_color(match: re.Match[str]) -> str:
        role = COMMAND_ROLES.get(match[2])
        if role is None:
            return match[0]
        if not HEX.fullmatch(match[3]):
            raise ValueError("Invalid Polybar command color")
        color = colors[role]
        return match[0] if match[3].lower() == color else match[1] + color + "}"

    updated = lines.copy()
    for role, color in colors.items():
        index, match = palette[role]
        if match[2].lower() != color:
            updated[index] = match[1] + color + match[3]
    try:
        for index in commands:
            updated[index] = COMMAND_COLOR.sub(command_color, lines[index])
    except ValueError:
        return None
    return updated if updated != lines else None


def update_config(path: Path) -> None:
    path = path.resolve(strict=True)
    if not path.is_file():
        return
    with path.open(encoding="utf-8", newline="") as source:
        original = os.fstat(source.fileno())
        updated = recolor(source.readlines())
    if updated is None:
        return

    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as output:
            output.writelines(updated)
        os.chmod(tmp, stat.S_IMODE(original.st_mode))
        current = path.stat()
        # Do not overwrite a newer Pawlette render during launcher startup.
        if (current.st_ino, current.st_mtime_ns) == (original.st_ino, original.st_mtime_ns):
            os.replace(tmp, path)
    finally:
        Path(tmp).unlink(missing_ok=True)


def main() -> int:
    config_home = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", nargs="?", type=Path, default=config_home / "polybar/config.ini")
    try:
        update_config(parser.parse_args().config)
    except (FileNotFoundError, UnicodeError):
        pass  # Missing or not a valid rendered config; leave it alone.
    except OSError as error:
        print(f"polybar-colors: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
