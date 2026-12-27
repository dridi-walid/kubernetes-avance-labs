#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster etcd; T="$STATE_DIR/lab-3.2"
absent() { ! kubectl -n default get configmap apres-snapshot; }
check "la suppression avait bien eu lieu" grep -q NotFound "$T/catastrophe"
check_eq "la ConfigMap est revenue avec sa valeur" 42 "$(cat "$T/prix")"
check_eq "le Deployment est de nouveau disponible" 2 "$(kubectl -n boutique get deploy caisse -o jsonpath='{.status.availableReplicas}')"
check "l'objet créé après le snapshot n'existe plus" absent
if [ "$(cat "$T/rv-apres")" -gt 1000000000 ]; then ok "le compteur de révisions a été avancé ($(cat "$T/rv-apres"))"; else ko "révision non avancée"; fi
check "l'ancien répertoire etcd est conservé" docker exec "$CLUSTER-control-plane" sh -c 'ls -d /var/lib/etcd-ancien-*'
finish
