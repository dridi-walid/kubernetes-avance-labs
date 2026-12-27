#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
kind_up upgrade "$OLD_NODE_IMAGE" manifests/cluster.yaml
kubectl wait --for=condition=Ready nodes --all --timeout=120s >/dev/null
kubectl apply -f manifests/app.yaml
kubectl rollout status deploy/vitrine --timeout=120s
show kubectl get nodes
