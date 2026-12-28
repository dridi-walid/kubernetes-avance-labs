#!/usr/bin/env bash
# Installe Cilium avec cilium-values.yaml sur un cluster jetable, puis éprouve cluster-network-policy.yaml.
# Prérequis : helm, 3 Gio de mémoire libre. Suppression : bash essayer.sh supprimer
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
if [ "${1:-}" = supprimer ]; then kind_down cilium; exit; fi
command -v helm >/dev/null || die "helm est nécessaire"
printf '%s\n' 'kind: Cluster' 'apiVersion: kind.x-k8s.io/v1alpha4' \
  'networking: { disableDefaultCNI: true, kubeProxyMode: none }' \
  'nodes: [{ role: control-plane }, { role: worker }, { role: worker }]' >"$STATE_DIR/cilium.yaml"

step "1. Un cluster sans plug-in réseau et sans kube-proxy"
KIND_WAIT=0s kind_up cilium "$NODE_IMAGE" "$STATE_DIR/cilium.yaml"; use_cluster cilium
kubectl apply --server-side -f "https://raw.githubusercontent.com/kubernetes-sigs/network-policy-api/$NETPOL_API_VERSION/config/crd/standard/policy.networking.k8s.io_clusternetworkpolicies.yaml"

step "2. Cilium, avec les valeurs de production"
# Seule l'adresse de l'API change : le cluster jetable n'a pas de load balancer.
helm upgrade --install cilium cilium --repo https://helm.cilium.io --version "$CILIUM_VERSION" -n kube-system \
  -f cilium-values.yaml --set "k8sServiceHost=$CLUSTER-control-plane" >/dev/null
kubectl -n kube-system rollout status daemonset/cilium --timeout=240s | tail -1
kubectl -n kube-system rollout status deployment/coredns --timeout=120s | tail -1
kubectl -n kube-system exec daemonset/cilium -c cilium-agent -- cilium-dbg status --verbose 2>/dev/null |
  grep -E "^KubeProxyReplacement:|^Routing:|^Masquerading:|Backend Selection:" | cut -c1-90 | tee "$STATE_DIR/cilium.etat"

step "3. Qui peut joindre prod/web ?"
kubectl apply -f essai.yaml >/dev/null
kubectl -n prod delete networkpolicy --all >/dev/null
for n in prod essai surveillance; do kubectl -n "$n" wait --for=condition=Ready pod --all --timeout=90s >/dev/null; done
IP="$(kubectl -n prod get pod web -o jsonpath='{.status.podIP}')"
oui() { if "$@" >/dev/null 2>&1; then echo oui; else echo non; fi; }
va()  { oui kubectl -n "$1" exec "$2" -- wget -qO- -T 2 "http://$IP:8080/"; }
releve() {
  va essai c; va prod voisin; va surveillance c
  oui kubectl -n prod exec voisin -- nslookup -timeout=2 kubernetes.default.svc.cluster.local
}
# Une politique met un instant à s'appliquer : on relève jusqu'à lire deux fois la même chose.
etat() {
  local a="" b="x"
  until [ "$a" = "$b" ]; do b="$a"; sleep 2; a="$(releve | tr '\n' ' ')"; done
  # shellcheck disable=SC2086
  printf '%-32s %-7s %-8s %-14s %s\n' "$1" $a
}
printf '%-32s %-7s %-8s %-14s %s\n' "" essai voisin surveillance "DNS"
{ etat "aucune politique"
  kubectl apply -f cluster-network-policy.yaml >/dev/null; etat "règles de la plateforme"
  kubectl apply -f essai.yaml -l essai=ouvre >/dev/null; etat "+ une équipe ouvre tout"
  kubectl apply -f essai.yaml -l essai=ferme >/dev/null; etat "+ une équipe ferme les sorties"
} | tee "$STATE_DIR/cilium.matrice"
kubectl delete -f cluster-network-policy.yaml >/dev/null

step "Vérification"
ligne() { grep -F "$1" "$STATE_DIR/cilium.matrice" | awk '{print $(NF-3), $(NF-2), $(NF-1), $NF}'; }
check "kube-proxy est remplacé" grep -q 'KubeProxyReplacement: *True' "$STATE_DIR/cilium.etat"
check "routage natif"           grep -q 'Network: Native' "$STATE_DIR/cilium.etat"
check "Maglev"                  grep -q 'Maglev' "$STATE_DIR/cilium.etat"
check_eq "au départ, tout est ouvert"                  "oui oui oui oui" "$(ligne "aucune politique")"
check_eq "fermé par défaut, surveillance permise"      "non non oui oui" "$(ligne "règles de la plateforme")"
check_eq "l'équipe ouvre à ses voisins, pas à l'essai" "non oui oui oui" "$(ligne "ouvre tout")"
check_eq "le DNS survit à une équipe trop prudente"    "non non oui oui" "$(ligne "ferme les sorties")"
finish
