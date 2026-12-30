#!/usr/bin/env bash
# Bouwt de patchtak en draait de unit tests van de pakketten die de RIG-patches raken.
#
# Welke pakketten dat zijn volgt uit de diff met de upstream-tag, zodat een nieuwe patch
# vanzelf zijn tests meekrijgt. gitops-engine is een eigen Go-module en draait onder -race,
# want daar zitten de cache-patches met hun concurrency.
#
# Gebruik: rig-test.sh <upstream-tag>      vanuit de root van de argo-cd checkout
set -euo pipefail

BASE_TAG="${1:?upstream-tag verplicht, bijvoorbeeld v3.5.13}"

changed_dirs() {
  git diff --name-only "$BASE_TAG" HEAD -- '*.go' | xargs -r -n1 dirname | sort -u
}

ROOT_PKGS=()
ENGINE_PKGS=()
E2E=false
while read -r dir; do
  [ -d "$dir" ] || continue
  case "$dir" in
    test/e2e*) E2E=true ;;
    gitops-engine/*) ENGINE_PKGS+=("./${dir#gitops-engine/}") ;;
    *) ROOT_PKGS+=("./$dir") ;;
  esac
done < <(changed_dirs)

echo "::group::go build ./..."
go build ./...
echo "::endgroup::"

if [ "${#ROOT_PKGS[@]}" -gt 0 ]; then
  echo "::group::go test ${ROOT_PKGS[*]}"
  go test "${ROOT_PKGS[@]}"
  echo "::endgroup::"
fi

if [ "${#ENGINE_PKGS[@]}" -gt 0 ]; then
  echo "::group::gitops-engine: go test -race ${ENGINE_PKGS[*]}"
  (cd gitops-engine && go test -race "${ENGINE_PKGS[@]}")
  echo "::endgroup::"
fi

# De e2e-tests vragen een cluster; hier alleen bewijzen dat ze compileren.
if [ "$E2E" = true ]; then
  echo "::group::go vet ./test/e2e/..."
  go vet ./test/e2e/...
  echo "::endgroup::"
fi
