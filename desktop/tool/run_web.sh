#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter_bin="${FLUTTER_BIN:-$(command -v flutter || true)}"
if [[ -z "$flutter_bin" && -x "$HOME/fvm/versions/3.50.1/bin/flutter" ]]; then
  flutter_bin="$HOME/fvm/versions/3.50.1/bin/flutter"
fi
if [[ -z "$flutter_bin" ]]; then echo 'Set FLUTTER_BIN to the Flutter SDK executable.' >&2; exit 1; fi
bash tool/prepare_web.sh
"$flutter_bin" pub get
"$(dirname "$flutter_bin")/dart" run tool/web_backend.dart &
bridge=$!
trap 'kill "$bridge" 2>/dev/null || true' EXIT
sleep 1
kill -0 "$bridge"
"$flutter_bin" run --no-pub -d web-server --web-hostname=127.0.0.1 --web-port=8417 --no-web-resources-cdn -t lib/web_main.dart
