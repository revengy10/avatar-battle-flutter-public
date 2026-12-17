#!/bin/bash

if [ -z "$1" ]; then
  echo "Please provide a package name. Usage: ./setup-android-project.sh com.example.name"
  exit 1
fi

PACKAGE_NAME="$1"
DOT_COUNT=$(echo "$PACKAGE_NAME" | awk -F'.' '{print NF-1}')
if [ "$DOT_COUNT" -ne 2 ]; then
  echo "❌ Error: Package name must contain exactly two dots (e.g., com.example.name)"
  exit 1
fi

PACKAGE_PATH=$(echo "$PACKAGE_NAME" | tr '.' '/')
BUILD_FILE="android/app/build.gradle.kts"
if [ ! -f "$BUILD_FILE" ]; then
  echo "❌ $BUILD_FILE not found."
  exit 1
fi

if [[ "$OSTYPE" == "darwin"* ]]; then
  sed -i '' -E "s/namespace =.*$/namespace = \"$PACKAGE_NAME\"/g" "$BUILD_FILE"
  sed -i '' -E "s/applicationId =.*$/applicationId = \"$PACKAGE_NAME\"/g" "$BUILD_FILE"
else
  sed -i -E "s/namespace =.*$/namespace = \"$PACKAGE_NAME\"/g" "$BUILD_FILE"
  sed -i -E "s/applicationId =.*$/applicationId = \"$PACKAGE_NAME\"/g" "$BUILD_FILE"
fi

cd android/app/src/main/kotlin || {
  echo "❌ Kotlin directory not found."
  exit 1
}

CURRENT_DIR=$(find . -name "MainActivity.kt" -exec dirname {} \; | head -n 1 | sed 's|^\./||')
if [ -z "$CURRENT_DIR" ]; then
  echo "❌ Could not find MainActivity.kt"
  exit 1
fi

if [ "$CURRENT_DIR" != "$PACKAGE_PATH" ]; then
  mkdir -p "$PACKAGE_PATH"
  mv "$CURRENT_DIR"/* "$PACKAGE_PATH"/

  # Remove old empty directories
  OLD_PATH="$CURRENT_DIR"
  while [ "$OLD_PATH" != "." ]; do
    rmdir "$OLD_PATH" 2>/dev/null || break
    OLD_PATH=$(dirname "$OLD_PATH")
  done
fi

find "$PACKAGE_PATH" -type f -name "*.kt" -exec sed -i '' "s/^package .*/package $PACKAGE_NAME/" {} \; 2>/dev/null || \
find "$PACKAGE_PATH" -type f -name "*.kt" -exec sed -i "s/^package .*/package $PACKAGE_NAME/" {} \;

echo "✅ All done!"
