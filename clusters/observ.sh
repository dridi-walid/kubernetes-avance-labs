#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"
kind_up observ "$NODE_IMAGE" "$LABS_ROOT/clusters/observ.yaml"
kubectl wait --for=condition=Ready nodes --all --timeout=120s >/dev/null
show kubectl get nodes
