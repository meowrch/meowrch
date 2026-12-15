import os
import shutil
import subprocess
import traceback
from pathlib import Path

import inquirer
from loguru import logger
from managers.apps_manager import AppsManager
from managers.chaotic_aur_manager import ChaoticAurManager
from managers.gpu_drivers_manager import GpuDriversManager
from managers.filesystem_manager import FileSystemManager
from managers.mewline_manager import MewlineManager
from managers.package_manager import PackageManager
from managers.post_install_manager import PostInstallation
from packages import BASE, CUSTOM
from question import Question
from utils import components_state
from utils.config_backup import ConfigBackup
from utils.schemes import BuildOptions, NotInstalledPackages, TerminalShell

class Builder:
    not_installed_packages = NotInstalledPackages()

    def run(self) -> None:
        logger.success(
            "The program has been launched successfully. We are starting the survey."
        )
        self.build_options: BuildOptions = Question.get_answers()
        logger.info(f"User Responses to Questions: {self.build_options}")

        # Убираем пакеты в зависимости от выбора пользователя
        if self.build_options.terminal_shell != TerminalShell.ZSH:
            BASE.pacman.common.remove("zsh")
            BASE.pacman.common.remove("zsh-syntax-highlighting")
            BASE.pacman.common.remove("zsh-autosuggestions")
            BASE.pacman.common.remove("zsh-history-substring-search")

        if self.build_options.terminal_shell != TerminalShell.FISH:
            BASE.pacman.common.remove("fish")

        if not self.build_options.install_grub:
            BASE.aur.common.remove("update-grub")

        if not self.build_options.install_plymouth:
            BASE.pacman.common.remove("plymouth")

        if not self.build_options.install_sddm:
            BASE.pacman.common.remove("sddm")
        
        # If dracut is already installed on the system, avoid installing mkinitcpio
        if PackageManager.check_package_installed("dracut"):
            if "mkinitcpio" in BASE.pacman.common:
                BASE.pacman.common.remove("mkinitcpio")
                logger.info("Detected dracut; skipping mkinitcpio installation.")

        # Проверка существующей установки
        if self._check_existing_installation():
            logger.warning("Meowrch is already installed for this user!")
            if not inquirer.confirm(
                "Continue anyway? This will update the installation."
            ):
                return

        # Создаём временный маркер начала установки
        self._create_installation_marker()

        try:
            if self.build_options.make_backup:
                logger.info(
                    "The process of creating a backup of configurations is started!"
                )
                FileSystemManager.make_backup()
                logger.warning(
                    "A backup of all your configuration files is located "
                    'in the root of the meowrch at the path "./backup/"'
                )
                logger.warning("Check the backup before you start the installation")
                input("Press Enter to continue with the installation: ")

            FileSystemManager.create_default_folders()
            FileSystemManager.copy_dotfiles()

            # Backup all critical system configs before any modifications
            ConfigBackup.backup_all()

            # Включаем multilib и обновляем базу данных
            PackageManager.update_pacman_conf(enable_multilib=True)
            PackageManager.update_database()

            # Установка Chaotic AUR
            if self.build_options.use_chaotic_aur:
                logger.info("Setting up Chaotic AUR...")
                ChaoticAurManager.install()

            PackageManager.install_aur_helper(self.build_options.aur_helper)

            self.packages_installation()
            if self.build_options.install_hyprland:
                self._build_hyprbars()

            # Установка GPU-драйверов (NVIDIA/Intel/AMD)
            GpuDriversManager().install(self.build_options)

            if self.build_options.install_grub:
                AppsManager.configure_grub()

            if self.build_options.install_sddm:
                AppsManager.configure_sddm()

            if self.build_options.install_plymouth:
                AppsManager.configure_plymouth(
                    allow_grub_config=self.build_options.install_grub
                )

            AppsManager.configure_firefox(
                darkreader=self.build_options.ff_darkreader,
                ublock=self.build_options.ff_ublock,
                twp=self.build_options.ff_twp,
                unpaywall=self.build_options.ff_unpaywall,
                vot=self.build_options.ff_vot,
            )
            AppsManager.configure_code()


            self.daemons_setting()
            PostInstallation.apply(self.build_options)
            self.apply_default_theme()
            self.write_mewline_config()
            self.record_components()

            self._remove_installation_marker()

            logger.warning(
                "The script was unable to automatically install these packages."
                "Try installing them manually."
            )
            logger.warning("Pacman: " + ", ".join(self.not_installed_packages.pacman))
            logger.warning("Aur: " + ", ".join(self.not_installed_packages.aur))
            logger.success(
                "Meowrch has been successfully installed! Restart your PC to apply the changes."
            )
        except BaseException:
            logger.error(f"Installation failed: {traceback.format_exc()}")
            self._cleanup_failed_installation()
            raise


    @staticmethod
    def apply_default_theme() -> None:
        pawlette = shutil.which("pawlette")
        if not pawlette:
            logger.warning("Pawlette is not installed; theme templates were not rendered.")
            return

        state_home = Path(os.environ.get("XDG_STATE_HOME", ""))
        if not state_home.is_absolute():
            state_home = Path.home() / ".local/state"
        palette = state_home / "pawlette/active_palette.json"
        args = ["render"] if palette.is_file() else ["apply", "theme", "catppuccin-mocha"]
        try:
            subprocess.run([pawlette, *args, "--skip-plugins"], check=True, timeout=180)
        except (OSError, subprocess.SubprocessError) as error:
            logger.warning(f"Could not render Pawlette templates: {error}")

    def write_mewline_config(self) -> None:
        """Record the AUR helper for the Mewline bar.

        The bar's package manager reads ~/.config/mewline/aur-helper to know
        whether to call yay or paru. Without the file it assumes yay, so a user
        who picked paru would see the bar's package actions fail.
        """
        helper = getattr(self.build_options.aur_helper, "value", None)
        if not helper:
            return
        # "yay-bin" is the yay package variant; the binary is still `yay`.
        helper = {"yay-bin": "yay"}.get(helper, helper)

        target = Path.home() / ".config" / "mewline" / "aur-helper"
        try:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(helper + "\n", encoding="utf-8")
            logger.success(f"Mewline AUR helper recorded: {helper}")
        except OSError as error:
            logger.warning(f"Could not write {target}: {error}")

    def packages_installation(self) -> None:
        logger.info("Starting the package installation process")
        pacman, aur = self._collect_selected_packages()

        # Устанавливаем pacman пакеты
        self.not_installed_packages.pacman.extend(
            PackageManager.install_packages(pacman)
        )

        # Устанавливаем aur пакеты
        self.not_installed_packages.aur.extend(
            PackageManager.install_packages(aur, aur=self.build_options.aur_helper)
        )

        logger.success("The installation process of all packages is complete!")

    def record_components(self) -> None:
        """Persist which window managers this install provides.

        `meowrch wm` reads this file instead of guessing from pacman, so it can
        tell a component the user chose from a package pulled in as a
        dependency.
        """
        try:
            manifest = Path(__file__).resolve().parent.parent / "misc" / "components.json"
            published = components_state.publish_system_manifest(manifest)
            logger.success(f"Component manifest installed at {published}")

            state = components_state.initial_state(
                install_bspwm=self.build_options.install_bspwm,
                install_hyprland=self.build_options.install_hyprland,
                install_niri=self.build_options.install_niri,
            )
            components_state.write_user_state(state)
            chosen = ", ".join(sorted(state["wm"])) or "none"
            logger.success(f"Recorded window managers: {chosen}")
        except (OSError, subprocess.CalledProcessError) as error:
            # A missing state file only costs `meowrch wm` its ability to tell
            # chosen components apart; the installation itself is complete.
            logger.warning(f"Could not record installed components: {error}")

    def _build_hyprbars(self) -> None:
        logger.info("Building Hyprbars for the Hyprland session...")
        try:
            artifact = MewlineManager.build_hyprbars()
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            logger.warning(
                "Hyprbars build failed; Hyprland still works without Desktop Mode. "
                f"Retry later with 'meowrch-hyprbars build': {error}"
            )
        else:
            logger.success(f"Hyprbars staged at {artifact} (not loaded)")

    def _collect_selected_packages(self):
        pacman: list[str] = []
        aur: list[str] = []

        pacman.extend(BASE.pacman.common)
        aur.extend(BASE.aur.common)

        for category in CUSTOM.keys():
            for package, info in CUSTOM[category].items():
                if not info.selected:
                    continue
                if info.aur:
                    aur.append(package)
                else:
                    pacman.append(package)

        for wm in ["bspwm", "hyprland", "niri"]:
            if getattr(self.build_options, f"install_{wm}"):
                pacman.extend(getattr(BASE.pacman, f"{wm}_packages"))
                aur.extend(getattr(BASE.aur, f"{wm}_packages"))

        # Deduplicate while preserving order
        pacman = list(dict.fromkeys(pacman))
        aur = list(dict.fromkeys(aur))
        return pacman, aur

    def daemons_setting(self) -> None:
        logger.info("The daemons are starting to run...")

        daemons = {
            "enable": ["NetworkManager", "bluetooth.service"],
            "start": ["bluetooth.service"],
        }

        if self.build_options.install_sddm:
            daemons["enable"].append("sddm.service")

        user_daemons = {
            "enable": ["battery-monitor.timer", "betterlockscreen-watch.path"],
            "start": ["battery-monitor.timer", "betterlockscreen-watch.path"],
        }

        error_msg = 'Daemon "{name}" {action} error: {err}'

        for action, dmns in daemons.items():
            for d in dmns:
                try:
                    subprocess.run(["sudo", "systemctl", action, d], check=True)
                except subprocess.CalledProcessError as e:
                    logger.error(error_msg.format(action=action, name=d, err=e.stderr))
                except Exception:
                    logger.error(
                        error_msg.format(
                            action=action, name=d, err=traceback.format_exc()
                        )
                    )

        for action, dmns in user_daemons.items():
            for d in dmns:
                try:
                    subprocess.run(["systemctl", "--user", action, d], check=True)
                except subprocess.CalledProcessError as e:
                    logger.error(error_msg.format(action=action, name=d, err=e.stderr))
                except Exception:
                    logger.error(
                        error_msg.format(
                            action=action, name=d, err=traceback.format_exc()
                        )
                    )

        logger.success("The setting of the daemons is complete!")

    def _remove_installation_marker(self) -> None:
        base_dir = Path(f"/usr/local/share/meowrch/users/{os.getenv('USER')}")
        subprocess.run(["sudo", "rm", "-f", str(base_dir / ".installing")], check=False)

    def _check_existing_installation(self) -> bool:
        version_file = Path(
            f"/usr/local/share/meowrch/users/{os.getenv('USER')}/version"
        )
        return version_file.exists()

    def _create_installation_marker(self) -> None:
        base_dir = Path(f"/usr/local/share/meowrch/users/{os.getenv('USER')}")
        subprocess.run(["sudo", "mkdir", "-p", str(base_dir)], check=True)

        # Временный файл для отслеживания процесса
        subprocess.run(
            ["sudo", "tee", str(base_dir / ".installing")],
            input=b"installation_in_progress",
            stdout=subprocess.DEVNULL,
            check=True,
        )

    def _cleanup_failed_installation(self) -> None:
        base_dir = Path(f"/usr/local/share/meowrch/users/{os.getenv('USER')}")

        # Удаляем временный маркер
        subprocess.run(["sudo", "rm", "-f", str(base_dir / ".installing")], check=False)

        logger.warning("Installation markers cleaned up due to failure")


if __name__ == "__main__":
    logger.add(
        sink="build_debug.log",
        format="{time} | {level} | {message}",
        level="DEBUG",
        encoding="utf-8",
    )

    builder = Builder()
    builder.run()
