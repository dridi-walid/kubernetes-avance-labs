#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-2.4"; mkdir -p "$T"
places() { kubectl -n lab-24 get pods -l "app=$1" -o json | jq -r '.items[].spec.nodeName' | sort | uniq -c; }

step "1. Un second scheduler, avec son propre profil"
kubectl create namespace lab-24 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-24 delete deploy reparti tasse --ignore-not-found >/dev/null
show kubectl apply -f manifests/scheduler.yaml
kubectl -n lab-24 rollout status deploy/binpack-scheduler --timeout=120s
info "Deux schedulers, deux baux :"
kubectl get leases -A --no-headers | awk '/scheduler/ {print "   " $1 "/" $2 " -> " $3}'

step "2. Le même Deployment, confié à chaque scheduler"
render manifests/charge.yaml NOM=reparti SCHEDULER=default-scheduler | kubectl apply -f -
kubectl -n lab-24 rollout status deploy/reparti --timeout=60s
info "Profil par défaut :"; places reparti | tee "$T/reparti"
kubectl -n lab-24 delete deploy reparti >/dev/null
render manifests/charge.yaml NOM=tasse SCHEDULER=binpack | kubectl apply -f -
kubectl -n lab-24 rollout status deploy/tasse --timeout=60s
info "Profil binpack :"; places tasse | tee "$T/tasse"
