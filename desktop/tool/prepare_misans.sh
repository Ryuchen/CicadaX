#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
font_dir="$PWD/assets/fonts"
checksums="$font_dir/MiSans.sha256"
# A checkout with autocrlf must not append a carriage return to ZIP member names.
check_fonts() {
  tr -d '\r' < "$checksums" | check_hash -c --status -
}
check_hash() {
  if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

if (cd "$font_dir" && check_fonts 2>/dev/null); then
  exit 0
fi

mkdir -p .dart_tool
font_tmp="$(mktemp -d "$PWD/.dart_tool/misans.XXXXXX")"
trap 'rm -rf "$font_tmp"' EXIT
echo 'Fetching the official MiSans fonts from Xiaomi…'
curl -fsSL --retry 2 https://hyperos.mi.com/font-download/MiSans.zip -o "$font_tmp/MiSans.zip"
while read -r checksum name; do
  unzip -p "$font_tmp/MiSans.zip" "MiSans/ttf/$name" > "$font_tmp/$name"
done < <(tr -d '\r' < "$checksums")
(cd "$font_tmp" && check_fonts)
for font in "$font_tmp"/*.ttf; do
  mv -f "$font" "$font_dir/"
done
