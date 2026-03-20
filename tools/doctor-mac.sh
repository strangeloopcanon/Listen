#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tools/mac-model-utils.sh"

status=0

check_cmd() {
  local name="$1"
  if command -v "$name" >/dev/null 2>&1; then
    printf "ok   %s -> %s\n" "$name" "$(command -v "$name")"
  else
    printf "miss %s\n" "$name"
    status=1
  fi
}

echo "Listen macOS doctor"
echo "repo: $ROOT"
echo

check_cmd swift
check_cmd cmake
check_cmd afconvert
check_cmd xcrun

echo
if xcrun --show-sdk-path >/dev/null 2>&1; then
  SDK_PATH="$(xcrun --show-sdk-path)"
  echo "ok   sdk -> $SDK_PATH"
else
  echo "miss xcode command line tools sdk"
  status=1
fi

echo
MODEL_PATH="$(listen_find_local_model "$ROOT" || true)"

if [[ -n "$MODEL_PATH" ]]; then
  echo "ok   model -> $MODEL_PATH"
  if [[ "$MODEL_PATH" == *"ggml-base.en.bin" && ! -f "$ROOT/models/ggml-small.en.bin" ]]; then
    echo "info higher-accuracy mac model available -> npm run models:download -- ggml-small.en models"
  fi
else
  echo "miss model -> run: npm run models:download -- ggml-base.en models"
  status=1
fi

CLI_PATH="$ROOT/build/native/asr/listen-asr-cli"
if [[ -x "$CLI_PATH" ]]; then
  echo "ok   asr cli -> $CLI_PATH"
else
  echo "info asr cli not built yet -> verify/install scripts will build it automatically"
fi

echo
SUPPORT_DIR="$HOME/Library/Application Support/Listen"
echo "info session store -> $SUPPORT_DIR"
echo "info first run will prompt for microphone and Mac audio capture permissions"

exit "$status"
