"""Offline bar status CLI tests; no live battery, notifications or upgrades."""

import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


BIN = Path(__file__).resolve().parents[1] / "home/.local/bin"
BATTERY = "/org/freedesktop/UPower/devices/battery_BAT0\n"
POLYBAR_COLORS = {
    "neutral": "#aBc", "info": "#123aEF", "success": "#ff00aa00",
    "warning": "#aaaa00", "error": "#aa0000",
}
POLYBAR_ARGS = tuple(arg for role, color in POLYBAR_COLORS.items() for arg in (f"--{role}-color", color))


class WaybarStatusTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        home = self.root / "home"
        home.mkdir()
        flags = self.root / "battery_flags"
        arch = self.root / "arch-release"
        arch.touch()
        self.events = self.root / "events"
        self.upower_calls = self.root / "upower_calls"
        self.cache = self.root / "cache/system-update/updates.cache"
        self.env = {
            "HOME": str(home), "XDG_CACHE_HOME": str(self.root / "cache"),
            "XDG_BIN_HOME": str(self.bin), "XDG_SESSION_TYPE": "wayland", "PATH": str(self.bin),
            "EVENTS": str(self.events), "BATTERY_FLAGS": str(flags), "ARCH_RELEASE": str(arch),
            "BATTERIES": BATTERY, "UPOWER_CALLS": str(self.upower_calls), "LC_ALL": "C.UTF-8",
        }
        # Match Arch's sh (Bash); only the listed commands are available to the scripts.
        (self.bin / "sh").symlink_to(shutil.which("bash"))
        for name in ("grep", "awk", "sed", "mkdir", "rm", "touch", "flock", "date", "stat", "cat", "wc"):
            (self.bin / name).symlink_to(shutil.which(name))
        self.stub("upower", '''printf '%s\n' "$*" >> "$UPOWER_CALLS"
case "$1" in
    -e) printf '%s' "$BATTERIES"; exit "${ENUMERATE_EXIT:-0}" ;;
    -i) printf '%s' "$BATTERY_INFO"; exit "${INFO_EXIT:-0}" ;;
    *) exit 99 ;;
esac
''')
        self.stub("notify-send", '''printf 'notify %s\n' "$*" >> "$EVENTS"\n''')
        self.stub("screen-lock.sh", '''printf 'screen-lock %s\n' "$*" >> "$EVENTS"
printf 'locker output\n'
''')
        self.stub("checkupdates", '''printf '%s' "$OFFICIAL_UPDATES"; exit "${UPDATE_EXIT:-0}"\n''')
        self.stub("yay", '''[ "$1" = -Qum ] || exit 99; printf '%s' "$AUR_UPDATES"\n''')
        self.stub("flatpak", '''[ "$1 $2" = 'remote-ls --updates' ] || exit 99; printf '%s' "$FLATPAK_UPDATES"\n''')
        self.stub("kitty", '''printf 'kitty %s\n' "$*" >> "$EVENTS"\n''')
        for name in ("pacman", "sudo", "systemctl"):
            self.stub(name, '''printf 'unexpected command: %s\n' "$0" >> "$EVENTS"; exit 99\n''')
        self.fixture("battery.sh", 'FLAG_DIR="/tmp/battery_flags"', 'FLAG_DIR="$BATTERY_FLAGS"')
        self.fixture("system-update.sh", "! -f /etc/arch-release", '! -f "$ARCH_RELEASE"')

    def stub(self, name, script):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + script, encoding="utf-8")
        path.chmod(0o700)

    def fixture(self, name, old, new):
        # Redirect the two hard-coded host paths, leaving the command logic intact.
        script = (BIN / name).read_text(encoding="utf-8")
        self.assertEqual(script.count(old), 1)
        (self.root / name).write_text(script.replace(old, new), encoding="utf-8")

    def cli(self, name, *args, **env):
        result = subprocess.run([self.bin / "sh", self.root / name, *args],
                                env=dict(self.env, **env), capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def battery(self, *args, charge="16", state="discharging", **env):
        env.setdefault("BATTERY_INFO", f"    state: {state}\n    percentage: {charge}%\n    time to empty: 2 hours\n")
        return self.cli("battery.sh", *args, **env)

    def record(self, output):
        self.assertEqual(len(output.splitlines()), 1)
        result = json.loads(output)
        self.assertEqual(result.keys(), {"text", "class"})
        self.assertNotIn("<span", result["text"])
        return result

    def test_battery_thresholds_and_charge_state_take_precedence(self):
        for charge, state, role, text in (
            ("16", "discharging", "neutral", "󰁺 16%"),
            ("15", "discharging", "warning", "󰁺 15% !"),
            ("6", "discharging", "warning", "󰂎 6% !"),
            ("5", "discharging", "error", "󰂎 5% !!"),
            ("3", "charging", "info", "󰂋 3%"),
            ("100", "fully-charged", "success", "󰁹 100%"),
            ("0", "empty", "error", "󰂎 0% !!"),
            ("5", "unknown", "neutral", "󰂎 5%"),
        ):
            with self.subTest(charge=charge, state=state):
                output = self.battery("--status", "--waybar-json", charge=charge, state=state)
                self.assertEqual(self.record(output), {"text": text, "class": role})
        self.assertEqual(self.record(self.battery("--waybar-json", "--icon-only", charge="5")),
                         {"text": "󰂎 ", "class": "error"})

    def test_battery_no_device_or_unreliable_data_is_neutral(self):
        absent = {"text": "󱟩", "class": "neutral"}
        self.assertEqual(self.record(self.battery("--waybar-json", BATTERIES="")), absent)
        output = self.battery("--waybar-json", BATTERY_INFO="present: no\nstate: empty\npercentage: 0%\n")
        self.assertEqual(self.record(output), absent)
        for env in (
            {"BATTERIES": BATTERY + BATTERY.replace("BAT0", "BAT1")},
            {"ENUMERATE_EXIT": "1"}, {"INFO_EXIT": "1"},
            {"BATTERY_INFO": "state: charging\n"},
            {"BATTERY_INFO": "state: fully-charged\npercentage: 101%\n"},
            {"BATTERY_INFO": 'state: discharging\npercentage: 5%"\n'},
            {"BATTERY_INFO": "state: discharging\npercentage: 5%\npercentage: 4%\n"},
        ):
            with self.subTest(env=env):
                output = self.battery("--waybar-json", charge="5", **env)
                self.assertEqual(self.record(output), {"text": "󰂎 N/A", "class": "neutral"})

    def test_battery_polybar_status_colors_and_boundaries(self):
        for charge, state, role, text in (
            ("16", "discharging", "neutral", "󰁺 16%"),
            ("15", "discharging", "warning", "󰁺 15%"),
            ("6", "discharging", "warning", "󰂎 6%"),
            ("5", "discharging", "error", "󰂎 5%"),
            ("5", "empty", "error", "󰂎 5%"),
            ("6", "empty", "neutral", "󰂎 6%"),
            ("0", "empty", "error", "󰂎 0%"),
            ("3", "charging", "info", "󰂋 3%"),
            ("100", "fully-charged", "success", "󰁹 100%"),
            ("5", "unknown", "neutral", "󰂎 5%"),
        ):
            with self.subTest(charge=charge, state=state):
                output = self.battery("--polybar-status", *POLYBAR_ARGS, charge=charge, state=state)
                self.assertEqual(output, f"%{{F{POLYBAR_COLORS[role]}}}{text}%{{F-}}\n")
        self.assertEqual(self.battery("--polybar-status", *POLYBAR_ARGS, "--icon-only", charge="5"),
                         "%{F#aa0000}󰂎 %{F-}\n")

    def test_battery_polybar_no_device_or_unreliable_snapshot_is_neutral(self):
        for text, env in (
            ("󱟩", {"BATTERIES": ""}),
            ("󱟩", {"BATTERY_INFO": "present: no\nstate: empty\npercentage: 0%\n"}),
            ("󰂎 N/A", {"BATTERIES": BATTERY + BATTERY.replace("BAT0", "BAT1")}),
            ("󰂎 N/A", {"ENUMERATE_EXIT": "1"}),
            ("󰂎 N/A", {"INFO_EXIT": "1"}),
            ("󰂎 N/A", {"BATTERY_INFO": 'state: discharging\npercentage: 5%"\n'}),
            ("󰂎 N/A", {"BATTERY_INFO": "state: discharging\npercentage: 5%\npercentage: 4%\n"}),
        ):
            with self.subTest(env=env):
                output = self.battery(*POLYBAR_ARGS, "--polybar-status", **env)
                self.assertEqual(output, f"%{{F#aBc}}{text}%{{F-}}\n")
        self.assertEqual(self.battery("--polybar-status", *POLYBAR_ARGS, "--icon-only", BATTERIES=""),
                         "%{F#aBc}󱟩%{F-}\n")

    def test_battery_polybar_invalid_or_missing_color_is_plain(self):
        for batteries, text in ((BATTERY, "󰁺 16%\n"), ("", "󱟩\n")):
            for color in ("", "red", "aabbcc", "#abcd", "#12é456", "#aabbcc\n", "#abc}%{F#456}",
                          "--%{F#456}", "--waybar-json"):
                with self.subTest(batteries=batteries, color=color):
                    self.assertEqual(self.battery("--polybar-status", "--neutral-color", color,
                                                  BATTERIES=batteries), text)
            for args in (("--polybar-status",), ("--polybar-status", "--neutral-color"),
                         ("--neutral-color", "", "--polybar-status")):
                with self.subTest(batteries=batteries, args=args):
                    self.assertEqual(self.battery(*args, BATTERIES=batteries), text)
        self.assertEqual(self.battery("--polybar-status", "--neutral-color", "#abc",
                                      "--warning-color", "#xyz", charge="15"), "󰁺 15%\n")

    def test_battery_polybar_reuses_single_status_snapshot_and_keeps_suspend(self):
        args = ("--polybar-status", "--error-color", "#f00")
        self.assertEqual(self.battery(*args, charge="3"), "%{F#f00}󰂎 3%%{F-}\n")
        # One status snapshot plus the existing notification check's percentage and state reads.
        self.assertEqual(self.upower_calls.read_text().splitlines(), ["-e", f"-i {BATTERY.strip()}"] * 3)
        self.assertEqual(self.battery(*args, charge="3"), "%{F#f00}󰂎 3%%{F-}\n")
        events = self.events.read_text().splitlines()
        self.assertEqual(len(events), 4)
        self.assertTrue(all(line.startswith("notify Low battery charge ") for line in events[:3]))
        self.assertEqual([line.rsplit(" ", 1)[-1] for line in events[:3]], ["10000", "10000", "0"])
        self.assertEqual(events[3], "screen-lock --suspend")

    def test_battery_legacy_markup_and_click_notification(self):
        args = ("--status", "--discharged-color", "#aa0000", "--charged-color", "#00cc00")
        self.assertEqual(self.battery(), "")
        self.assertEqual(self.battery("--icon-only"), "")
        self.assertEqual(self.battery("--status", *POLYBAR_ARGS), "󰁺 16%\n")
        self.assertEqual(self.battery(*args, "--icon-only", BATTERIES=""), "󱟩\n")
        self.assertEqual(self.battery(*args, charge="15"), '<span color="#aa0000">󰁺 15%</span>\n')
        self.assertEqual(self.battery(*args, "--icon-only", XDG_SESSION_TYPE="x11"),
                         "%{F#00cc00}󰁺 %{F-}\n")
        self.assertEqual(self.battery(*args, BATTERIES=""), "<span color='#aa0000'>󱟩</span>\n")
        self.assertEqual(self.battery("--notify"), "")
        self.assertIn("notify Battery Status Remaining time: 2 hours", self.events.read_text().splitlines())

    def test_battery_json_keeps_the_notification_and_suspend_thresholds(self):
        self.record(self.battery("--waybar-json", charge="3"))
        self.record(self.battery("--waybar-json", charge="3"))
        events = self.events.read_text().splitlines()
        self.assertEqual(len(events), 4)
        self.assertTrue(all(line.startswith("notify Low battery charge ") for line in events[:3]))
        self.assertEqual([line.rsplit(" ", 1)[-1] for line in events[:3]], ["10000", "10000", "0"])
        self.assertEqual(events[3], "screen-lock --suspend")

    def test_update_json_marks_only_known_positive_counts(self):
        self.assertEqual(self.record(self.cli("system-update.sh", "--waybar-json", UPDATE_EXIT="1")),
                         {"text": "󰮯  ", "class": "neutral"})
        for cached in ('-1', 'unavailable"\n9', ''):
            with self.subTest(cache=cached):
                self.cache.write_text(cached, encoding="utf-8")
                self.assertEqual(self.record(self.cli("system-update.sh", "--status", "--waybar-json")),
                                 {"text": "󰮯  ", "class": "neutral"})
        args = ("--waybar-json", "--force")
        output = self.cli("system-update.sh", *args, OFFICIAL_UPDATES="linux\ndbus\n",
                          AUR_UPDATES="example\n", FLATPAK_UPDATES="example\n")
        self.assertEqual(self.record(output), {"text": "󰮯 4 ", "class": "info"})
        self.assertFalse(self.events.exists())

    def test_update_legacy_markup_and_upgrade_dispatch(self):
        args = ("--status", "--updated-color", "#11aa00", "--unupdated-color", "#ccaa11")
        self.assertEqual(self.cli("system-update.sh", *args), '<span color="#11aa00">󰮯  </span>\n')
        self.assertEqual(self.cli("system-update.sh", *args, "--force", XDG_SESSION_TYPE="x11",
                                  OFFICIAL_UPDATES="linux\n"), "%{F#ccaa11}󰮯 1 %{F-}\n")
        self.assertEqual(self.cli("system-update.sh"), "")
        self.assertEqual(len(self.events.read_text().splitlines()), 1)
        self.assertTrue(self.events.read_text().startswith("kitty -e bash -c sudo yay -Syu && flatpak update -y;"))
        self.assertFalse(self.cache.exists())


if __name__ == "__main__":
    unittest.main()
