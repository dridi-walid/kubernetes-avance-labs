#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-7.4"; mkdir -p "$T"
A=v1.lab-74.kav.example
k() { kubectl -n lab-74 "$@"; }
disponible() { kubectl get apiservice "$A" -o jsonpath='{.status.conditions[?(@.type=="Available")]}'; }

step "1. Un serveur, son certificat, et une ligne dans l'annuaire des API"
kubectl create namespace lab-74 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k delete rolebinding dalia --ignore-not-found >/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=couts" \
  -addext "subjectAltName=DNS:couts.lab-74.svc" -keyout "$T/tls.key" -out "$T/tls.crt" 2>/dev/null
k create secret tls couts-tls --cert="$T/tls.crt" --key="$T/tls.key" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k create configmap code --from-file=serveur.py --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f manifests/serveur.yaml; k scale deployment couts --replicas=1 >/dev/null
k rollout restart deployment/couts >/dev/null; k rollout status deployment/couts --timeout=90s >/dev/null
render manifests/apiservice.yaml CA="$(base64 <"$T/tls.crt" | tr -d '\n')" | kubectl apply -f -
show kubectl wait --for=condition=Available "apiservice/$A" --timeout=60s

step "2. Une ressource calculée, qu'on lit comme les autres"
servie() { kubectl get couts.lab-74.kav.example -n kube-system; }
wait_until 30 "la nouvelle API est découverte" servie
servie | tee "$T/couts"
info "CRD correspondante : $(kubectl get crd -o name | grep -c lab-74 || true)"
k get couts.lab-74.kav.example -o json | jq -c '.items[0] | {kind, cpu, memoireGio, eurosParMois}'

step "3. Les droits restent ceux de Kubernetes"
k --as=dalia get couts.lab-74.kav.example 2>&1 | tee "$T/interdit" || true
kubectl apply -f manifests/lecture.yaml >/dev/null
k --as=dalia get couts.lab-74.kav.example | tee "$T/permis"

step "4. Et si on appelle le serveur directement, en se disant administrateur ?"
IP="$(k get service couts -o jsonpath='{.spec.clusterIP}')"
docker exec "$CLUSTER-worker" curl -sk -m5 -H "X-Remote-User: admin" -H "X-Remote-Group: system:masters" \
  "https://$IP/apis/lab-74.kav.example/v1/couts" | jq -c '{code, message}' | tee "$T/direct"

step "5. Le serveur tombe : qui en souffre ?"
k scale deployment couts --replicas=0 >/dev/null
tombe() { disponible | grep '"status":"False"'; }
wait_until 60 "l'APIService passe indisponible" tombe
disponible | jq -r '.reason' | tee "$T/raison"
kubectl get --raw /apis/lab-74.kav.example/v1 2>&1 | cut -c1-200 | tee "$T/decouverte" || true
info "supprimons un namespace sans aucun rapport :"
# L'annuaire des API n'est relu que de temps en temps : le blocage peut demander quelques essais.
victime() {
  kubectl create namespace lab-74-victime || true; kubectl delete namespace lab-74-victime --wait=false; sleep 4
  kubectl get namespace lab-74-victime -o json | jq -e 'any(.status.conditions[]?; .type == "NamespaceDeletionDiscoveryFailure" and .status == "True")'
}
wait_until 15 "le namespace reste bloqué" victime
kubectl get namespace lab-74-victime -o json |
  jq -r '"\(.status.phase) : " + (.status.conditions[] | select(.type == "NamespaceDeletionDiscoveryFailure") | .reason)' | tee "$T/victime"

step "6. Le serveur revient"
k scale deployment couts --replicas=1 >/dev/null
show kubectl wait --for=condition=Available "apiservice/$A" --timeout=90s
show kubectl wait --for=delete namespace/lab-74-victime --timeout=90s
