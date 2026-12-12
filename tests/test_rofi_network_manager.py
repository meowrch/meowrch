"""Exercise the Rofi Wi-Fi menu with an allowlisted PATH and a fake XDG session."""

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "home/.local/bin/rofi-menus/network-manager.sh"
DEVICE = "wlp2s0"
OTHER_DEVICE = "wlx1234"
BSSID = "02:00:00:00:00:01"
OTHER_BSSID = "02:00:00:00:00:02"
UUID = "11111111-1111-4111-8111-111111111111"
OTHER_UUID = "22222222-2222-4222-8222-222222222222"
CONNECT, DISCONNECT, FORGET = "󰸋  Connect", "  Disconnect", "  Forget"
RETRY = "󰸋  Retry in terminal"
REFRESH = "󰑐  Refresh"
WIFI_MENU = "󱓥 Manage Wi-Fi"
WIFI_PROMPT = "Wi-Fi SSID (Ctrl+R = refresh): "

# Every fake command consumes exactly one expected invocation. No mock executes its arguments.
MOCK = """
import json
import os
from pathlib import Path
import sys

log = Path(os.environ['CALL_LOG'])
index = len(log.read_text().splitlines()) if log.exists() else 0
name = Path(sys.argv[0]).name
actual = [name, *sys.argv[1:]]
if name == 'rofi':
    menu = sys.stdin.read()
with log.open('a') as file:
    print(json.dumps(actual), file=file)
steps = json.loads(Path(os.environ['FIXTURE']).read_text())
if index >= len(steps) or actual != steps[index]['argv']:
    sys.exit(98)
step = steps[index]
if 'menu' in step and menu != step['menu']:
    Path(os.environ['CALL_LOG'] + '.bad-menu').write_text(repr(menu))
    sys.exit(98)
print(step['out'], end='')
print(step['err'], end='', file=sys.stderr)
sys.exit(step['code'])
"""


def command(*argv, out="", err="", code=0):
    return {"argv": list(argv), "out": out, "err": err, "code": code}


def rofi(prompt, reply, *flags, rows=None, code=0, after_prompt=()):
    step = command("rofi", "-dmenu", *flags, "-p", prompt, *after_prompt, out=reply + "\n", code=code)
    if rows is not None:
        step["menu"] = "\n".join(rows) + "\n"
    return step


def terse(*values):
    return ":".join(value.replace("\\", "\\\\").replace(":", "\\:") for value in values) + "\n"


def ap(ssid, *, security="WPA2", device=DEVICE, bssid=BSSID, active=" "):
    return terse(active, "80", security, device, bssid, ssid)


def start(reply=WIFI_MENU, *, code=0, radio="enabled"):
    return [
        command("pgrep", "-x", "NetworkManager"),
        command("nmcli", "-t", "-f", "WIFI", "general", out=radio + "\n"),
        rofi(" Network Management: ", reply, "-no-custom", code=code, rows=(
            ["󱛅  Disable Wi-Fi", WIFI_MENU, "󱓥 Manage Ethernet"] if radio == "enabled"
            else ["󱚽  Enable Wi-Fi", "󱓥 Manage Ethernet"]
        )),
    ]


def pick_network(networks, reply="0", *, rows=None, code=0):
    lines = [line for line in networks.splitlines() if line]
    has_active = any(line.startswith("*:") for line in lines)
    selected_row = (2 if len(lines) > 1 else 1) if has_active else 1
    if rows is not None:
        rows = [REFRESH, *rows]
    return [
        command("nmcli", "-t", "-e", "yes", "-f", "IN-USE,SIGNAL,SECURITY,DEVICE,BSSID,SSID",
                "device", "wifi", "list", "--rescan", "auto", out=networks),
        rofi(WIFI_PROMPT, reply, "-no-custom", "-format", "i", "-i", "-selected-row", str(selected_row),
             after_prompt=("-kb-custom-1", "ctrl+r"), rows=rows, code=code),
    ]


def choose_action(reply, *, primary=CONNECT, code=0):
    return rofi("Action: ", reply, "-no-custom", rows=[primary, FORGET], code=code)


def profiles(*rows):
    return command("nmcli", "-t", "-e", "yes", "-f", "UUID,TYPE,DEVICE,NAME",
                   "connection", "show", out="".join(terse(*row) for row in rows))


def profile(uuid, ssid, bound=""):
    return command("nmcli", "-e", "no", "-g", "connection.interface-name,802-11-wireless.ssid",
                   "connection", "show", "uuid", uuid, out=f"{bound}\n{ssid}\n")


def activate(uuid=UUID, **result):
    return command("nmcli", "connection", "up", "uuid", uuid, "ifname", DEVICE, "ap", BSSID, **result)


def active_network(*rows, device=DEVICE):
    return command("nmcli", "-t", "-e", "yes", "-f", "IN-USE,SSID", "device", "wifi", "list",
                   "--rescan", "no", "ifname", device, out="".join(terse(*row) for row in rows))


def notify(title, message):
    return command("notify-send", "--", title, message)


def connected(ssid):
    return notify("Connection Established", f'You are now connected to the Wi-Fi network "{ssid}".')


def terminal(ssid, bssid=BSSID, device=DEVICE, **result):
    return command("kitty", "--class", "meowrch-wifi-password",
                   "--title", f"Connect to {ssid} ({device})",
                   "-o", "remember_window_size=no",
                   "-o", "initial_window_width=420",
                   "-o", "initial_window_height=140",
                   "-e", "nmcli", "--ask", "device", "wifi", "connect", bssid, "ifname", device, **result)


class RofiNetworkTests(unittest.TestCase):
    def cli(self, steps, *args, session="wayland", code=0, stdout=""):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            env = {"PATH": str(bin_dir), "XDG_SESSION_TYPE": session, "LC_ALL": "C.UTF-8"}
            for key in ("HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR", "TMPDIR"):
                path = root / key
                path.mkdir(mode=0o700)
                env[key] = str(path)
            # The bar configurations invoke `sh` (Bash on Arch). Only grep is real, for --status.
            (bin_dir / "sh").symlink_to(shutil.which("bash"))
            (bin_dir / "grep").symlink_to(shutil.which("grep"))
            for name in ("nmcli", "rofi", "pgrep", "notify-send", "kitty", "sudo", "systemctl"):
                stub = bin_dir / name
                stub.write_text(f"#!{sys.executable} -I\n" + MOCK, encoding="utf-8")
                stub.chmod(0o700)
            log, fixture = root / "calls.jsonl", root / "fixture.json"
            fixture.write_text(json.dumps(steps), encoding="utf-8")
            env.update(CALL_LOG=str(log), FIXTURE=str(fixture))
            result = subprocess.run([bin_dir / "sh", SCRIPT, *args], env=env, cwd=root,
                                    capture_output=True, text=True, timeout=10)
            actual = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            self.assertEqual(actual, [step["argv"] for step in steps])
            bad_menu = log.with_suffix(".jsonl.bad-menu")
            self.assertFalse(bad_menu.exists(), bad_menu.read_text() if bad_menu.exists() else "")
            self.assertEqual(result.returncode, code, result.stderr)
            self.assertEqual(result.stderr, "")
            self.assertEqual(result.stdout, stdout)
            self.assertFalse((root / "marker").exists(), "menu text was executed")

    def test_saved_uuid_uses_actual_ssid_instead_of_name(self):
        ssid = r" Office:\floor 2 "
        self.cli([
            *start(), *pick_network(ap(ssid), "1", rows=[f"󰤪  {ssid}"]), choose_action(CONNECT),
            profiles((OTHER_UUID, "802-11-wireless", "", ssid),
                     (UUID, "802-11-wireless", "", r"Team:\profile")),
            profile(OTHER_UUID, "Different SSID"), profile(UUID, ssid, DEVICE),
            activate(out="Verbunden\n"), connected(ssid),
        ])

    def test_open_network_uses_selected_bssid_and_interface_without_password(self):
        # The adapter suffix disambiguates two rows with a MAC-like SSID.
        ssid = "12:34:56:78:9A:BC"
        self.cli([
            *start(), *pick_network(ap(ssid, security="--", device=OTHER_DEVICE, bssid=OTHER_BSSID)
                                    + ap(ssid, security=""), "2",
                                    rows=[f"󰤨  {ssid} ({OTHER_DEVICE})", f"󰤨  {ssid} ({DEVICE})"]),
            choose_action(CONNECT), profiles(),
            command("nmcli", "device", "wifi", "connect", BSSID, "ifname", DEVICE), connected(ssid),
        ])

    def test_new_protected_network_uses_literal_data_and_checks_active_ssid(self):
        ssid = r'''-Wi:\n '"$( : >marker) '''
        self.cli([
            *start(), *pick_network(ap(ssid, bssid=OTHER_BSSID), "1", rows=[f"󰤪  {ssid}"]), choose_action(CONNECT), profiles(),
            active_network(), terminal(ssid, bssid=OTHER_BSSID), active_network((" ", "Other"), ("*", ssid)), connected(ssid),
        ])

    def test_closing_terminal_without_new_target_is_not_success(self):
        ssid = "New password network"
        for active in ((), (("*", "Other network"),)):
            with self.subTest(active=active):
                self.cli([
                    *start(), *pick_network(ap(ssid), "1"), choose_action(CONNECT), profiles(),
                    active_network(), terminal(ssid), active_network(*active),
                ])
        self.cli([
            *start(), *pick_network(ap(ssid) + ap(ssid, bssid=OTHER_BSSID, active="*"), "2"),
            choose_action(CONNECT), profiles(), active_network(("*", ssid)), terminal(ssid),
        ])

    def test_failed_activation_reports_stderr_and_requires_retry(self):
        ssid = "Saved Wi-Fi"
        error = "Error: Secrets were required, but not provided."
        for reply, code in ((RETRY, 0), ("Cancel", 0), (RETRY, 1)):
            with self.subTest(reply=reply, code=code):
                tail = []
                if reply == RETRY and not code:
                    tail = [active_network(), terminal(ssid), active_network(("*", ssid)), connected(ssid)]
                self.cli([
                    *start(), *pick_network(ap(ssid), "1"), choose_action(CONNECT),
                    profiles((UUID, "802-11-wireless", "", "Renamed profile")), profile(UUID, ssid),
                    activate(out="successfully activated\n", err=error + "\n", code=4), notify("Error", error),
                    rofi("Connection failed: ", reply, "-no-custom", rows=[RETRY, "Cancel"], code=code), *tail,
                ])

    def test_cancel_or_invalid_selection_does_not_act(self):
        networks = ap("First") + ap("Last", device=OTHER_DEVICE, bssid=OTHER_BSSID)
        for reply, code in (("0", 1), ("-1", 0), ("3", 0), ("x[$(: >marker)]", 0)):
            with self.subTest(reply=reply, code=code):
                self.cli([*start(), *pick_network(networks, reply, code=code)])
        self.cli([*start(), *pick_network(networks, "1"), choose_action(CONNECT, code=1)])

    def test_refresh_row_rescans_and_reopens_menu(self):
        networks = ap("One") + ap("Two")
        rows = ["󰤪  One", "󰤪  Two"]
        self.cli([
            *start(), *pick_network(networks, "0", rows=rows),
            command("nmcli", "-t", "-e", "yes", "-f", "IN-USE,SIGNAL,SECURITY,DEVICE,BSSID,SSID",
                    "device", "wifi", "list", "--rescan", "yes", out=networks),
            rofi(WIFI_PROMPT, "", "-no-custom", "-format", "i", "-i", "-selected-row", "1",
                 after_prompt=("-kb-custom-1", "ctrl+r"), rows=[REFRESH, *rows], code=1),
        ])

    def test_ctrl_r_rescans_and_reopens_menu(self):
        networks = ap("One")
        rows = ["󰤪  One"]
        self.cli([
            *start(), *pick_network(networks, "", rows=rows, code=10),
            command("nmcli", "-t", "-e", "yes", "-f", "IN-USE,SIGNAL,SECURITY,DEVICE,BSSID,SSID",
                    "device", "wifi", "list", "--rescan", "yes", out=networks),
            rofi(WIFI_PROMPT, "", "-no-custom", "-format", "i", "-i", "-selected-row", "1",
                 after_prompt=("-kb-custom-1", "ctrl+r"), rows=[REFRESH, *rows], code=1),
        ])

    def test_disconnect_only_selected_adapter_and_still_active_ssid(self):
        ssid = "Same SSID"
        networks = ap(ssid, active="*") + ap(ssid, device=OTHER_DEVICE, bssid=OTHER_BSSID, active="*")
        actions = [*start(), *pick_network(networks, "2"), choose_action(DISCONNECT, primary=DISCONNECT)]
        self.cli([
            *actions, active_network(("*", ssid), device=OTHER_DEVICE),
            command("nmcli", "device", "disconnect", OTHER_DEVICE),
            notify("Disconnected", f"You have been disconnected from {ssid}."),
        ])
        self.cli([*actions, active_network(("*", "Now a different network"), device=OTHER_DEVICE)])

    def test_connected_network_is_listed_first(self):
        # The active row moves to index 0 even when nmcli reports it later.
        networks = ap("Other network") + ap("Active network", active="*")
        self.cli([
            *start(), *pick_network(networks, "1"), choose_action(DISCONNECT, primary=DISCONNECT),
            active_network(("*", "Active network")),
            command("nmcli", "device", "disconnect", DEVICE),
            notify("Disconnected", "You have been disconnected from Active network."),
        ])

    def test_forget_uses_active_profile_or_explicit_profile_selection(self):
        ssid = "Shared SSID"
        keep = (OTHER_UUID, "802-11-wireless", OTHER_DEVICE, ssid)
        target = (UUID, "802-11-wireless", DEVICE, "My profile")
        self.cli([
            *start(), *pick_network(ap(ssid, active="*"), "1"), choose_action(FORGET, primary=DISCONNECT),
            profiles(keep, target), profile(UUID, ssid), command("nmcli", "connection", "delete", "uuid", UUID),
            notify("Forgotten", f"The network {ssid} has been forgotten."),
        ])
        self.cli([
            *start(), *pick_network(ap(ssid), "1"), choose_action(FORGET),
            profiles((UUID, "802-11-wireless", "", "My profile"), (OTHER_UUID, "802-11-wireless", "", ssid)),
            profile(UUID, ssid), profile(OTHER_UUID, ssid),
            rofi("Wi-Fi profile: ", "1", "-no-custom", "-format", "i",
                 rows=[f"My profile ({UUID})", f"{ssid} ({OTHER_UUID})"]),
            command("nmcli", "connection", "delete", "uuid", OTHER_UUID),
            notify("Forgotten", f"The network {ssid} has been forgotten."),
        ])

    def test_main_menu_does_not_scan_or_start_networkmanager(self):
        self.cli(start(code=1))
        self.cli(start(reply="", code=1, radio="disabled"))
        self.cli([
            command("pgrep", "-x", "NetworkManager", code=1), notify("Error", "NetworkManager is not running."),
        ])

    def test_legacy_status_output_and_exit_code(self):
        status = [
            command("nmcli", "-t", "-f", "TYPE,STATE", "device", "status", out="wifi:connected\n"),
            command("nmcli", "-t", "-f", "TYPE,STATE", "device", "status", out="wifi:connected\n"),
            command("nmcli", "--terse", "--fields", "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list",
                    "--rescan", "no", out="*:80:WPA2:Test\n"),
        ]
        args = ("--status", "--disabled-color", "#234", "--enabled-color", "#123")
        self.cli(status, *args, code=1, stdout='<span color="#123">󰤪 </span>\n')
        self.cli(status, *args, code=1, session="x11", stdout="%{F#123}󰤪 %{F-}\n")


if __name__ == "__main__":
    unittest.main()
