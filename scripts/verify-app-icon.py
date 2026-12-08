"""Ensure Xcode compiled the launcher icon into a built iPhone or Watch app."""
import json
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1])
with (app / "Info.plist").open("rb") as handle:
    info = plistlib.load(handle)

primary = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
name = primary.get("CFBundleIconName") or info.get("CFBundleIconName")
if name != "AppIcon":
    raise SystemExit(f"{app.name}: missing AppIcon in the built Info.plist")

catalog = app / "Assets.car"
if not catalog.is_file():
    raise SystemExit(f"{app.name}: missing compiled asset catalog")

rows = json.loads(subprocess.check_output(["xcrun", "assetutil", "--info", str(catalog)]))
renditions = [
    row for row in rows
    if any(str(row.get(key, "")).startswith((name, "Fuel-Orbit-")) for key in ("Name", "RenditionName"))
    and 0 < int(row.get("PixelWidth") or 0) < 1024
]
# Some iOS toolchains emit phone-size icons as loose PNGs rather than
# catalog renditions. They still have to be in the built bundle.
loose_icons = [
    path for stem in primary.get("CFBundleIconFiles", [])
    for path in app.glob(f"{stem.removesuffix('.png')}*.png")
    if path.is_file()
]
if not renditions and not loose_icons:
    print("Catalog entries:", [(row.get("Name"), row.get("RenditionName"), row.get("PixelWidth")) for row in rows][:24])
    raise SystemExit(f"{app.name}: no compiled launcher-size icon found")
print(f"{app.name}: AppIcon is present in the built bundle")
