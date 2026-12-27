#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster ha; T="$STATE_DIR/lab-3.1"; P="$PREFIX-ha"
check_eq "quatre nœuds prêts" 4 "$(kubectl get nodes --no-headers | grep -cw Ready)"
check_eq "trois control planes" 3 "$(kubectl get nodes -l node-role.kubernetes.io/control-plane --no-headers | wc -l | tr -d ' ')"
check_eq "trois membres etcd" 3 "$(kubectl -n kube-system get pods -l component=etcd --no-headers | grep -c Running)"
check_eq "aucun CoreDNS sur le control plane" 0 "$(kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide --no-headers | grep -c -- "$P-cp" || true)"
check_eq "CoreDNS tourne sur le worker" 3 "$(kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide --no-headers | grep -- "$P-w1" | grep -c Running)"
check "les clients passent par le load balancer" sh -c "kubectl -n kube-system get cm kubeadm-config -o yaml | grep -q 'controlPlaneEndpoint: $P-lb:6443'"
check "le nœud coupé a bien été vu NotReady" grep -q NotReady "$T/pendant-panne"
reussies="$(grep -c ok "$T/ecritures")"
if [ "$reussies" -ge 25 ]; then ok "les écritures ont continué pendant la panne ($reussies sur 40)"; else ko "trop d'écritures perdues ($reussies sur 40)"; fi
check_eq "la dernière écriture a réussi" ok "$(tail -1 "$T/ecritures")"
finish
