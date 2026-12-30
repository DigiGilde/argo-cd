#!/usr/bin/env bash
# Zet de RIG-patchtak op de nieuwste upstream-release van een release-lijn.
#
# Draait in een checkout van de fork (remote "origin") met volledige historie. Zoekt de
# hoogste tak rig/ns-sync-<lijn>.<patch>, de hoogste upstream-tag v<lijn>.<patch>, en
# rebaset de commits van die tak op de nieuwe tag als rig/ns-sync-<nieuwe versie>.
#
# Uitvoer (naar $GITHUB_OUTPUT als die bestaat, anders stdout):
#   changed=true|false   er is een nieuwe tak gepusht (of die bestond al zonder image)
#   branch=...           de tak waaruit gebouwd moet worden
#   base_tag=...         de upstream-tag onder die tak
#   image_tag=...        <base_tag>-rig1
#   conflict=true        de rebase liep vast; conflict_commit en conflict_files staan erbij
#
# Gebruik: rig-rebase.sh <lijn> [--dry-run]     bijvoorbeeld: rig-rebase.sh 3.5
set -euo pipefail

LINE="${1:?release-lijn verplicht, bijvoorbeeld 3.5}"
DRY_RUN="${2:-}"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/argoproj/argo-cd.git}"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

out() { echo "$1=$2" >> "$OUT"; }

highest() { sort -V | tail -1; }

git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "$UPSTREAM_URL"
git fetch --quiet --no-tags upstream "refs/tags/v${LINE}.*:refs/tags/v${LINE}.*"
git fetch --quiet origin "refs/heads/rig/*:refs/remotes/origin/rig/*"

LATEST_TAG="$(git tag -l "v${LINE}.*" | grep -E "^v${LINE//./\\.}\.[0-9]+$" | highest)"
CURRENT_BRANCH="$(git for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/origin/rig/ns-sync-${LINE}.*" \
  | grep -E "^rig/ns-sync-${LINE//./\\.}\.[0-9]+$" | highest)"

if [ -z "$CURRENT_BRANCH" ]; then
  echo "::error::Geen tak rig/ns-sync-${LINE}.* in de fork; begin die met de hand."
  exit 1
fi

CURRENT_TAG="v${CURRENT_BRANCH#rig/ns-sync-}"
NEW_BRANCH="rig/ns-sync-${LATEST_TAG#v}"
echo "Patchtak: $CURRENT_BRANCH (op $CURRENT_TAG), nieuwste upstream: $LATEST_TAG"

if [ "$CURRENT_TAG" = "$LATEST_TAG" ]; then
  echo "Patchtak staat al op de nieuwste release."
  out changed false
  out branch "$CURRENT_BRANCH"
  out base_tag "$CURRENT_TAG"
  exit 0
fi

if ! git merge-base --is-ancestor "$CURRENT_TAG" "origin/$CURRENT_BRANCH"; then
  echo "::error::$CURRENT_BRANCH staat niet op $CURRENT_TAG; de naam van de tak klopt niet met de basis."
  exit 1
fi

echo "Te rebasen commits:"
git log --oneline "$CURRENT_TAG..origin/$CURRENT_BRANCH"

git -c advice.detachedHead=false checkout --quiet --detach "origin/$CURRENT_BRANCH"
if ! git -c core.editor=true rebase --quiet --onto "$LATEST_TAG" "$CURRENT_TAG"; then
  COMMIT="$(git log -1 --format='%h %s' REBASE_HEAD 2>/dev/null || echo onbekend)"
  FILES="$(git diff --name-only --diff-filter=U | paste -sd ' ' -)"
  git rebase --abort
  echo "::error::Rebase van $CURRENT_BRANCH op $LATEST_TAG loopt vast op $COMMIT ($FILES)"
  out changed false
  out conflict true
  out base_tag "$LATEST_TAG"
  out branch "$NEW_BRANCH"
  out conflict_commit "$COMMIT"
  out conflict_files "$FILES"
  exit 0
fi

echo "Rebase op $LATEST_TAG gelukt:"
git log --oneline "$LATEST_TAG..HEAD"

if [ "$DRY_RUN" = "--dry-run" ]; then
  echo "--dry-run: $NEW_BRANCH niet gepusht."
else
  git push --quiet origin "HEAD:refs/heads/$NEW_BRANCH"
  echo "Gepusht: $NEW_BRANCH"
fi

out changed true
out branch "$NEW_BRANCH"
out base_tag "$LATEST_TAG"
out image_tag "${LATEST_TAG}-rig1"
