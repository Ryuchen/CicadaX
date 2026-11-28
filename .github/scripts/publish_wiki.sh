#!/usr/bin/env bash
# Run a page renderer against a disposable Wiki checkout; publish one atomic commit.
set -euo pipefail
gh auth setup-git --hostname github.com
wiki=$(mktemp -d "$RUNNER_TEMP/cicadax-wiki.XXXXXX")
git clone --quiet "${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}.wiki.git" "$wiki"
git -C "$wiki" config user.name 'github-actions[bot]'
git -C "$wiki" config user.email '41898282+github-actions[bot]@users.noreply.github.com'
for attempt in 1 2 3; do
  python3 "$@" "$wiki"
  git -C "$wiki" add -- '*.md'
  if [[ "$1" == ".github/scripts/publish_weekly.py" ]]; then
    git -C "$wiki" add -- weekly-data/
  fi
  if git -C "$wiki" diff --cached --quiet; then
    echo 'Wiki is up to date.'
    exit 0
  fi
  git -C "$wiki" commit -m "Sync $(basename "$1" .py) from Actions run $GITHUB_RUN_ID"
  if git -C "$wiki" push origin HEAD; then exit 0; fi
  git -C "$wiki" fetch origin
  git -C "$wiki" reset --hard '@{upstream}'
done
exit 1
