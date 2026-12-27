#!/usr/bin/env bash
# Nettoyage générique : clean-ns.sh <numéro du lab> <namespace>
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"
use_cluster base
kubectl delete namespace "$2" --ignore-not-found
# Objets hors namespace : ils portent tous le préfixe "<namespace>-".
kubectl get clusterroles,clusterrolebindings,flowschemas,prioritylevelconfigurations -o name |
  { grep "/$2-" || true; } | while read -r objet; do kubectl delete "$objet"; done
kubectl -n kube-system get rolebindings -o name |
  { grep "/$2-" || true; } | while read -r objet; do kubectl -n kube-system delete "$objet"; done
rm -rf "${STATE_DIR:?}/lab-$1"
