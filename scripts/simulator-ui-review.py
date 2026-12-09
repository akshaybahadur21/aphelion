"""Capture a visual QA matrix from Debug apps running on Apple's simulators."""
import base64
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

temp, output = (Path(p) for p in sys.argv[1:])
output.mkdir(parents=True, exist_ok=True)
results = {}
def sim(*args, timeout=50, required=True, env=None):
    try:
        p = subprocess.run(["xcrun", "simctl", *map(str, args)],
                           text=True, capture_output=True, timeout=timeout, env=env)
    except subprocess.TimeoutExpired:
        print("Timed out:", " ".join(map(str, args)), flush=True)
        if required:
            raise
        return None
    if p.returncode:
        print("simctl", " ".join(map(str, args)), ":", p.stderr.strip(), flush=True)
        if required:
            raise RuntimeError(f"simctl {args[0]} failed")
        return None
    return p.stdout

def inventory():
    data = json.loads(sim("list", "devices", "available", "-j", timeout=120))
    grouped = {}
    for runtime, devices in data.get("devices", {}).items():
        for system in ("iOS", "watchOS"):
            suffix = runtime.split(".")[-1]
            if suffix.startswith(system + "-"):
                ver = tuple(int(n) for n in re.findall(r"\d+", suffix))
                for dev in devices:
                    if dev.get("isAvailable") and ("iPhone" if system == "iOS" else "Apple Watch") in dev["name"]:
                        want = ["iPhone 17", "iPhone 16"] if system == "iOS" else ["Apple Watch Series 11 (42mm)", "Apple Watch Series 10 (42mm)", "Apple Watch SE 3 (40mm)"]
                        priority = len(want) - want.index(dev["name"]) if dev["name"] in want else 0
                        grouped.setdefault(system, []).append((ver, priority, runtime, dev))
    selection = {}
    for system, items in grouped.items():
        ver, _, runtime, device = max(items, key=lambda i: (i[0], i[1]))
        selection[system] = device
        print(f"{system}: {device['name']} / {runtime} / {device['udid']}", flush=True)
    return selection

def prepare(target):
    udid = target["udid"]
    if target["state"] != "Booted":
        sim("boot", udid, timeout=120, required=False)
    # First-launch services can keep bootstatus busy even when the app can launch.
    sim("bootstatus", udid, timeout=130, required=False)
    return udid

def launch_capture(device, app, bundle, prefix, modes):
    if not app.exists():
        raise RuntimeError(f"Missing built app: {app}")
    for retry in range(3):
        if sim("install", device, app, timeout=65, required=False) is not None:
            break
        time.sleep(5)
    else:
        raise RuntimeError("Could not install the built app")
    if prefix == "iphone":
        sim("status_bar", device, "override", "--time", "9:41",
            "--batteryState", "unplugged", "--batteryLevel", "100", required=False)
    for mode in modes:
        env = dict(os.environ)
        if mode != "actual":
            env["SIMCTL_CHILD_APHELION_UI_REVIEW"] = mode
        out = sim("launch", "--terminate-running-process", device, bundle,
                  timeout=60, required=False, env=env)
        if out is None or bundle not in out:
            sim("terminate", device, bundle, required=False)
            out = sim("launch", device, bundle, timeout=65, env=env)
        print(f"{prefix}/{mode}: {out.strip()}", flush=True)
        time.sleep(3)
        path = output / f"{prefix}-{mode}.png"
        sim("io", device, "screenshot", path, timeout=45)
        if not path.is_file() or path.stat().st_size < 3000:
            raise RuntimeError(f"Screenshot missing or suspiciously small: {path.name}")
        print(f"Captured {path.name} ({path.stat().st_size:,} bytes)", flush=True)

def attempt(devices, system, app, bundle, prefix, modes):
    device = None
    try:
        target = devices[system]
        if system == "watchOS" and "iOS" in devices:
            # Best effort. Direct installation is supported by some runtimes;
            # pairing also covers runtimes which expect a companion.
            other = devices["iOS"]["udid"]
            sim("pair", target["udid"], other, timeout=50, required=False)
            sim("boot", other, timeout=65, required=False)
        device = prepare(target)
        launch_capture(device, app, bundle, prefix, modes)
        results[system] = "captured"
    except (KeyError, RuntimeError, OSError, subprocess.TimeoutExpired) as exc:
        results[system] = f"blocked: {exc}"
    finally:
        if device:
            sim("shutdown", device, required=False)

devices = inventory()
attempt(devices, "iOS", temp / "AphelionPhone/Build/Products/Debug-iphonesimulator/Aphelion.app",
        "com.akshaybahadur.aphelion", "iphone", ("actual", "fresh", "full"))
attempt(devices, "watchOS", temp / "AphelionWatch/Build/Products/Debug-watchsimulator/AphelionWatch.app",
        "com.akshaybahadur.aphelion.watchkitapp", "watch", ("actual", "fresh", "stale", "full", "empty", "settings"))
(output / "capture-status.json").write_text(json.dumps(results, indent=2) + "\n")
print(json.dumps(results), flush=True)
if not all(v == "captured" for v in results.values()):
    sys.exit(1)
