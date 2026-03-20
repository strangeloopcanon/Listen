#!/usr/bin/env bash
set -euo pipefail

status=0

echo "Listen Android doctor"
echo

JAVA_17_HOME=""
if /usr/libexec/java_home -V 2>&1 | rg -q '(^|[[:space:]])17(\.|[[:space:]])'; then
  JAVA_17_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || true)"
fi

if [[ -z "$JAVA_17_HOME" && -d "$(brew --prefix openjdk@17 2>/dev/null)/libexec/openjdk.jdk/Contents/Home" ]]; then
  JAVA_17_HOME="$(brew --prefix openjdk@17)/libexec/openjdk.jdk/Contents/Home"
fi

if [[ -n "$JAVA_17_HOME" ]]; then
  echo "ok   java17 -> $JAVA_17_HOME"
else
  echo "miss java17 -> brew install openjdk@17"
  status=1
fi

if command -v adb >/dev/null 2>&1; then
  echo "ok   adb -> $(command -v adb)"
else
  echo "miss adb -> brew install android-platform-tools"
  status=1
fi

SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
if [[ -d "$SDK_ROOT" ]]; then
  echo "ok   sdk root -> $SDK_ROOT"
else
  echo "miss sdk root -> create/install at $SDK_ROOT"
  status=1
fi

SDKMANAGER=""
if command -v sdkmanager >/dev/null 2>&1; then
  SDKMANAGER="$(command -v sdkmanager)"
fi

for candidate in \
  "$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" \
  "$SDK_ROOT/cmdline-tools/bin/sdkmanager" \
  "/opt/homebrew/bin/sdkmanager"
do
  if [[ -x "$candidate" ]]; then
    SDKMANAGER="$candidate"
    break
  fi
done

if [[ -n "$SDKMANAGER" ]]; then
  echo "ok   sdkmanager -> $SDKMANAGER"
else
  echo "miss sdkmanager -> brew install android-commandlinetools"
  status=1
fi

if command -v gradle >/dev/null 2>&1; then
  echo "ok   gradle -> $(command -v gradle)"
elif [[ -x "$(brew --prefix gradle@8 2>/dev/null)/bin/gradle" ]]; then
  echo "ok   gradle -> $(brew --prefix gradle@8)/bin/gradle"
else
  echo "miss gradle -> brew install gradle@8"
  status=1
fi

echo
echo "required Android packages:"
echo "  platforms;android-35"
echo "  build-tools;35.0.0"
echo "  platform-tools"
echo "  ndk;27.1.12297006"
echo "  cmake;3.22.1"

exit "$status"
