#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash tool/prepare_misans.sh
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
