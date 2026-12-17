#!/usr/bin/env bash
# Unity's Flutter Embed exports Xcode sources; SwiftPM links the separately
# compiled xcframework. Refresh both before launching a local simulator build.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="ios/unityLibrary/Unity-iPhone.xcodeproj/project.pbxproj"
if [ ! -f "$PROJECT" ] || ! grep -q -- '--target-is-simulator' "$PROJECT"; then
  echo "Export Unity with Simulator SDK using Flutter Embed first." >&2
  exit 1
fi

flutter pub get
ruby scripts/patch_unity_framework.rb
bash scripts/build_unity_xcframework.sh
python3 scripts/check_ios_sdk.py simulator
python3 scripts/write_build_identity.py --sdk simulator
flutter run --dart-define-from-file=build/build-identity.json "$@"
