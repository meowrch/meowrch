"""Check that a cancelled screenshot selection never reaches Satty."""

import base64
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "home/.local/bin/screenshot.sh"
STAMP = "1700000000"
RAW = f"/tmp/screenshot_raw_{STAMP}.png"
OUTPUT = f"/tmp/screenshot_{STAMP}.png"
PNG = b"\x89PNG\r\n\x1a\nfake-capture"

# Every fake command consumes exactly one expected invocation. No mock executes its arguments.
MOCK = """
import base64
import json
import os
from pathlib import Path
import sys

log = Path(os.environ['CALL_LOG'])
index = len(log.read_text().splitlines()) if log.exists() else 0
name = Path(sys.argv[0]).name
actual = [name, *sys.argv[1:]]
entry = {"argv": actual}
if name == 'satty':
    path = Path(sys.argv[sys.argv.index('--filename') + 1])
    entry["file_size"] = path.stat().st_size if path.exists() else -1
with log.open('a') as file:
    print(json.dumps(entry), file=file)
steps = json.loads(Path(os.environ['FIXTURE']).read_text())
if index >= len(steps) or actual != steps[index]['argv']:
    sys.exit(98)
step = steps[index]
sys.stdout.buffer.write(base64.b64decode(step['out']) if step.get('binary') else step['out'].encode())
sys.stderr.write(step['err'])
sys.exit(step['code'])
"""


def command(*argv, out="", err="", code=0, binary=False):
    if binary:
        out = base64.b64encode(out).decode()
    return {"argv": list(argv), "out": out, "err": err, "code": code, "binary": binary}


def slurp(reply="", *, code=0):
    return command("slurp", "-b", "b4befe1a", "-c", "b4befeff", "-w", "3", out=reply, code=code)


def grim_select(*, code=0, out=b""):
    return command("grim", "-g", "10,10 100x100", "-", out=out if code == 0 else b"", code=code,
                   binary=True)


def satty():
    return command("satty", "--filename", RAW, "--output-filename", OUTPUT)


class ScreenshotTests(unittest.TestCase):
    def run_script(self, steps, *args, wayland=True, ordered=True):
        Path(RAW).unlink(missing_ok=True)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            env = {"PATH": str(bin_dir), "HOME": str(root)}
            if wayland:
                env["WAYLAND_DISPLAY"] = "wayland-test"
            for key in ("XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR", "TMPDIR"):
                path = root / key
                path.mkdir(mode=0o700)
                env[key] = str(path)
            (bin_dir / "sh").symlink_to(shutil.which("bash"))
            (bin_dir / "bc").symlink_to(shutil.which("bc"))
            (bin_dir / "rm").symlink_to(shutil.which("rm"))
            date = bin_dir / "date"
            date.write_text(f"#!/bin/sh\necho {STAMP}\n", encoding="utf-8")
            date.chmod(0o700)
            for name in ("jq", "tr", "slurp", "grim", "satty", "notify-send", "wl-copy", "maim", "xclip"):
                stub = bin_dir / name
                stub.write_text(f"#!{sys.executable} -I\n" + MOCK, encoding="utf-8")
                stub.chmod(0o700)
            log, fixture = root / "calls.jsonl", root / "fixture.json"
            fixture.write_text(json.dumps(steps), encoding="utf-8")
            env.update(CALL_LOG=str(log), FIXTURE=str(fixture))
            result = subprocess.run([bin_dir / "sh", SCRIPT, *args], env=env, cwd=root,
                                    stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            actual = [call["argv"] for call in calls]
            expected = [step["argv"] for step in steps]
            # Commands in a shell pipeline start concurrently, so their order
            # is not guaranteed; compare as a multiset there.
            self.assertEqual(sorted(actual) if not ordered else actual,
                             sorted(expected) if not ordered else expected)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, "")
            self.assertFalse(Path(RAW).exists(), "the raw capture was not cleaned up")
            return calls

    def test_cancelled_selection_never_opens_satty(self):
        # Esc makes slurp exit non-zero without printing a geometry.
        self.run_script([slurp(code=1)])

    def test_empty_geometry_is_treated_as_cancel(self):
        self.run_script([slurp("")])

    def test_failed_capture_never_opens_satty(self):
        self.run_script([slurp("10,10 100x100"), grim_select(code=1)])

    def test_successful_selection_opens_satty_with_a_real_file(self):
        calls = self.run_script([slurp("10,10 100x100"), grim_select(out=PNG), satty()])
        self.assertEqual(calls[-1]["file_size"], len(PNG))

    def test_x11_cancel_never_opens_satty(self):
        self.run_script([
            command("maim", "-s", "-c", ".70,.74,.99,0.7", "-l", "-b", "3", code=1),
        ], wayland=False)

    def test_x11_selection_opens_satty(self):
        calls = self.run_script([
            command("maim", "-s", "-c", ".70,.74,.99,0.7", "-l", "-b", "3", out=PNG, binary=True),
            satty(),
        ], wayland=False)
        self.assertEqual(calls[-1]["file_size"], len(PNG))

    def test_fullscreen_copies_to_clipboard(self):
        self.run_script([
            command("grim", "-t", "png", "-", out=PNG, binary=True),
            command("wl-copy", "-t", "image/png"),
            command("notify-send", "Screenshot",
                    "A screenshot of the entire screen has been taken", "-i", "screenshot"),
        ], "--full", ordered=False)


if __name__ == "__main__":
    unittest.main()
