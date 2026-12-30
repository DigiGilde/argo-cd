#!/usr/bin/env bash
# Smoke test van een argocd-rig image: versie, eigen UID, en draaien onder een willekeurige
# UID met gid 0 zoals OpenShift die toekent. Dezelfde controles als `task test` in
# RIG-Cluster/images/argocd-rig.
#
# Gebruik: rig-smoke.sh <image-ref> <verwachte-versie>
set -euo pipefail

IMG="${1:?image verplicht}"
WANT="${2:?verwachte versie verplicht, bijvoorbeeld v3.5.13-rig1}"
UID_PROBE="${UID_PROBE:-1001620000}"

run() { docker run --rm "$@"; }

echo "1/3 versie"
GOT="$(run "$IMG" argocd version --client --short | awk '{print $2}')"
[ "$GOT" = "$WANT" ] || { echo "::error::argocd meldt $GOT, verwacht $WANT"; exit 1; }
echo "  argocd $GOT"

echo "2/3 eigen UID"
run "$IMG" id | grep -q '^uid=999(argocd)' || { echo "::error::image draait niet als uid 999"; exit 1; }

echo "3/3 willekeurige UID $UID_PROBE:0 (OpenShift)"
run --user "$UID_PROBE:0" "$IMG" argocd version --client --short >/dev/null
run --user "$UID_PROBE:0" "$IMG" sh -c 'touch /home/argocd/.uid-probe'
run --user "$UID_PROBE:0" "$IMG" sh -c \
  'cd /tmp && git init -q probe && cd probe && git -c user.email=probe@rig.local -c user.name=probe commit -q --allow-empty -m probe'
run --user "$UID_PROBE:0" "$IMG" sh -c 'helm version --short >/dev/null && kustomize version >/dev/null'

if run --entrypoint sh "$IMG" -c 'test -e /usr/bin/pebble'; then
  echo "::error::/usr/bin/pebble staat in de image"
  exit 1
fi

echo "Smoke test geslaagd voor $IMG"
