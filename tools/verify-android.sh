#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Listen Android verification"
echo "repo: $ROOT"
echo

bash "$ROOT/tools/doctor-android.sh"

echo
echo "Building Android debug APK..."
bash "$ROOT/tools/build-android-app.sh"

echo
echo "Android verification passed."
echo "Next:"
echo "  Connect a Pixel with USB debugging enabled"
echo "  npm run install:android"
