#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-1.3"; mkdir -p "$T"
versions() { kubectl -n lab-13 get pods -l app=web -o json | jq -r '[.items[] | "\(.metadata.name)=\(.spec.containers[0].env[0].value)"] | join(" ")'; }
uid_web1() { kubectl -n lab-13 get pod web-1 -o jsonpath='{.metadata.uid}'; }
web1_recree() { local u; u="$(uid_web1)" && [ -n "$u" ] && [ "$u" != "$1" ]; }
pvc2_absent() { ! kubectl -n lab-13 get pvc data-web-2; }

step "1. Création ordonnée : web-0, puis web-1, puis web-2"
kubectl create namespace lab-13 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
show kubectl apply -f manifests/web.yaml
kubectl -n lab-13 rollout status sts/web --timeout=180s
kubectl -n lab-13 get pods -l app=web -o custom-columns='POD:.metadata.name,INDEX:.metadata.labels.apps\.kubernetes\.io/pod-index,CREE:.metadata.creationTimestamp,IP:.status.podIP'

step "2. Identité réseau : un nom DNS stable par pod"
show kubectl -n lab-13 exec web-0 -c nginx -- wget -qO- http://web-1.web.lab-13.svc.cluster.local

step "3. Le pod meurt, l'identité et le volume restent"
AVANT="$(uid_web1)"
show kubectl -n lab-13 delete pod web-1
wait_until 60 "web-1 recréé" web1_recree "$AVANT"
kubectl -n lab-13 wait --for=condition=Ready pod/web-1 --timeout=60s
kubectl -n lab-13 exec web-1 -c nginx -- cat /usr/share/nginx/html/index.html | tee "$T/contenu"

step "4. Canari : partition=2, seul l'ordinal 2 change"
kubectl -n lab-13 patch sts web --type=merge -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":2}}}}'
show kubectl -n lab-13 set env sts/web -c nginx VERSION=v2
kubectl -n lab-13 rollout status sts/web --timeout=120s
versions | tee "$T/canari"
info "Le canari est bon : on ouvre la partition."
kubectl -n lab-13 patch sts web --type=merge -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":0}}}}'
kubectl -n lab-13 rollout status sts/web --timeout=180s
versions

step "5. Réduction : le PVC de l'ordinal retiré est supprimé"
show kubectl -n lab-13 scale sts/web --replicas=2
wait_until 60 "PVC data-web-2 supprimé" pvc2_absent
show kubectl -n lab-13 get pvc
