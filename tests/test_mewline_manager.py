import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / 'Builder'))
from managers.mewline_manager import MewlineManager

RESOLVER = REPO / 'home/.local/bin/mewline-qs-dir.sh'


class MewlineManagerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='mewline install ')
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.package = root / 'package'
        self.checkout = root / 'data/meowrch/mewline-qs'
        self.resolver = root / 'home/.local/bin/mewline-qs-dir.sh'
        self.resolver.parent.mkdir(parents=True)
        self.resolver.write_text(RESOLVER.read_text().replace(
            'package=/usr/share/mewline-qs', f'package="{self.package}"', 1
        ))
        environment = patch.dict(os.environ, {
            'HOME': str(root / 'home'), 'XDG_DATA_HOME': str(root / 'data'),
            'MEWLINE_QS_DIR': '',
        })
        environment.start()
        self.addCleanup(environment.stop)

    def create_integration(self, root):
        shell = root / 'quickshell'
        shell.mkdir(parents=True)
        (shell / 'shell.qml').touch()
        integration = root / 'hyprland'
        integration.mkdir()
        (integration / 'desktop-mode.lua').touch()
        helper = integration / 'mewline-hyprbars'
        helper.write_text('print("staged plugin")\n')
        helper.chmod(0o755)
        return shell

    def resolve(self):
        return Path(subprocess.check_output(['sh', str(self.resolver)], text=True).strip())

    def test_package_takes_priority_over_cached_checkout(self):
        self.create_integration(self.checkout / 'config')
        package_shell = self.create_integration(self.package)
        with patch.object(MewlineManager, '_build', return_value='package artifact') as build:
            self.assertEqual(MewlineManager.build_hyprbars(), 'package artifact')
        build.assert_called_once_with(package_shell)
        self.assertEqual(self.resolve(), package_shell)

    def test_explicit_override_does_not_fall_back(self):
        self.create_integration(self.package)
        with patch.dict(os.environ, {'MEWLINE_QS_DIR': '/missing/quickshell'}):
            with self.assertRaisesRegex(RuntimeError, 'MEWLINE_QS_DIR'):
                MewlineManager.build_hyprbars()
        self.assertFalse(self.checkout.exists())

    @unittest.skipUnless(shutil.which('git'), 'requires git')
    def test_pinned_checkout_is_published_only_after_successful_build(self):
        upstream = self.package.parent / 'upstream'
        shell = self.create_integration(upstream / 'config')
        git = ['git', '-C', str(upstream)]
        subprocess.run([*git, 'init', '--quiet'], check=True)
        subprocess.run([*git, 'add', 'config'], check=True)
        subprocess.run([*git, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
                        'commit', '--quiet', '-m', 'Fixture'], check=True)
        revision = subprocess.check_output([*git, 'rev-parse', 'HEAD'], text=True).strip()
        with patch.multiple(MewlineManager, REPOSITORY=upstream.as_uri(), REVISION=revision):
            with patch.object(MewlineManager, '_build', side_effect=RuntimeError('build failed')):
                with self.assertRaisesRegex(RuntimeError, 'build failed'):
                    MewlineManager.build_hyprbars()
            self.assertFalse(self.checkout.exists())
            self.assertEqual(MewlineManager.build_hyprbars(), 'staged plugin')
        self.assertEqual(self.resolve(), self.checkout / 'config/quickshell')
        self.assertTrue((self.resolve() / shell.joinpath('shell.qml').name).is_file())
