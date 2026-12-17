#!/usr/bin/env python3
"""Record both source revisions without including credentials or machine paths."""

import argparse
import json
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--unity", type=Path)
parser.add_argument("--sdk", choices=["device", "simulator"], required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
flutter = json.loads(
    subprocess.check_output(["flutter", "--version", "--machine"], text=True)
)
expected = (root / ".flutter-version").read_text().strip()
if flutter["frameworkVersion"] != expected:
    raise SystemExit(
        f"Flutter SDK mismatch: use {expected}; this runner has {flutter['frameworkVersion']}."
    )


def revision(path):
    sha = subprocess.check_output(
        ["git", "-C", str(path), "rev-parse", "HEAD"], text=True
    ).strip()
    dirty = subprocess.check_output(
        ["git", "-C", str(path), "status", "--porcelain", "--untracked-files=no"],
        text=True,
    ).strip()
    return sha + ("-dirty" if dirty else "")


stamp = root / "ios/unityLibrary/avatarbattle-build.json"
export = json.loads(stamp.read_text()) if stamp.exists() else {}
unity = export.get("sourceRevision", "unverified-export")
if args.unity and not export:
    # A working checkout alone cannot prove which source an existing export contains.
    unity = "unverified-export (checkout " + revision(args.unity) + ")"
data = {
    "FLUTTER_GIT_SHA": revision(root),
    "UNITY_GIT_SHA": unity,
    "UNITY_SDK": args.sdk,
    "UNITY_VERSION": export.get("editorVersion", "unknown"),
}
if export and export.get("sdk") != args.sdk:
    raise SystemExit("Export identity has a different SDK. Export Unity again.")
output = root / "build/build-identity.json"
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(data, indent=2) + "\n")
print(json.dumps(data))
