import argparse
import configparser
import csv
import fcntl
import json
import math
import os
import stat
import subprocess
import tempfile
import time
from dataclasses import asdict, dataclass
from os.path import expandvars
from pathlib import Path


# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX (Modified by K1rsN7)
# Github: https://github.com/DIMFLIX


@dataclass
class ValIcons:
	percent_icon: str
	percent_critical: bool
	temp_icon: str
	temp_critical: bool


def get_icon(percent_val: int, temp_val: int) -> ValIcons:
	percent_critical = False
	temp_critical = False

	if percent_val < 40:
		percent_icon = "󰾆 "
	elif percent_val < 70:
		percent_icon = "󰾅 "
	elif percent_val < 90:
		percent_icon = "󰓅 "
	else:
		percent_critical = True
		percent_icon = " "

	if temp_val < 40:
		temp_icon = " "
	elif temp_val < 70:
		temp_icon = " "
	elif temp_val < 90:
		temp_icon = " "
	else:
		temp_critical = True
		temp_icon = " "

	return ValIcons(percent_icon, percent_critical, temp_icon, temp_critical)


def _metric_text(value, unit: str) -> str:
	return "N/A" if value is None else f"{value:g}{unit}"


def _processor_info(icon, label_mode, name, percent, temp):
	icons = get_icon(percent or 0, temp or 0)
	percent_text = _metric_text(percent, "%")
	temp_text = _metric_text(temp, "°C")
	is_temp = label_mode == "temp"
	return {
		'text': f"{icon} {temp_text if is_temp else percent_text}",
		'tooltip': (
			f"{icon} Name: {name or 'N/A'}\n"
			f"{icons.percent_icon}Utilization: {percent_text}\n{icons.temp_icon}Temp: {temp_text}"
		),
		'critical': icons.temp_critical if is_temp else icons.percent_critical
	}


def _load_psutil():
	try:
		import psutil
		return psutil
	except (ImportError, OSError):
		return None


def get_cpu_info(label_mode: str):
	"""
	label_mode: str = utilization - Вывод загруженности в процентах
	label_mode: str = temp - Вывод температуры в градусах Цельсия
	"""
	cpu_name = cpu_percent = cpu_temp = None
	try:
		with open("/proc/cpuinfo", "r", encoding="utf-8") as cpu_info:
			for line in cpu_info:
				key, _, value = line.partition(":")
				if key.strip() == "model name":
					cpu_name = value.strip()
					break
	except (OSError, UnicodeError):
		pass

	psutil = _load_psutil()
	if psutil is not None:
		try:
			cpu_percent = int(psutil.cpu_percent(interval=1))
		except (AttributeError, OSError, TypeError, ValueError, OverflowError):
			pass
		try:
			cpu_temp = int(psutil.sensors_temperatures()['coretemp'][0].current)
		except (AttributeError, KeyError, IndexError, OSError, TypeError, ValueError, OverflowError):
			pass

	return _processor_info("󰍛", label_mode, cpu_name, cpu_percent, cpu_temp)


def get_ram_info():
	psutil = _load_psutil()
	try:
		svmem = psutil.virtual_memory() if psutil is not None else None
	except (AttributeError, OSError):
		svmem = None
	if svmem is None:
		return {
			'text': "󰾆  N/A",
			'tooltip': "󰾆 Percent Utilization: N/A\n  Utilization: N/A",
			'critical': False
		}

	total = str(round(svmem.total / (1024.0 ** 3), 2))
	used = round(svmem.used / (1024.0 ** 3), 2)
	icons = get_icon(svmem.percent, 0)
	icon = icons.percent_icon
	return {
		'text': f"{icon} {str(used)} GB",
		'tooltip': f"{icon}Percent Utilization: {svmem.percent}%\n  Utilization: {str(used)}/{total} GB",
		'critical': icons.percent_critical
	}


PCI_DEVICES = Path("/sys/bus/pci/devices")
RUN_USER = Path("/run/user")


@dataclass(frozen=True)
class GpuReadings:
	name: str | None = None
	percent: float | None = None
	temp: float | None = None

	@property
	def has_metrics(self) -> bool:
		return self.percent is not None or self.temp is not None


def _read_sysfs(path: Path) -> str:
	try:
		return path.read_text(encoding="utf-8").strip()
	except (OSError, UnicodeError):
		return ""


def _bound_driver(device: Path) -> str:
	try:
		return (device / "driver").resolve(strict=True).name
	except (OSError, RuntimeError):
		return ""


def _gpu_awake(device: Path) -> bool:
	return (
		_read_sysfs(device / "power/runtime_status") in ("active", "unsupported")
		and _read_sysfs(device / "power_state") == "D0"
	)


def _number(text: str) -> float | None:
	try:
		value = float(text)
	except ValueError:
		return None
	return value if math.isfinite(value) else None


def _gpu_percent(text: str) -> float | None:
	value = _number(text)
	return value if value is not None and 0 <= value <= 100 else None


def _probe_nvidia(device: Path) -> GpuReadings:
	try:
		result = subprocess.run([
			"nvidia-smi", "-i", device.name,
			"--query-gpu=name,utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"
		], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=0.5, check=True)
		rows = list(csv.reader(result.stdout.splitlines(), skipinitialspace=True, strict=True))
	except (OSError, subprocess.SubprocessError, UnicodeError, csv.Error):
		return GpuReadings()
	if len(rows) != 1 or len(rows[0]) != 3:
		return GpuReadings()
	name, percent, temp = (field.strip() for field in rows[0])
	if not name or name.startswith("[") or name.casefold() in ("n/a", "not supported"):
		name = None
	return GpuReadings(name, _gpu_percent(percent), _number(temp))


def _probe_amd(device: Path) -> GpuReadings:
	percent = _gpu_percent(_read_sysfs(device / "gpu_busy_percent"))
	try:
		for sensor in sorted((device / "hwmon").glob("hwmon*/temp1_input")):
			millidegrees = _number(_read_sysfs(sensor))
			if millidegrees is not None:
				return GpuReadings(percent=percent, temp=millidegrees / 1000)
	except OSError:
		pass
	return GpuReadings(percent=percent)


def _probe_gpu() -> GpuReadings:
	try:
		devices = sorted(PCI_DEVICES.iterdir())
	except OSError:
		return GpuReadings()

	nvidia = []
	amd = []
	for device in devices:
		try:
			if int(_read_sysfs(device / "class"), 16) >> 16 != 0x03:
				continue
		except ValueError:
			continue
		vendor = _read_sysfs(device / "vendor")
		if vendor == "0x10de":
			nvidia.append(device)
		elif vendor == "0x1002":
			amd.append(device)

	readings = GpuReadings()
	selected = next((device for device in nvidia if _bound_driver(device) == "nvidia"), None)
	# Shared NVIDIA initialization can touch other GPUs even with a targeted -i.
	if selected is not None and all(_gpu_awake(device) for device in nvidia):
		readings = _probe_nvidia(selected)
		if readings.has_metrics:
			return readings
	for device in amd:
		if _bound_driver(device) == "amdgpu" and _gpu_awake(device):
			amd_readings = _probe_amd(device)
			if amd_readings.has_metrics:
				return amd_readings
	return readings


def _private_dir(path: Path) -> bool:
	info = path.lstat()
	return stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and not info.st_mode & 0o077


def _gpu_cache_dir() -> Path | None:
	xdg_runtime = os.environ.get("XDG_RUNTIME_DIR")
	runtime = Path(xdg_runtime) if xdg_runtime else RUN_USER / str(os.getuid())
	try:
		if not runtime.is_absolute() or not _private_dir(runtime):
			return None
		directory = runtime / "meowrch"
		directory.mkdir(mode=0o700, exist_ok=True)
		return directory if _private_dir(directory) else None
	except OSError:
		return None


def _read_gpu_cache(path: Path) -> GpuReadings | None:
	try:
		data = json.loads(path.read_text(encoding="utf-8"))
		sampled_at = data["sampled_at"]
		if type(sampled_at) not in (int, float):
			return None
		readings = GpuReadings(data["name"], data["percent"], data["temp"])
		if readings.name is not None and not isinstance(readings.name, str):
			return None
		for value in (readings.percent, readings.temp):
			if value is not None and (type(value) not in (int, float) or not math.isfinite(value)):
				return None
		ttl = 3 if readings.has_metrics else 8
		if 0 <= time.monotonic() - sampled_at < ttl:
			return readings
	except (OSError, ValueError, TypeError, KeyError, OverflowError):
		pass
	return None


def _publish_gpu_cache(path: Path, readings: GpuReadings):
	fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
	try:
		with os.fdopen(fd, "w", encoding="utf-8") as snapshot:
			json.dump({"sampled_at": time.monotonic(), **asdict(readings)}, snapshot)
		os.replace(tmp, path)
	finally:
		Path(tmp).unlink(missing_ok=True)


def _wait_for_gpu_cache(path: Path) -> GpuReadings:
	deadline = time.monotonic() + 0.6
	while True:
		readings = _read_gpu_cache(path)
		if readings is not None:
			return readings
		remaining = deadline - time.monotonic()
		if remaining <= 0:
			return GpuReadings()
		time.sleep(min(0.025, remaining))


def _get_gpu_readings() -> GpuReadings:
	directory = _gpu_cache_dir()
	if directory is None:
		# Don't run uncoordinated probes if no private runtime storage is usable.
		return GpuReadings()
	path = directory / "system-info-gpu.json"
	readings = _read_gpu_cache(path)
	if readings is not None:
		return readings

	try:
		lock = os.open(directory / "system-info-gpu.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
	except OSError:
		return GpuReadings()
	try:
		try:
			fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
		except BlockingIOError:
			return _wait_for_gpu_cache(path)
		except OSError:
			return GpuReadings()

		readings = _read_gpu_cache(path)
		if readings is not None:
			return readings
		readings = _probe_gpu()
		try:
			_publish_gpu_cache(path, readings)
		except OSError:
			pass
		return readings
	finally:
		os.close(lock)


def get_gpu_info(label_mode: str):
	readings = _get_gpu_readings()
	return _processor_info("󰢮", label_mode, readings.name, readings.percent, readings.temp)


def get_system_info_config(config_path: str):
	os.makedirs(os.path.dirname(config_path), exist_ok=True)
	config = configparser.ConfigParser()

	if not os.path.isfile(config_path):
		config['DEFAULT'] = {
			'cpu-label-mode': 'utilization',
			'gpu-label-mode': 'utilization'
		}

		with open(config_path, 'w') as configfile:
			config.write(configfile)

		return 'utilization', 'utilization'


	config.read(config_path)

	cpu_label_mode = config.get('DEFAULT', 'cpu-label-mode', fallback='utilization')
	gpu_label_mode = config.get('DEFAULT', 'gpu-label-mode', fallback='utilization')

	if cpu_label_mode not in ['utilization', 'temp']:
		cpu_label_mode = 'utilization'
	
	if gpu_label_mode not in ['utilization', 'temp']:
		gpu_label_mode = 'utilization'

	return cpu_label_mode, gpu_label_mode

def set_system_info_config(config_path: str, cpu_mode: str, gpu_mode: str):
	os.makedirs(os.path.dirname(config_path), exist_ok=True)
	config = configparser.ConfigParser()

	if not os.path.isfile(config_path):
		config['DEFAULT'] = {
			'cpu-label-mode': 'utilization',
			'gpu-label-mode': 'utilization'
		}
	else:
		config.read(config_path)


	if cpu_mode in ['utilization', 'temp']:
		config['DEFAULT']['cpu-label-mode'] = cpu_mode
	else:
		config['DEFAULT']['cpu-label-mode'] = 'utilization'

	if gpu_mode in ['utilization', 'temp']:
		config['DEFAULT']['gpu-label-mode'] = gpu_mode
	else:
		config['DEFAULT']['gpu-label-mode'] = 'utilization'

	with open(config_path, 'w') as configfile:
		config.write(configfile)

def main():
	config_path = os.path.expanduser("~/.cache/meowrch/system-info.ini")
	SESSION_TYPE = (lambda s: s if s != "$XDG_SESSION_TYPE" else None)(expandvars("$XDG_SESSION_TYPE"))
	cpu_label_mode, gpu_label_mode = get_system_info_config(config_path)

	parser = argparse.ArgumentParser()
	parser.add_argument("--cpu",  action="store_true")
	parser.add_argument("--ram",  action="store_true")
	parser.add_argument("--gpu",  action="store_true")
	parser.add_argument("--click",  action="store_true")
	parser.add_argument("--waybar-json", action="store_true", help="Emit plain text and a CSS class with --gpu")
	parser.add_argument("--normal-color", default="#a6e3a1")
	parser.add_argument("--critical-color", default="#f38ba8")

	args = parser.parse_args()

	if args.cpu:
		if args.click:
			set_system_info_config(
				config_path=config_path, 
				cpu_mode='temp' if cpu_label_mode == 'utilization' else 'utilization',
				gpu_mode=gpu_label_mode
			)
		else:
			cpu = get_cpu_info(label_mode=cpu_label_mode)
			color = args.critical_color if cpu['critical'] else args.normal_color
			del cpu['critical']
			
			if SESSION_TYPE == "x11":
				print("%{F" + color + "}" + cpu['text'] + "%{F-}")
			elif SESSION_TYPE == "wayland":
				cpu["text"] = f"<span color=\"{color}\">{cpu['text']}</span>"
				print(json.dumps(cpu))
			else:
				print("N/A")
	elif args.ram:
		ram = get_ram_info()
		color = args.critical_color if ram['critical'] else args.normal_color
		del ram['critical']

		if SESSION_TYPE == "x11":
			print("%{F" + color + "}" + ram['text'] + "%{F-}")
		elif SESSION_TYPE == "wayland":
			ram["text"] = f"<span color=\"{color}\">{ram['text']}</span>"
			print(json.dumps(ram))
		else:
			print("N/A")

	elif args.gpu:
		if args.click:
			set_system_info_config(
				config_path=config_path, 
				cpu_mode=cpu_label_mode,
				gpu_mode='temp' if gpu_label_mode == 'utilization' else 'utilization'
			)
		else:
			gpu = get_gpu_info(label_mode=gpu_label_mode)
			critical = gpu.pop("critical")
			if args.waybar_json:
				gpu["class"] = "warning" if critical else "neutral"
				if critical:
					gpu["text"] += " !"
				print(json.dumps(gpu))
				return

			color = args.critical_color if critical else args.normal_color
			if SESSION_TYPE == "x11":
				print("%{F" + color + "}" + gpu['text'] + "%{F-}")
			elif SESSION_TYPE == "wayland":
				gpu["text"] = f"<span color=\"{color}\">{gpu['text']}</span>"
				print(json.dumps(gpu))
			else:
				print("N/A")
	else:
		print("Enter one of the arguments:\n--cpu to get information about the processor\n--ram to get information about RAM\n--gpu to get information about the graphics card")


if __name__ == "__main__":
	main()
