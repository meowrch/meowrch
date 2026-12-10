import os
import re
import stat
import subprocess
import tempfile
import tomllib
import unittest
from pathlib import Path

HOME_FILES = Path(__file__).resolve().parents[1] / "home"
PAWLETTE = HOME_FILES / ".local/share/pawlette"
PLUGIN = PAWLETTE / "plugins/polybar-colors.py"
TEMPLATE = HOME_FILES / ".config/polybar/config.ini.pawlette"
ROLES = (
    "accent-metrics", "accent-utility", "accent-audio", "status-success",
    "status-warning", "status-error", "status-info",
)
# Reference values from GTK 3's lookup of the rendered Waybar CSS colors.
GTK_COLORS = {
    "mocha": ("#a0acf0", "#a4cdb7", "#b7a3ea", "#83ae9c", "#b0a38d", "#c4979d", "#89a0d7"),
    "latte": ("#4451a0", "#435f4d", "#593d90", "#3c644f", "#695941", "#7d4d50", "#42568b"),
}


def render(theme):
    palette = tomllib.loads((PAWLETTE / f"themes/catppuccin-{theme}/colors.toml").read_text())["colors"]
    return re.sub(r"\{\{([a-z0-9_]+)\}\}", lambda m: palette[m[1]], TEMPLATE.read_text())


class PolybarColorsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="meowrch polybar ")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.config = self.root / "xdg/polybar/config.ini"
        self.env = {
            "HOME": str(self.root / "home"),
            "XDG_CONFIG_HOME": str(self.config.parents[1]),
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "PAWLETTE_COLOR_TEXT": "#ff0000",  # Only the rendered config is authoritative.
        }

    def run_plugin(self, *args):
        result = subprocess.run([PLUGIN, *args], env=self.env, capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_gtk_roles_and_exec_defaults(self):
        self.config.parent.mkdir(parents=True)
        for theme, expected_values in GTK_COLORS.items():
            with self.subTest(theme=theme):
                rendered = render(theme)
                self.assertNotIn("{{", rendered)
                # Check exact preservation, including comments and non-output HEX elsewhere.
                rendered = rendered.replace("[bar/top]\n", "[bar/top]\n; ${MEOWRCH_PB_ACCENT_AUDIO:-#112233}\n")
                rendered = rendered.replace("status-warning = ", "status-warning\t= \t")
                self.config.write_bytes(rendered.rstrip("\n").replace("\n", "\r\n").encode())
                self.config.chmod(0o640)
                original = self.config.read_bytes()
                inode = self.config.stat().st_ino
                self.run_plugin()
                updated = self.config.read_bytes()
                self.assertNotEqual(inode, self.config.stat().st_ino)
                self.assertEqual(stat.S_IMODE(self.config.stat().st_mode), 0o640)
                expected = dict(zip(ROLES, expected_values))
                header, modules = original.split(b"[bar/top]", 1)
                for role, color in expected.items():
                    header, count = re.subn(rb"(?m)^(" + role.encode() + rb"[ \t]*=[ \t]*)#[0-9a-f]{6}", rb"\g<1>" + color.encode(), header)
                    self.assertEqual(count, 1)
                    marker = b"${MEOWRCH_PB_" + role.upper().replace("-", "_").encode() + b":-"
                    header, count = re.subn(re.escape(marker) + rb"#[0-9a-f]{6}\}", marker + color.encode() + b"}", header)
                    self.assertGreater(count, 0)
                self.assertEqual(updated, header + b"[bar/top]" + modules)
                current = self.config.stat()
                self.run_plugin()
                self.assertEqual(self.config.read_bytes(), updated)
                self.assertEqual((self.config.stat().st_ino, self.config.stat().st_mtime_ns),
                                 (current.st_ino, current.st_mtime_ns))
                self.assertEqual(list(self.config.parent.iterdir()), [self.config])

    def test_invalid_missing_and_unrendered_config_are_not_written(self):
        override = self.root / "override.ini"
        self.run_plugin(override)
        self.assertFalse(override.exists())
        current = render("mocha")
        for source in (
            TEMPLATE.read_text(),
            re.sub(r"(?m)^primary = .*\n", "", current),
            re.sub(r"(?m)^secondary = .*", "secondary = not-hex", current),
            re.sub(r"(?m)^status-error = .*", "status-error = not-hex", current),
            re.sub(r"(MEOWRCH_PB_STATUS_WARNING:-)#[a-f0-9]+", r"\1not-hex", current),
            current + "\n[colors]\ntext = #112233\n",
        ):
            with self.subTest(source=source[:25]):
                override.write_text(source)
                inode = override.stat().st_ino
                self.run_plugin(override)
                self.assertEqual(override.read_text(), source)
                self.assertEqual(override.stat().st_ino, inode)
        self.assertFalse(self.config.exists())

    def test_uses_home_config_when_xdg_is_empty(self):
        self.env["XDG_CONFIG_HOME"] = ""
        config = Path(self.env["HOME"]) / ".config/polybar/config.ini"
        config.parent.mkdir(parents=True)
        config.write_text(render("latte"))
        self.run_plugin()
        self.assertIn("accent-metrics = #4451a0\n", config.read_text())


if __name__ == "__main__":
    unittest.main()
