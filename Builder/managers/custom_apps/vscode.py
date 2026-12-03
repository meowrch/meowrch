import re
import shutil
import subprocess
import traceback
from pathlib import Path

from loguru import logger

from ..package_manager import PackageManager
from .base import AppConfigurer

# Every VS Code fork the theme supports, with the extension dir it keeps.
# The installer only touches editors that are actually present.
EDITOR_CLIS = ("code", "code-insiders", "codium", "code-oss", "cursor",
               "antigravity", "windsurf")

VSIX_DEST = Path.home() / ".local/share/meowrch/vscode"


class VSCodeConfigurer(AppConfigurer):
    def setup(self) -> None:
        self._install_vscode()
        self._publish_vsix()
        self._install_theme_extension()

    def _install_vscode(self) -> None:
        try:
            result = subprocess.run(
                ["code", "--version"], capture_output=True, text=True
            )
            code_exists = result.returncode == 0
        except FileNotFoundError:
            code_exists = False

        if not code_exists:
            PackageManager.install_packages(packages_list=["code"])

    @staticmethod
    def _latest_vsix() -> Path | None:
        """Return the newest misc/meowrch-theme-*.vsix, or None if there is none."""
        candidates = list(Path("./misc").glob("meowrch-theme-*.vsix"))

        def version_key(path: Path) -> tuple[int, ...]:
            match = re.search(r"meowrch-theme-(\d+(?:\.\d+)*)\.vsix$", path.name)
            return tuple(int(part) for part in match.group(1).split(".")) if match else ()

        return max(candidates, key=version_key) if candidates else None

    def _publish_vsix(self) -> None:
        """Copy the VSIX where the pawlette plugin looks for it.

        The plugin runs on every theme apply, long after the installer has
        finished, so the bundle has to live in a stable data directory rather
        than next to this checkout.
        """
        vsix = self._latest_vsix()
        if vsix is None:
            logger.warning("No meowrch-theme VSIX found in misc/")
            return
        try:
            VSIX_DEST.mkdir(parents=True, exist_ok=True)
            destination = VSIX_DEST / vsix.name
            shutil.copy2(vsix, destination)
            logger.success(f"Published {vsix.name} to {VSIX_DEST}")
        except Exception:
            logger.error(
                "Error publishing the VS Code theme: {err}".format(
                    err=traceback.format_exc()
                )
            )

    def _install_theme_extension(self) -> None:
        error_msg = "Error installing the VS Code theme extension: {err}"
        vsix = self._latest_vsix()
        if vsix is None:
            logger.warning("No meowrch-theme VSIX found in misc/, skipping extension")
            return

        for cli in EDITOR_CLIS:
            if shutil.which(cli) is None:
                continue
            try:
                subprocess.run(
                    [cli, "--install-extension", str(vsix), "--force"],
                    check=True,
                    capture_output=True,
                    text=True,
                )
                logger.success(f"Installed the theme into {cli} from {vsix.name}")
            except subprocess.CalledProcessError as e:
                logger.error(error_msg.format(err=e.stderr or e.stdout))
            except Exception:
                logger.error(error_msg.format(err=traceback.format_exc()))
