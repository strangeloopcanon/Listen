#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_ROOT="$ROOT/apps/android"
SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
JAVA_HOME=""
if /usr/libexec/java_home -V 2>&1 | rg -q '(^|[[:space:]])17(\.|[[:space:]])'; then
  JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || true)"
fi

if [[ -z "$JAVA_HOME" && -d "$(brew --prefix openjdk@17 2>/dev/null)/libexec/openjdk.jdk/Contents/Home" ]]; then
  JAVA_HOME="$(brew --prefix openjdk@17)/libexec/openjdk.jdk/Contents/Home"
fi

GRADLE_BIN=""
if command -v gradle >/dev/null 2>&1; then
  GRADLE_BIN="$(command -v gradle)"
elif [[ -x "$(brew --prefix gradle@8 2>/dev/null)/bin/gradle" ]]; then
  GRADLE_BIN="$(brew --prefix gradle@8)/bin/gradle"
fi

if [[ -z "$JAVA_HOME" ]]; then
  echo "Missing Java 17. Run: npm run bootstrap:android"
  exit 1
fi

if [[ -z "$GRADLE_BIN" ]]; then
  echo "Missing Gradle 8.x. Run: npm run bootstrap:android"
  exit 1
fi

if [[ ! -d "$SDK_ROOT" ]]; then
  echo "Missing Android SDK root at $SDK_ROOT. Run: npm run bootstrap:android"
  exit 1
fi

cat > "$ANDROID_ROOT/local.properties" <<EOF
sdk.dir=$SDK_ROOT
EOF

echo "Building Android debug APK..."
JAVA_HOME="$JAVA_HOME" ANDROID_SDK_ROOT="$SDK_ROOT" "$GRADLE_BIN" -p "$ANDROID_ROOT" assembleDebug

echo
echo "APK:"
echo "  $ANDROID_ROOT/app/build/outputs/apk/debug/app-debug.apk"
