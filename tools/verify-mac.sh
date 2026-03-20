#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Listen macOS verification"
echo "repo: $ROOT"
echo

bash "$ROOT/tools/doctor-mac.sh"

echo
echo "Running shared schema tests..."
(cd "$ROOT" && npm test)

echo
echo "Building native ASR CLI..."
cmake -S "$ROOT" -B "$ROOT/build" >/dev/null
cmake --build "$ROOT/build" --target listen-asr-cli >/dev/null

echo
echo "Running macOS diagnostics..."
(cd "$ROOT/apps/mac" && swift run ListenMacDiagnostics)

echo
echo "macOS verification passed."
echo "Next:"
echo "  npm run run:mac"
echo
echo "When the app launches, grant microphone and Mac audio capture permission on first use."
