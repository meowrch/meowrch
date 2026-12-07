#!/usr/bin/env python3
"""Guards the component manifest against drift from Builder/packages.py.

`misc/components.json` drives `meowrch wm add/remove`; `Builder/packages.py`
drives the installer. Both must describe the same packages, or installing a WM
through the CLI and through the installer would produce different systems.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).parent.parent
sys.path.insert(0, str(ROOT / "Builder"))

from packages import BASE  # noqa: E402

MANIFEST = json.loads((ROOT / "misc" / "components.json").read_text(encoding="utf-8"))


def wm_names() -> list[str]:
    return sorted(MANIFEST["components"])


def test_manifest_covers_every_window_manager():
    assert wm_names() == ["bspwm", "hyprland", "niri"]


@pytest.mark.parametrize("wm", wm_names())
def test_pacman_lists_match_the_installer(wm):
    from_installer = getattr(BASE.pacman, f"{wm}_packages")
    from_manifest = MANIFEST["components"][wm]["pacman"]
    assert sorted(from_manifest) == sorted(from_installer), (
        f"misc/components.json and Builder/packages.py disagree about {wm} packages"
    )


@pytest.mark.parametrize("wm", wm_names())
def test_aur_lists_match_the_installer(wm):
    from_installer = getattr(BASE.aur, f"{wm}_packages")
    from_manifest = MANIFEST["components"][wm]["aur"]
    assert sorted(from_manifest) == sorted(from_installer)


@pytest.mark.parametrize("wm", wm_names())
def test_no_duplicate_packages(wm):
    packages = MANIFEST["components"][wm]["pacman"]
    assert len(packages) == len(set(packages))


@pytest.mark.parametrize("wm", wm_names())
def test_required_fields(wm):
    component = MANIFEST["components"][wm]
    for field in ("description", "session", "primary", "pacman", "aur", "owns", "needs"):
        assert field in component, f"{wm} is missing '{field}'"
    assert component["session"] in ("x11", "wayland")
    # Detection must key on a package only this component brings in, otherwise
    # the shared waybar/hyprlock set makes every Wayland WM look installed.
    assert component["primary"] in component["pacman"]


@pytest.mark.parametrize("wm", wm_names())
def test_owned_paths_are_relative_to_home(wm):
    for path in MANIFEST["components"][wm]["owns"]:
        assert not path.startswith("/"), f"{wm} owns an absolute path: {path}"
        assert not path.startswith(".."), f"{wm} owns a path outside home: {path}"


def test_owned_config_paths_exist_in_the_dotfiles():
    for wm in wm_names():
        for path in MANIFEST["components"][wm]["owns"]:
            assert (ROOT / "home" / path).exists(), (
                f"{wm} claims to own {path}, which is not shipped"
            )


def test_niri_keeps_the_shared_locker_config():
    """Niri locks through Hyprland's hyprlock.conf, so it must be a dependency."""
    assert ".config/hypr/hyprlock.conf" in MANIFEST["components"]["niri"]["needs"]


def test_shared_packages_are_actually_shared():
    """The overlap drives remove: it must not be empty, or the guard is dead code."""
    hypr = set(MANIFEST["components"]["hyprland"]["pacman"])
    niri = set(MANIFEST["components"]["niri"]["pacman"])
    assert {"waybar", "hyprlock", "awww", "uwsm"} <= hypr & niri


def test_primary_packages_are_unique_per_component():
    primaries = [c["primary"] for c in MANIFEST["components"].values()]
    assert len(primaries) == len(set(primaries))


def test_primary_packages_are_not_shared():
    """A shared primary would make two components detect as installed at once."""
    seen: dict[str, str] = {}
    for wm in wm_names():
        other_packages = set()
        for other in wm_names():
            if other != wm:
                other_packages.update(MANIFEST["components"][other]["pacman"])
        primary = MANIFEST["components"][wm]["primary"]
        assert primary not in other_packages, f"{primary} is used by more than one WM"
        seen[primary] = wm
