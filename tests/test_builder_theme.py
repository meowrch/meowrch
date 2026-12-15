import importlib
import subprocess
from pathlib import Path
from unittest.mock import Mock

import pytest


@pytest.fixture
def installer(monkeypatch, tmp_path):
    monkeypatch.syspath_prepend(str(Path(__file__).resolve().parents[1] / "Builder"))
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("XDG_STATE_HOME", raising=False)
    return importlib.import_module("install")


@pytest.mark.parametrize(("state_dir", "has_palette", "args"), [
    (None, False, ["apply", "theme", "catppuccin-mocha"]),
    (None, True, ["render"]),
    ("custom-state", True, ["render"]),
])
def test_builder_renders_theme_templates(installer, monkeypatch, tmp_path, state_dir, has_palette, args):
    if state_dir:
        monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / state_dir))
    if has_palette:
        palette = tmp_path / (state_dir or ".local/state") / "pawlette/active_palette.json"
        palette.parent.mkdir(parents=True)
        palette.write_text("{}")
    monkeypatch.setattr(installer.shutil, "which", lambda _: "/usr/bin/pawlette")
    render = Mock()
    monkeypatch.setattr(installer.subprocess, "run", render)

    installer.Builder.apply_default_theme()

    render.assert_called_once_with(["/usr/bin/pawlette", *args, "--skip-plugins"], check=True, timeout=180)


def test_builder_does_not_abort_when_theme_rendering_fails(installer, monkeypatch):
    monkeypatch.setattr(installer.shutil, "which", lambda _: "/usr/bin/pawlette")
    render = Mock(side_effect=subprocess.TimeoutExpired("pawlette", 180))
    monkeypatch.setattr(installer.subprocess, "run", render)

    installer.Builder.apply_default_theme()

    render.assert_called_once()
