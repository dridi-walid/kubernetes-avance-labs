#!/usr/bin/env bash
# Facultatif (Go 1.26 ou plus) : le même contrat, tenu par l'opérateur écrit avec controller-runtime.
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
command -v go >/dev/null || die "Go est absent : cette variante est facultative"
use_cluster base
T="$STATE_DIR/lab-7.2"; mkdir -p "$T"
k() { kubectl -n lab-72 "$@"; }

step "1. Compiler, puis lancer l'opérateur sur votre poste"
kubectl -n lab-72-operateur scale deployment operateur-sites --replicas=0 >/dev/null
( cd go && go build -o "$T/operateur-go" . )
"$T/operateur-go" >"$T/journal-go" 2>&1 & OPERATEUR=$!
trap 'kill "$OPERATEUR" 2>/dev/null || true' EXIT
show kubectl apply -f manifests/site.yaml
show kubectl -n lab-72 wait --for=condition=Ready site/vitrine --timeout=90s
k get sites
ok "le Site est prêt"

step "2. Cette fois, le Service aussi est observé"
AVANT="$(k get service vitrine -o jsonpath='{.metadata.uid}')"
k delete service vitrine
revenu() { local u; u="$(k get service vitrine -o jsonpath='{.metadata.uid}')"; [ -n "$u" ] && [ "$u" != "$AVANT" ]; }
wait_until 20 "le Service revient" revenu; ok "le Service est revenu seul"

step "3. Suppression"
k delete site vitrine --timeout=30s
check_eq "l'annuaire est nettoyé" '{}' "$(kubectl -n lab-72-operateur get configmap annuaire -o json | jq -c '.data // {}')"
kill "$OPERATEUR"; wait "$OPERATEUR" 2>/dev/null || true
kubectl -n lab-72-operateur scale deployment operateur-sites --replicas=2 >/dev/null
finish
