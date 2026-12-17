#!/usr/bin/env python3
"""Fail early when export and linked Unity framework target different SDKs."""

import argparse
import json
import plistlib
from pathlib import Path
from urllib.parse import unquote, urlparse

parser = argparse.ArgumentParser()
parser.add_argument("sdk", choices=["device", "simulator"])
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
project = root / "ios/unityLibrary/Unity-iPhone.xcodeproj/project.pbxproj"
if not project.exists():
    raise SystemExit("Unity iOS export is missing. Export with Flutter Embed first.")
simulator = "--target-is-simulator" in project.read_text()
if simulator != (args.sdk == "simulator"):
    raise SystemExit(
        f"Unity export SDK mismatch: requested {args.sdk}. Export Unity again."
    )
config = json.loads((root / ".dart_tool/package_config.json").read_text())
package = next(
    p for p in config["packages"] if p["name"] == "flutter_embed_unity_2022_3_ios"
)
uri = package["rootUri"]
package_root = (
    Path(unquote(urlparse(uri).path))
    if uri.startswith("file:")
    else (root / ".dart_tool" / uri).resolve()
)
plist = (
    package_root
    / "ios/flutter_embed_unity_2022_3_ios/UnityFrameworkStubs/StaticLibrary/UnityFramework.xcframework/Info.plist"
)
if not plist.exists():
    raise SystemExit(
        "Unity xcframework missing. Run scripts/build_unity_xcframework.sh."
    )
libraries = plistlib.loads(plist.read_bytes())["AvailableLibraries"]
if not any(
    p.get("SupportedPlatform") == "ios"
    and (p.get("SupportedPlatformVariant") == "simulator") == simulator
    for p in libraries
):
    raise SystemExit(
        f"Unity xcframework has no {args.sdk} slice. Rebuild it with scripts/build_unity_xcframework.sh."
    )
print(f"Unity export and xcframework agree: {args.sdk}")
