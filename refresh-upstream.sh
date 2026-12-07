#!/usr/bin/env bash
# Rebuild this fork from a fresh upstream release.
#
# Design note — why the repo has no upstream history:
# upstream is ~131 GB of objects, and Forgejo refuses shallow pushes
# ("shallow update not allowed" unless receive.shallowupdate is enabled
# server-side). So instead of carrying history we materialise the upstream
# *tree* for a tag into a shallow scratch clone and rsync it into a repo that
# holds exactly ONE synthetic commit. Builds only need the tree, Obtainium only
# needs versionCode, and there are never merge conflicts.
#
# Usage:  ./refresh-upstream.sh            # only acts if upstream has a new tag
#         ./refresh-upstream.sh --force    # rebuild the current latest tag
#
# Layout:
#   /home/nick/ha-android/repo      single-commit repo, force-pushed to Forgejo
#   /home/nick/ha-android/payload   files we add on top of upstream
#   /home/nick/ha-android/.work     scratch shallow clone (deleted each run)

set -euo pipefail

UPSTREAM="${UPSTREAM:-https://github.com/home-assistant/android.git}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$ROOT/repo"
PAYLOAD="$ROOT/payload"
WORK="$ROOT/.work"
FORCE="${1:-}"

log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }

NEW_TAG="$(git ls-remote --tags "$UPSTREAM" \
  | grep -oE 'refs/tags/[0-9]{4}\.[0-9]+\.[0-9]+$' \
  | sed 's#refs/tags/##' | sort -V | tail -1)"
[ -n "$NEW_TAG" ] || { log "ERROR: no upstream tag found"; exit 1; }

CURRENT_TAG=""
if [ -d "$REPO/.git" ]; then
  CURRENT_TAG="$(git -C "$REPO" log -1 --format=%s | sed -n 's/^hermes: upstream //p' | cut -d' ' -f1)"
fi
log "upstream latest=$NEW_TAG current=${CURRENT_TAG:-none} force=${FORCE:-no}"

if [ "$NEW_TAG" = "$CURRENT_TAG" ] && [ "$FORCE" != "--force" ]; then
  log "already at $NEW_TAG — nothing to do"; exit 0
fi

# 1. Materialise the upstream tree for that tag
rm -rf "$WORK"
git clone --quiet --depth 1 --branch "$NEW_TAG" "$UPSTREAM" "$WORK"
log "checked out upstream $NEW_TAG"

# 2. Sync it into the (single-commit) repo working tree
mkdir -p "$REPO"
rsync -a --delete --exclude '.git/' "$WORK/" "$REPO"/

cd "$REPO"

# 3. Re-apply the payload
cp -a "$PAYLOAD"/. .
# Drop upstream CI: their pipelines (e2e, translations, Play publishing) are not
# ours to run. Composite actions under .github/actions/ are kept — our workflow uses one.
find .github/workflows -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) -delete 2>/dev/null || true
mkdir -p .github/workflows
cp "$PAYLOAD/.github/workflows/hermes-build.yml" .github/workflows/

# 4. One synthetic commit
[ -d .git ] || { git init -q -b main; git remote add origin http://192.168.1.61:3010/nick/ha-android-hermes.git; git config credential.helper store; }
git config user.name hermes
git config user.email hermes@localhost
git add -A
if git diff --cached --quiet; then
  log "tree unchanged; refreshing tag only"
else
  git commit -q -m "hermes: upstream $NEW_TAG"
fi

# 5. Publish main (the mirror forwards it to GitHub).
git push --force origin HEAD:main

# Only tag when the trained model is actually in the tree: the tag is what fires
# the GitHub build, so tagging without it just produces a red run that fails the
# "model missing" guard.
if [ -f app/src/main/assets/wakeword/hey_hermes.json ] && [ -f app/src/main/assets/wakeword/hey_hermes.tflite ]; then
  git tag -f "hermes-v$NEW_TAG" >/dev/null
  git push --force origin "hermes-v$NEW_TAG"
  log "pushed hermes-v$NEW_TAG — tag push triggers the GitHub build"
else
  log "no hey_hermes model in payload — pushed main only, skipped tag/build"
fi

rm -rf "$WORK"
