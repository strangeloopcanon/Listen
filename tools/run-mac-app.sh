#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

source "$ROOT/tools/mac-model-utils.sh"

mkdir -p models

MODEL_ID="${LISTEN_MAC_MODEL_ID:-ggml-small.en}"
MODEL_PATH="${LISTEN_MODEL_PATH:-}"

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

echo "Launching ListenMacApp"
echo "model: $MODEL_PATH"
LISTEN_REPO_ROOT="$ROOT" \
LISTEN_MODEL_PATH="$MODEL_PATH" \
LISTEN_ASR_CLI="$ROOT/build/native/asr/listen-asr-cli" \
  "$ROOT/apps/mac/.build/debug/ListenMacApp"
