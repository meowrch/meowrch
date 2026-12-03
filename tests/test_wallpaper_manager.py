"""meowrch-wallpaper: kind detection, backend plans and state handling.

The manager is a shell CLI, so the tests drive it through subprocess with a
throwaway HOME/XDG tree and a stub PATH. Nothing here touches a compositor or
a real wallpaper daemon: every plan is produced with --dry-run.
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


HOME_FILES = Path(__file__).resolve().parents[1] / 'home'
MANAGER = HOME_FILES / '.local/bin/meowrch-wallpaper'
SET_WALLPAPER = HOME_FILES / '.local/bin/set-wallpaper.sh'

# Every tool the backends probe for. The stubs only have to exist: --dry-run
# never executes them.
STUB_BINARIES = (
    'awww', 'awww-daemon', 'feh', 'mpv', 'mpvpaper',
    'xwinwrap', 'linux-wallpaperengine', 'neowall', 'xrandr',
)

# A package installed on the host must not leak into these tests: a real
# /usr/bin/mpvpaper would silently satisfy a plan the test expects to fail.
# The sandbox PATH therefore holds symlinks to just the utilities the manager
# needs, and nothing else.
HOST_UTILITIES = (
    'bash', 'jq', 'find', 'realpath', 'md5sum', 'mktemp', 'cat', 'mkdir',
    'rm', 'mv', 'cp', 'ln', 'date', 'sleep', 'flock', 'sed', 'awk', 'grep',
    'head', 'tail', 'tr', 'cut', 'sort', 'wc', 'xargs', 'dirname', 'basename',
    'readlink', 'touch', 'chmod', 'setsid', 'pgrep', 'pkill', 'stat',
)


class WallpaperManagerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='meowrch wallpaper ')
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.home = self.root / 'home'
        self.state = self.root / 'state'
        self.cache = self.root / 'cache'
        self.data = self.root / 'data'
        self.config = self.root / 'config'
        self.bin = self.root / 'bin'
        self.wallpapers = self.data / 'wallpapers'
        self.steam = self.root / 'steam/431960'
        self.shaders = self.root / 'shaders'

        for path in (self.home, self.wallpapers, self.steam, self.shaders, self.bin):
            path.mkdir(parents=True)

        # Only the utilities the manager shells out to are reachable, so the
        # host's own wallpaper packages cannot satisfy a backend check.
        self.host_bin = self.root / 'host-bin'
        self.host_bin.mkdir()
        for name in HOST_UTILITIES:
            source = shutil.which(name)
            if source:
                (self.host_bin / name).symlink_to(source)

        for name in STUB_BINARIES:
            stub = self.bin / name
            stub.write_text('#!/bin/sh\nexit 0\n')
            stub.chmod(0o755)

        # xrandr reports two outputs so the X11 multi-monitor plans are real.
        xrandr = self.bin / 'xrandr'
        xrandr.write_text(
            '#!/bin/sh\n'
            'cat <<OUT\n'
            'Screen 0: current 3840 x 1080\n'
            'HDMI-1 connected 1920x1080+0+0 (normal) 527mm x 296mm\n'
            'DP-2 connected primary 1920x1080+1920+0 (normal) 527mm x 296mm\n'
            'OUT\n'
        )
        xrandr.chmod(0o755)

        # The manager is copied next to its helpers so SELF_DIR resolution is
        # exercised the same way an installed tree works.
        installed_bin = self.home / '.local/bin'
        installed_bin.mkdir(parents=True)
        shutil.copy2(MANAGER, installed_bin / 'meowrch-wallpaper')
        shutil.copytree(HOME_FILES / '.local/bin/wallpaper', installed_bin / 'wallpaper')
        self.manager = installed_bin / 'meowrch-wallpaper'

        (self.config / 'meowrch').mkdir(parents=True)
        (self.config / 'meowrch/wallpaper.conf').write_text(
            f'WALLPAPER_IMAGE_DIRS=("{self.wallpapers}")\n'
            f'WALLPAPER_VIDEO_DIRS=("{self.wallpapers}")\n'
            f'WALLPAPER_ENGINE_DIRS=("{self.steam}")\n'
            f'WALLPAPER_SHADER_DIRS=("{self.shaders}")\n'
        )

        # Assets the manager reads through the wallpaper sources.
        (self.wallpapers / 'photo.png').write_bytes(b'\x89PNG\r\n\x1a\n')
        (self.wallpapers / 'clip.mp4').write_bytes(b'\x00\x00\x00\x18ftypmp42')
        (self.shaders / 'aurora.glsl').write_text('void main() {}\n')

        for project_id, title in (('111', 'Neon City'), ('222', 'Rain Window')):
            project = self.steam / project_id
            project.mkdir()
            (project / 'project.json').write_text(
                json.dumps({'type': 'scene', 'title': title, 'preview': 'preview.jpg'})
            )
            (project / 'preview.jpg').write_bytes(b'\xff\xd8\xff\xe0')

    def env(self, session='wayland', extra=None):
        env = {
            'HOME': str(self.home),
            'PATH': f'{self.bin}:{self.host_bin}',
            'XDG_SESSION_TYPE': session,
            'XDG_CONFIG_HOME': str(self.config),
            'XDG_STATE_HOME': str(self.state),
            'XDG_CACHE_HOME': str(self.cache),
            'XDG_DATA_HOME': str(self.data),
            'XDG_BIN_HOME': str(self.home / '.local/bin'),
            'LANG': 'C.UTF-8',
        }
        if extra:
            env.update(extra)
        return env

    def run_manager(self, *args, session='wayland', check=True, extra_env=None):
        result = subprocess.run(
            ['bash', str(self.manager), *args],
            env=self.env(session, extra_env),
            capture_output=True,
            text=True,
        )
        if check and result.returncode != 0:
            self.fail(f'{args} exited {result.returncode}\nstdout: {result.stdout}\nstderr: {result.stderr}')
        return result

    def plan(self, *args, session='wayland'):
        result = self.run_manager(*args, '--dry-run', '--json', session=session)
        return json.loads(result.stdout)

    # ------------------------------------------------------------------
    # Kind detection
    # ------------------------------------------------------------------
    def test_photo_is_detected_by_extension(self):
        payload = self.plan('apply', str(self.wallpapers / 'photo.png'))
        self.assertEqual(payload['kind'], 'image')
        self.assertEqual(payload['commands'][0]['argv'][:2], ['awww', 'img'])

    def test_video_is_detected_by_extension(self):
        payload = self.plan('apply', str(self.wallpapers / 'clip.mp4'))
        self.assertEqual(payload['kind'], 'video')

    def test_wallpaper_engine_folder_is_detected(self):
        # linux-wallpaperengine needs explicit output names, so the plan is
        # built against the X11 stub that reports two monitors.
        payload = self.plan('apply', str(self.steam / '111'), session='x11')
        self.assertEqual(payload['kind'], 'engine')

    def test_shader_is_detected_by_extension(self):
        payload = self.plan('apply', str(self.shaders / 'aurora.glsl'))
        self.assertEqual(payload['kind'], 'shader')

    def test_unknown_extension_needs_an_explicit_kind(self):
        mystery = self.wallpapers / 'mystery.bin'
        mystery.write_bytes(b'?')
        result = self.run_manager('apply', '--dry-run', '--json', str(mystery), check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn('pass --kind', result.stderr)

    # ------------------------------------------------------------------
    # Backend plans
    # ------------------------------------------------------------------
    def test_image_plan_on_wayland_uses_awww(self):
        argv = self.plan('apply', str(self.wallpapers / 'photo.png'))['commands'][0]['argv']
        self.assertEqual(argv[0], 'awww')
        self.assertIn('--transition-type', argv)

    def test_image_plan_on_x11_uses_feh(self):
        argv = self.plan('apply', str(self.wallpapers / 'photo.png'), session='x11')['commands'][0]['argv']
        self.assertEqual(argv[:4], ['feh', '--no-fehbg', '--bg-fill', str(self.wallpapers / 'photo.png')])

    def test_video_plan_on_wayland_uses_mpvpaper_for_all_outputs(self):
        argv = self.plan('apply', str(self.wallpapers / 'clip.mp4'))['commands'][0]['argv']
        self.assertEqual(argv[0], 'mpvpaper')
        self.assertEqual(argv[-2:], ['ALL', str(self.wallpapers / 'clip.mp4')])
        self.assertIn('-o', argv)

    def test_video_plan_on_x11_spawns_one_xwinwrap_per_output(self):
        commands = self.plan('apply', str(self.wallpapers / 'clip.mp4'), session='x11')['commands']
        self.assertEqual(len(commands), 2)
        geometries = {cmd['argv'][2] for cmd in commands}
        self.assertEqual(geometries, {'1920x1080+0+0', '1920x1080+1920+0'})
        for command in commands:
            self.assertEqual(command['argv'][0], 'xwinwrap')
            self.assertIn('mpv', command['argv'])

    def _set_xwinwrap_help(self, text, exit_code=1):
        """Replace the xwinwrap stub with one that prints given help text.

        The real binary prints its usage to stderr and exits non-zero, which
        is what broke the placeholder detection under pipefail.
        """
        stub = self.bin / 'xwinwrap'
        stub.write_text(f'#!/bin/sh\ncat >&2 <<\'OUT\'\n{text}\nOUT\nexit {exit_code}\n')
        stub.chmod(0o755)

    def test_x11_video_uses_the_fork_placeholder_in_the_option(self):
        """takase1121's fork (xwinwrap-git) substitutes %WID, inside --wid=.

        Passing a bare WID to it hands mpv the literal string, and mpv exits
        with "The wid option must be an integer" — the wallpaper never shows.
        """
        self._set_xwinwrap_help("Usage: xwinwrap [-g ...] [-sub] - ...")
        argv = self.plan('apply', '--kind', 'video', str(self.wallpapers / 'clip.mp4'), session='x11')['commands'][0]['argv']
        self.assertIn('--wid=%WID', argv)
        self.assertIn('-fdt', argv)

    def test_x11_video_detects_the_original_xwinwrap_placeholder(self):
        """The launchpad original has no -sub and wants a bare WID."""
        self._set_xwinwrap_help("Usage: xwinwrap [-g {w}x{h}+{x}+{y}] ... COMMAND ARG1")
        argv = self.plan('apply', '--kind', 'video', str(self.wallpapers / 'clip.mp4'), session='x11')['commands'][0]['argv']
        self.assertIn('--wid=WID', argv)

    def test_engine_plan_names_every_output(self):
        argv = self.plan('apply', '--kind', 'engine', '111', session='x11')['commands'][0]['argv']
        self.assertEqual(argv[0], 'linux-wallpaperengine')
        self.assertEqual(argv.count('--screen-root'), 2)
        self.assertEqual(argv.count('--bg'), 2)
        self.assertIn(str(self.steam / '111'), argv)

    def test_engine_accepts_a_bare_workshop_id(self):
        argv = self.plan('apply', '--kind', 'engine', '111', session='x11')['commands'][0]['argv']
        self.assertIn('--bg', argv)
        self.assertEqual(argv[argv.index('--bg') + 1], str(self.steam / '111'))

    def test_engine_restricts_to_requested_outputs(self):
        argv = self.plan('apply', '--kind', 'engine', '--outputs', 'HDMI-1', '111', session='x11')['commands'][0]['argv']
        self.assertEqual(argv.count('--screen-root'), 1)
        self.assertEqual(argv[argv.index('--screen-root') + 1], 'HDMI-1')

    def test_stop_backend_kills_the_recorded_process_group(self):
        """A recorded pid is signalled, and its pid file is removed.

        This is the step that was missing when re-applying the same live kind:
        the old renderer kept its layer surface and the new wallpaper stayed
        hidden behind it.
        """
        pidfile = self.state / 'meowrch/wallpaper/procs/engine.pid'
        pidfile.parent.mkdir(parents=True, exist_ok=True)

        sleeper = subprocess.Popen(
            ['bash', '-c', 'while :; do sleep 1; done', 'linux-wallpaperengine'],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        self.addCleanup(sleeper.wait)
        self.addCleanup(sleeper.kill)
        comm = Path(f'/proc/{sleeper.pid}/comm').read_text().strip()
        pidfile.write_text(f'{sleeper.pid} {sleeper.pid} {comm}\n')

        script = (
            'source "$1/wallpaper/common.sh"; '
            'wp_init; '
            'wp_stop_backend engine; '
            'echo done'
        )
        result = subprocess.run(
            ['bash', '-c', script, '_', str(self.manager.parent)],
            env=self.env(), capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(pidfile.exists(), 'the pid file must be removed')
        polled = sleeper.poll()
        self.assertIsNotNone(polled, 'the renderer should have been signalled')

    def test_stop_backend_drains_every_record_of_one_backend(self):
        """X11 video spawns one xwinwrap per monitor.

        Each spawn is recorded separately (video.pid, video.2.pid, ...), so
        stopping the backend has to drain them all — recording only the last
        one left every other monitor's window on screen.
        """
        procs_dir = self.state / 'meowrch/wallpaper/procs'
        procs_dir.mkdir(parents=True, exist_ok=True)

        sleepers = []
        for index, name in enumerate(('video.pid', 'video.2.pid', 'video.3.pid'), start=1):
            proc = subprocess.Popen(
                ['bash', '-c', 'while :; do sleep 1; done', f'xwinwrap-{index}'],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            self.addCleanup(proc.wait)
            self.addCleanup(proc.kill)
            comm = Path(f'/proc/{proc.pid}/comm').read_text().strip()
            (procs_dir / name).write_text(f'{proc.pid} {proc.pid} {comm}\n')
            sleepers.append(proc)

        script = (
            'source "$1/wallpaper/common.sh"; '
            'wp_init; '
            'wp_stop_backend video; '
            'echo done'
        )
        result = subprocess.run(
            ['bash', '-c', script, '_', str(self.manager.parent)],
            env=self.env(), capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

        self.assertEqual(list(procs_dir.glob('video*.pid')), [],
                         'every record for the backend must be removed')
        for index, proc in enumerate(sleepers, start=1):
            self.assertIsNotNone(proc.poll(), f'renderer {index} was not stopped')

    def test_shader_plan_uses_a_managed_config(self):
        payload = self.plan('apply', str(self.shaders / 'aurora.glsl'))
        argv = payload['commands'][0]['argv']
        self.assertEqual(argv[0], 'neowall')
        self.assertEqual(argv[1], '-c')
        managed = Path(argv[2])
        self.assertTrue(str(managed).startswith(str(self.state)))
        self.assertTrue(managed.is_file())
        text = managed.read_text()
        self.assertIn(str(self.shaders / 'aurora.glsl'), text)
        # The user's own neowall config must never be the one handed over.
        self.assertNotIn(str(self.config / 'neowall'), text)

    def test_bare_shader_name_is_resolved_from_the_shader_dirs(self):
        payload = self.plan('apply', '--kind', 'shader', 'aurora')
        self.assertIn(str(self.shaders / 'aurora.glsl'), payload['source'])

    def test_running_neowall_is_switched_by_reload(self):
        """neowall is a singleton: a second instance refuses to start.

        Applying another shader while the daemon runs must therefore rewrite
        the managed config and call `neowall reload`, not spawn again.
        """
        managed = self.state / 'meowrch/wallpaper/neowall.vibe'
        managed.parent.mkdir(parents=True, exist_ok=True)
        managed.write_text('default { shader old.glsl }\n')

        # A stand-in daemon whose argv names the managed config: that is how
        # the manager tells "my daemon" from one started with a user config.
        # Its stdout/stderr are detached: a test process must never inherit
        # the pipe that the caller's `tail` reads, or the run never returns.
        runtime = self.root / 'runtime'
        runtime.mkdir()
        daemon_script = self.root / 'fake-daemon.sh'
        # The loop keeps this shell as the process, so /proc/<pid>/cmdline
        # still carries the managed config path the manager looks for.
        daemon_script.write_text('#!/bin/sh\nwhile :; do sleep 1; done\n')
        daemon_script.chmod(0o755)
        daemon = subprocess.Popen(
            ['bash', str(daemon_script), str(managed)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        self.addCleanup(daemon.wait)
        self.addCleanup(daemon.kill)
        (runtime / 'neowall.pid').write_text(str(daemon.pid))

        calls = self.root / 'neowall-calls'
        neowall = self.bin / 'neowall'
        neowall.write_text(
            '#!/bin/sh\n'
            f'printf "%s\\n" "$*" >> "{calls}"\n'
            # ping always succeeds: a daemon is running and answering
            'exit 0\n'
        )
        neowall.chmod(0o755)

        result = subprocess.run(
            ['bash', str(self.manager), 'apply', '--kind', 'shader', '--json', str(self.shaders / 'aurora.glsl')],
            env=self.env(extra={'XDG_RUNTIME_DIR': str(runtime)}),
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

        recorded = calls.read_text() if calls.exists() else ''
        self.assertIn('reload', recorded, f'expected a reload, got: {recorded}')
        self.assertNotIn('kill', recorded.split('\n'), 'an owned daemon must not be killed')
        # The managed config must point at the newly selected shader.
        self.assertIn(str(self.shaders / 'aurora.glsl'), managed.read_text())

    def test_missing_backend_reports_an_install_hint(self):
        (self.bin / 'mpvpaper').unlink()
        (self.bin / 'xwinwrap').unlink()
        result = self.run_manager('apply', '--dry-run', '--json', str(self.wallpapers / 'clip.mp4'), check=False)
        self.assertEqual(result.returncode, 3)
        self.assertIn('yay -S mpvpaper', result.stderr)

    # ------------------------------------------------------------------
    # Listing
    # ------------------------------------------------------------------
    def test_list_reports_every_kind(self):
        payload = json.loads(self.run_manager('list', '--json').stdout)
        kinds = {entry['kind'] for entry in payload}
        self.assertEqual(kinds, {'image', 'video', 'engine', 'shader'})

    def test_list_uses_project_titles_and_file_stems(self):
        payload = json.loads(self.run_manager('list', '--json').stdout)
        titles = {entry['kind']: set() for entry in payload}
        for entry in payload:
            titles[entry['kind']].add(entry['title'])
        self.assertEqual(titles['engine'], {'Neon City', 'Rain Window'})
        self.assertEqual(titles['shader'], {'aurora'})
        self.assertEqual(titles['image'], {'photo.png'})
        self.assertEqual(titles['video'], {'clip.mp4'})

    def test_list_of_one_kind_is_filtered(self):
        payload = json.loads(self.run_manager('list', '--kind', 'engine', '--json').stdout)
        self.assertEqual({entry['kind'] for entry in payload}, {'engine'})

    def test_engine_projects_are_not_listed_twice(self):
        """~/.steam/steam is a symlink to ~/.local/share/Steam.

        Both paths are in the default search list, so the same workshop folder
        used to appear twice for every scene.
        """
        steam_link = self.root / 'steam-link'
        steam_link.symlink_to(self.steam)

        config = self.config / 'meowrch/wallpaper.conf'
        config.write_text(
            f'WALLPAPER_IMAGE_DIRS=("{self.wallpapers}")\n'
            f'WALLPAPER_VIDEO_DIRS=("{self.wallpapers}")\n'
            f'WALLPAPER_ENGINE_DIRS=("{self.steam}" "{steam_link}")\n'
            f'WALLPAPER_SHADER_DIRS=("{self.shaders}")\n'
        )

        payload = json.loads(self.run_manager('list', '--kind', 'engine', '--json').stdout)
        paths = [entry['path'] for entry in payload]
        self.assertEqual(len(paths), len(set(paths)), f'duplicates in {paths}')
        self.assertEqual(len(paths), 2)

    def test_engine_assets_and_presets_are_not_offered(self):
        """The workshop folder also holds things that are not wallpapers.

        An asset (category "Asset") and a colour preset (a "preset" block with
        no "type") both make linux-wallpaperengine fail with "Project type
        missing" and draw nothing, which looks like a broken wallpaper.
        """
        asset = self.steam / '333'
        asset.mkdir()
        (asset / 'project.json').write_text(
            json.dumps({'category': 'Asset', 'title': 'Basic Visualizer', 'preview': 'preview.jpg'})
        )
        (asset / 'preview.jpg').write_bytes(b'\xff\xd8\xff\xe0')

        preset = self.steam / '444'
        preset.mkdir()
        (preset / 'project.json').write_text(
            json.dumps({
                'dependency': '111',
                'title': 'Abstract Colours',
                'preset': {'colour1': '1 0 0'},
                'preview': 'preview.jpg',
            })
        )
        (preset / 'preview.jpg').write_bytes(b'\xff\xd8\xff\xe0')

        # A "web" project (index.html) crashes the engine outright.
        web = self.steam / '555'
        web.mkdir()
        (web / 'project.json').write_text(
            json.dumps({'type': 'web', 'title': 'HTML Scene', 'file': 'index.html'})
        )

        payload = json.loads(self.run_manager('list', '--kind', 'engine', '--json').stdout)
        titles = {entry['title'] for entry in payload}
        self.assertEqual(titles, {'Neon City', 'Rain Window'})

    def test_applying_an_engine_asset_is_refused_with_an_explanation(self):
        asset = self.steam / '333'
        asset.mkdir()
        (asset / 'project.json').write_text(
            json.dumps({'category': 'Asset', 'title': 'Basic Visualizer'})
        )

        result = self.run_manager('apply', '--kind', 'engine', str(asset), check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn('not a playable Wallpaper Engine project', result.stderr)

    def test_empty_kind_lists_as_an_empty_array(self):
        shutil.rmtree(self.shaders)
        payload = json.loads(self.run_manager('list', '--kind', 'shader', '--json').stdout)
        self.assertEqual(payload, [])

    # ------------------------------------------------------------------
    # Doctor
    # ------------------------------------------------------------------
    def test_doctor_reports_the_installed_backends(self):
        report = json.loads(self.run_manager('doctor', '--json').stdout)
        self.assertEqual(report['session'], 'wayland')
        available = {entry['name']: entry['available'] for entry in report['backends']}
        self.assertTrue(all(available.values()))
        self.assertEqual(set(report['kinds']), {'image', 'video', 'engine', 'shader'})

    def test_doctor_marks_missing_binaries(self):
        (self.bin / 'neowall').unlink()
        report = json.loads(self.run_manager('doctor', '--json').stdout)
        available = {entry['name']: entry['available'] for entry in report['backends']}
        self.assertFalse(available['shader'])
        self.assertTrue(available['image'])

    # ------------------------------------------------------------------
    # State
    # ------------------------------------------------------------------
    def test_current_without_state_is_reported_as_empty(self):
        result = self.run_manager('current', '--json', check=False)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(json.loads(result.stdout), {'kind': '', 'source': '', 'poster': ''})

    def test_stop_keeps_the_source_for_a_later_restore(self):
        state_dir = self.state / 'meowrch/wallpaper'
        state_dir.mkdir(parents=True)
        (state_dir / 'state.json').write_text(json.dumps({
            'version': 1, 'kind': 'video', 'source': str(self.wallpapers / 'clip.mp4'),
            'backend': 'video', 'outputs': [], 'poster': '', 'session': 'wayland',
            'updated_at': '2026-01-01T00:00:00Z',
        }))

        payload = json.loads(self.run_manager('stop', '--json').stdout)
        self.assertTrue(payload['ok'])
        # The source survives so `restore` can bring the live wallpaper back
        # even though the manager no longer reports it as active.
        current = json.loads(self.run_manager('current', '--json').stdout)
        self.assertEqual(current['source'], str(self.wallpapers / 'clip.mp4'))

    def test_restore_rebuilds_the_kind_after_a_stop(self):
        state_dir = self.state / 'meowrch/wallpaper'
        state_dir.mkdir(parents=True)
        (state_dir / 'state.json').write_text(json.dumps({
            'version': 1, 'kind': '', 'source': str(self.wallpapers / 'photo.png'),
            'backend': 'image', 'outputs': [], 'poster': '', 'session': 'wayland',
            'updated_at': '2026-01-01T00:00:00Z',
        }))

        # `restore` must infer the kind from the remembered source instead of
        # failing on the empty value `stop` leaves behind.
        result = self.run_manager('restore', '--json', check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)['kind'], 'image')

    def test_invalid_kind_is_rejected(self):
        result = self.run_manager('apply', '--kind', 'hologram', '--dry-run', str(self.wallpapers / 'photo.png'), check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn('--kind must be one of', result.stderr)


class SetWallpaperWrapperTest(unittest.TestCase):
    """set-wallpaper.sh stays the stable entry point for every session."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='meowrch wrapper ')
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.bin = root / 'bin'
        self.bin.mkdir()
        shutil.copy2(SET_WALLPAPER, self.bin / 'set-wallpaper.sh')

        # A stub manager records its arguments instead of touching anything.
        self.calls = root / 'calls'
        manager = self.bin / 'meowrch-wallpaper'
        manager.write_text(f'#!/bin/sh\nprintf "%s\\n" "$@" > "{self.calls}"\n')
        manager.chmod(0o755)

        self.env = {
            'PATH': f'{self.bin}:/usr/bin:/bin',
            'HOME': str(root),
            'XDG_BIN_HOME': str(self.bin),
        }

    def invoke(self, *args):
        return subprocess.run(
            ['bash', str(self.bin / 'set-wallpaper.sh'), *args],
            env=self.env, capture_output=True, text=True,
        )

    def test_current_delegates_to_restore(self):
        result = self.invoke('--current')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.calls.read_text().split(), ['restore'])

    def test_path_is_forwarded_to_apply(self):
        result = self.invoke('/tmp/a b/wall.png')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.calls.read_text().split('\n')[:2], ['apply', '--'])
        self.assertIn('/tmp/a b/wall.png', self.calls.read_text())

    def test_stop_is_forwarded(self):
        result = self.invoke('--stop')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.calls.read_text().split(), ['stop'])


class AwwwOwnershipTest(unittest.TestCase):
    """The manager must only ever stop a daemon it started itself.

    Regression: `wp_awww_daemon_pid` used a bare `pgrep -x awww-daemon`, which
    matches every daemon on the machine. A test run applying a live wallpaper
    therefore killed the user's real wallpaper process, leaving a black screen.
    """

    def _source_common(self, tmp_path):
        common = (HOME_FILES / '.local/bin/wallpaper/common.sh')
        return common.read_text()

    def test_stop_ignores_daemon_it_did_not_start(self):
        # No pid file -> nothing to own -> nothing to kill.
        import subprocess, tempfile, textwrap

        with tempfile.TemporaryDirectory(prefix='awww-ownership ') as tmp:
            root = Path(tmp)
            state = root / 'state'
            pid_dir = state / 'meowrch/wallpaper/procs'
            pid_dir.mkdir(parents=True)

            # A decoy process the manager never recorded.
            decoy = subprocess.Popen(['sleep', '30'])

            common = (HOME_FILES / '.local/bin/wallpaper/common.sh').read_text()
            script = textwrap.dedent(f"""
                set -u
                WP_STATE_HOME='{state}'
                WP_STATE_DIR='{pid_dir.parent}'
                WP_PID_DIR='{pid_dir}'
                WP_BIN_DIR='/nonexistent'
                {common}
                wp_stop_awww_daemon
                exit 0
            """)
            subprocess.run(
                ['bash', '-c', script],
                env={'PATH': '/usr/bin:/bin', 'HOME': str(root)},
                capture_output=True,
                text=True,
            )

            self.assertIsNone(
                decoy.poll(), 'an unrecorded awww-daemon must not be killed'
            )
            decoy.terminate()
            decoy.wait(timeout=5)


if __name__ == '__main__':
    unittest.main()
