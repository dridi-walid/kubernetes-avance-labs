#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster upgrade; T="$STATE_DIR/lab-3.3"
check_eq "API server en $UPGRADE_TO" "$UPGRADE_TO" "$(kubectl version -o json | jq -r .serverVersion.gitVersion)"
check_eq "tous les kubelets en $UPGRADE_TO" "$UPGRADE_TO" "$(kubectl get nodes -o json | jq -r '[.items[].status.nodeInfo.kubeletVersion] | unique | join(",")')"
check_eq "aucun nœud laissé en cordon" 0 "$(kubectl get nodes -o json | jq '[.items[] | select(.spec.unschedulable)] | length')"
check_eq "aucune requête perdue par les utilisateurs" 0 "$(awk '$2 != 200 {e += $4} END {print e + 0}' "$T/codes.txt")"
check "la sauvegarde etcd existe" docker exec "$CLUSTER-control-plane" test -s /var/sauvegarde/avant-upgrade.db
finish
