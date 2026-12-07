#!/usr/bin/env python3
"""Tests for FileSystemManager.copy_with_exclusions.

The installer overwrites the whole ~/.config tree on every run, so the
preserve-if-exists rule is what keeps user edits to userprefs.lua/kdl alive.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parent.parent))

from Builder.managers.filesystem_manager import FileSystemManager


def _tree(root: Path, files: dict[str, str]) -> None:
    for rel, content in files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)


def test_copies_plain_files(tmp_path):
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"a.conf": "new"})
    FileSystemManager.copy_with_exclusions(src, dst, [])
    assert (dst / "a.conf").read_text() == "new"


def test_replaces_existing_regular_files(tmp_path):
    """System configs are meant to be refreshed on reinstall."""
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"a.conf": "new"})
    _tree(dst, {"a.conf": "old"})
    FileSystemManager.copy_with_exclusions(src, dst, [])
    assert (dst / "a.conf").read_text() == "new"


def test_preserves_userprefs_when_present(tmp_path):
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"hypr/userprefs.lua": "default", "hypr/default.lua": "new"})
    _tree(dst, {"hypr/userprefs.lua": "my custom settings"})

    FileSystemManager.copy_with_exclusions(
        src, dst, [], preserve_if_exists=FileSystemManager.PRESERVE_IF_EXISTS
    )

    assert (dst / "hypr/userprefs.lua").read_text() == "my custom settings"
    assert (dst / "hypr/default.lua").read_text() == "new"


def test_creates_userprefs_when_missing(tmp_path):
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"niri/userprefs.kdl": "default"})

    FileSystemManager.copy_with_exclusions(
        src, dst, [], preserve_if_exists=FileSystemManager.PRESERVE_IF_EXISTS
    )

    assert (dst / "niri/userprefs.kdl").read_text() == "default"


def test_handles_nested_userprefs(tmp_path):
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"a/b/c/userprefs.kdl": "default"})
    _tree(dst, {"a/b/c/userprefs.kdl": "mine"})

    FileSystemManager.copy_with_exclusions(
        src, dst, [], preserve_if_exists=FileSystemManager.PRESERVE_IF_EXISTS
    )

    assert (dst / "a/b/c/userprefs.kdl").read_text() == "mine"


def test_exclusions_still_apply(tmp_path):
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"skip.conf": "x", "keep.conf": "y"})
    FileSystemManager.copy_with_exclusions(src, dst, ["skip.conf"])
    assert not (dst / "skip.conf").exists()
    assert (dst / "keep.conf").exists()


def test_backup_run_copies_everything(tmp_path):
    """Without preserve_if_exists (the backup call path) nothing is skipped."""
    src, dst = tmp_path / "src", tmp_path / "dst"
    _tree(src, {"userprefs.lua": "new"})
    _tree(dst, {"userprefs.lua": "old"})
    FileSystemManager.copy_with_exclusions(src, dst, [])
    assert (dst / "userprefs.lua").read_text() == "new"
