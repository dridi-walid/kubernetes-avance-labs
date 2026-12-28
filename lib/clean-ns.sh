#!/usr/bin/env bash
# Nettoyage générique : clean-ns.sh <numéro du lab> <namespace> <cluster>
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"
use_cluster "$3"
supprime() { # supprime <motif> <types> : tous les objets globaux dont le nom correspond
  local objet
  kubectl get "$2" -o name 2>/dev/null | { grep -E "$1" || true; } | while read -r objet; do kubectl delete "$objet"; done
}
# D'abord ce qui peut bloquer l'API, puis les namespaces, puis les autres objets globaux.
# Tous portent le nom du lab : en préfixe, ou dans leur groupe d'API (xxx.lab-71.kav.example).
supprime "[/.]$2[-.]" validatingwebhookconfigurations,mutatingwebhookconfigurations,apiservices
supprime "[/.]$2[-.]" validatingadmissionpolicybindings,validatingadmissionpolicies,mutatingadmissionpolicybindings,mutatingadmissionpolicies
supprime "/$2(-|\$)" namespaces
supprime "[/.]$2[-.]" customresourcedefinitions,clusterroles,clusterrolebindings,flowschemas,prioritylevelconfigurations,certificatesigningrequests
supprime "/$2-" storageversionmigrations
kubectl -n kube-system get rolebindings -o name |
  { grep "/$2-" || true; } | while read -r objet; do kubectl -n kube-system delete "$objet"; done
rm -rf "${STATE_DIR:?}/lab-$1"
