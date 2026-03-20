#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "Cleaning generated workspace files..."

remove_if_present() {
  local path="$1"
  if [[ -e "$path" ]]; then
    echo "  removing $path"
    rm -rf "$path"
  fi
}

remove_if_present "$ROOT/build"
remove_if_present "$ROOT/apps/mac/.build"
remove_if_present "$ROOT/apps/android/.gradle"
remove_if_present "$ROOT/apps/android/.kotlin"
remove_if_present "$ROOT/apps/android/build"
remove_if_present "$ROOT/apps/android/app/build"
remove_if_present "$ROOT/apps/android/app/.cxx"
remove_if_present "$ROOT/apps/android/local.properties"
remove_if_present "$ROOT/.tmp-whisper"
remove_if_present "$ROOT/.swiftpm"

echo "Done."
