#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tools/mac-model-utils.sh"

APP_NAME="${LISTEN_MAC_APP_NAME:-Listen.app}"
OUTPUT_DIR="${1:-/Applications}"
APP_DIR="$OUTPUT_DIR/$APP_NAME"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MODEL_PATH="${LISTEN_MODEL_PATH:-}"
MODEL_ID="${LISTEN_MAC_MODEL_ID:-ggml-small.en}"

mkdir -p models

if [[ -e "$APP_DIR" ]]; then
  echo "Refusing to overwrite existing app bundle:"
  echo "  $APP_DIR"
  echo "Delete it first, or choose a different output directory:"
  echo "  npm run package:mac -- /some/other/folder"
  exit 1
fi

if [[ -z "$MODEL_PATH" ]]; then
  PREFERRED_MODEL_PATH="$(listen_model_path_for_id "$ROOT" "$MODEL_ID" || true)"
  if [[ -n "$PREFERRED_MODEL_PATH" && -f "$PREFERRED_MODEL_PATH" ]]; then
    MODEL_PATH="$PREFERRED_MODEL_PATH"
  else
    echo "Preparing preferred Mac model $MODEL_ID ..."
    node tools/model-manager/download-model.mjs "$MODEL_ID" "$ROOT/models"
    if [[ -n "$PREFERRED_MODEL_PATH" && -f "$PREFERRED_MODEL_PATH" ]]; then
      MODEL_PATH="$PREFERRED_MODEL_PATH"
    else
      MODEL_PATH="$(listen_find_local_model "$ROOT")"
    fi
  fi
fi

echo "Building native ASR CLI..."
cmake -S . -B build >/dev/null
cmake --build build --target listen-asr-cli >/dev/null

echo "Building mac app..."
(
  cd apps/mac
  swift build >/dev/null
)

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

APP_BINARY_SOURCE="$ROOT/apps/mac/.build/debug/ListenMacApp"
CLI_SOURCE="$ROOT/build/native/asr/listen-asr-cli"
MODEL_FILENAME="$(basename "$MODEL_PATH")"
MODEL_TARGET="$RESOURCES_DIR/$MODEL_FILENAME"
APP_BINARY_TARGET="$MACOS_DIR/ListenMacApp"
CLI_TARGET="$RESOURCES_DIR/listen-asr-cli"
PLIST_TARGET="$CONTENTS_DIR/Info.plist"

cp "$APP_BINARY_SOURCE" "$APP_BINARY_TARGET"
cp "$CLI_SOURCE" "$CLI_TARGET"
chmod +x "$APP_BINARY_TARGET" "$CLI_TARGET"

if ! ln "$MODEL_PATH" "$MODEL_TARGET" 2>/dev/null; then
  cp "$MODEL_PATH" "$MODEL_TARGET"
fi

cat > "$PLIST_TARGET" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>ListenMacApp</string>
  <key>CFBundleIdentifier</key>
  <string>dev.listen.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Listen</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Listen records microphone audio so it can build transcripts.</string>
  <key>NSAudioCaptureUsageDescription</key>
  <string>Listen captures Mac audio so it can transcribe other people in calls and meetings.</string>
</dict>
</plist>
EOF

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

echo
echo "Created Mac app:"
echo "  $APP_DIR"
echo
echo "Open it from Finder to launch the app."
echo "The app bundle uses:"
echo "  model -> Resources/$MODEL_FILENAME"
echo "  asr   -> Resources/listen-asr-cli"
