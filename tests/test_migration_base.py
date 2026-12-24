#!/usr/bin/env python3
"""Tests for misc/migration_base.py, the shared migration helper.

These cover the guards a migration depends on and the path handling of
GitHubSync, which writes into the user's home. Nothing here hits the network:
``urlopen`` is stubbed.
"""

from __future__ import annotations

import io
import stat
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parent.parent / "misc"))

import migration_base as mb  # noqa: E402


# ---------------------------------------------------------------------------
# Guards
# ---------------------------------------------------------------------------

def test_runner_guard_refuses_a_direct_run(monkeypatch):
    monkeypatch.delenv("MEOWRCH_UPDATE_RUNNER", raising=False)
    with pytest.raises(SystemExit) as exc:
        mb.check_called_from_update_script()
    assert exc.value.code == 1


def test_runner_guard_accepts_the_updater(monkeypatch):
    monkeypatch.setenv("MEOWRCH_UPDATE_RUNNER", "1")
    mb.check_called_from_update_script()  # must not raise


def _fake_run(mapping):
    """Build a subprocess.run replacement driven by command prefix."""
    def run(cmd, **kwargs):
        for prefix, result in mapping.items():
            if cmd[: len(prefix)] == list(prefix):
                return subprocess.CompletedProcess(cmd, result[0], result[1], result[2])
        return subprocess.CompletedProcess(cmd, 1, "", "unknown command")
    return run


def test_tools_guard_rejects_a_missing_package(monkeypatch):
    monkeypatch.setattr(mb.subprocess, "run", _fake_run({("pacman", "-Q"): (1, "", "")}))
    with pytest.raises(SystemExit) as exc:
        mb.check_meowrch_tools_updated()
    assert "not installed" in str(exc.value.code) or exc.value.code == 1


def test_tools_guard_passes_when_up_to_date(monkeypatch):
    monkeypatch.setattr(
        mb.subprocess, "run",
        _fake_run({
            ("pacman", "-Q"): (0, "meowrch-tools 3.2.0-1", ""),
            ("pacman", "-Qu"): (0, "", ""),
        }),
    )
    monkeypatch.setattr(mb.PackageManager, "detect_aur_helper", staticmethod(lambda: None))
    mb.check_meowrch_tools_updated()  # must not raise


def test_tools_guard_names_the_aur_helper_for_the_fix(monkeypatch, capsys):
    """meowrch-tools is AUR-only: telling the user to run pacman -S is useless."""
    monkeypatch.setattr(
        mb.subprocess, "run",
        _fake_run({
            ("pacman", "-Q"): (0, "meowrch-tools 3.1.2-1", ""),
            ("pacman", "-Qu"): (0, "", ""),
            ("paru", "-Qu"): (0, "meowrch-tools 3.1.2-1 -> 3.2.0-1", ""),
        }),
    )
    monkeypatch.setattr(mb.PackageManager, "detect_aur_helper", staticmethod(lambda: "paru"))
    with pytest.raises(SystemExit):
        mb.check_meowrch_tools_updated()
    err = capsys.readouterr().err
    assert "paru -S meowrch-tools" in err
    assert "sudo pacman -S meowrch-tools" not in err


# ---------------------------------------------------------------------------
# GitHubSync
# ---------------------------------------------------------------------------

@pytest.fixture()
def sync(monkeypatch, tmp_path):
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: tmp_path))
    return mb.GitHubSync(repo="meowrch/meowrch", tag="4.2.0"), tmp_path


def _serve(monkeypatch, payload: bytes):
    class Resp(io.BytesIO):
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    monkeypatch.setattr(mb, "urlopen", lambda *a, **k: Resp(payload))


def test_sync_file_writes_under_home(sync, monkeypatch):
    gh, home = sync
    _serve(monkeypatch, b"content\n")
    target = gh.sync_file("home/.config/foo/bar.conf")
    assert target == home / ".config/foo/bar.conf"
    assert target.read_text() == "content\n"


def test_sync_file_makes_scripts_executable(sync, monkeypatch):
    gh, home = sync
    _serve(monkeypatch, b"#!/bin/bash\n")
    target = gh.sync_file("home/.local/bin/thing.sh", executable=True)
    assert target.stat().st_mode & stat.S_IXUSR


def test_sync_files_returns_the_count(sync, monkeypatch):
    gh, _ = sync
    _serve(monkeypatch, b"x")
    count = gh.sync_files(["home/a", "home/b", "home/c"])
    assert count == 3


def test_paths_outside_home_are_rejected(sync, monkeypatch):
    """A migration must never be able to write outside ~/."""
    gh, _ = sync
    _serve(monkeypatch, b"x")
    with pytest.raises(SystemExit):
        gh.sync_file(".config/escape.conf")


def test_traversal_out_of_home_is_rejected(sync, monkeypatch):
    gh, _ = sync
    _serve(monkeypatch, b"x")
    with pytest.raises(SystemExit):
        # "home/../etc/passwd" starts with "home/" but resolves outside it.
        gh.sync_file("home/../etc/passwd")


def test_symlink_target_is_replaced_not_followed(sync, monkeypatch, tmp_path):
    """A dev checkout often symlinks a config into a repo outside $HOME.

    The migration must replace the link with the downloaded file instead of
    writing through it (or refusing the file as an escape).
    """
    gh, home = sync
    outside = tmp_path.parent / (tmp_path.name + "-outside")
    outside.write_text("keep")
    try:
        link = home / ".config" / "linked.conf"
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(outside)
        _serve(monkeypatch, b"new-content")
        target = gh.sync_file("home/.config/linked.conf")
        assert target.read_text() == "new-content"
        assert not target.is_symlink()
        assert outside.read_text() == "keep"
    finally:
        outside.unlink(missing_ok=True)


def test_fetch_failure_reports_the_url(sync, monkeypatch):
    from urllib.error import HTTPError

    gh, _ = sync

    def boom(*a, **k):
        raise HTTPError("http://x", 404, "Not Found", {}, None)

    monkeypatch.setattr(mb, "urlopen", boom)
    with pytest.raises(SystemExit):
        gh.fetch_file("home/.config/missing.conf")


# ---------------------------------------------------------------------------
# PackageManager
# ---------------------------------------------------------------------------

def test_detect_aur_helper_prefers_yay(monkeypatch):
    monkeypatch.setattr(mb.shutil, "which", lambda name: f"/usr/bin/{name}")
    assert mb.PackageManager.detect_aur_helper() == "yay"


def test_detect_aur_helper_returns_none_when_missing(monkeypatch):
    monkeypatch.setattr(mb.shutil, "which", lambda name: None)
    assert mb.PackageManager.detect_aur_helper() is None


def test_install_aur_fails_without_a_helper(monkeypatch):
    monkeypatch.setattr(mb.shutil, "which", lambda name: None)
    with pytest.raises(SystemExit):
        mb.PackageManager.install_aur(["somepkg"])


def test_remove_pacman_is_non_fatal(monkeypatch, capsys):
    """Removal is cleanup: a failure warns instead of aborting the migration."""
    monkeypatch.setattr(
        mb.subprocess, "run",
        _fake_run({("sudo", "pacman"): (1, "", "target not found")}),
    )
    mb.PackageManager.remove_pacman(["gone"])
    assert "continuing" in capsys.readouterr().err


def test_remove_pacman_uses_rns_by_default(monkeypatch):
    seen = {}

    def run(cmd, **kwargs):
        seen["cmd"] = cmd
        return subprocess.CompletedProcess(cmd, 0, "", "")

    monkeypatch.setattr(mb.subprocess, "run", run)
    mb.PackageManager.remove_pacman(["pkg"])
    assert "-Rns" in seen["cmd"]


def test_install_pacman_fails_loudly(monkeypatch):
    monkeypatch.setattr(
        mb.subprocess, "run",
        _fake_run({("sudo", "pacman"): (1, "", "error")}),
    )
    with pytest.raises(SystemExit):
        mb.PackageManager.install_pacman(["nope"])
