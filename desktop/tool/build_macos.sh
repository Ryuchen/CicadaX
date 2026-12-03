#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter_bin="${FLUTTER_BIN:-flutter}"
bash tool/prepare_misans.sh
"$flutter_bin" pub get
"$flutter_bin" build macos --release --no-pub
app="build/macos/Build/Products/Release/CicadaX.app"
# Flutter refreshes App.framework on incremental builds. Seal the outer bundle last.
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"
forbidden=$(find "$app" \( -iname '*.py' -o -iname '*.pyc' -o -iname 'Python.framework' -o -iname 'python3*' -o -name site-packages -o -iname '*.gguf' -o -name llama-cli -o -name course.json -o -name 'weekly-*.json' \) -print -quit)
if [[ -n "$forbidden" ]]; then
  echo "Unexpected payload in desktop bundle: $forbidden" >&2
  exit 1
fi
du -sh "$app"
