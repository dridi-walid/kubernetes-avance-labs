#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-2.2"; mkdir -p "$T"
W1="$CLUSTER-worker"; W3="$CLUSTER-worker3"
places() { kubectl -n lab-22 get pods -l "app=$1" -o json | jq -r '.items[] | "\(.spec.nodeName // "-") \(.status.phase)"' | sort | uniq -c; }
en_attente() { [ "$(kubectl -n lab-22 get pods -l app=api -o json | jq '[.items[] | select(.status.phase=="Pending" and .metadata.deletionTimestamp==null)] | length')" = 1 ]; }
nettoyer() { kubectl uncordon "$W1" >/dev/null 2>&1 || true; kubectl taint node "$W3" pool- >/dev/null 2>&1 || true; kubectl taint node "$W1" maintenance- >/dev/null 2>&1 || true; kubectl label node "$W3" pool- >/dev/null 2>&1 || true; }
trap nettoyer EXIT   # le cluster est partagé : on le rend propre, même en cas d'erreur
nettoyer

step "1. Un pool dédié : label pour attirer, taint pour repousser"
kubectl create namespace lab-22 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-22 delete deploy --all >/dev/null
show kubectl label node "$W3" pool=calcul
show kubectl taint node "$W3" pool=calcul:NoSchedule
show kubectl apply -f manifests/dedie.yaml
kubectl -n lab-22 rollout status deploy/calcul --timeout=60s
kubectl -n lab-22 rollout status deploy/tolere-seulement --timeout=60s
info "Avec toleration et affinité :";    places calcul | tee "$T/calcul"
info "Avec toleration seule (les pods vont n'importe où) :"; places tolere-seulement | tee "$T/tolere"
kubectl taint node "$W3" pool- >/dev/null

step "2. Une réplique par zone"
show kubectl apply -f manifests/zones.yaml
kubectl -n lab-22 rollout status deploy/api --timeout=60s
places api | tee "$T/zones"

step "3. Maintenance de la zone A : NoExecute expulse après 5 s"
info "cordon d'abord : nos pods tolèrent ce taint 5 s, ils pourraient revenir sur ce nœud."
show kubectl cordon "$W1"
show kubectl taint node "$W1" maintenance=oui:NoExecute
wait_until 40 "un pod de remplacement en attente" en_attente
places api | tee "$T/maintenance"
info "Pourquoi ce pod attend-il ? Le scheduler l'explique :"
kubectl -n lab-22 get events --field-selector reason=FailedScheduling -o json | jq -r '.items[-1].message' | tee "$T/raison"

step "4. Fin de la maintenance : la répartition se rétablit"
show kubectl taint node "$W1" maintenance-
show kubectl uncordon "$W1"
kubectl -n lab-22 rollout status deploy/api --timeout=60s
places api | tee "$T/retour"
