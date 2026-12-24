#!/usr/bin/env python3
"""Meowrch 4.2.0 -> 4.3.0 light migration.

4.3 ships eight own neowall shaders, a richer rofi control center (night
light, DND, screen recording, OCR) that stays in sync with mewline-qs, native
CPU/memory bar modules and shared theme/status colours, fixes Wi-Fi connect,
screenshot cancel and deferred wallpaper scans. Every step below is safe to
re-run: the updater keeps the version unchanged when a migration fails, so the
user may run it again immediately.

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
# v4.3.0 light migration
# ──────────────────────────────────────────────────────────────────────────────

MIGRATION_TAG = "4.3.0"
REPO = "meowrch/meowrch"

# Network reads are retried: a single TLS timeout must not abort a
# migration that has already rewritten part of the config tree.
FETCH_ATTEMPTS = 5
FETCH_TIMEOUT = 20
FETCH_BACKOFF = 2

# Files that 4.3 rewrote or introduced. Everything else under ~/.config stays
# untouched, in particular the user-owned userprefs.lua / userprefs.kdl.
SYNC_PATHS: tuple[str, ...] = (
    # Session configs
    "home/.config/hypr/default/appearance.lua",
    "home/.config/hypr/default/appearance.lua.pawlette",
    "home/.config/hypr/default/windowrules.lua",
    # Wallpaper manager + bundled shaders
    "home/.config/meowrch/wallpaper.conf",
    "home/.config/neowall/shaders/black_hole.glsl",
    "home/.config/neowall/shaders/black_hole.neowall",
    "home/.config/neowall/shaders/butterfly.glsl",
    "home/.config/neowall/shaders/butterfly.neowall",
    "home/.config/neowall/shaders/crimson_eye.glsl",
    "home/.config/neowall/shaders/crimson_eye.neowall",
    "home/.config/neowall/shaders/diamond_ring.glsl",
    "home/.config/neowall/shaders/diamond_ring.neowall",
    "home/.config/neowall/shaders/goldfish.glsl",
    "home/.config/neowall/shaders/goldfish.neowall",
    "home/.config/neowall/shaders/music_notes.glsl",
    "home/.config/neowall/shaders/music_notes.neowall",
    "home/.config/neowall/shaders/night_tide.glsl",
    "home/.config/neowall/shaders/night_tide.neowall",
    "home/.config/neowall/shaders/watching.glsl",
    # Bars and menus
    "home/.config/polybar/config.ini.pawlette",
    "home/.config/polybar/launch.sh",
    "home/.config/rofi/selecting.rasi",
    "home/.config/waybar/config.jsonc.pawlette",
    "home/.config/waybar/style.css.pawlette",
    "home/.config/yazi/keymap.toml",
    "home/.config/yazi/yazi.toml",
    # Helpers
    "home/.local/bin/battery.sh",
    "home/.local/bin/dnd-toggle.sh",
    "home/.local/bin/do-not-disturb.sh",
    "home/.local/bin/menu-dispatch.sh",
    "home/.local/bin/meowrch-wallpaper",
    "home/.local/bin/night-light.sh",
    "home/.local/bin/ocr.sh",
    "home/.local/bin/rofi-menus/network-manager.sh",
    "home/.local/bin/rofi-menus/wallpaper-selector.sh",
    "home/.local/bin/screen-record.sh",
    "home/.local/bin/screenshot.sh",
    "home/.local/bin/system-info.py",
    "home/.local/bin/system-update.sh",
    "home/.local/bin/wallpaper/common.sh",
    "home/.local/bin/wallpaper/poster.sh",
    "home/.local/bin/wallpaper/scan.sh",
    # pawlette plugins
    "home/.local/share/pawlette/plugins/polybar-colors.py",
    "home/.local/share/pawlette/plugins/tela-folder.py",
)

EXECUTABLE_FILES: frozenset[str] = frozenset({
    "home/.config/polybar/launch.sh",
    "home/.local/bin/battery.sh",
    "home/.local/bin/dnd-toggle.sh",
    "home/.local/bin/do-not-disturb.sh",
    "home/.local/bin/menu-dispatch.sh",
    "home/.local/bin/meowrch-wallpaper",
    "home/.local/bin/night-light.sh",
    "home/.local/bin/ocr.sh",
    "home/.local/bin/rofi-menus/network-manager.sh",
    "home/.local/bin/rofi-menus/wallpaper-selector.sh",
    "home/.local/bin/screen-record.sh",
    "home/.local/bin/screenshot.sh",
    "home/.local/bin/system-info.py",
    "home/.local/bin/system-update.sh",
    "home/.local/bin/wallpaper/common.sh",
    "home/.local/bin/wallpaper/poster.sh",
    "home/.local/bin/wallpaper/scan.sh",
    "home/.local/share/pawlette/plugins/polybar-colors.py",
    "home/.local/share/pawlette/plugins/tela-folder.py",
})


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
        "\n==================== Meowrch 4.2.0 -> 4.3.0 ====================\n"
        "This migration will:\n"
        "  * Back up ~/.config to ~/.local/state/meowrch/backups/\n"
        "      (if the updater did not already do it).\n"
        "  * Install the control center helpers:\n"
        "      OCR (tesseract + eng/rus), wf-recorder and hyprsunset where\n"
        "      the compositor needs them.\n"
        "  * Add eight bundled neowall shaders with their pass manifests.\n"
        "  * Extend the rofi control center (Super+P) with Night light, DND,\n"
        "      Screen recording and OCR, synced with mewline-qs.\n"
        "  * Overwrite the bar, menu, yazi and wallpaper configs with 4.3.0.\n"
        "  * Keep ~/.config/hypr/userprefs.lua and ~/.config/niri/userprefs.kdl.\n"
        "\n"
        "Your current wallpaper is preserved; the session starter picks it up\n"
        "at the next login just as before.\n"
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
    """Install the tools the 4.3 control center and OCR add."""
    info("Installing 4.3 packages...")
    packages = ["tesseract", "tesseract-data-eng", "tesseract-data-rus"]
    if PackageManager.is_installed("hyprland"):
        packages.append("hyprsunset")
    if PackageManager.is_installed("hyprland") or PackageManager.is_installed("niri"):
        packages.append("wf-recorder")
    PackageManager.install_pacman(
        packages,
        title="Installing OCR, night light and screen recording tools",
    )


def step_system_upgrade() -> None:
    """Full upgrade before touching anything else.

    The steps below use `pacman -Sy`; on a system that has not been upgraded in
    months that is a partial upgrade, which is how Arch systems break. Do it
    explicitly and keep the version untouched if it fails.
    """
    info("Running a full system upgrade first (pacman -Syu)...")
    PackageManager.update_all_pacman()


def step_sync_configs() -> None:
    """Write the 4.3 config files, reporting progress and surviving a flaky line."""
    info(f"Syncing 4.3.0 configuration ({len(SYNC_PATHS)} files)...")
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


def step_permissions() -> None:
    """Restore the executable bit on scripts the previous steps could not set."""
    home = _home()
    for rel in EXECUTABLE_FILES:
        path = home / Path(rel).relative_to("home")
        if path.is_file():
            mode = path.stat().st_mode
            path.chmod(mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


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


def step_render_templates() -> None:
    """Render the changed .pawlette templates (waybar, polybar, hypr appearance)."""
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
        # A timeout or a missing binary must not invalidate the files that were
        # already written: warn, keep going, and let the user rerun.
        warn(f"`pawlette render` could not run ({error}); rerun it manually.")
        return
    if proc.returncode != 0:
        warn(
            "`pawlette render` failed (rc="
            f"{proc.returncode}); run it manually after the migration."
        )
        return
    info("Templates rendered.")


def step_finish() -> None:
    print(
        "\n==================== Migration 4.2.0 -> 4.3.0 complete ====================\n"
        "  Configs          : synced from the 4.3.0 tag\n"
        "  Shaders          : eight new neowall wallpapers in ~/.config/neowall/shaders\n"
        "  Control center   : Night light, DND, Screen recording and OCR in Super+P\n"
        "  Bars             : native CPU/memory modules, shared accents and colours\n"
        "\n"
        "NEXT: log out and back in so the bar configs (waybar/polybar), the menu\n"
        "      and the wallpaper picker pick up the new files.\n"
        "      mewline-qs' control center sync (DND / night light) appears once\n"
        "      mewline-qs is updated to a build with the controlcenter IPC.\n"
        "==========================================================================\n",
        file=sys.stderr,
    )


def main() -> None:
    check_called_from_update_script()
    check_meowrch_tools_updated()

    info(f"Starting light migration to Meowrch {MIGRATION_TAG}")

    step_consent_gate()     # 1. say what happens, ask once
    step_backup_config()    # 2. restore point, if the updater made none
    step_system_upgrade()   # 3. full -Syu before anything else
    step_packages()         # 4. OCR / night light / recording tools
    step_sync_configs()     # 5. fetch the 4.3.0 configs and shaders
    step_permissions()      # 6. restore the executable bit
    step_render_templates() # 7. render the changed .pawlette files
    step_finish()           # 8. tell the user what to do next

    info(f"Migration to {MIGRATION_TAG} complete.")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except KeyboardInterrupt:
        fail("Migration interrupted by user (Ctrl+C). Version stays at 4.2.0.")
    except BaseException as exc:  # noqa: BLE001 — clean message instead of a traceback
        fail(f"Migration aborted unexpectedly: {exc!r}. Version stays at 4.2.0.")
