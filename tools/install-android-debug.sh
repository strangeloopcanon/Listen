#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APK_PATH="$ROOT/apps/android/app/build/outputs/apk/debug/app-debug.apk"

if ! command -v adb >/dev/null 2>&1; then
  echo "adb is not installed. Run: npm run bootstrap:android"
  exit 1
fi

if [[ ! -f "$APK_PATH" ]]; then
  echo "Debug APK not found. Run: npm run build:android"
  exit 1
fi

DEVICE_COUNT="$(adb devices | awk 'NR>1 && $2 == "device" { count++ } END { print count+0 }')"
if [[ "$DEVICE_COUNT" -eq 0 ]]; then
  echo "No Android device detected. Connect a Pixel with USB debugging enabled, then rerun."
  exit 1
fi

echo "Installing $APK_PATH ..."
adb install -r "$APK_PATH"
adb shell am start -n com.listen.local/.MainActivity

echo "App installed and launched on connected device."
