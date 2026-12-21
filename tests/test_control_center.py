"""Control center helpers: night light, DND, screen recording and OCR.

Every script is exercised against fake commands on PATH, so the tests check the
arguments that reach each tool instead of asserting on a live desktop.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import textwrap
import time
import unittest


BIN = Path(__file__).resolve().parents[1] / "home/.local/bin"

# Fake tools log their argv and answer according to a per-tool script. Only the
# calls a test declares are allowed: anything else fails loudly.
STUB = textwrap.dedent(
    """\
    #!/bin/bash
    name=$(basename "$0")
    printf '%s\\n' "$name $*" >> "$CALL_LOG"
    case "$name" in
        {cases}
    esac
    exit 0
    """
)


class Sandbox:
    """Temporary HOME plus a PATH full of stub binaries."""

    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.home = self.root / "home"
        self.home.mkdir()
        self.call_log = self.root / "calls"
        # The PATH holds the stubs plus a directory of harmless coreutils
        # symlinks. The real /usr/bin is deliberately absent: a test that leaks
        # a call must not reach the live session (a real notify-send would try
        # to talk to the user's notification daemon and block for a minute).
        self.sys = self.root / "sys"
        self.sys.mkdir()
        for tool in ("bash", "cat", "date", "printf", "sed", "sleep", "tr",
                     "wc", "awk", "basename", "dirname", "mkdir", "rm", "pkill",
                     "setsid", "grep", "head", "sort", "uniq", "timeout",
                     "jq", "chmod", "mv"):
            real = shutil.which(tool, path="/usr/bin:/bin")
            if real:
                (self.sys / tool).symlink_to(real)
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{self.bin}:{self.sys}",
            "CALL_LOG": str(self.call_log),
            "XDG_RUNTIME_DIR": str(self.root / "run"),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
        }
        (self.root / "run").mkdir()

    def stub(self, name, body=""):
        path = self.bin / name
        path.write_text(
            "#!/bin/bash\n"
            f'printf "%s\\n" "{name} $*" >> "$CALL_LOG"\n'
            f"{body}\n"
            "exit 0\n"
        )
        path.chmod(0o755)

    def write_prefs(self, **values):
        prefs = self.home / ".cache/quickshell/settings_prefs.json"
        prefs.parent.mkdir(parents=True, exist_ok=True)
        prefs.write_text(json.dumps(values))

    def read_prefs(self):
        prefs = self.home / ".cache/quickshell/settings_prefs.json"
        return json.loads(prefs.read_text())

    def calls(self):
        if not self.call_log.exists():
            return []
        return self.call_log.read_text().splitlines()

    def wait_for_call(self, needle, timeout=3.0):
        """Wait until a logged call contains `needle`, then return all calls."""
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            calls = self.calls()
            if any(needle in call for call in calls):
                return calls
            time.sleep(0.02)
        return self.calls()

    def run(self, script, *args, timeout=60, **env_overrides):
        env = {**self.env, **env_overrides}
        return subprocess.run(
            ["bash", str(BIN / script), *args],
            capture_output=True,
            text=True,
            env=env,
            stdin=subprocess.DEVNULL,
            timeout=timeout,
        )

    def cleanup(self):
        # Kill anything still running out of this sandbox (a recorder stub left
        # behind by a failed assertion), otherwise the loop outlives the test.
        for pid in self._sandbox_pids():
            try:
                os.kill(pid, 9)
            except OSError:
                pass
        self.tmp.cleanup()

    def _sandbox_pids(self):
        root = str(self.root)
        found = []
        for entry in Path("/proc").iterdir():
            if not entry.name.isdigit():
                continue
            try:
                cmdline = (entry / "cmdline").read_bytes().replace(b"\0", b" ").decode()
            except OSError:
                continue
            if root in cmdline:
                found.append(int(entry.name))
        return found


def process_alive(pid):
    """True when pid is running (a zombie counts as gone)."""
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return False
    return stat.rsplit(")", 1)[1].split()[0] != "Z"


class NightLightTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def test_hyprland_uses_hyprsunset_with_the_temperature(self):
        self.box.stub("hyprsunset")
        # pgrep must not match anything, so the first toggle starts the tool.
        self.box.stub("pgrep", "exit 1")
        result = self.box.run(
            "night-light.sh", "on",
            XDG_CURRENT_DESKTOP="Hyprland", XDG_SESSION_TYPE="wayland",
            NIGHT_LIGHT_TEMP="4000",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("hyprsunset -t 4000", self.box.wait_for_call("hyprsunset -t 4000"))

    def test_niri_prefers_gammastep(self):
        self.box.stub("gammastep")
        self.box.stub("pgrep", "exit 1")
        result = self.box.run(
            "night-light.sh", "on",
            NIRI_SOCKET="/run/user/1000/niri.sock",
            XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(
            any("gammastep -O 4500" in call
                for call in self.box.wait_for_call("gammastep -O 4500"))
        )

    def test_x11_uses_the_one_shot_redshift_and_remembers_the_state(self):
        self.box.stub("redshift")
        result = self.box.run(
            "night-light.sh", "on",
            XDG_SESSION_TYPE="x11", DISPLAY=":0",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("redshift -P -O 4500", self.box.calls())
        marker = self.box.root / "run/meowrch-night-light.on"
        self.assertTrue(marker.exists())

        status = self.box.run("night-light.sh", "status", XDG_SESSION_TYPE="x11")
        self.assertEqual(status.stdout.strip(), "on")

        self.box.run("night-light.sh", "off", XDG_SESSION_TYPE="x11")
        self.assertIn("redshift -x", self.box.calls())
        self.assertFalse(marker.exists())

    def test_toggle_off_stops_the_running_daemon(self):
        self.box.stub("hyprsunset")
        self.box.stub("pgrep", "exit 0")  # pretend it is already running
        self.box.stub("pkill")
        result = self.box.run(
            "night-light.sh",
            XDG_CURRENT_DESKTOP="Hyprland", XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("pkill -x hyprsunset", self.box.calls())

    def test_missing_backend_fails_with_a_clear_message(self):
        result = self.box.run("night-light.sh", "on", XDG_SESSION_TYPE="x11")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("install hyprsunset", result.stderr)

    def test_quickshell_ipc_is_used_when_mewline_runs(self):
        self.box.stub("pgrep", "echo 4242")
        self.box.stub("qs", 'echo on')
        result = self.box.run(
            "night-light.sh", "toggle",
            XDG_CURRENT_DESKTOP="Hyprland", XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "on")
        calls = self.box.calls()
        self.assertTrue(
            any(c.startswith("qs ipc --pid 4242 call controlcenter nightLight toggle")
                for c in calls), calls)
        # mewline owns the backend; the script must not poke hyprsunset as well.
        self.assertFalse(any(c.startswith("hyprsunset") for c in calls), calls)

    def test_quickshell_ipc_reports_status(self):
        self.box.stub("pgrep", "echo 4242")
        self.box.stub("qs", 'echo off')
        result = self.box.run("night-light.sh", "status", XDG_SESSION_TYPE="wayland")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "off")
        self.assertTrue(any("nightLight status" in c for c in self.box.calls()))

    def test_native_toggle_mirrors_state_into_mewline_prefs(self):
        self.box.write_prefs(nightLightActive=False,
                             nightLightTemperature=4500)
        self.box.stub("redshift")
        self.box.run("night-light.sh", "on", XDG_SESSION_TYPE="x11", DISPLAY=":0")
        self.assertTrue(self.box.read_prefs()["nightLightActive"])

    def test_fresh_install_creates_the_shared_prefs_file(self):
        # No mewline-qs has run yet, so settings_prefs.json does not exist.
        self.box.stub("redshift")
        self.box.run("night-light.sh", "on", XDG_SESSION_TYPE="x11", DISPLAY=":0")
        self.assertTrue(self.box.read_prefs()["nightLightActive"])

    def test_temperature_comes_from_the_saved_setting(self):
        self.box.write_prefs(nightLightActive=False,
                             nightLightTemperature=3800)
        self.box.stub("redshift")
        self.box.run("night-light.sh", "on", XDG_SESSION_TYPE="x11", DISPLAY=":0")
        self.assertIn("redshift -P -O 3800", self.box.calls())


class DndTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def swaync(self, state="false"):
        """Stub swaync-client: -D/-dn/-df answer, -sw is skipped like the real tool."""
        self.box.stub(
            "swaync-client",
            'for arg in "$@"; do\n'
            '  case "$arg" in\n'
            f'    -D) echo {state}; exit 0;;\n'
            '    -dn) echo true; exit 0;;\n'
            '    -df) echo false; exit 0;;\n'
            '  esac\n'
            'done',
        )

    def dunst(self, state="false"):
        self.box.stub(
            "dunstctl",
            'case "$1" in\n'
            f'  is-paused) echo {state};;\n'
            '  set-paused) exit 0;;\n'
            'esac',
        )

    def test_swaync_backend_toggles_on(self):
        self.swaync("false")
        result = self.box.run("dnd-toggle.sh", "on")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("swaync-client -dn", self.box.calls())

    def test_swaync_backend_toggles_off_when_enabled(self):
        # -D reports the current state; the toggle must turn it off.
        self.swaync("true")
        self.box.run("dnd-toggle.sh")
        self.assertIn("swaync-client -df", self.box.calls())

    def test_dunst_is_used_when_swaync_is_absent(self):
        self.dunst("false")
        result = self.box.run("dnd-toggle.sh", "on")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("dunstctl set-paused true", self.box.calls())

    def test_status_reports_the_raw_state(self):
        self.swaync("true")
        result = self.box.run("dnd-toggle.sh", "status")
        self.assertEqual(result.stdout.strip(), "on")

    def test_dead_swaync_falls_back_to_dunst(self):
        # swaync-client returns non-zero when the CC service cannot start; the
        # probe must then try dunst instead of hanging or failing.
        self.box.stub("swaync-client", 'echo "Will wait" >&2; exit 1')
        self.dunst("false")
        result = self.box.run("dnd-toggle.sh", "status")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "off")
        self.assertIn("swaync-client -sw -D", " ".join(self.box.calls()))
        self.assertIn("dunstctl is-paused", " ".join(self.box.calls()))

    def test_no_backend_fails_instead_of_hanging(self):
        self.box.stub("swaync-client", "exit 1")
        self.box.stub("dunstctl", "exit 1")
        result = self.box.run("dnd-toggle.sh", "status", timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no notification daemon", result.stderr)

    def test_quickshell_ipc_is_used_when_mewline_runs(self):
        self.box.stub("swaync-client", "exit 1")
        self.box.stub("pgrep", "printf '4242\\n'")
        self.box.stub("qs", "echo on")
        result = self.box.run("dnd-toggle.sh", "toggle")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "on")
        calls = self.box.calls()
        self.assertTrue(
            any(c.startswith("qs ipc --pid 4242 call controlcenter dnd toggle")
                for c in calls), calls)
        # mewline mirrors the bit to swaync/dunst itself; no double toggle here.
        self.assertFalse(any(c.startswith("swaync-client -dn") for c in calls))

    def test_quickshell_ipc_reports_status(self):
        self.box.stub("pgrep", "printf '4242\\n'")
        self.box.stub("qs", "echo on")
        result = self.box.run("dnd-toggle.sh", "status")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "on")
        self.assertTrue(any("dnd status" in c for c in self.box.calls()))

    def test_native_toggle_mirrors_state_into_mewline_prefs(self):
        self.box.write_prefs(dndEnabled=False)
        self.swaync("false")
        self.box.run("dnd-toggle.sh", "on")
        self.assertTrue(self.box.read_prefs()["dndEnabled"])

    def test_fresh_install_creates_the_shared_prefs_file(self):
        self.swaync("false")
        self.box.run("dnd-toggle.sh", "on")
        self.assertTrue(self.box.read_prefs()["dndEnabled"])


class ScreenRecordTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def _recorder(self):
        # A recorder that writes its output file and then blocks until it is
        # signalled, like wf-recorder does.
        body = (
            'out=""\n'
            'while [ $# -gt 0 ]; do\n'
            '  case "$1" in -f) out="$2"; shift 2;; -g) shift 2;; *) shift;; esac\n'
            'done\n'
            '[ -n "$out" ] && printf media > "$out"\n'
            'trap "exit 0" INT\n'
            'while true; do sleep 0.05; done'
        )
        self.box.stub("wf-recorder", body)

    def test_wayland_start_and_stop_round_trip(self):
        self._recorder()
        started = self.box.run("screen-record.sh", "start", XDG_SESSION_TYPE="wayland")
        self.assertEqual(started.returncode, 0, started.stderr)

        status = self.box.run("screen-record.sh", "status", XDG_SESSION_TYPE="wayland")
        self.assertTrue(status.stdout.startswith("recording"), status.stdout)
        pid = int((self.box.root / "run/meowrch-screen-record.pid").read_text().strip())

        stopped = self.box.run("screen-record.sh", "stop", XDG_SESSION_TYPE="wayland")
        self.assertEqual(stopped.returncode, 0, stopped.stderr)
        self.assertFalse(process_alive(pid), "recorder survived stop")

        status = self.box.run("screen-record.sh", "status", XDG_SESSION_TYPE="wayland")
        self.assertEqual(status.stdout.strip(), "idle")

        recordings = self.box.home / "Videos/Recordings"
        self.assertTrue(any(recordings.glob("Recording-*.mkv")))

    def test_second_start_is_refused_while_recording(self):
        self._recorder()
        self.box.run("screen-record.sh", "start", XDG_SESSION_TYPE="wayland")
        again = self.box.run("screen-record.sh", "start", XDG_SESSION_TYPE="wayland")
        self.assertNotEqual(again.returncode, 0)
        self.assertIn("already recording", again.stderr)
        self.box.run("screen-record.sh", "stop", XDG_SESSION_TYPE="wayland")

    def test_region_passes_the_selection_to_the_recorder(self):
        self._recorder()
        self.box.stub("slurp", 'echo "100,100 400x200"')
        self.box.run("screen-record.sh", "region", XDG_SESSION_TYPE="wayland")
        self.assertTrue(
            any("wf-recorder" in call and '-g 100,100 400x200' in call
                for call in self.box.calls()),
            self.box.calls(),
        )
        self.box.run("screen-record.sh", "stop", XDG_SESSION_TYPE="wayland")

    def test_cancelled_region_does_not_start(self):
        self._recorder()
        self.box.stub("slurp", "exit 1")
        result = self.box.run("screen-record.sh", "region", XDG_SESSION_TYPE="wayland")
        self.assertEqual(result.returncode, 0)
        self.assertFalse(any("wf-recorder" in call for call in self.box.calls()))

    def test_recorder_that_dies_immediately_is_reported(self):
        self.box.stub("wf-recorder", "exit 1")
        result = self.box.run("screen-record.sh", "start", XDG_SESSION_TYPE="wayland")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("exited immediately", result.stderr)
        self.assertFalse((self.box.root / "run/meowrch-screen-record.pid").exists())

    def test_x11_region_uses_x11grab_comma_offset(self):
        self.box.stub("slop", 'echo "400x200+100+100"')
        self.box.stub("ffmpeg", "trap 'exit 0' INT\nwhile true; do sleep 0.05; done")
        result = self.box.run(
            "screen-record.sh", "region", XDG_SESSION_TYPE="x11", DISPLAY=":0",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(
            any("ffmpeg" in call and "-i :0+100,100" in call
                for call in self.box.calls()),
            self.box.calls(),
        )
        self.box.run("screen-record.sh", "stop", XDG_SESSION_TYPE="x11")

    def test_x11_uses_ffmpeg_x11grab(self):
        self.box.stub("ffmpeg", "trap 'exit 0' INT\nwhile true; do sleep 0.05; done")
        self.box.stub("xdpyinfo", "echo '  dimensions:    1920x1080 pixels (508x285 millimeters)'")
        self.box.run("screen-record.sh", "start", XDG_SESSION_TYPE="x11", DISPLAY=":0")
        self.assertTrue(
            any("ffmpeg" in call and "-f x11grab" in call
                for call in self.box.calls()),
            self.box.calls(),
        )
        self.box.run("screen-record.sh", "stop", XDG_SESSION_TYPE="x11")


class OcrTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def _wayland_tools(self, *, slurp_reply="100,100 400x200", slurp_code=0,
                       text="hello world"):
        self.box.stub("slurp", f'echo "{slurp_reply}"\nexit {slurp_code}')
        # grim writes a capture; the script only checks that it is non-empty.
        self.box.stub(
            "grim",
            'while [ $# -gt 0 ]; do if [ "$1" = "-g" ]; then shift 2; '
            'else out="$1"; shift; fi; done\nprintf x > "$out"',
        )
        self.box.stub("tesseract", f'printf "{text}\\n"')
        self.box.stub("wl-copy", 'cat > "$CALL_LOG.clip"')

    def test_wayland_pipeline_copies_the_recognised_text(self):
        self._wayland_tools()
        result = self.box.run(
            "ocr.sh", WAYLAND_DISPLAY="wayland-1", XDG_SESSION_TYPE="wayland",
            OCR_LANGS="eng",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.box.calls()
        self.assertTrue(any(c.startswith("slurp") for c in calls), calls)
        self.assertTrue(any(f"{self.box.root}" not in c and c.startswith("grim -g")
                            for c in calls), calls)
        self.assertTrue(any(c == "tesseract - - -l eng" or "tesseract" in c
                            for c in calls), calls)
        self.assertTrue(any(c.startswith("wl-copy") for c in calls), calls)
        self.assertEqual((self.box.root / "calls.clip").read_text(), "hello world")

    def test_cancelled_selection_exits_quietly(self):
        self._wayland_tools(slurp_reply="", slurp_code=1)
        result = self.box.run(
            "ocr.sh", WAYLAND_DISPLAY="wayland-1", XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stderr, "")
        self.assertFalse(any("grim" in call for call in self.box.calls()))

    def test_empty_recognition_is_reported(self):
        self._wayland_tools(text="")
        result = self.box.run(
            "ocr.sh", WAYLAND_DISPLAY="wayland-1", XDG_SESSION_TYPE="wayland",
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no text found", result.stderr)

    def test_missing_tool_is_named(self):
        self._wayland_tools()
        (self.box.bin / "tesseract").unlink()
        result = self.box.run(
            "ocr.sh", WAYLAND_DISPLAY="wayland-1", XDG_SESSION_TYPE="wayland",
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("tesseract", result.stderr)

    def test_explicit_geometry_skips_the_selection(self):
        self._wayland_tools()
        self.box.run(
            "ocr.sh", "100,100 400x200",
            WAYLAND_DISPLAY="wayland-1", XDG_SESSION_TYPE="wayland",
        )
        self.assertFalse(any(c.startswith("slurp") for c in self.box.calls()))

    def test_x11_pipeline_uses_slop_maim_and_xclip(self):
        self.box.stub("slop", 'echo "400x200+100+100"')
        self.box.stub(
            "maim",
            'while [ $# -gt 0 ]; do if [ "$1" = "-g" ]; then shift 2; '
            'else out="$1"; shift; fi; done\nprintf x > "$out"',
        )
        self.box.stub("tesseract", 'printf "x11 text\\n"')
        self.box.stub("xclip", 'cat > "$CALL_LOG.clip"')
        result = self.box.run("ocr.sh", XDG_SESSION_TYPE="x11", DISPLAY=":0")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.box.calls()
        self.assertTrue(any(c.startswith("slop") for c in calls), calls)
        self.assertTrue(any(c.startswith("maim -g") for c in calls), calls)
        self.assertTrue(any(c.startswith("xclip -selection clipboard") for c in calls), calls)
        self.assertEqual((self.box.root / "calls.clip").read_text(), "x11 text")


class DoNotDisturbWrapperTest(unittest.TestCase):
    """The waybar/polybar DND module keeps its icon contract but shares state."""

    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def delegate(self, state):
        stub = self.box.bin / "dnd-toggle.sh"
        stub.write_text(
            "#!/bin/bash\n"
            'printf "%s\\n" "dnd-toggle $*" >> "$CALL_LOG"\n'
            f'echo "{state}"\n'
        )
        stub.chmod(0o755)

    def test_status_shows_the_disabled_icon_when_dnd_is_on(self):
        self.delegate("on")
        result = self.box.run(
            "do-not-disturb.sh", "--status",
            "--enabled-color", "#111111", "--disabled-color", "#222222",
            XDG_BIN_HOME=str(self.box.bin), XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("<span color=\"#222222\">", result.stdout)

    def test_status_shows_the_enabled_icon_when_dnd_is_off(self):
        self.delegate("off")
        result = self.box.run(
            "do-not-disturb.sh", "--status",
            "--enabled-color", "#111111", "--disabled-color", "#222222",
            XDG_BIN_HOME=str(self.box.bin), XDG_SESSION_TYPE="wayland",
        )
        self.assertIn("<span color=\"#111111\">", result.stdout)

    def test_click_delegates_the_toggle(self):
        self.delegate("off")
        result = self.box.run(
            "do-not-disturb.sh",
            XDG_BIN_HOME=str(self.box.bin), XDG_SESSION_TYPE="wayland",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("dnd-toggle toggle", self.box.calls())


class MenuDispatchTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def _dispatch_env(self):
        return {
            "XDG_BIN_HOME": str(BIN),
            # No quickshell, so the rofi path is taken.
            "PATH": self.box.env["PATH"],
        }

    def bin_copy(self):
        """A writable copy of the repo's bin dir with the helpers stubbed.

        menu-dispatch.sh resolves its helpers as $XDG_BIN_HOME/<script>, so the
        stubs have to sit next to it: patching the repo directory itself would
        leave files behind in the checkout.
        """
        target = self.box.root / "xdg-bin"
        shutil.copytree(BIN, target)
        return target

    def test_control_center_lists_the_new_actions(self):
        self.box.stub("pgrep", "exit 1")
        # rofi reads the entry list on stdin and prints the selection; the stub
        # records the list and then answers with the first entry.
        self.box.stub(
            "rofi",
            'entries=$(cat)\n'
            'printf "%s\\n" "menu:" >> "$CALL_LOG"\n'
            'printf "%s\\n" "$entries" >> "$CALL_LOG"\n'
            'printf "%s\\n" "Night light"',
        )
        bin_dir = self.bin_copy()
        # The menu asks the helpers for their state to annotate the entries; the
        # stubs keep that lookup from depending on a real backend.
        for name, state in (("night-light.sh", "on"), ("dnd-toggle.sh", "off"),
                            ("screen-record.sh", "idle")):
            stub = bin_dir / name
            stub.write_text(
                "#!/bin/bash\n"
                f'printf "%s\\n" "{name} $*" >> "$CALL_LOG"\n'
                f'echo "{state}"\n'
                "exit 0\n"
            )
            stub.chmod(0o755)
        result = self.box.run(
            "menu-dispatch.sh", "control-center",
            **{**self._dispatch_env(), "XDG_BIN_HOME": str(bin_dir)},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        # The menu was built with all entries; rofi selected the night light.
        # The entries are fed through stdin, so they are logged after a "menu:"
        # marker rather than as part of rofi's argv.
        calls = self.box.calls()
        start = calls.index("menu:")
        entries = "\n".join(calls[start + 1:])
        for entry in ("Wi-Fi", "Bluetooth", "Sound", "Night light",
                      "Do not disturb", "Record screen", "Record region", "OCR"):
            self.assertIn(entry, entries)

    def test_fallback_actions_have_no_quickshell_widget(self):
        # An empty widget id must be accepted instead of reported as unknown.
        self.box.stub("pgrep", "exit 1")
        bin_dir = self.bin_copy()
        (bin_dir / "night-light.sh").write_text(
            '#!/bin/bash\nprintf "%s\\n" "night-light $*" >> "$CALL_LOG"\n'
        )
        (bin_dir / "night-light.sh").chmod(0o755)
        result = self.box.run(
            "menu-dispatch.sh", "night-light",
            **{**self._dispatch_env(), "XDG_BIN_HOME": str(bin_dir)},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("night-light", " ".join(self.box.calls()))

    def test_unknown_action_still_fails(self):
        result = self.box.run(
            "menu-dispatch.sh", "nope", **self._dispatch_env()
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unknown action", result.stdout)


if __name__ == "__main__":
    unittest.main()
