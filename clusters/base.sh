#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"
render "$LABS_ROOT/clusters/base.yaml" ROOT="$LABS_ROOT" >"$STATE_DIR/base.yaml"
kind_up base "$NODE_IMAGE" "$STATE_DIR/base.yaml"
kubectl wait --for=condition=Ready nodes --all --timeout=120s >/dev/null
show kubectl get nodes -L topology.kubernetes.io/zone
