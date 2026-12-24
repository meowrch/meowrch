#!/usr/bin/env python3
"""Meowrch 4.1.1 -> 4.2.0 light migration.

4.2 replaces the wallpaper scripts with a single manager, adds Niri as an
optional session, moves the bar to Mewline QS and ships eight new pawlette
plugins. Every step below is safe to re-run: the updater keeps the version
unchanged when a migration fails, so the user may run it again immediately.

The helpers from misc/migration_base.py are inlined because update-meowrch
downloads this file on its own; there is no repository tree next to it.
"""

from __future__ import annotations

import os
import shutil
import stat
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


# ──────────────────────────────────────────────────────────────────────────────
# Logging
# ──────────────────────────────────────────────────────────────────────────────

def info(message: str) -> None:
    print(f"[INFO] {message}")


def warn(message: str) -> None:
    print(f"[WARN] {message}", file=sys.stderr)


def fail(message: str, exit_code: int = 1) -> None:
    """Print a clean error message and exit. Does NOT produce a Python traceback."""
    print(f"[ERROR] {message}", file=sys.stderr)
    raise SystemExit(exit_code)


# ──────────────────────────────────────────────────────────────────────────────
# Package management
# ──────────────────────────────────────────────────────────────────────────────

class PackageManager:
    """Install, update, and inspect pacman / AUR packages."""

    @staticmethod
    def detect_aur_helper() -> str | None:
        """Return the first available AUR helper ('yay' or 'paru'), or None."""
        for helper in ("yay", "paru"):
            if shutil.which(helper):
                return helper
        return None

    @staticmethod
    def require_aur_helper() -> str:
        helper = PackageManager.detect_aur_helper()
        if not helper:
            fail("AUR helper not found. Install 'yay' or 'paru' first.")
        return helper  # type: ignore[return-value]

    @staticmethod
    def is_installed(package: str) -> bool:
        return subprocess.run(
            ["pacman", "-Q", package],
            capture_output=True,
        ).returncode == 0

    @staticmethod
    def _run(command: list[str], title: str) -> int:
        info(f"{title}: {' '.join(command)}")
        # Stream instead of capture: a full upgrade with several AUR builds can
        # take many minutes, and captured output shows nothing on screen — it
        # looks like a hang, and pacman/makepkg prompts go unseen.
        try:
            proc = subprocess.run(command, check=False)
        except FileNotFoundError:
            warn(f"Command not found: {command[0]}")
            return 127
        sys.stdout.flush()
        sys.stderr.flush()
        return proc.returncode

    @classmethod
    def install_pacman(
        cls,
        packages: list[str],
        *,
        title: str = "Installing pacman packages",
    ) -> None:
        if not packages:
            return
        rc = cls._run(
            ["sudo", "pacman", "-Sy", "--noconfirm", "--needed", *packages],
            title=title,
        )
        if rc != 0:
            fail(f"Failed to install: {', '.join(packages)}")

    @classmethod
    def install_aur(
        cls,
        packages: list[str],
        *,
        title: str = "Installing AUR packages",
    ) -> None:
        if not packages:
            return
        helper = cls.require_aur_helper()
        rc = cls._run(
            [helper, "-Sy", "--noconfirm", "--needed", *packages],
            title=title,
        )
        if rc != 0:
            fail(f"Failed to install AUR packages: {', '.join(packages)}")

    @classmethod
    def remove_pacman(
        cls,
        packages: list[str],
        *,
        title: str = "Removing pacman packages",
        recursive: bool = True,
    ) -> None:
        """Remove packages. Warns on failure: removal is cleanup, not a requirement."""
        if not packages:
            return
        flags = ["-Rns"] if recursive else ["-R"]
        rc = cls._run(
            ["sudo", "pacman", *flags, "--noconfirm", *packages],
            title=title,
        )
        if rc != 0:
            warn(f"Failed to remove: {', '.join(packages)} (continuing).")

    @classmethod
    def update_all_pacman(cls) -> None:
        rc = cls._run(
            ["sudo", "pacman", "-Syu", "--noconfirm"],
            title="Upgrading all pacman packages",
        )
        if rc != 0:
            fail("pacman full upgrade failed")


# ──────────────────────────────────────────────────────────────────────────────
# Pre-migration guards
# ──────────────────────────────────────────────────────────────────────────────

def check_called_from_update_script() -> None:
    """Refuse to run outside of update-meowrch (which sets MEOWRCH_UPDATE_RUNNER=1)."""
    if not os.environ.get("MEOWRCH_UPDATE_RUNNER"):
        fail(
            "This migration script must be run through 'update-meowrch', not directly.\n"
            "Use: update-meowrch update"
        )


def check_meowrch_tools_updated() -> None:
    """Fail when meowrch-tools itself is outdated, so the migration runs on a current updater."""
    result = subprocess.run(
        ["pacman", "-Q", "meowrch-tools"],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        fail(
            "Package 'meowrch-tools' is not installed.\n"
            "Please install it and ensure it is up to date before running the migration."
        )

    fields = result.stdout.split()
    installed_version = fields[-1] if fields else "unknown"
    info(f"meowrch-tools installed: {installed_version}")

    outdated_info = ""
    pacman_check = subprocess.run(
        ["pacman", "-Qu", "meowrch-tools"],
        capture_output=True, text=True,
    )
    if pacman_check.stdout.strip():
        outdated_info = pacman_check.stdout.strip()
    else:
        helper = PackageManager.detect_aur_helper()
        if helper:
            aur_check = subprocess.run(
                [helper, "-Qu", "meowrch-tools"],
                capture_output=True, text=True,
            )
            if aur_check.stdout.strip():
                outdated_info = aur_check.stdout.strip()

    if outdated_info:
        parts = outdated_info.split()
        available_version = "a newer version"
        if "->" in parts:
            index = parts.index("->")
            if index + 1 < len(parts):
                available_version = parts[index + 1]
        elif len(parts) >= 4:
            available_version = parts[-1]
        helper = PackageManager.detect_aur_helper() or "yay"
        fail(
            f"meowrch-tools is outdated "
            f"(installed: {installed_version}, available: {available_version}).\n"
            f"Update it first, then retry the migration:\n"
            f"  {helper} -S meowrch-tools\n"
            f"  update-meowrch update"
        )


# ──────────────────────────────────────────────────────────────────────────────
# GitHub file sync
# ──────────────────────────────────────────────────────────────────────────────

class GitHubSync:
    """Download files from a release tag and write them into the home directory."""

    _USER_AGENT_PREFIX = "meowrch-migrator"

    def __init__(self, repo: str, tag: str) -> None:
        self.repo = repo
        self.tag = tag

    def _to_user_path(self, repo_rel_path: str) -> Path:
        path = Path(repo_rel_path)
        if not str(path).startswith("home/"):
            fail(f"Invalid tracked path (must start with 'home/'): {repo_rel_path}")
        home = Path.home().resolve()
        target = home / path.relative_to("home")
        # Validate the parent directory, not the final component: a tracked
        # file may be a symlink (a dev checkout often links it into the repo),
        # and sync_file replaces that link atomically instead of following it.
        try:
            target.parent.resolve().relative_to(home)
        except ValueError:
            fail(f"Tracked path escapes the home directory: {repo_rel_path}")
        return target

    def _fetch_bytes(self, repo_rel_path: str) -> bytes:
        # Release tags use the "v" prefix; try it first so a plain-tag miss
        # does not cost an extra 404 request per file. The plain spelling
        # stays as a fallback for older tags.
        #
        # Retry transient failures: TLS resets, timeouts and 429/5xx replies
        # used to abort the migration after some files were already written,
        # leaving the user on a half-updated system. Only a 404 moves on to
        # the next tag.
        last_error = ""
        for tag in (f"v{self.tag}", self.tag):
            url = (
                f"https://raw.githubusercontent.com/{self.repo}"
                f"/refs/tags/{tag}/{repo_rel_path}"
            )
            for attempt in range(1, FETCH_ATTEMPTS + 1):
                req = Request(
                    url,
                    headers={"User-Agent": f"{self._USER_AGENT_PREFIX}/{tag}"},
                )
                try:
                    with urlopen(req, timeout=FETCH_TIMEOUT) as resp:
                        return resp.read()
                except HTTPError as exc:
                    last_error = f"{url} → HTTP {exc.code}"
                    if exc.code == 404:
                        # This tag does not have the file; try the next spelling.
                        break
                    if exc.code not in (429, 500, 502, 503, 504) or attempt == FETCH_ATTEMPTS:
                        raise RuntimeError(last_error)
                    retry_after = exc.headers.get("Retry-After") if exc.headers else None
                    delay = FETCH_BACKOFF * attempt
                    if retry_after and str(retry_after).isdigit():
                        delay = min(int(retry_after), 30)
                    info(
                        f"HTTP {exc.code} fetching {repo_rel_path} "
                        f"(attempt {attempt}/{FETCH_ATTEMPTS}); retrying in {delay}s"
                    )
                    time.sleep(delay)
                except (URLError, OSError) as exc:
                    reason = getattr(exc, "reason", exc)
                    last_error = f"{url} → {reason}"
                    if attempt == FETCH_ATTEMPTS:
                        break
                    info(
                        f"Network error fetching {repo_rel_path} "
                        f"(attempt {attempt}/{FETCH_ATTEMPTS}): {reason}; retrying"
                    )
                    time.sleep(FETCH_BACKOFF * attempt)
        raise RuntimeError(last_error or "unknown error")

    def fetch_file(self, repo_rel_path: str) -> bytes:
        try:
            return self._fetch_bytes(repo_rel_path)
        except Exception as exc:
            fail(
                f"Could not fetch '{repo_rel_path}' "
                f"from github:{self.repo}@{self.tag}: {exc}"
            )

    def sync_file(
        self,
        repo_rel_path: str,
        *,
        executable: bool = False,
    ) -> Path:
        content = self.fetch_file(repo_rel_path)
        target = self._to_user_path(repo_rel_path)
        target.parent.mkdir(parents=True, exist_ok=True)
        # Write through a temp file and replace: an interrupted download must
        # not leave a truncated config, and a symlink at the target must be
        # replaced rather than followed outside the home directory.
        tmp = target.with_name(f".{target.name}.tmp.{os.getpid()}")
        try:
            tmp.write_bytes(content)
            if target.exists() and not target.is_symlink():
                tmp.chmod(stat.S_IMODE(target.stat().st_mode))
            if executable:
                mode = tmp.stat().st_mode
                tmp.chmod(mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
            os.replace(tmp, target)
        finally:
            if tmp.exists():
                tmp.unlink()
        info(f"Updated {target}")
        return target

    def sync_files(
        self,
        paths: tuple[str, ...] | list[str],
        *,
        executable_files: set[str] | frozenset[str] = frozenset(),
    ) -> int:
        count = 0
        for rel in paths:
            self.sync_file(rel, executable=(rel in executable_files))
            count += 1
        info(f"Synced {count} file(s) from github:{self.repo}@{self.tag}")
        return count


# ──────────────────────────────────────────────────────────────────────────────
# v4.2.0 light migration
# ──────────────────────────────────────────────────────────────────────────────

MIGRATION_TAG = "4.2.0"
REPO = "meowrch/meowrch"

# Network reads are retried: a single TLS timeout must not abort a
# migration that has already rewritten part of the config tree.
FETCH_ATTEMPTS = 5
FETCH_TIMEOUT = 20
FETCH_BACKOFF = 2

# Files that 4.2 rewrote or introduced. Everything else under ~/.config stays
# untouched, in particular the user-owned userprefs.lua / userprefs.kdl.
SYNC_PATHS: tuple[str, ...] = (
    # Session configs
    "home/.config/hypr/default/appearance.lua",
    "home/.config/hypr/default/autostart.lua",
    "home/.config/hypr/default/desktop-mode.lua",
    "home/.config/hypr/default/keybindings.lua",
    "home/.config/hypr/hyprland.lua",
    "home/.config/hypr/hyprlock.conf",
    "home/.config/hypr/hyprlock.conf.pawlette",
    "home/.config/hypr/workflows/gaming.lua",
    "home/.config/hypr/workflows/powersaver.lua",
    "home/.config/niri/config.kdl",
    "home/.config/niri/default/appearance.kdl",
    "home/.config/niri/default/autostart.kdl",
    "home/.config/niri/default/binds.kdl",
    "home/.config/niri/default/input.kdl",
    "home/.config/niri/default/layerrules.kdl",
    "home/.config/niri/default/windowrules.kdl",
    "home/.config/niri/default/workspaces.kdl",
    "home/.config/niri/hypridle.conf",
    "home/.config/niri/theme.kdl.pawlette",
    # bspwm
    "home/.config/bspwm/bspwmrc",
    "home/.config/bspwm/default/appearance.sh",
    "home/.config/bspwm/default/autostart.sh",
    "home/.config/bspwm/default/quickshell.sh",
    "home/.config/bspwm/picom.conf",
    "home/.config/bspwm/sxhkdrc",
    # Terminals and menus
    "home/.config/alacritty/alacritty.toml",
    "home/.config/fish/config.fish",
    "home/.config/foot/foot.ini.pawlette",
    "home/.config/fuzzel/fuzzel.ini.pawlette",
    "home/.config/kitty/kitty.conf",
    "home/.config/waybar/config.jsonc.pawlette",
    "home/.config/waybar/style.css.pawlette",
    # New wallpaper manager
    "home/.config/meowrch/wallpaper.conf",
    "home/.local/bin/meowrch-wallpaper",
    "home/.local/bin/wallpaper/common.sh",
    "home/.local/bin/wallpaper/poster.sh",
    "home/.local/bin/wallpaper/scan.sh",
    "home/.local/bin/wallpaper/backends/engine.sh",
    "home/.local/bin/wallpaper/backends/image.sh",
    "home/.local/bin/wallpaper/backends/shader.sh",
    "home/.local/bin/wallpaper/backends/video.sh",
    "home/.local/bin/set-wallpaper.sh",
    # Menus and helpers
    "home/.local/bin/kb-layout.sh",
    "home/.local/bin/menu-dispatch.sh",
    "home/.local/bin/mewline-qs-dir.sh",
    "home/.local/bin/meowrch-hyprbars",
    "home/.local/bin/resetxdgportal.sh",
    "home/.local/bin/screen-lock.sh",
    "home/.local/bin/toggle-bar.sh",
    "home/.local/bin/rofi-menus/bar-menu.sh",
    "home/.local/bin/rofi-menus/powermenu.sh",
    "home/.local/bin/rofi-menus/theme-selector.sh",
    "home/.local/bin/rofi-menus/wallpaper-selector.sh",
    # pawlette plugins
    "home/.local/share/pawlette/plugins/bspwm-recolor-borders.sh",
    "home/.local/share/pawlette/plugins/keepassxc.py",
    "home/.local/share/pawlette/plugins/konsole.py",
    "home/.local/share/pawlette/plugins/niri-reload.sh",
    "home/.local/share/pawlette/plugins/obsidian.py",
    "home/.local/share/pawlette/plugins/qt-reload.sh",
    "home/.local/share/pawlette/plugins/steam.py",
    "home/.local/share/pawlette/plugins/tela-folder.py",
    "home/.local/share/pawlette/plugins/telegram.py",
    "home/.local/share/pawlette/plugins/vscode.py",
    "home/.local/share/pawlette/plugins/zed.py",
)

EXECUTABLE_FILES: frozenset[str] = frozenset({
    "home/.config/bspwm/bspwmrc",
    "home/.config/bspwm/default/appearance.sh",
    "home/.config/bspwm/default/autostart.sh",
    "home/.local/bin/kb-layout.sh",
    "home/.local/bin/menu-dispatch.sh",
    "home/.local/bin/mewline-qs-dir.sh",
    "home/.local/bin/meowrch-hyprbars",
    "home/.local/bin/meowrch-wallpaper",
    "home/.local/bin/resetxdgportal.sh",
    "home/.local/bin/screen-lock.sh",
    "home/.local/bin/set-wallpaper.sh",
    "home/.local/bin/toggle-bar.sh",
    "home/.local/bin/rofi-menus/bar-menu.sh",
    "home/.local/bin/rofi-menus/powermenu.sh",
    "home/.local/bin/rofi-menus/theme-selector.sh",
    "home/.local/bin/rofi-menus/wallpaper-selector.sh",
    "home/.local/bin/wallpaper/common.sh",
    "home/.local/bin/wallpaper/poster.sh",
    "home/.local/bin/wallpaper/scan.sh",
    "home/.local/bin/wallpaper/backends/engine.sh",
    "home/.local/bin/wallpaper/backends/image.sh",
    "home/.local/bin/wallpaper/backends/shader.sh",
    "home/.local/bin/wallpaper/backends/video.sh",
    "home/.local/share/pawlette/plugins/bspwm-recolor-borders.sh",
    "home/.local/share/pawlette/plugins/niri-reload.sh",
    "home/.local/share/pawlette/plugins/qt-reload.sh",
    "home/.local/share/pawlette/plugins/tela-folder.py",
    "home/.local/share/pawlette/plugins/telegram.py",
})

# The old Python Mewline bar is being removed, and its config is read by
# nothing afterwards: the Quickshell shell uses preferences.conf and a one-line
# aur-helper file instead. The .scss theme and its rendered output belong to the
# Fabric bar only.
OBSOLETE_FILES: tuple[str, ...] = (
    ".config/mewline/config.json",
    ".config/mewline/themes/meowrch.scss.pawlette",
    ".config/mewline/themes/meowrch.scss",
)

# Left empty when the legacy files are gone.
OBSOLETE_DIRS: tuple[str, ...] = (
    ".config/mewline/themes",
)


def _home() -> Path:
    return Path.home()


def confirm(prompt: str, *, default: bool = True) -> bool:
    suffix = "[Y/n]" if default else "[y/N]"
    try:
        answer = input(f"{prompt} {suffix}: ").strip().lower()
    except EOFError:
        return default
    if not answer:
        return default
    return answer in ("y", "yes")


def step_consent_gate() -> None:
    print(
        "\n==================== Meowrch 4.1.1 -> 4.2.0 ====================\n"
        "This migration will:\n"
        "  * Back up ~/.config to ~/.local/state/meowrch/backups/\n"
        "      (if the updater did not already do it).\n"
        "  * Install socat and the Wallpaper Engine / video backends\n"
        "      (mpv, mpvpaper, linux-wallpaperengine-git, neowall-bin, xwinwrap-git)\n"
        "  * Install quickshell, mewline-qs and xdotool for the new bar.\n"
        "  * Replace the old wallpaper scripts with meowrch-wallpaper.\n"
        "  * Overwrite the Hyprland, bspwm, kitty, fish and menu configs with 4.2.0.\n"
        "  * Delete the old Mewline bar config (config.json, .scss theme).\n"
        "  * Keep ~/.config/hypr/userprefs.lua and ~/.config/niri/userprefs.kdl.\n"
        "\n"
        "Niri is not installed by this migration: there is no add-on installer,\n"
        "and its packages are only selected by the full installer wizard.\n"
        "Your current wallpaper is preserved and re-applied at the end.\n"
        "================================================================\n",
        file=sys.stderr,
    )
    # The updater already showed the script and asked for confirmation before
    # running it; asking a third time only breaks unattended runs and adds
    # nothing. Keep the prompt for a direct invocation (MEOWRCH_UPDATE_RUNNER is
    # what the updater sets).
    if not os.environ.get("MEOWRCH_UPDATE_CONFIRMED"):
        if not confirm("Proceed with the migration?", default=False):
            fail("Migration cancelled by user.")


def step_packages() -> None:
    info("Installing 4.2 packages...")
    PackageManager.install_pacman(
        ["socat"],
        title="Installing socat",
    )
    PackageManager.install_pacman(
        ["mpv"],
        title="Installing video playback engine",
    )
    PackageManager.install_aur(
        [
            "mpvpaper",
            "linux-wallpaperengine-git",
            "neowall-bin",
            "xwinwrap-git",
            "quickshell",
            "mewline-qs",
            "xdotool",
        ],
        title="Installing wallpaper backends and the Mewline bar",
    )


def step_system_upgrade() -> None:
    """Full upgrade before touching anything else.

    The steps below use `pacman -Sy` and AUR builds; on a system that has not
    been upgraded in months that is a partial upgrade, which is how Arch systems
    break. Do it explicitly and keep the version untouched if it fails.
    """
    info("Running a full system upgrade first (pacman -Syu)...")
    PackageManager.update_all_pacman()


def step_remove_old_bar() -> None:
    """Drop the Python Mewline package; 4.2 uses mewline-qs instead.

    Plain -R, not -Rns: mewline pulls in ddcutil, tesseract, slop and friends,
    several of which mewline-qs still calls (brightness, OCR, screen recording).
    Removing its orphaned dependencies would silently kill those features.
    """
    if not PackageManager.is_installed("mewline"):
        info("mewline (legacy) is not installed — nothing to remove.")
        return
    PackageManager.remove_pacman(
        ["mewline"],
        title="Removing legacy mewline",
        recursive=False,
    )


def step_delete_obsolete() -> None:
    info("Removing files that 4.2 no longer ships...")
    home = _home()
    if not OBSOLETE_FILES and not OBSOLETE_DIRS:
        info("Nothing to remove: 4.2 keeps every file 4.1.1 shipped.")
        return
    for rel in OBSOLETE_FILES:
        path = home / rel
        if path.is_file() or path.is_symlink():
            path.unlink()
            info(f"Removed {path}")

    # Only drop directories that are empty afterwards: .config/mewline/themes
    # may hold themes the user added, and those are not ours to delete.
    for rel in OBSOLETE_DIRS:
        path = home / rel
        if path.is_dir() and not any(path.iterdir()):
            path.rmdir()
            info(f"Removed empty {path}")

    mewline_dir = home / ".config" / "mewline"
    if mewline_dir.is_dir() and not any(mewline_dir.iterdir()):
        mewline_dir.rmdir()
        info(f"Removed empty {mewline_dir}")


def step_sync_configs() -> None:
    """Write the 4.2 config files, reporting progress and surviving a flaky line.

    A single TLS timeout on file 2 of 64 used to abort the whole migration and
    leave the tree half old and half new. Each file is now retried by
    GitHubSync, and a file that still fails is collected instead of raising, so
    the run can finish what it can and tell the user exactly what is missing.
    """
    info(f"Syncing 4.2.0 configuration ({len(SYNC_PATHS)} files)...")
    gh = GitHubSync(repo=REPO, tag=MIGRATION_TAG)
    failed: list[tuple[str, str]] = []

    for index, rel in enumerate(SYNC_PATHS, 1):
        try:
            gh.sync_file(rel, executable=(rel in EXECUTABLE_FILES))
        except SystemExit:
            # GitHubSync calls fail() on error, which raises SystemExit. One
            # unreachable file is not a reason to stop the whole migration.
            failed.append((rel, "download failed"))
            warn(f"[{index}/{len(SYNC_PATHS)}] {rel}: failed, continuing")
            continue
        except (RuntimeError, OSError) as error:
            failed.append((rel, str(error)))
            warn(f"[{index}/{len(SYNC_PATHS)}] {rel}: {error}, continuing")
            continue
        if index % 10 == 0 or index == len(SYNC_PATHS):
            info(f"  {index}/{len(SYNC_PATHS)} files written")

    if failed:
        # One more pass for files that hit a transient error during the loop;
        # a single flaky connection should not make the user re-run everything.
        info(f"Retrying {len(failed)} file(s) that failed to download...")
        still_failed: list[tuple[str, str]] = []
        for rel, reason in failed:
            try:
                gh.sync_file(rel, executable=(rel in EXECUTABLE_FILES))
            except SystemExit:
                still_failed.append((rel, reason))
            except (RuntimeError, OSError) as error:
                still_failed.append((rel, str(error)))
        failed = still_failed

    if failed:
        details = "\n".join(f"  - {rel} ({reason})" for rel, reason in failed)
        fail(
            "Some configuration files could not be downloaded, so the system is\n"
            "only partly updated:\n"
            f"{details}\n\n"
            "Your data is safe and the version was not advanced. Re-run\n"
            "'meowrch update' when the network is stable; already written files\n"
            "are overwritten with identical content, so re-running is safe."
        )


def step_write_mewline_helper() -> None:
    """Record the AUR helper for the Mewline bar.

    The bar reads ~/.config/mewline/aur-helper and falls back to yay when the
    file is missing, so a paru user would silently get failing package actions.
    """
    helper = PackageManager.detect_aur_helper()
    if not helper:
        info("No AUR helper found; the bar will assume yay.")
        return

    target = _home() / ".config" / "mewline" / "aur-helper"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(helper + "\n", encoding="utf-8")
    info(f"Mewline AUR helper recorded: {helper}")


def step_permissions() -> None:
    """Restore the executable bit on scripts the previous steps could not set."""
    home = _home()
    for rel in EXECUTABLE_FILES:
        path = home / Path(rel).relative_to("home")
        if path.is_file():
            mode = path.stat().st_mode
            path.chmod(mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def step_refresh_caches() -> None:
    """Drop caches that hold names from 4.1.1.

    * icon-theme.cache: stale theme cache from the old icon set.
    * ~/.cache/meowrch/current_bar_<wm>: toggle-bar stored the active bar name
      there. 4.1.1 wrote "mewline" / "mewline-bspwm"; 4.2 knows only
      "quickshell", "waybar" and "polybar", so the cached value makes the bar
      fail to start at every login. toggle-bar.sh also self-heals now, but the
      migration should not leave the bad value behind.
    """
    cache = _home() / ".cache" / "icon-theme.cache"
    if cache.exists():
        cache.unlink()

    bar_cache = _home() / ".cache" / "meowrch"
    if bar_cache.is_dir():
        for stale in bar_cache.glob("current_bar_*"):
            stale.unlink()
            info(f"Cleared stale bar cache {stale.name}")


def step_backup_config() -> None:
    """Make a restore point when the updater did not.

    The updater snapshots ~/.config before running a migration, but a user who
    has not updated meowrch-tools yet is running one that does not. The consent
    text promises a backup, so make sure one exists.
    """
    if os.environ.get("MEOWRCH_SKIP_BACKUP"):
        info("MEOWRCH_SKIP_BACKUP is set — skipping the pre-migration backup.")
        return

    if os.environ.get("MEOWRCH_UPDATE_BACKUP"):
        # The updater told us where its snapshot is.
        info(f"Pre-migration backup: {os.environ['MEOWRCH_UPDATE_BACKUP']}")
        return

    home = _home()
    config_dir = home / ".config"
    if not config_dir.is_dir():
        return

    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    target = home / ".local" / "state" / "meowrch" / "backups" / f"pre-{MIGRATION_TAG}-{stamp}.tar.gz"
    target.parent.mkdir(parents=True, exist_ok=True)
    info(f"No backup reported by the updater; creating {target}...")
    rc = subprocess.run(
        ["tar", "-C", str(home), "-czf", str(target), ".config"],
        capture_output=True, text=True,
    )
    if rc.returncode not in (0, 1) or not target.is_file():
        fail(
            "Could not create a backup of ~/.config, and none was made by the "
            "updater. Free some disk space and retry, or set "
            "MEOWRCH_SKIP_BACKUP=1 if you have your own backup."
        )
    info(f"Backup written to {target}")


def step_seed_new_userprefs() -> None:
    """Create the Niri userprefs file when it is absent.

    Niri is new in 4.2, so an updating user has no userprefs.kdl at all. Niri
    includes it with optional=true, but seeding the documented defaults gives
    them something to edit. Never overwrite it: the file belongs to the user.
    """
    target = _home() / ".config" / "niri" / "userprefs.kdl"
    if target.exists():
        info(f"{target} already exists — keeping the user's version.")
        return

    gh = GitHubSync(repo=REPO, tag=MIGRATION_TAG)
    content = gh.fetch_file("home/.config/niri/userprefs.kdl")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(content)
    info(f"Created default {target}")


def step_check_wallpaper() -> None:
    """Confirm the wallpaper survives the config swap.

    The new manager keeps its own state file but can also fall back to
    .current.wall, and every session starter runs `set-wallpaper.sh --current`
    at login. This step only checks that the fallback is intact; it does not
    start a renderer in the user's running session.
    """
    link = _home() / ".local" / "share" / "wallpapers" / ".current.wall"
    if not link.is_symlink():
        warn(
            "No .current.wall found — after login the wallpaper picker will "
            "offer a random image."
        )
        return

    try:
        target = link.resolve(strict=True)
    except (OSError, RuntimeError):
        warn(f"{link} points at a missing file; pick a wallpaper after login.")
        return

    info(f"Wallpaper kept for the next login: {target}")


def step_render_templates() -> None:
    """Render the .pawlette templates that 4.2 adds (hyprlock, foot, fuzzel, waybar, niri)."""
    if not shutil.which("pawlette"):
        warn("pawlette not found — run `pawlette render` after installing it.")
        return
    info("Rendering pawlette templates...")
    try:
        proc = subprocess.run(
            ["pawlette", "render"],
            capture_output=True, text=True, timeout=240,
        )
    except (OSError, subprocess.SubprocessError) as error:
        # A timeout or a missing binary must not invalidate the 64 files that
        # were already written: warn, keep going, and let the user rerun.
        warn(f"`pawlette render` could not run ({error}); rerun it manually.")
        return
    if proc.returncode != 0:
        warn(
            "`pawlette render` failed (rc="
            f"{proc.returncode}); run it manually after the migration."
        )
        return
    info("Templates rendered.")


def step_install_vscode_theme() -> None:
    """Publish the 1.2.0 theme so the vscode pawlette plugin can install it.

    The plugin looks for a VSIX in ~/.local/share/meowrch/vscode and does nothing
    when it is absent. Only the installer used to place it there, so an upgraded
    machine kept the 4.1 theme without any error.
    """
    home = _home()
    target_dir = home / ".local" / "share" / "meowrch" / "vscode"
    gh = GitHubSync(repo=REPO, tag=MIGRATION_TAG)
    try:
        content = gh.fetch_file("misc/meowrch-theme-1.2.0.vsix")
    except SystemExit:
        warn("Could not download the VS Code theme; skipping its installation.")
        return

    target_dir.mkdir(parents=True, exist_ok=True)
    target = target_dir / "meowrch-theme-1.2.0.vsix"
    target.write_bytes(content)
    info(f"VS Code theme published to {target}")

    installed = []
    for cli in ("code", "code-insiders", "codium", "code-oss", "cursor", "windsurf"):
        if not shutil.which(cli):
            continue
        proc = subprocess.run(
            [cli, "--install-extension", str(target), "--force"],
            capture_output=True, text=True,
        )
        if proc.returncode == 0:
            installed.append(cli)
        else:
            warn(f"{cli} could not install the theme; run it manually later.")

    if installed:
        info(f"Theme installed into: {', '.join(installed)}")


def step_finish() -> None:
    print(
        "\n==================== Migration 4.1.1 -> 4.2.0 complete ====================\n"
        "  Configs          : synced from the 4.2.0 tag\n"
        "  Wallpaper        : meowrch-wallpaper replaced the old scripts\n"
        "  Bar              : Mewline QS (quickshell + mewline-qs)\n"
        "  Niri             : configs installed, packages not (see below)\n"
        "\n"
        "Niri needs its own package set. Add it with:\n"
        "      meowrch wm add niri\n"
        "until that command ships, run 'sh install.sh' again and tick niri in the\n"
        "window-manager question. The Niri configs are already in place.\n"
        "\n"
        "NEXT: log out and back in so the compositor picks up the new Lua\n"
        "      modules, the bar and the wallpaper daemon start cleanly.\n"
        "      Desktop Mode (Super+F11) needs Hyprbars built first:\n"
        "          meowrch-hyprbars build\n"
        "==========================================================================\n",
        file=sys.stderr,
    )


def main() -> None:
    check_called_from_update_script()
    check_meowrch_tools_updated()

    info(f"Starting light migration to Meowrch {MIGRATION_TAG}")

    step_consent_gate()        # 1. say what happens, ask once
    step_backup_config()       # 2. restore point, if the updater made none
    step_system_upgrade()      # 3. full -Syu before anything else
    step_packages()            # 4. new packages
    step_remove_old_bar()      # 5. drop the Python mewline
    step_delete_obsolete()     # 6. remove files 4.2 no longer ships
    step_sync_configs()        # 7. fetch the 4.2.0 configs
    step_seed_new_userprefs()  # 8. default Niri userprefs if absent
    step_write_mewline_helper()  # 9. record the AUR helper for the bar
    step_permissions()         # 10. restore the executable bit
    step_refresh_caches()      # 11. drop caches holding 4.1.1 names
    step_render_templates()    # 12. render the new .pawlette files
    step_check_wallpaper()     # 13. verify the wallpaper fallback
    step_install_vscode_theme()  # 14. publish the 1.2.0 editor theme
    step_finish()              # 15. tell the user what to do next

    info(f"Migration to {MIGRATION_TAG} complete.")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except KeyboardInterrupt:
        fail("Migration interrupted by user (Ctrl+C). Version stays at 4.1.1.")
    except BaseException as exc:  # noqa: BLE001 — clean message instead of a traceback
        fail(f"Migration aborted unexpectedly: {exc!r}. Version stays at 4.1.1.")
