#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter_bin="${FLUTTER_BIN:-$(command -v flutter || true)}"
if [[ -z "$flutter_bin" && -x "$HOME/fvm/versions/3.50.1/bin/flutter" ]]; then
  flutter_bin="$HOME/fvm/versions/3.50.1/bin/flutter"
fi
if [[ -z "$flutter_bin" ]]; then echo 'Set FLUTTER_BIN to the Flutter SDK executable.' >&2; exit 1; fi
font_file=web/fonts/MiSans-Regular.ttf
if [[ ! -s "$font_file" ]]; then
  mkdir -p web/fonts .dart_tool
  font_tmp="$(mktemp -d .dart_tool/misans.XXXXXX)"
  trap 'rm -rf "$font_tmp"' EXIT
  curl -fL --retry 2 https://hyperos.mi.com/font-download/MiSans.zip -o "$font_tmp/font.zip"
  unzip -p "$font_tmp/font.zip" MiSans/ttf/MiSans-Regular.ttf > "$font_tmp/MiSans-Regular.ttf"
  test -s "$font_tmp/MiSans-Regular.ttf"
  mv "$font_tmp/MiSans-Regular.ttf" "$font_file"
  rm -rf "$font_tmp"
  trap - EXIT
fi
mermaid_file=web/vendor/mermaid-12.4.0.min.js
mermaid_sha=c0891e4c0413d0710ad193b431d8cbbe9d031636e51c467d11daa4721ba22094
if ! echo "$mermaid_sha  $mermaid_file" | shasum -a 256 -c --status 2>/dev/null; then
  mkdir -p web/vendor .dart_tool
  mermaid_tmp="$(mktemp .dart_tool/mermaid.XXXXXX)"
  trap 'rm -f "$mermaid_tmp"' EXIT
  curl -fL --retry 2 'https://cdn.jsdelivr.net/npm/mermaid@12.4.0/dist/mermaid.min.js' -o "$mermaid_tmp"
  echo "$mermaid_sha  $mermaid_tmp" | shasum -a 256 -c --status
  mv "$mermaid_tmp" "$mermaid_file"
  trap - EXIT
fi
"$flutter_bin" pub get
"$(dirname "$flutter_bin")/dart" run tool/web_backend.dart &
bridge=$!
trap 'kill "$bridge" 2>/dev/null || true' EXIT
sleep 1
kill -0 "$bridge"
"$flutter_bin" run --no-pub -d web-server --web-hostname=127.0.0.1 --web-port=8417 --no-web-resources-cdn -t lib/web_main.dart
