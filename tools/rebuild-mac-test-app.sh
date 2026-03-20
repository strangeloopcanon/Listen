#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${LISTEN_MAC_OUTPUT_DIR:-/Applications}"
APP_BUNDLE_NAME="${LISTEN_MAC_APP_NAME:-Listen.app}"
APP_BUNDLE_PATH="$INSTALL_DIR/$APP_BUNDLE_NAME"
LEGACY_DOWNLOADS_APP="$HOME/Downloads/Listen Test.app"
LEGACY_APPLICATIONS_APP="$INSTALL_DIR/Listen Test.app"

echo "Listen Mac app refresh"
echo "repo: $ROOT"
echo "install dir: $INSTALL_DIR"
echo

if pgrep -f "$APP_BUNDLE_PATH/Contents/MacOS/ListenMacApp" >/dev/null 2>&1; then
  echo "Stopping running installed app..."
  pkill -f "$APP_BUNDLE_PATH/Contents/MacOS/ListenMacApp" || true
  sleep 1
fi

if [[ -e "$APP_BUNDLE_PATH" ]]; then
  echo "Removing previous installed app bundle..."
  rm -rf "$APP_BUNDLE_PATH"
fi

if [[ -e "$LEGACY_APPLICATIONS_APP" && "$LEGACY_APPLICATIONS_APP" != "$APP_BUNDLE_PATH" ]]; then
  echo "Removing legacy app bundle..."
  rm -rf "$LEGACY_APPLICATIONS_APP"
fi

if [[ -e "$LEGACY_DOWNLOADS_APP" ]]; then
  echo "Removing old Downloads copy..."
  rm -rf "$LEGACY_DOWNLOADS_APP"
fi

echo "Packaging fresh app bundle..."
bash "$ROOT/tools/package-mac-test-app.sh" "$INSTALL_DIR"

echo
echo "Launching fresh app bundle..."
open "$APP_BUNDLE_PATH"

echo
echo "Done."
echo "Use the L menu bar item or open the app window to test recording."
