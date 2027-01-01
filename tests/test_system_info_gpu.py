"""Offline tests for the GPU sampler and its legacy panel CLI."""

import configparser
import fcntl
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace
import unittest
from unittest import mock


SCRIPT = Path(__file__).resolve().parents[1] / "home/.local/bin/system-info.py"
SPEC = importlib.util.spec_from_file_location("meowrch_system_info", SCRIPT)
system_info = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = system_info
SPEC.loader.exec_module(system_info)

# The CLI takes its production options unchanged; only its sysfs root and
# availability of optional modules differ in the child process.
CLI = """
import builtins
import os
from pathlib import Path
import runpy
import sys

script, pci, *args = sys.argv[1:]
sys.argv = [script, *args]
original_import = builtins.__import__

def without_optional_modules(name, *args, **kwargs):
    if name.lower() in ('psutil', 'gputil', 'pyamdgpuinfo'):
        with open(os.environ['IMPORT_LOG'], 'a', encoding='utf-8') as log:
            print(name, file=log)
        raise ImportError(name)
    return original_import(name, *args, **kwargs)

builtins.__import__ = without_optional_modules
main = runpy.run_path(script)['main']
main.__globals__['PCI_DEVICES'] = Path(pci)
main()
"""


class FakeClock:
    def __init__(self):
        self.now = 100.0

    def monotonic(self):
        return self.now

    def sleep(self, delay):
        self.now += delay


class SystemInfoGpuTests(unittest.TestCase):
    NVIDIA = "0000:20:00.0"
    AMD = "0000:04:00.0"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        base = Path(temporary.name)
        self.home = base / "home"
        self.runtime = base / "runtime"
        self.run_user = base / "run/user"
        self.bin = base / "bin"
        self.pci = base / "sys/bus/pci/devices"
        self.drivers = self.pci.parent / "drivers"
        for directory in (self.home, self.runtime, self.bin, self.pci, self.drivers):
            directory.mkdir(mode=0o700, parents=True)
        self.smi_log = base / "smi.log"
        self.pip_log = base / "pip.log"
        self.import_log = base / "imports.log"
        self.cache = self.runtime / "meowrch" / "system-info-gpu.json"
        self.lock = self.cache.with_suffix(".lock")
        self.ini = self.home / ".cache/meowrch/system-info.ini"
        self.env = dict(os.environ, HOME=str(self.home), XDG_RUNTIME_DIR=str(self.runtime),
                        PATH=str(self.bin), SMI_LOG=str(self.smi_log), PIP_LOG=str(self.pip_log),
                        IMPORT_LOG=str(self.import_log), SMI_OUTPUT="NVIDIA Test, 34, 51\n",
                        SMI_DELAY="0", SMI_STATUS="0")
        for patch in (mock.patch.dict(os.environ, self.env, clear=True),
                      mock.patch.object(system_info, "PCI_DEVICES", self.pci),
                      mock.patch.object(system_info, "RUN_USER", self.run_user)):
            patch.start()
            self.addCleanup(patch.stop)

    def card(self, bdf, vendor, driver, *, pci_class="0x030000", runtime="active", power="D0",
             load=None, temp=None):
        device = self.pci / bdf
        device.mkdir()
        if driver is not None:
            binding = self.drivers / driver
            binding.mkdir(exist_ok=True)
            (device / "driver").symlink_to(binding, target_is_directory=True)
        attributes = {"class": pci_class, "vendor": vendor, "power/runtime_status": runtime,
                      "power_state": power, "gpu_busy_percent": load, "hwmon/hwmon9/temp1_input": temp}
        for name, value in attributes.items():
            if value is not None:
                attr = device / name
                attr.parent.mkdir(parents=True, exist_ok=True)
                attr.write_text(f"{value}\n", encoding="utf-8")
        return device

    def executable(self, name, contents):
        script = self.bin / name
        script.write_text(contents, encoding="utf-8")
        script.chmod(0o700)

    def fake_smi(self):
        self.executable("nvidia-smi", f"#!{sys.executable} -I\n" + """\
import json
import os
import sys
import time

with open(os.environ['SMI_LOG'], 'a', encoding='utf-8') as log:
    print(json.dumps(sys.argv[1:]), file=log)
time.sleep(float(os.environ['SMI_DELAY']))
sys.stdout.write(os.environ['SMI_OUTPUT'])
sys.exit(int(os.environ['SMI_STATUS']))
""")

    def cli(self, *args, session="wayland", **env):
        result = subprocess.run([sys.executable, "-I", "-B", "-S", "-c", CLI, str(SCRIPT),
                                 str(self.pci), *args],
                                env=dict(self.env, XDG_SESSION_TYPE=session, **env),
                                capture_output=True, text=True, timeout=5)
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        return result.stdout

    def waybar(self, *args, **env):
        output = json.loads(self.cli(*args, **env))
        self.assertEqual(set(output), {"text", "tooltip"})
        return output

    def smi_calls(self):
        return [json.loads(line) for line in self.smi_log.read_text().splitlines()] if self.smi_log.exists() else []

    def stale_cache(self):
        self.cache.parent.mkdir(mode=0o700, exist_ok=True)
        self.cache.write_text(json.dumps({"sampled_at": time.monotonic() - 9,
                                          "name": "Stale GPU", "percent": 99, "temp": 99}), encoding="utf-8")

    def test_nvidia_priority_and_shared_raw_snapshot_across_panels_and_click(self):
        self.card(self.AMD, "0x1002", "amdgpu", load=16, temp=40000)
        self.card(self.NVIDIA, "0x10de", "nvidia", pci_class="0x030200")
        self.card("0000:20:00.1", "0x10de", "snd_hda_intel", pci_class="0x040300",
                  runtime="suspended", power="D3cold")
        self.fake_smi()
        colors = ("--normal-color", "#010203", "--critical-color", "#ea0000")
        self.assertEqual(self.cli("--gpu", *colors, session="x11", SMI_OUTPUT='"NVIDIA, Test", 94, 37\n'),
                         "%{F#ea0000}󰢮 94%%{F-}\n")
        snapshot = self.cache.read_bytes()
        modified = self.cache.stat().st_mtime_ns
        raw = json.loads(snapshot)
        self.assertEqual(set(raw), {"sampled_at", "name", "percent", "temp"})
        self.assertEqual((raw["name"], raw["percent"], raw["temp"]), ("NVIDIA, Test", 94, 37))
        self.assertEqual(self.waybar("--gpu", *colors), {
            "text": '<span color="#ea0000">󰢮 94%</span>',
            "tooltip": "󰢮 Name: NVIDIA, Test\n Utilization: 94%\n Temp: 37°C",
        })
        self.assertEqual(self.cli("--gpu", "--click", session="x11"), "")
        self.assertEqual(self.waybar("--gpu", *colors)["text"], '<span color="#010203">󰢮 37°C</span>')
        self.assertEqual((self.cache.read_bytes(), self.cache.stat().st_mtime_ns), (snapshot, modified))
        self.assertEqual(self.smi_calls(), [["-i", self.NVIDIA,
                                            "--query-gpu=name,utilization.gpu,temperature.gpu",
                                            "--format=csv,noheader,nounits"]])

    def test_click_only_changes_ini_when_snapshot_is_missing_or_expired(self):
        self.card(self.NVIDIA, "0x10de", "nvidia")
        self.fake_smi()
        self.assertEqual(self.cli("--gpu", "--click"), "")
        self.assertFalse(self.cache.parent.exists())
        config = configparser.ConfigParser()
        config.read(self.ini)
        self.assertEqual(config["DEFAULT"]["gpu-label-mode"], "temp")
        self.stale_cache()
        self.assertEqual(self.cli("--cpu", "--click"), "")
        snapshot = self.cache.read_bytes()
        modified = self.cache.stat().st_mtime_ns
        self.assertEqual(self.cli("--gpu", "--click"), "")
        config.read(self.ini)
        self.assertEqual(config["DEFAULT"]["gpu-label-mode"], "utilization")
        self.assertEqual(config["DEFAULT"]["cpu-label-mode"], "temp")
        self.assertEqual((self.cache.read_bytes(), self.cache.stat().st_mtime_ns), (snapshot, modified))
        self.assertEqual(self.smi_calls(), [])

    def test_amd_hwmon_matches_pci_and_unsupported_runtime_pm_in_d0(self):
        sleeping = self.card("0000:01:00.0", "0x1002", "amdgpu", runtime="suspended", power="D3hot",
                             load=88, temp=111000)
        self.card(self.AMD, "0x1002", "amdgpu", runtime="unsupported", load=0, temp=61500)
        with mock.patch.object(system_info, "_read_sysfs", wraps=system_info._read_sysfs) as read:
            self.assertEqual(system_info._probe_gpu(), system_info.GpuReadings(percent=0, temp=61.5))
        reads = [call.args[0] for call in read.call_args_list]
        self.assertNotIn(sleeping / "gpu_busy_percent", reads)
        self.assertNotIn(sleeping / "hwmon/hwmon9/temp1_input", reads)
        output = self.waybar("--gpu")
        self.assertIn("0%", output["text"])
        self.assertIn("Temp: 61.5°C", output["tooltip"])

    def test_no_telemetry_without_matching_bound_driver(self):
        self.card(self.NVIDIA, "0x10de", "nouveau")
        self.card("0000:21:00.0", "0x10de", None)
        self.card(self.AMD, "0x1002", "vfio-pci", load=50, temp=40000)
        self.card("0000:05:00.0", "0x8086", "amdgpu", load=67, temp=30000)
        with mock.patch.object(system_info, "_probe_nvidia") as nvidia, \
                mock.patch.object(system_info, "_probe_amd") as amd:
            self.assertEqual(system_info._probe_gpu(), system_info.GpuReadings())
        nvidia.assert_not_called()
        amd.assert_not_called()

    def test_second_sleeping_or_unknown_nvidia_blocks_smi(self):
        self.card(self.NVIDIA, "0x10de", "nvidia")
        # Be conservative about every NVIDIA display device, even if unbound.
        other = self.card("0000:21:00.0", "0x10de", None)
        self.card(self.AMD, "0x1002", "amdgpu", load=12, temp=40000)
        status, state = other / "power/runtime_status", other / "power_state"
        cases = (("suspended", "D0"), ("active", "D3cold"), ("unsupported", "D3hot"),
                 ("resuming", "D0"), ("error", "D0"), ("unknown", "D0"),
                 (None, "D0"), ("active", None), ("unsupported", "unknown"))
        with mock.patch.object(system_info, "_probe_nvidia") as nvidia:
            for runtime_status, power_state in cases:
                with self.subTest(runtime=runtime_status, power=power_state):
                    for attr, value in ((status, runtime_status), (state, power_state)):
                        if value is None:
                            attr.unlink(missing_ok=True)
                        else:
                            attr.write_text(value, encoding="utf-8")
                    self.assertEqual(system_info._probe_gpu(), system_info.GpuReadings(percent=12, temp=40))
            nvidia.assert_not_called()

    def test_partial_nvidia_still_has_priority_and_zero_is_valid(self):
        self.card(self.NVIDIA, "0x10de", "nvidia", runtime="unsupported")
        self.card(self.AMD, "0x1002", "amdgpu", load=70, temp=96000)
        self.fake_smi()
        output = self.waybar("--gpu", SMI_OUTPUT="[N/A], 0, [Not Supported]\n")
        self.assertIn("0%", output["text"])
        self.assertIn("Name: N/A", output["tooltip"])
        self.assertIn("Temp: N/A", output["tooltip"])
        self.assertNotIn("N/A°C", output["tooltip"])
        self.cli("--gpu", "--click")
        self.assertEqual(self.waybar("--gpu")["text"], '<span color="#a6e3a1">󰢮 N/A</span>')
        self.assertEqual(len(self.smi_calls()), 1)

    def test_partial_amd_can_report_zero_temperature_or_load(self):
        device = self.card(self.AMD, "0x1002", "amdgpu", load="bad", temp=0)
        self.assertEqual(system_info._probe_gpu(), system_info.GpuReadings(temp=0))
        output = self.waybar("--gpu")
        self.assertIn("󰢮 N/A", output["text"])
        self.assertIn("Utilization: N/A\n Temp: 0°C", output["tooltip"])
        (device / "hwmon/hwmon9/temp1_input").unlink()
        (device / "gpu_busy_percent").write_text("0\n", encoding="utf-8")
        self.assertEqual(system_info._probe_gpu(), system_info.GpuReadings(percent=0))

    def test_smi_missing_timeout_nonzero_and_malformed_are_unavailable(self):
        self.card(self.NVIDIA, "0x10de", "nvidia")
        cases = (None, {"SMI_DELAY": "2"}, {"SMI_STATUS": "1"}, {"SMI_OUTPUT": "broken CSV\n"},
                 {"SMI_OUTPUT": "NVIDIA Test, 32, 50\nWrong GPU, 93, 92\n"},
                 {"SMI_OUTPUT": "NVIDIA Test, nan, inf\n"})
        for env in cases:
            with self.subTest(env=env):
                self.cache.unlink(missing_ok=True)
                if env is not None:
                    self.fake_smi()
                output = self.waybar("--gpu", **(env or {}))
                self.assertEqual(output["text"], '<span color="#a6e3a1">󰢮 N/A</span>')
                self.assertIn("Utilization: N/A\n Temp: N/A", output["tooltip"])
                self.assertNotIn("N/A%", output["tooltip"])
                self.assertNotIn("N/A°C", output["tooltip"])
        self.assertEqual(len(self.smi_calls()), len(cases) - 1)

    def test_amd_fallback_after_failed_nvidia_probe(self):
        self.card(self.NVIDIA, "0x10de", "nvidia")
        self.card(self.AMD, "0x1002", "amdgpu", load=86, temp=85000)
        self.fake_smi()
        output = self.waybar("--gpu", SMI_STATUS="1")
        self.assertIn("86%", output["text"])
        self.assertIn("Temp: 85°C", output["tooltip"])
        self.assertEqual(len(self.smi_calls()), 1)

    def test_ttl_for_metrics_and_unavailable_and_corrupt_snapshot(self):
        clock = FakeClock()
        metrics = system_info.GpuReadings(percent=0)
        unavailable = system_info.GpuReadings(name="Unavailable metrics")
        refreshed = system_info.GpuReadings(temp=0)
        with mock.patch.object(system_info, "time", clock), \
                mock.patch.object(system_info, "_probe_gpu", side_effect=[metrics, unavailable, refreshed, metrics]) as probe:
            self.assertEqual(system_info._get_gpu_readings(), metrics)
            clock.now = 102.999
            self.assertEqual(system_info._get_gpu_readings(), metrics)
            self.assertEqual(probe.call_count, 1)
            clock.now = 103.0
            self.assertEqual(system_info._get_gpu_readings(), unavailable)
            clock.now = 110.999
            self.assertEqual(system_info._get_gpu_readings(), unavailable)
            self.assertEqual(probe.call_count, 2)
            clock.now = 111.0
            self.assertEqual(system_info._get_gpu_readings(), refreshed)
            self.cache.write_text("{not-json", encoding="utf-8")
            self.assertEqual(system_info._get_gpu_readings(), metrics)
            self.assertEqual(probe.call_count, 4)

    def test_unset_runtime_dir_uses_only_existing_private_run_user(self):
        os.environ.pop("XDG_RUNTIME_DIR")
        runtime = self.run_user / str(os.getuid())
        readings = system_info.GpuReadings(percent=81)
        with mock.patch.object(system_info, "_probe_gpu", return_value=readings) as probe:
            self.assertEqual(system_info._get_gpu_readings(), system_info.GpuReadings())
            self.assertFalse(runtime.exists())
            runtime.mkdir(mode=0o755, parents=True)
            self.assertEqual(system_info._get_gpu_readings(), system_info.GpuReadings())
            probe.assert_not_called()
            self.assertFalse((runtime / "meowrch").exists())
            runtime.chmod(0o700)
            self.assertEqual(system_info._get_gpu_readings(), readings)
            probe.assert_called_once_with()
        cache_dir = runtime / "meowrch"
        self.assertEqual(stat.S_IMODE(cache_dir.stat().st_mode), 0o700)
        self.assertEqual({entry.name for entry in cache_dir.iterdir()}, {self.cache.name, self.lock.name})
        for entry in cache_dir.iterdir():
            self.assertEqual(stat.S_IMODE(entry.stat().st_mode), 0o600)

    def test_concurrent_processes_refresh_empty_and_expired_snapshot_once(self):
        self.card(self.NVIDIA, "0x10de", "nvidia")
        self.fake_smi()
        for expired in (False, True):
            with self.subTest(expired=expired):
                if expired:
                    self.stale_cache()
                self.smi_log.unlink(missing_ok=True)
                with ThreadPoolExecutor(max_workers=2) as pool:
                    first = pool.submit(self.waybar, "--gpu", SMI_DELAY="0.25")
                    deadline = time.monotonic() + 3
                    while not self.smi_log.exists() and time.monotonic() < deadline:
                        time.sleep(0.005)
                    self.assertTrue(self.smi_log.exists())
                    second = pool.submit(self.waybar, "--gpu", SMI_OUTPUT="Unexpected extra probe, 98, 98\n")
                    output = first.result()
                    self.assertEqual(second.result(), output)
                self.assertIn("34%", output["text"])
                self.assertEqual(len(self.smi_calls()), 1)

    def test_lock_rechecks_ttl_after_another_process_publishes(self):
        self.stale_cache()
        readings = system_info.GpuReadings(percent=27)
        flock = fcntl.flock

        def publish_then_acquire(fd, flags):
            system_info._publish_gpu_cache(self.cache, readings)
            flock(fd, flags)

        with mock.patch.object(fcntl, "flock", side_effect=publish_then_acquire) as lock, \
                mock.patch.object(system_info, "_probe_gpu") as probe:
            self.assertEqual(system_info._get_gpu_readings(), readings)
            lock.assert_called_once()
            probe.assert_not_called()

    def test_busy_or_unusable_lock_does_not_repeat_probe(self):
        self.stale_cache()
        before = self.cache.read_bytes()
        clock = FakeClock()
        with mock.patch.object(system_info, "time", clock), mock.patch.object(system_info, "_probe_gpu") as probe:
            # Expired relative to the fake clock, irrespective of machine uptime.
            clock.now = json.loads(before)["sampled_at"] + 9
            start = clock.now
            with self.lock.open("wb") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                self.assertEqual(system_info._get_gpu_readings(), system_info.GpuReadings())
            self.assertAlmostEqual(clock.now - start, 0.6, places=6)
            self.lock.unlink()
            self.lock.mkdir()
            self.assertEqual(system_info._get_gpu_readings(), system_info.GpuReadings())
            probe.assert_not_called()
        self.assertEqual(self.cache.read_bytes(), before)

    def test_failed_atomic_publish_keeps_snapshot_and_removes_temp_file(self):
        self.stale_cache()
        before = self.cache.read_bytes()
        readings = system_info.GpuReadings(temp=70)
        with mock.patch.object(system_info, "_probe_gpu", return_value=readings), \
                mock.patch.object(system_info.os, "replace", side_effect=OSError("unwritable")) as replace:
            self.assertEqual(system_info._get_gpu_readings(), readings)
            replace.assert_called_once()
            source, dest = replace.call_args.args
            self.assertEqual((Path(source).parent, dest), (self.cache.parent, self.cache))
        self.assertFalse(Path(source).exists())
        self.assertEqual(self.cache.read_bytes(), before)

    def test_no_pip_and_psutil_only_needed_for_legacy_cpu_ram(self):
        self.executable("pip", '#!/bin/sh\nprintf "called\\n" >> "$PIP_LOG"\n')
        self.waybar("--gpu")
        self.assertEqual(self.cli("--gpu", "--click"), "")
        self.assertEqual(self.cli("--cpu", "--click"), "")
        self.assertFalse(self.import_log.exists())
        cpu = self.waybar("--cpu")
        self.assertEqual(cpu["text"], '<span color="#a6e3a1">󰍛 N/A</span>')
        self.assertIn("Utilization: N/A\n Temp: N/A", cpu["tooltip"])
        ram = self.waybar("--ram")
        self.assertEqual(ram["text"], '<span color="#a6e3a1">󰾆  N/A</span>')
        self.assertIn("Utilization: N/A", ram["tooltip"])
        self.assertNotIn("GB", ram["tooltip"])
        self.assertEqual(self.import_log.read_text().splitlines(), ["psutil", "psutil"])
        self.assertFalse(self.pip_log.exists())

    def test_legacy_cpu_and_ram_metrics_with_psutil_stub(self):
        stub = SimpleNamespace(cpu_percent=mock.Mock(return_value=94.7),
                               sensors_temperatures=lambda: {"coretemp": [SimpleNamespace(current=69.5)]},
                               virtual_memory=lambda: SimpleNamespace(total=8 * 1024 ** 3, used=3 * 10 ** 9, percent=35))
        with mock.patch.dict(sys.modules, {"psutil": stub}):
            cpu = system_info.get_cpu_info("utilization")
            self.assertEqual((cpu["text"], cpu["critical"]), ("󰍛 94%", True))
            self.assertIn(" Temp: 69°C", cpu["tooltip"])
            stub.cpu_percent.assert_called_once_with(interval=1)
            self.assertEqual(system_info.get_ram_info()["text"], "󰾆  2.79 GB")

    def test_ram_usage_units_and_critical_thresholds(self):
        stub = SimpleNamespace(
            virtual_memory=lambda: SimpleNamespace(
                total=16 * 1024 ** 3,
                used=15 * 1024 ** 3,
                percent=93.8
            )
        )
        with mock.patch.dict(sys.modules, {"psutil": stub}):
            ram = system_info.get_ram_info()
            self.assertIn("15.0/16.0 GB", ram["tooltip"])
            self.assertTrue(ram["critical"])

    def test_waybar_json_warns_for_the_displayed_metric_only(self):
        device = self.card(self.AMD, "0x1002", "amdgpu", load=90, temp=89000)
        args = ("--gpu", "--waybar-json")
        output = json.loads(self.cli(*args))
        self.assertEqual(output, {
            "text": "󰢮 90% !",
            "tooltip": "󰢮 Name: N/A\n Utilization: 90%\n Temp: 89°C",
            "class": "warning",
        })
        self.assertEqual(self.cli("--gpu", "--click"), "")
        output = json.loads(self.cli(*args))
        self.assertEqual((output["text"], output["class"]), ("󰢮 89°C", "neutral"))

        sensor = device / "hwmon/hwmon9/temp1_input"
        for value, expected in (("90000", ("󰢮 90°C !", "warning")),
                                ("bad", ("󰢮 N/A", "neutral"))):
            with self.subTest(sensor=value):
                self.cache.unlink()
                sensor.write_text(value, encoding="utf-8")
                output = json.loads(self.cli(*args))
                self.assertEqual((output["text"], output["class"]), expected)
        self.assertEqual(self.smi_calls(), [])

    def test_icon_thresholds_are_unchanged(self):
        for value, percent, temp, critical in ((39, "󰾆 ", " ", False), (40, "󰾅 ", " ", False),
                                               (69, "󰾅 ", " ", False), (70, "󰓅 ", " ", False),
                                               (89, "󰓅 ", " ", False), (90, " ", " ", True)):
            with self.subTest(value=value):
                self.assertEqual(system_info.get_icon(value, value),
                                 system_info.ValIcons(percent, critical, temp, critical))


if __name__ == "__main__":
    unittest.main()
