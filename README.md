# DigiGilde/argo-cd — waarom deze fork er is

Dit is een fork van [argoproj/argo-cd](https://github.com/argoproj/argo-cd) voor het RIG-platform ([RijksICTGilde/RIG-Cluster](https://github.com/RijksICTGilde/RIG-Cluster)). We draaien Argo CD in **namespace-mode**, met tientallen namespaces in de clusterconfiguratie. Precies op dat pad zitten bugs die upstream nog niet heeft opgelost: de clustercache loopt stuk als een namespace verdwijnt, en na elke projectaanmaak hing `user-applications` minutenlang. Daarom draaien we upstream Argo CD met een kleine set eigen patches, als image `argocd-rig`.

De fork is er voor twee dingen:

1. **De patches bijhouden en automatisch meebouwen.** De patchtak heet `rig/ns-sync-<upstream-versie>`, bijvoorbeeld `rig/ns-sync-3.5.13`: de upstream-tag plus onze commits erbovenop. Deze fork is de bron van waarheid voor die patches.
2. **De patches upstream krijgen.** PR's naar argoproj gaan vanuit deze fork. Elke patch die upstream landt, valt hier weg.

De fork mag weg zodra alle patches hieronder upstream in een release zitten. Dan draait RIG gewoon `quay.io/argoproj/argocd`.

## De patches

| Patch | Herkomst | Upstream |
|---|---|---|
| cherry-pick PR 27528 | Clustercache blijft leven als een namespace verdwijnt of RBAC-restricted is | [#27528](https://github.com/argoproj/argo-cd/pull/27528), open |
| drop stranded GVK on error, cap sync warnings | Twee fixes uit onze review op 27528 | hoort bij #27528 |
| refresh app health on tree-only refresh | `status.health` in de Application CR volgt de resource tree direct | nog geen issue/PR |
| adapt carried cache tests | Testaanpassing aan de 3.5-basis | vervalt met 27528 |
| cherry-pick PR 25229 (incremental namespace sync) | Een project aanmaken of verwijderen synct alleen die namespace bij | [#25229](https://github.com/argoproj/argo-cd/pull/25229), open |
| enable incremental namespace sync by default | Staat standaard aan; `ARGOCD_ENABLE_INCREMENTAL_NAMESPACE_SYNC=false` op de controller is de nooduitknop | vervalt met 25229 |
| pass incremental namespace sync flag at release-3.5 call sites | Testaanpassing aan de 3.5-basis | vervalt met 25229 |
| bump golang.org/x/net, drop pebble | CVE's in `x/net` (v0.64.0, CVE-2026-97044); `/usr/bin/pebble` uit de Ubuntu-basis | vervalt zodra upstream x/net ≥ v0.64.0 heeft |
| stop the watches of a removed namespace | Na een full sync bleven watches van een verwijderd project draaien en verzadigden de client-limiter | gat zit ook in #25229 |

De volledige toelichting per patch staat in de commitberichten op de patchtak.

## Wat er automatisch gebeurt

Deze tak (`rig-ci`) is de default-branch van de fork en bevat alleen de CI. De code staat op de patchtakken.

- **`rig-sync`**: elke ochtend om 05:17 UTC. Is er een nieuwe upstream-release `v3.5.x`, dan rebaset hij de patchtak daarop als `rig/ns-sync-3.5.x` en bouwt `v3.5.x-rig1`. Loopt de rebase vast, dan opent hij een issue in deze fork.
- **`rig-image`**: bouwt een image uit een patchtak. Eerst de unit tests van de pakketten die de patches raken (`gitops-engine` onder `-race`). Dan een native build voor amd64 en arm64, met per architectuur een smoke test, inclusief draaien onder een willekeurige OpenShift-UID. Pas daarna komt de tag op een multi-arch index in `ghcr.io/digigilde/argocd-rig`. Een bestaande tag wordt nooit overschreven.

In RIG-Cluster ziet Renovate de nieuwe tag en opent een PR. Uitrollen blijft een bewuste merge: eerst staging, dan productie.

De upstream-workflows van argoproj staan in deze fork uit.

## Met de hand

Een nieuwe image van dezelfde upstream-basis, bijvoorbeeld na een gewijzigde patch:

```bash
git push rig rig/ns-sync-3.5.13
gh workflow run rig-image.yaml -R DigiGilde/argo-cd -f branch=rig/ns-sync-3.5.13 -f image_tag=v3.5.13-rig4
```

### Een vastgelopen rebase oplossen

```bash
git fetch upstream --tags && git fetch rig
git switch -c rig/ns-sync-3.5.14 rig/rig/ns-sync-3.5.13
git rebase --onto v3.5.14 v3.5.13
# conflicten oplossen; bij go.mod: neem die van upstream en herhaal alleen onze bumps,
# bijvoorbeeld `go get golang.org/x/net@v0.64.0 && go mod tidy`
git push rig rig/ns-sync-3.5.14
gh workflow run rig-image.yaml -R DigiGilde/argo-cd -f branch=rig/ns-sync-3.5.14 -f image_tag=v3.5.14-rig1
```

Sluit daarna het issue.

## Instellingen van de fork

- Secret `RIG_PUSH_TOKEN`: een fine-grained personal access token, alleen voor `DigiGilde/argo-cd`, met de rechten Contents en Workflows op read/write. `rig-sync` pusht daarmee de nieuwe patchtak. Het `GITHUB_TOKEN` mag dat niet, omdat de tak upstream-wijzigingen in `.github/workflows` bevat, en deploy keys staan in de organisatie DigiGilde uit. Het token verloopt; vernieuw het op tijd, anders faalt `rig-sync` met een duidelijke melding.
- Variabelen (optioneel): `RIG_LINE` (standaard `3.5`) en `RIG_IMAGE` (standaard `ghcr.io/digigilde/argocd-rig`).
