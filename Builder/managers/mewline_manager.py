import os
import subprocess
import tempfile
from pathlib import Path


class MewlineManager:
    REPOSITORY = "https://github.com/meowrch/mewline-qs.git"
    REVISION = "63e33ba72d00b4c8d6e267916c51c25715e3a604"

    @staticmethod
    def _run(*args: str, timeout: int) -> str:
        result = subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=timeout)
        if result.returncode != 0:
            raise RuntimeError(result.stderr.strip() or f"{args[0]} exited with status {result.returncode}")
        return result.stdout.strip()

    @staticmethod
    def _has_integration(shell: Path) -> bool:
        integration = shell.parent / "hyprland"
        return (
            os.access(shell / "shell.qml", os.R_OK)
            and os.access(integration / "desktop-mode.lua", os.R_OK)
            and os.access(integration / "mewline-hyprbars", os.X_OK)
        )

    @classmethod
    def _build(cls, shell: Path) -> str:
        return cls._run("python3", "-I", str(shell.parent / "hyprland/mewline-hyprbars"), "build", timeout=900)

    @classmethod
    def build_hyprbars(cls) -> str:
        resolver = Path.home() / ".local/bin/mewline-qs-dir.sh"
        shell = Path(cls._run("sh", str(resolver), timeout=10))
        if cls._has_integration(shell):
            return cls._build(shell)
        if os.environ.get("MEWLINE_QS_DIR"):
            raise RuntimeError(f"MEWLINE_QS_DIR points to {shell}, which lacks the Hyprland integration")

        data_home = Path(os.environ.get("XDG_DATA_HOME", ""))
        if not data_home.is_absolute():
            data_home = Path.home() / ".local/share"
        checkout = data_home / "meowrch/mewline-qs"
        if checkout.exists() or checkout.is_symlink():
            raise RuntimeError(f"Cannot stage Mewline QS: {checkout} exists without a usable integration")
        checkout.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".mewline-", dir=checkout.parent) as temporary:
            source = Path(temporary) / "source"
            source.mkdir()
            cls._run("git", "-C", str(source), "init", "--quiet", timeout=15)
            cls._run("git", "-C", str(source), "fetch", "--quiet", "--depth=1", cls.REPOSITORY, cls.REVISION, timeout=120)
            cls._run("git", "-C", str(source), "checkout", "--quiet", "--detach", "FETCH_HEAD", timeout=60)
            if cls._run("git", "-C", str(source), "rev-parse", "HEAD", timeout=15) != cls.REVISION:
                raise RuntimeError("Unexpected Mewline QS checkout revision")
            shell = source / "config/quickshell"
            if not cls._has_integration(shell):
                raise RuntimeError("Pinned Mewline QS checkout is missing its Hyprland integration")
            artifact = cls._build(shell)
            if checkout.exists() or checkout.is_symlink():
                raise RuntimeError(f"Cannot stage Mewline QS: {checkout} already exists")
            source.rename(checkout)
        return artifact
