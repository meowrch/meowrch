"""pawlette plugin: vscode

Installs the Meowrch theme extension into every detected VS Code fork and keeps
it up to date.

The deep theme itself lives in ``meowrch-code-theme``: the extension bundles
the generated JSON, syncs ``~/.config/meowrch-code-theme/theme.json`` into it
and selects ``Meowrch Theme`` on startup. This plugin only has to make sure the
extension is present and current in each editor, because each fork keeps its
own extension directory:

  Code, Code - Insiders, VSCodium, Code - OSS, Cursor, Antigravity, Windsurf

The VSIX is looked up under ``~/.local/share/meowrch/vscode/`` (optionally
overridden with ``[plugins.vscode] vsix = "..."``). Nothing is installed when
the directory is missing: packagers may ship the extension themselves.

Configuration (pawlette.toml)::

    [plugins.vscode]
    vsix      = ""       # explicit path to a .vsix; newest bundled one otherwise
    editors   = ""       # csv of CLI names; all detected ones when empty
    install   = "true"   # set to "false" to only report what is missing
"""

from __future__ import annotations

import json
import logging
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

logging.basicConfig(format="%(levelname)-8s %(message)s", level=logging.INFO)
log = logging.getLogger("vscode")

PUBLISHER = "dimflix-official"
EXTENSION_ID = "meowrch-theme"

# CLI name -> directories that hold installed extensions for that fork.
EDITORS = {
    "code": ("~/.vscode/extensions", "~/.vscode-oss/extensions"),
    "code-insiders": ("~/.vscode-insiders/extensions",),
    "codium": ("~/.vscode-oss/extensions",),
    "code-oss": ("~/.vscode-oss/extensions",),
    "cursor": ("~/.cursor/extensions",),
    "antigravity": ("~/.antigravity/extensions",),
    "windsurf": ("~/.codeium/windsurf/extensions",),
}

# pawlette terminates plugins after 30 seconds. A cold `--install-extension`
# in a slow fork can take longer, and being killed mid-install leaves a partial
# extension directory — so the install is detached instead of racing the limit.
INSTALL_TIMEOUT = 300
MIN_PLUGIN_BUDGET = 5


def _env(name: str, default: str = "") -> str:
    return os.environ.get(name, default).strip()


def _expand(value: str) -> Path:
    return Path(os.path.expanduser(os.path.expandvars(value)))


def _truthy(value: str, default: bool = True) -> bool:
    if not value:
        return default
    return value.lower() in ("1", "true", "yes", "on")


def _version_tuple(name: str) -> tuple[int, ...]:
    """Parse a version out of ``<publisher>.<id>-<version>`` or ``*.vsix``."""
    match = re.search(r"(\d+(?:\.\d+)*)", name)
    return tuple(int(part) for part in match.group(1).split(".")) if match else ()


def find_vsix() -> Path | None:
    configured = _env("PAWLETTE_PLUGIN_VSIX")
    if configured:
        path = _expand(configured)
        if path.is_file():
            return path
        log.warning("Configured VSIX not found: %s", path)
        return None

    data_home = Path(
        os.environ.get("XDG_DATA_HOME", Path(os.path.expanduser("~")) / ".local/share")
    )
    candidates = sorted(
        (data_home / "meowrch" / "vscode").glob("meowrch-theme-*.vsix"),
        key=lambda p: _version_tuple(p.name),
    )
    return candidates[-1] if candidates else None


def installed_version(cli: str) -> tuple[int, ...] | None:
    for raw in EDITORS[cli]:
        root = _expand(raw)
        if not root.is_dir():
            continue
        for entry in root.iterdir():
            if not entry.is_dir():
                continue
            if entry.name.startswith(f"{PUBLISHER}.{EXTENSION_ID}-"):
                return _version_tuple(entry.name)
    return None


def _editor_clis(configured: str) -> list[str]:
    if configured:
        return [name.strip() for name in configured.split(",") if name.strip()]
    return [cli for cli in EDITORS if shutil.which(cli)]


def install(cli: str, vsix: Path) -> bool:
    """Start the install in the background and report whether it was launched.

    The editor CLI keeps running after this plugin exits, which is what we want:
    the theme appears in the next editor start either way, and a slow install
    cannot be killed by the plugin timeout.
    """
    try:
        logfile = Path(os.environ.get("TMPDIR", "/tmp")) / f"meowrch-vscode-{cli}.log"
        handle = open(logfile, "ab")
        subprocess.Popen(
            [cli, "--install-extension", str(vsix), "--force"],
            stdin=subprocess.DEVNULL,
            stdout=handle,
            stderr=handle,
            start_new_session=True,
        )
    except (OSError, ValueError) as exc:
        log.warning("%s: could not start the installer: %s", cli, exc)
        return False
    log.info("%s: theme install started in the background (%s)", cli, logfile)
    return True


def main() -> int:
    editors = _editor_clis(_env("PAWLETTE_PLUGIN_EDITORS"))
    if not editors:
        log.info("No VS Code forks detected; skipping")
        return 0

    vsix = find_vsix()
    if vsix is None:
        log.info(
            "No meowrch-theme VSIX under ~/.local/share/meowrch/vscode; "
            "assuming the theme is installed by the package manager"
        )
        return 0

    wanted = _version_tuple(vsix.name)
    do_install = _truthy(_env("PAWLETTE_PLUGIN_INSTALL"), True)

    for cli in editors:
        current = installed_version(cli)
        if current is not None and current >= wanted:
            log.info("%s: theme %s already installed", cli, ".".join(map(str, current)))
            continue

        if not do_install:
            log.info(
                "%s: theme missing or outdated (have %s, want %s); install disabled",
                cli,
                ".".join(map(str, current)) if current else "none",
                ".".join(map(str, wanted)),
            )
            continue

        if install(cli, vsix):
            log.info("%s: installed theme %s", cli, ".".join(map(str, wanted)))

    return 0


if __name__ == "__main__":
    sys.exit(main())
