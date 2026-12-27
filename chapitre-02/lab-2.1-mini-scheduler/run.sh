#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-2.1"; mkdir -p "$T"

step "1. Des pods confiés à un scheduler qui n'existe pas"
kubectl create namespace lab-21 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-21 delete deploy app --ignore-not-found --wait=true >/dev/null
show kubectl apply -f manifests/rbac.yaml -f manifests/app.yaml
sleep 4
kubectl -n lab-21 get pods --no-headers | tee "$T/avant"

step "2. Une identité, un jeton court, et curl"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"
CA="$T/ca.crt"; kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d >"$CA"
TOKEN="$(kubectl -n lab-21 create token bash-scheduler --duration=10m)"
export API CA TOKEN
info "Droits du jeton (principe du moindre privilège) :"
for q in "list pods" "create pods --subresource=binding" "delete pods" "get secrets"; do
  # shellcheck disable=SC2086
  info "$q : $(kubectl auth can-i $q --as=system:serviceaccount:lab-21:bash-scheduler 2>/dev/null || true)"
done
info "Lecture des secrets avec ce jeton :"
curl -sS --cacert "$CA" -H "Authorization: Bearer $TOKEN" "$API/api/v1/namespaces/kube-system/secrets" | jq -r '"   \(.code) \(.reason)"' | tee "$T/secrets"

step "3. Notre scheduler entre en scène"
CYCLES=6 ./bash-scheduler.sh | tee "$T/decisions"
kubectl -n lab-21 rollout status deploy/app --timeout=60s
show kubectl -n lab-21 get pods -o custom-columns='POD:.metadata.name,NOEUD:.spec.nodeName,PHASE:.status.phase'
