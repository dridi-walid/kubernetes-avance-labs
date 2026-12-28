#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-5.3"; mkdir -p "$T"
k() { kubectl -n lab-53 "$@"; }
DNS="$(kubectl -n kube-system get service kube-dns -o jsonpath='{.spec.clusterIP}')"
questions() { # questions <pod> <nom> : résout le nom, puis montre ce que le serveur a reçu
  local avant; avant="$(k logs espion | grep -cE '^\[INFO\]')"
  k exec "$1" -- getent ahosts "$2" >/dev/null || true
  sleep 1; k logs espion | grep -E '^\[INFO\]' | tail -n "+$((avant + 1))" | sed 's/^\[INFO\] //'
}

step "1. Un serveur DNS qui écrit tout ce qu'on lui demande"
kubectl create namespace lab-53 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k delete pod espion defaut regle --ignore-not-found >/dev/null
render manifests/dns.yaml DNS_CLUSTER="$DNS" \
  IMAGE_COREDNS="$(kubectl -n kube-system get deployment coredns -o jsonpath='{.spec.template.spec.containers[0].image}')" | kubectl apply -f -
render manifests/clients.yaml ESPION="$(k get service espion -o jsonpath='{.spec.clusterIP}')" | kubectl apply -f -
k apply -f manifests/base.yaml
k wait --for=condition=Ready pod --all --timeout=120s >/dev/null
repond() { questions defaut kubernetes.default | grep NOERROR; }
wait_until 30 "l'espion répond" repond
k exec defaut -- cat /etc/resolv.conf

step "2. Une seule résolution, combien de questions ?"
info "api.exterieur.example avec ndots:5"
questions defaut api.exterieur.example | tee "$T/ndots5"
info "api.exterieur.example avec ndots:2"
questions regle api.exterieur.example | tee "$T/ndots2"
info "api.exterieur.example. avec un point final"
questions defaut api.exterieur.example. | tee "$T/point"
info "bilan : $(wc -l <"$T/ndots5" | tr -d ' ') questions, puis $(wc -l <"$T/ndots2" | tr -d ' '), puis $(wc -l <"$T/point" | tr -d ' ')"

step "3. Et les noms internes ?"
info "base.lab-53 avec ndots:2 : le nom n'a qu'un point, la recherche s'applique encore"
questions regle base.lab-53 | tee "$T/interne"

step "4. Un Service sans adresse virtuelle"
resout() { k exec defaut -- nslookup "$@" "$DNS" 2>/dev/null | awk '/^Name/ {n = 1} n && /^Address/ {print $2}' | sort; }
info "les pods derrière base :"; resout base.lab-53.svc.cluster.local | tee "$T/headless"
info "un membre précis, base-1 :"; resout base-1.base.lab-53.svc.cluster.local | tee "$T/membre"
info "port et noms, par un enregistrement SRV :"
k exec defaut -- nslookup -type=srv _sql._tcp.base.lab-53.svc.cluster.local "$DNS" | grep 'service =' | sort | tee "$T/srv"

step "5. Non prêt : absent d'un nom, présent dans l'autre"
k exec base-1 -- rm /tmp/pret
absent() { [ "$(resout base.lab-53.svc.cluster.local | wc -l)" -eq 1 ]; }
DEBUT="$(date +%s)"; wait_until 60 "base-1 sort du nom base" absent
info "base-1 a quitté le nom base après $(( $(date +%s) - DEBUT )) s"
info "base          : $(resout base.lab-53.svc.cluster.local | wc -l | tr -d ' ') adresse(s)" | tee "$T/public"
info "base-membres  : $(resout base-membres.lab-53.svc.cluster.local | wc -l | tr -d ' ') adresse(s)" | tee "$T/membres"
k exec base-1 -- touch /tmp/pret
