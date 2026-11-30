"""Meowrch Desktop Mode discovery without a compositor or an installed plugin."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


HOME_FILES = Path(__file__).resolve().parents[1] / 'home'
ADAPTER = HOME_FILES / '.local/bin/meowrch-hyprbars'
RESOLVER = HOME_FILES / '.local/bin/mewline-qs-dir.sh'
LOADER = HOME_FILES / '.config/hypr/default/desktop-mode.lua'


class DesktopModeAdapters(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='mewline checkout ')
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.home = root / 'home'
        resolver = self.home / '.local/bin/mewline-qs-dir.sh'
        resolver.parent.mkdir(parents=True)
        shutil.copyfile(RESOLVER, resolver)
        qs = root / 'config/quickshell'
        qs.mkdir(parents=True)
        self.integration = qs.parent / 'hyprland'
        self.env = {'PATH': os.defpath, 'HOME': str(self.home), 'MEWLINE_QS_DIR': str(qs) + '/'}

    def invoke(self, *args, **kwargs):
        return subprocess.run(args, env=self.env, capture_output=True, text=True, **kwargs)

    def test_helper_delegates_arguments_and_exit_status(self):
        self.integration.mkdir()
        (self.integration / 'desktop-mode.lua').touch()
        helper = self.integration / 'mewline-hyprbars'
        helper.write_text('#!/bin/sh\nprintf "<%s>\\n" "$@"\nexit 7\n')
        helper.chmod(0o755)
        result = self.invoke('sh', ADAPTER, 'load', '--if-present')
        self.assertEqual(result.stdout, '<load>\n<--if-present>\n')
        self.assertEqual(result.returncode, 7)  # Do not hide a canonical load/ABI failure.

    def test_missing_integration(self):
        startup = self.invoke('sh', ADAPTER, 'load', '--if-present')
        self.assertEqual((startup.returncode, startup.stdout, startup.stderr), (0, '', ''))
        for action in ('build', 'load'):
            explicit = self.invoke('sh', ADAPTER, action)
            self.assertNotEqual(explicit.returncode, 0)
            self.assertIn('MEWLINE_QS_DIR', explicit.stderr)
            self.assertIn('mewline-qs', explicit.stderr)

    @unittest.skipUnless(shutil.which('lua'), 'requires lua')
    def test_lua_discovery(self):
        probe = 'local result = dofile(arg[1]); print(MewlineDesktop, result)'
        missing = self.invoke('lua', '-', LOADER, input=probe, check=True)
        self.assertEqual(missing.stdout, 'nil\tnil\n')
        self.integration.mkdir()
        (self.integration / 'desktop-mode.lua').write_text('MewlineDesktop = "checkout"; return 42')
        found = self.invoke('lua', '-', LOADER, input=probe, check=True)
        self.assertEqual(found.stdout, 'checkout\t42\n')


if __name__ == '__main__':
    unittest.main()
