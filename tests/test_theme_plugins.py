"""pawlette app-theme plugins: obsidian, zed, keepassxc, steam, konsole,
gtk, vscode.

Every plugin is a standalone script that reads the palette from ``PAWLETTE_*``
env vars, so the tests run them through subprocess against a throwaway HOME
tree. Nothing here requires the real applications to be installed: the tests
only assert the generated files and the config edits.
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PLUGINS = (
    Path(__file__).resolve().parents[1]
    / 'home/.local/share/pawlette/plugins'
)

PALETTE = {
    'PAWLETTE_COLOR_BG': '#1e1e2e',
    'PAWLETTE_COLOR_BG_ALT': '#181825',
    'PAWLETTE_COLOR_SURFACE': '#313244',
    'PAWLETTE_COLOR_SURFACE_ALT': '#45475a',
    'PAWLETTE_COLOR_TEXT': '#cdd6f4',
    'PAWLETTE_COLOR_TEXT_MUTED': '#a6adc8',
    'PAWLETTE_COLOR_TEXT_SUBTLE': '#7f849c',
    'PAWLETTE_COLOR_PRIMARY': '#cba6f7',
    'PAWLETTE_COLOR_SECONDARY': '#89b4fa',
    'PAWLETTE_COLOR_BORDER_ACTIVE': '#cba6f7',
    'PAWLETTE_COLOR_BORDER_INACTIVE': '#313244',
    'PAWLETTE_COLOR_CURSOR': '#f5e0dc',
    'PAWLETTE_COLOR_SELECTION_BG': '#585b70',
    'PAWLETTE_ANSI_COLOR0': '#45475a',
    'PAWLETTE_ANSI_COLOR1': '#f38ba8',
    'PAWLETTE_ANSI_COLOR2': '#a6e3a1',
    'PAWLETTE_ANSI_COLOR3': '#f9e2af',
    'PAWLETTE_ANSI_COLOR4': '#89b4fa',
    'PAWLETTE_ANSI_COLOR5': '#f5c2e7',
    'PAWLETTE_ANSI_COLOR6': '#94e2d5',
    'PAWLETTE_ANSI_COLOR7': '#bac2de',
    'PAWLETTE_ANSI_COLOR8': '#585b70',
    'PAWLETTE_ANSI_COLOR9': '#f38ba8',
    'PAWLETTE_ANSI_COLOR10': '#a6e3a1',
    'PAWLETTE_ANSI_COLOR11': '#f9e2af',
    'PAWLETTE_ANSI_COLOR12': '#89b4fa',
    'PAWLETTE_ANSI_COLOR13': '#f5c2e7',
    'PAWLETTE_ANSI_COLOR14': '#94e2d5',
    'PAWLETTE_ANSI_COLOR15': '#a6adc8',
}


class PluginTestCase(unittest.TestCase):
    """Sandbox with HOME/XDG pointing into a temporary directory."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='meowrch theme ')
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.home = self.root / 'home'
        self.home.mkdir()
        self.config = self.home / '.config'
        self.config.mkdir()

        self.env = {
            'HOME': str(self.home),
            'XDG_CONFIG_HOME': str(self.config),
            'XDG_DATA_HOME': str(self.home / '.local/share'),
            'XDG_STATE_HOME': str(self.home / '.local/state'),
            'PATH': os.environ.get('PATH', '/usr/bin:/bin'),
            **PALETTE,
        }

    def run_plugin(self, name, **overrides):
        env = {**self.env, **overrides}
        return subprocess.run(
            [sys.executable, str(PLUGINS / f'{name}.py')],
            env=env,
            capture_output=True,
            text=True,
        )

    def apply_all(self):
        for name in ('obsidian', 'zed', 'keepassxc', 'steam', 'konsole', 'vscode'):
            result = self.run_plugin(name)
            self.assertEqual(result.returncode, 0, f'{name}: {result.stderr}')


class ObsidianTest(PluginTestCase):
    def setUp(self):
        super().setUp()
        self.vault = self.root / 'vault'
        (self.vault / '.obsidian').mkdir(parents=True)
        (self.config / 'obsidian').mkdir()
        (self.config / 'obsidian/obsidian.json').write_text(
            json.dumps({'vaults': {'v1': {'path': str(self.vault)}}})
        )

    def test_writes_and_enables_snippet_last(self):
        appearance = self.vault / '.obsidian/appearance.json'
        appearance.write_text(
            json.dumps({'enabledCssSnippets': ['minflair', 'Other']})
        )

        result = self.run_plugin('obsidian')
        self.assertEqual(result.returncode, 0, result.stderr)

        css = (self.vault / '.obsidian/snippets/pawlette.css').read_text()
        self.assertIn('--interactive-accent: #cba6f7;', css)
        self.assertIn('--background-primary: #1e1e2e;', css)

        enabled = json.loads(appearance.read_text())['enabledCssSnippets']
        self.assertEqual(enabled, ['minflair', 'Other', 'pawlette'])

    def test_is_idempotent(self):
        self.assertEqual(self.run_plugin('obsidian').returncode, 0)
        css_path = self.vault / '.obsidian/snippets/pawlette.css'
        first = css_path.read_text()
        appearance = self.vault / '.obsidian/appearance.json'
        first_appearance = appearance.read_text()

        self.assertEqual(self.run_plugin('obsidian').returncode, 0)

        self.assertEqual(css_path.read_text(), first)
        self.assertEqual(appearance.read_text(), first_appearance)
        self.assertEqual(
            json.loads(appearance.read_text())['enabledCssSnippets'],
            ['pawlette'],
        )

    def test_skips_without_palette(self):
        result = self.run_plugin('obsidian', PAWLETTE_COLOR_BG='')
        self.assertEqual(result.returncode, 0)
        self.assertFalse(
            (self.vault / '.obsidian/snippets/pawlette.css').exists()
        )


class ZedTest(PluginTestCase):
    def test_generates_full_theme(self):
        zed = self.config / 'zed'
        zed.mkdir()
        (zed / 'settings.json').write_text(
            '// keep me\n{\n  // colour\n  "broad": 1,\n  "theme": "One Dark",\n'
            '  /* tail */ "buffer_font_size": 14,\n}\n'
        )

        result = self.run_plugin('zed')
        self.assertEqual(result.returncode, 0, result.stderr)

        theme = json.loads((zed / 'themes/meowrch.json').read_text())
        self.assertEqual(theme['name'], 'Meowrch')
        self.assertEqual(theme['themes'][0]['name'], 'Meowrch')
        self.assertEqual(theme['themes'][0]['appearance'], 'dark')
        style = theme['themes'][0]['style']
        self.assertEqual(style['background'], '#1e1e2e')
        self.assertEqual(style['terminal.ansi.red'], '#f38ba8')
        self.assertGreaterEqual(len(style['syntax']), 90)
        self.assertEqual(len(style['accents']), 7)
        self.assertEqual(
            [k for k, v in style.items() if isinstance(v, str) and v.startswith('$')],
            [],
        )

        settings = (zed / 'settings.json').read_text()
        self.assertIn('// keep me', settings)
        self.assertIn('/* tail */', settings)
        self.assertIn('"theme": "Meowrch"', settings)
        self.assertNotIn('"One Dark"', settings)

    def test_inserts_theme_into_empty_settings(self):
        zed = self.config / 'zed'
        zed.mkdir()
        (zed / 'settings.json').write_text('{\n  "buffer_font_size": 14\n}\n')

        self.assertEqual(self.run_plugin('zed').returncode, 0)

        settings = (zed / 'settings.json').read_text()
        self.assertIn('"theme": "Meowrch"', settings)
        self.assertIn('"buffer_font_size": 14', settings)

    def test_creates_settings_when_missing(self):
        self.assertEqual(self.run_plugin('zed').returncode, 0)
        settings = self.config / 'zed/settings.json'
        self.assertTrue(settings.is_file())
        self.assertEqual(json.loads(settings.read_text())['theme'], 'Meowrch')

    def test_light_palette_switches_appearance(self):
        result = self.run_plugin(
            'zed',
            PAWLETTE_COLOR_BG='#eff1f5',
            PAWLETTE_COLOR_TEXT='#4c4f69',
        )
        self.assertEqual(result.returncode, 0)
        theme = json.loads((self.config / 'zed/themes/meowrch.json').read_text())
        self.assertEqual(theme['themes'][0]['appearance'], 'light')


class KeePassXCTest(PluginTestCase):
    def test_sets_classic_theme_and_keeps_other_keys(self):
        ini = self.config / 'keepassxc/keepassxc.ini'
        ini.parent.mkdir(parents=True)
        ini.write_text(
            '[General]\nConfigVersion=2\n\n'
            '[GUI]\nTrayIconAppearance=monochrome-light\n'
        )

        result = self.run_plugin('keepassxc')
        self.assertEqual(result.returncode, 0, result.stderr)

        text = ini.read_text()
        self.assertIn('ApplicationTheme=classic', text)
        self.assertIn('TrayIconAppearance=monochrome-light', text)
        self.assertEqual(text.count('[GUI]'), 1)

        self.assertEqual(self.run_plugin('keepassxc').returncode, 0)
        self.assertEqual(ini.read_text(), text)

    def test_creates_ini_when_missing(self):
        self.assertEqual(self.run_plugin('keepassxc').returncode, 0)
        text = (self.config / 'keepassxc/keepassxc.ini').read_text()
        self.assertIn('[GUI]', text)
        self.assertIn('ApplicationTheme=classic', text)


class SteamTest(PluginTestCase):
    def setUp(self):
        super().setUp()
        self.steam = self.home / '.steam/steam'
        self.steam.mkdir(parents=True)

    def test_skips_without_millennium(self):
        result = self.run_plugin('steam')
        self.assertEqual(result.returncode, 0)
        self.assertFalse((self.steam / 'millennium').exists())

    def test_writes_theme_and_activates_with_millennium(self):
        (self.steam / 'millennium').mkdir()
        millennium_config = self.config / 'millennium/config.json'
        millennium_config.parent.mkdir()
        millennium_config.write_text(
            json.dumps({'themes': {'activeTheme': 'default'}})
        )

        result = self.run_plugin('steam')
        self.assertEqual(result.returncode, 0, result.stderr)

        theme_dir = self.steam / 'millennium/themes/pawlette'
        skin = json.loads((theme_dir / 'skin.json').read_text())
        self.assertTrue(skin['UseDefaultPatches'])
        self.assertEqual(skin['RootColors'], 'colors.css')
        self.assertIn('--color-accent-4: #cba6f7', (theme_dir / 'colors.css').read_text())
        for name in (
            'libraryroot.custom.css',
            'bigpicture.custom.css',
            'friends.custom.css',
        ):
            self.assertTrue((theme_dir / name).is_file(), name)

        self.assertEqual(
            json.loads(millennium_config.read_text())['themes']['activeTheme'],
            'pawlette',
        )

    def test_does_not_create_millennium_config(self):
        (self.steam / 'millennium').mkdir()
        self.assertEqual(self.run_plugin('steam').returncode, 0)
        self.assertFalse((self.config / 'millennium/config.json').exists())


class KonsoleTest(PluginTestCase):
    def test_writes_scheme_profile_and_default(self):
        result = self.run_plugin('konsole')
        self.assertEqual(result.returncode, 0, result.stderr)

        scheme = self.home / '.local/share/konsole/Meowrch.colorscheme'
        self.assertTrue(scheme.is_file())
        text = scheme.read_text()
        self.assertIn('[Background]\nColor=#1e1e2e', text)
        self.assertIn('[Foreground]\nColor=#cdd6f4', text)
        self.assertIn('[Color15]', text)
        self.assertIn('[Color7Intense]', text)
        self.assertIn('Color=#cba6f7', text)  # Color6 = magenta

        profile = self.home / '.local/share/konsole/Meowrch.profile'
        self.assertIn('ColorScheme=Meowrch', profile.read_text())

        rc = self.config / 'konsolerc'
        self.assertIn('DefaultProfile=Meowrch.profile', rc.read_text())

    def test_preserves_other_konsolerc_keys(self):
        rc = self.config / 'konsolerc'
        rc.write_text(
            '[Desktop Entry]\n'
            'DefaultProfile=Other.profile\n'
            'Name=Konsole\n'
            '\n'
            '[MainWindow]\n'
            'MenuBar=Disabled\n'
        )
        self.assertEqual(self.run_plugin('konsole').returncode, 0)
        text = rc.read_text()
        self.assertIn('DefaultProfile=Meowrch.profile', text)
        self.assertNotIn('Other.profile', text)
        self.assertIn('MenuBar=Disabled', text)
        self.assertIn('Name=Konsole', text)

    def test_can_leave_default_profile_alone(self):
        result = self.run_plugin('konsole', PAWLETTE_PLUGIN_SET_DEFAULT='false')
        self.assertEqual(result.returncode, 0)
        self.assertFalse((self.config / 'konsolerc').exists())


class VSCodeTest(PluginTestCase):
    def _vsix_dir(self) -> Path:
        target = self.home / '.local/share/meowrch/vscode'
        target.mkdir(parents=True)
        return target

    def _stub_editors(self, clis: tuple[str, ...]) -> tuple[Path, Path]:
        """Fake editor CLIs and the log they append to.

        The log path must not contain spaces: the stub is /bin/sh and the
        temporary HOME does.
        """
        bin_dir = self.root / 'bin'
        bin_dir.mkdir()
        log = Path(tempfile.mkdtemp(prefix='vscode-log-')) / 'installs.log'
        self.addCleanup(lambda: __import__('shutil').rmtree(log.parent, ignore_errors=True))
        for cli in clis or ('code',):
            script = bin_dir / cli
            script.write_text(
                '#!/bin/sh\n'
                f'echo "{cli} $@" >> "'
                f'{log}"\n'
            )
            script.chmod(0o755)
        return bin_dir, log

    def test_installs_into_every_editor_found_on_path(self):
        self._vsix_dir().joinpath('meowrch-theme-1.2.0.vsix').write_bytes(b'vsix')
        bin_dir, log = self._stub_editors(('code', 'cursor'))

        result = self.run_plugin(
            'vscode', PATH=f"{bin_dir}:{os.environ.get('PATH', '')}"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

        calls = log.read_text()
        self.assertIn('code --install-extension', calls)
        self.assertIn('cursor --install-extension', calls)
        self.assertIn('meowrch-theme-1.2.0.vsix', calls)

    def test_skips_when_extension_is_current(self):
        self._vsix_dir().joinpath('meowrch-theme-1.2.0.vsix').write_bytes(b'vsix')
        ext = self.home / '.vscode/extensions/dimflix-official.meowrch-theme-1.2.0'
        ext.mkdir(parents=True)

        bin_dir, log = self._stub_editors(('code',))

        result = self.run_plugin(
            'vscode', PATH=f"{bin_dir}:{os.environ.get('PATH', '')}"
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(log.exists())

    def test_upgrades_older_install(self):
        self._vsix_dir().joinpath('meowrch-theme-1.2.0.vsix').write_bytes(b'vsix')
        ext = self.home / '.vscode/extensions/dimflix-official.meowrch-theme-1.1.1'
        ext.mkdir(parents=True)

        bin_dir, log = self._stub_editors(('code',))

        result = self.run_plugin(
            'vscode', PATH=f"{bin_dir}:{os.environ.get('PATH', '')}"
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('--install-extension', log.read_text())

    def test_reports_missing_without_installing(self):
        self._vsix_dir().joinpath('meowrch-theme-1.2.0.vsix').write_bytes(b'vsix')
        bin_dir, _ = self._stub_editors(())

        result = self.run_plugin(
            'vscode',
            PATH=f"{bin_dir}:{os.environ.get('PATH', '')}",
            PAWLETTE_PLUGIN_INSTALL='false',
        )
        self.assertEqual(result.returncode, 0)
        self.assertIn('install disabled', result.stderr + result.stdout)


class FullApplyTest(PluginTestCase):
    def test_all_plugins_coexist(self):
        (self.config / 'obsidian').mkdir()
        vault = self.root / 'vault'
        (vault / '.obsidian').mkdir(parents=True)
        (self.config / 'obsidian/obsidian.json').write_text(
            json.dumps({'vaults': {'v1': {'path': str(vault)}}})
        )
        (self.home / '.steam/steam/millennium').mkdir(parents=True)

        self.apply_all()

        self.assertTrue((vault / '.obsidian/snippets/pawlette.css').is_file())
        self.assertTrue((self.config / 'zed/themes/meowrch.json').is_file())
        self.assertTrue((self.config / 'keepassxc/keepassxc.ini').is_file())
        self.assertTrue(
            (self.home / '.local/share/konsole/Meowrch.colorscheme').is_file()
        )
        self.assertTrue((self.config / 'konsolerc').is_file())
        self.assertTrue(
            (self.home / '.steam/steam/millennium/themes/pawlette/skin.json').is_file()
        )

    def test_plugins_do_not_touch_browsers(self):
        """Firefox and Zen are deliberately left alone."""
        firefox = self.home / '.mozilla/firefox/abc.default-release'
        firefox.mkdir(parents=True)
        (firefox / 'prefs.js').write_text('')
        zen = self.config / 'zen/abc.Default (release)'
        zen.mkdir(parents=True)
        (self.config / 'zen/profiles.ini').write_text(
            '[Profile0]\nPath=abc.Default (release)\n'
        )

        self.apply_all()

        self.assertFalse((firefox / 'chrome/pawlette-theme.css').exists())
        self.assertFalse((firefox / 'user.js').exists())
        self.assertFalse((zen / 'chrome/pawlette-theme.css').exists())
        self.assertFalse((zen / 'user.js').exists())


if __name__ == '__main__':
    unittest.main()
