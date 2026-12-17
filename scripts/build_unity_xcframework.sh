#!/usr/bin/env bash
# Builds UnityFramework from the exported Unity Xcode project and installs it,
# as an xcframework, over the empty stub the flutter_embed_unity_2022_3_ios
# package ships in the pub cache.
#
# Why this exists: the plugin declares its SwiftPM product as `type: .dynamic`,
# so the product is linked on its own and every symbol has to resolve at that
# link. The stub the plugin ships carries only headers and a modulemap - it
# defines no symbols at all - so the link fails with
#
#     Undefined symbol: _OBJC_CLASS_$_UnityFramework
#
# CocoaPods never hit this, because `use_frameworks! :linkage => :static` made
# the plugin static and deferred the symbol to the app's final link, where the
# embedded UnityFramework.framework resolved it. Handing SwiftPM the real
# framework removes the need for that deferral, which is what lets the project
# drop CocoaPods entirely.
#
# Run from the repository root, after `flutter pub get` (the pub cache has to
# be populated) and before building the app.
set -euo pipefail

UNITY_PROJECT="ios/unityLibrary/Unity-iPhone.xcodeproj"
CONFIGURATION="${CONFIGURATION:-Release}"

if [ ! -d "$UNITY_PROJECT" ]; then
  echo "error: $UNITY_PROJECT not found. Export the Unity project first." >&2
  exit 1
fi

# A Unity export is built for exactly one destination and its IL2CPP build
# script hardcodes which: a simulator export passes --target-is-simulator.
# Building it against the other SDK fails deep inside clang with "architecture
# not supported", so read the export instead of guessing.
if grep -q -- "--target-is-simulator" "$UNITY_PROJECT/project.pbxproj"; then
  SDK="iphonesimulator"
else
  SDK="iphoneos"
fi
echo "Unity export targets $SDK"

xcodebuild build \
  -project "$UNITY_PROJECT" \
  -target UnityFramework \
  -configuration "$CONFIGURATION" \
  -sdk "$SDK" \
  CODE_SIGNING_ALLOWED=NO

FRAMEWORK="ios/unityLibrary/build/$CONFIGURATION-$SDK/UnityFramework.framework"
if [ ! -d "$FRAMEWORK" ]; then
  echo "error: the build did not produce $FRAMEWORK." >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$FRAMEWORK" "$STAGE/"

# BUILD_LIBRARY_FOR_DISTRIBUTION is off (see scripts/patch_unity_framework.rb),
# so the Swift module carries no .swiftinterface and -create-xcframework
# refuses the framework. The plugin only ever uses the Objective-C interface,
# so drop the Swift module and keep the modulemap next to it.
rm -rf "$STAGE/UnityFramework.framework/Modules/UnityFramework.swiftmodule"

xcodebuild -create-xcframework \
  -framework "$STAGE/UnityFramework.framework" \
  -output "$STAGE/UnityFramework.xcframework"

PUB_CACHE_DIR="${PUB_CACHE:-$HOME/.pub-cache}"
PLUGIN="$(find "$PUB_CACHE_DIR/hosted" -maxdepth 2 -type d \
  -name 'flutter_embed_unity_2022_3_ios-*' 2>/dev/null | sort | tail -1)"
if [ -z "$PLUGIN" ]; then
  echo "error: flutter_embed_unity_2022_3_ios is not in $PUB_CACHE_DIR." >&2
  echo "       Run 'flutter pub get' before this script." >&2
  exit 1
fi

STUB="$PLUGIN/ios/flutter_embed_unity_2022_3_ios/UnityFrameworkStubs/StaticLibrary/UnityFramework.xcframework"
if [ ! -d "$STUB" ]; then
  echo "error: the stub is not where it was expected: $STUB" >&2
  exit 1
fi

rm -rf "$STUB"
cp -R "$STAGE/UnityFramework.xcframework" "$STUB"
echo "Installed the real UnityFramework.xcframework over the stub:"
echo "  $STUB"
