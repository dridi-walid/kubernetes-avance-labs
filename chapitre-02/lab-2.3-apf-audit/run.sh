#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-2.3"; mkdir -p "$T"
CP="$CLUSTER-control-plane"

step "1. Les couloirs par défaut de l'API server"
kubectl create namespace lab-23 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl get prioritylevelconfigurations -o json |
  jq -r '.items[] | "\(.metadata.name)\t\(.spec.type)\t\(.spec.limited.nominalConcurrencyShares // .spec.exempt.nominalConcurrencyShares // 0)"' | sort | column -t

step "2. Un couloir étroit pour le client bruyant"
show kubectl apply -f manifests/apf.yaml
sleep 2

step "3. Le client bavard : 1500 listes de tous les pods, 60 à la fois"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"
kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d >"$T/ca.crt"
TOKEN="$(kubectl -n lab-23 create token bavard --duration=10m)"
kubectl get --raw /version >/dev/null
( umask 077; printf 'header = "Authorization: Bearer %s"\ncacert = "%s"\nsilent\noutput = "/dev/null"\nwrite-out = "%%{http_code}\\n"\n' "$TOKEN" "$T/ca.crt" >"$T/curlrc" )
curl -K "$T/curlrc" --parallel --parallel-max 60 "$API/api/v1/pods?req=[1-1500]" >"$T/codes" 2>/dev/null &
BRUIT=$!
sleep 1
info "Pendant ce temps, un administrateur travaille normalement :"
for _ in 1 2 3; do kubectl get --raw '/api/v1/namespaces/default' >/dev/null && echo 200; done | tee "$T/admin" | tr '\n' ' '; echo
wait "$BRUIT" || true
info "Réponses reçues par le client bavard :"
sort "$T/codes" | uniq -c

step "4. La métrique à surveiller"
kubectl get --raw /metrics | grep '^apiserver_flowcontrol_rejected_requests_total' | grep lab-23 | tee "$T/metrique"

step "5. L'audit : qui a lu ce Secret ?"
kubectl -n lab-23 create secret generic coffre --from-literal=motdepasse=ne-doit-pas-fuiter --dry-run=client -o yaml | kubectl apply -f - >/dev/null
curl -K "$T/curlrc" "$API/api/v1/namespaces/lab-23/secrets/coffre"
rm -f "$T/curlrc"
sleep 2
docker exec "$CP" cat /var/log/kubernetes/audit.log |
  jq -c 'select(.objectRef.resource=="secrets" and .objectRef.name=="coffre" and .verb=="get")
         | {heure: .requestReceivedTimestamp, qui: .user.username, verbe: .verb, objet: "\(.objectRef.namespace)/\(.objectRef.name)", code: .responseStatus.code}' | tail -1 | tee "$T/audit"
docker exec "$CP" cat /var/log/kubernetes/audit.log | grep -c 'ne-doit-pas-fuiter' >"$T/fuite" || true
info "Occurrences du mot de passe dans l'audit : $(cat "$T/fuite")"
