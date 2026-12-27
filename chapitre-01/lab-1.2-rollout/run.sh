#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-1.2"; mkdir -p "$T"

step "1. Déployer la version naïve et la version de production"
kubectl create namespace lab-12 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
show kubectl apply -f manifests/naif.yaml -f manifests/prod.yaml
kubectl -n lab-12 rollout status deploy/naif --timeout=180s
kubectl -n lab-12 rollout status deploy/prod --timeout=180s
sleep 6   # laisse le naïf finir son démarrage réel

step "2. Charge de 100 req/s sur les deux services, puis rollout au bout de 5 s"
for c in naif prod; do
  kubectl -n lab-12 delete job "charge-$c" --ignore-not-found >/dev/null
  render manifests/charge.yaml CIBLE=$c IMAGE="$FORTIO_IMAGE" | kubectl apply -f - >/dev/null
done
for c in naif prod; do kubectl -n lab-12 wait --for=jsonpath='{.status.ready}'=1 "job/charge-$c" --timeout=180s >/dev/null; done
sleep 5
show kubectl -n lab-12 rollout restart deploy/naif deploy/prod

step "3. Résultat"
for c in naif prod; do
  kubectl -n lab-12 wait --for=condition=complete "job/charge-$c" --timeout=120s >/dev/null
  # Fortio résume par code HTTP : "Code 200 : 3496 (100.0 %)", "Code  -1 : 508 (14.5 %)"
  kubectl -n lab-12 logs "job/charge-$c" | grep '^Code ' >"$T/$c.txt"
  awk -v c="$c" '{n += $4; if ($2 != 200) e += $4} END {printf "   %-5s %d requêtes, %d en erreur (%.1f %%)\n", c, n, e, e * 100 / n}' "$T/$c.txt"
done
