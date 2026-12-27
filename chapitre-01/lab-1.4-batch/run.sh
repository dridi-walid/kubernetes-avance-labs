#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base

step "1. Job indexé : six index, l'index 3 est irrécupérable"
kubectl create namespace lab-14 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-14 delete job lot rapport-manuel --ignore-not-found >/dev/null
show kubectl apply -f manifests/lot.yaml
kubectl -n lab-14 wait --for=condition=Failed job/lot --timeout=120s
kubectl -n lab-14 get job lot -o json |
  jq '{completedIndexes: .status.completedIndexes, failedIndexes: .status.failedIndexes, succeeded: .status.succeeded, raison: (.status.conditions[] | select(.type=="Failed") | .reason)}'

step "2. CronJob avec fuseau horaire, déclenché à la main"
show kubectl apply -f manifests/rapport.yaml
show kubectl -n lab-14 create job rapport-manuel --from=cronjob/rapport
kubectl -n lab-14 wait --for=condition=complete job/rapport-manuel --timeout=60s
kubectl -n lab-14 logs job/rapport-manuel

step "3. DaemonSet : un agent par nœud, control plane compris"
show kubectl apply -f manifests/agent.yaml
kubectl -n lab-14 rollout status ds/agent --timeout=120s
kubectl -n lab-14 get pods -l app=agent -o custom-columns='POD:.metadata.name,NOEUD:.spec.nodeName'
