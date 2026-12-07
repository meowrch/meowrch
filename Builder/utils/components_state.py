"""Per-user state of installed Meowrch components.

Lives next to the version file so the installer, the CLI and future tools all
read the same source:

    /usr/local/share/meowrch/users/<user>/components.json

The file is written with sudo (the directory is root-owned) and made
read-only, exactly like the version file. Only stdlib is used here: the
installer imports this module, and `meowrch` must be able to reason about the
same layout without pulling in Builder's dependencies.
"""

from __future__ import annotations

import json
import os
import subprocess
from datetime import datetime, timezone
from pathlib import Path

SCHEMA = 1
MANIFEST_NAME = "components.json"


def state_dir(user: str | None = None) -> Path:
    """Directory holding Meowrch's per-user state."""
    return Path("/usr/local/share/meowrch/users") / (user or os.getenv("USER", ""))


def system_manifest_path() -> Path:
    """Copy of the component manifest shared by the whole system."""
    return Path("/usr/local/share/meowrch") / MANIFEST_NAME


def user_state_path(user: str | None = None) -> Path:
    return state_dir(user) / MANIFEST_NAME


def empty_state() -> dict:
    return {"schema": SCHEMA, "wm": {}}


def load_user_state(user: str | None = None) -> dict:
    """Read the user's component state, or an empty state when absent.

    An unreadable or malformed file is reported as empty rather than raising:
    the caller can still fall back to asking pacman what is installed.
    """
    path = user_state_path(user)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return empty_state()

    if not isinstance(data, dict) or data.get("schema") != SCHEMA:
        return empty_state()
    wm = data.get("wm")
    if not isinstance(wm, dict):
        data["wm"] = {}
    return data


def installed_wms(user: str | None = None) -> list[str]:
    return sorted(load_user_state(user).get("wm", {}))


def mark_installed(component: str, user: str | None = None) -> dict:
    """Return the state with *component* recorded, timestamped now."""
    state = load_user_state(user)
    state.setdefault("wm", {})[component] = {
        "installed_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    }
    return state


def mark_removed(component: str, user: str | None = None) -> dict:
    state = load_user_state(user)
    state.get("wm", {}).pop(component, None)
    return state


def write_user_state(state: dict, user: str | None = None) -> None:
    """Write the state with sudo, matching how the version file is created."""
    path = user_state_path(user)
    subprocess.run(["sudo", "mkdir", "-p", str(path.parent)], check=True)
    payload = json.dumps(state, indent=2, sort_keys=True) + "\n"
    subprocess.run(
        ["sudo", "tee", str(path)],
        input=payload.encode(),
        stdout=subprocess.DEVNULL,
        check=True,
    )
    subprocess.run(["sudo", "chmod", "444", str(path)], check=True)


def publish_system_manifest(source: Path) -> Path:
    """Install the component manifest where the CLI expects it."""
    target = system_manifest_path()
    subprocess.run(["sudo", "mkdir", "-p", str(target.parent)], check=True)
    subprocess.run(["sudo", "cp", str(source), str(target)], check=True)
    subprocess.run(["sudo", "chmod", "444", str(target)], check=True)
    return target


def initial_state(install_bspwm: bool, install_hyprland: bool, install_niri: bool,
                  user: str | None = None) -> dict:
    """State for a fresh install, from the installer's window-manager answers."""
    state = empty_state()
    stamp = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
    for name, chosen in (
        ("bspwm", install_bspwm),
        ("hyprland", install_hyprland),
        ("niri", install_niri),
    ):
        if chosen:
            state["wm"][name] = {"installed_at": stamp}
    return state
