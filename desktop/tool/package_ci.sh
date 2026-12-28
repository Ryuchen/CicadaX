#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/macos/Build/Products/Release/CicadaX.app
test -s build/web/index.html
test -s build/web/main.dart.js
codesign --verify --deep --strict "$app"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
ditto -c -k --keepParent --norsrc --noextattr "$app" "$out/CicadaX-macOS.zip"
ditto -c -k --keepParent --norsrc --noextattr build/web "$out/CicadaX-Web.zip"
ditto -x -k "$out/CicadaX-macOS.zip" "$out/check"
codesign --verify --deep --strict "$out/check/CicadaX.app"
unzip -tq "$out/CicadaX-Web.zip"
(cd "$out" && shasum -a 256 ./*.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mkdir -p build/ci
cp "$out"/*.zip "$out/SHA256SUMS" build/ci/
