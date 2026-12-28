#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
# Sans réseau, les nœuds restent NotReady : inutile d'attendre.
KIND_WAIT=0s kind_up cni "$NODE_IMAGE" manifests/cluster.yaml
show kubectl get nodes
