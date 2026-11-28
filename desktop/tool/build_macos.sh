#!/bin/bash
# Assemble an offline Apple silicon app using hash-pinned upstream assets.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -m)" == arm64 ]] || { echo "An Apple silicon Mac is required." >&2; exit 1; }
flutter_bin="${FLUTTER_BIN:-flutter}"
cache="$PWD/build/tutor"
mkdir -p "$cache"

fetch() {
  local file="$cache/$1" digest="$2" url="$3" actual
  if [[ -f "$file" ]]; then
    actual=$(shasum -a 256 "$file" | cut -d' ' -f1)
    if [[ "$actual" == "$digest" ]]; then return; fi
  fi
  curl -fL --retry 3 -o "$file.download" "$url"
  actual=$(shasum -a 256 "$file.download" | cut -d' ' -f1)
  [[ "$actual" == "$digest" ]] || { echo "Checksum mismatch for $1" >&2; exit 1; }
  mv "$file.download" "$file"
}
upstream="https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67"
fetch model.gguf 74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db "$upstream/qwen2.5-0.5b-instruct-q4_k_m.gguf"
fetch Qwen-LICENSE 832dd9e00a68dd83b3c3fb9f5588dad7dcf337a0db50f7d9483f310cd292e92e "$upstream/LICENSE"
fetch runtime.zip b2a1afe7622770152076e5657e692845d6d24717caa48c9c193927a863dac4e4 "https://github.com/ggml-org/llama.cpp/releases/download/b6238/llama-b6238-bin-macos-arm64.zip"

"$flutter_bin" pub get
"$flutter_bin" build macos --release --no-pub
unzip -oq "$cache/runtime.zip" -d "$cache"
bin="$cache/build/bin"
mkdir -p build/local
stage=$(mktemp -d "$PWD/build/local/stage.XXXXXX")
app="$stage/CicadaX.app"
ditto build/macos/Build/Products/Release/CicadaX.app "$app"
helper="$app/Contents/Helpers"
resources="$app/Contents/Resources/Tutor"
libs="$app/Contents/Frameworks"
mkdir -p "$helper" "$resources/licenses"
cp "$cache/model.gguf" "$resources/model.gguf"
cp "$cache/Qwen-LICENSE" "$resources/licenses/"
cp "$bin"/LICENSE* "$resources/licenses/"
cp "$bin/llama-cli" "$helper/llama-cli"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$helper/llama-cli"
for lib in "$bin"/libggml*.dylib "$bin/libllama.dylib"; do
  cp "$lib" "$libs/"
  codesign --force --sign - "$libs/$(basename "$lib")"
done
codesign --force --sign - --entitlements tool/Tutor.entitlements "$helper/llama-cli"
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"
ditto "$app" build/local/CicadaX.app
codesign --verify --deep --strict build/local/CicadaX.app
# The staging directory contains only this script's completed copy.
rm -r "$stage"
echo "Built $PWD/build/local/CicadaX.app"
