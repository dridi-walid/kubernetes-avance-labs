#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
printf 'kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\nnodes: [{ role: control-plane }]\n' >"$STATE_DIR/etcd.yaml"
kind_up etcd "$NODE_IMAGE" "$STATE_DIR/etcd.yaml"
kubectl wait --for=condition=Ready nodes --all --timeout=120s
