#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"

echo "Installing Android prerequisites with Homebrew..."
brew install openjdk@17 gradle@8 android-commandlinetools android-platform-tools

JAVA_HOME=""
if /usr/libexec/java_home -V 2>&1 | rg -q '(^|[[:space:]])17(\.|[[:space:]])'; then
  JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || true)"
fi
if [[ -z "$JAVA_HOME" ]]; then
  JAVA_HOME="$(brew --prefix openjdk@17)/libexec/openjdk.jdk/Contents/Home"
fi

GRADLE_BIN="$(brew --prefix gradle@8)/bin/gradle"
SDKMANAGER=""
if command -v sdkmanager >/dev/null 2>&1; then
  SDKMANAGER="$(command -v sdkmanager)"
fi

for candidate in \
  "$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" \
  "/opt/homebrew/bin/sdkmanager"
do
  if [[ -x "$candidate" ]]; then
    SDKMANAGER="$candidate"
    break
  fi
done

if [[ -z "$SDKMANAGER" ]]; then
  echo "Unable to locate sdkmanager after installing android-commandlinetools."
  exit 1
fi

mkdir -p "$SDK_ROOT"

echo "Accepting Android SDK licenses..."
set +o pipefail
yes | "$SDKMANAGER" --sdk_root="$SDK_ROOT" --licenses >/dev/null
set -o pipefail

echo "Installing Android SDK packages into $SDK_ROOT ..."
"$SDKMANAGER" --sdk_root="$SDK_ROOT" \
  "platform-tools" \
  "platforms;android-35" \
  "build-tools;35.0.0" \
  "ndk;27.1.12297006" \
  "cmake;3.22.1"

cat > "$ROOT/apps/android/local.properties" <<EOF
sdk.dir=$SDK_ROOT
EOF

cat <<EOF

Android bootstrap complete.
JAVA_HOME=$JAVA_HOME
ANDROID_SDK_ROOT=$SDK_ROOT
GRADLE_BIN=$GRADLE_BIN

Next:
  JAVA_HOME="$JAVA_HOME" ANDROID_SDK_ROOT="$SDK_ROOT" "$GRADLE_BIN" -p "$ROOT/apps/android" assembleDebug
EOF
