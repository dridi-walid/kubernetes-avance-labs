#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-5.4"; mkdir -p "$T"
PODS="lab-54/front lab-54/api lab-54/base lab-54-autre/collecte lab-54-autre/intrus"
ip_de() { kubectl -n lab-54 get pod "$1" -o jsonpath='{.status.podIP}'; }
essais() { # depuis un pod : une colonne par destination, puis le DNS
  kubectl -n "${1%/*}" exec "${1#*/}" -- sh -c '
    oui() { "$@" >/dev/null 2>&1 && echo oui || echo .; }
    for ip in '"$IPS"'; do oui wget -qO- -T1 "http://$ip:8080" >"/tmp/$ip" & done
    oui timeout 2 nslookup -type=a kubernetes.default.svc.cluster.local >/tmp/dns & wait
    for f in '"$IPS"' dns; do cat "/tmp/$f"; done' | tr '\n' ' '
}
matrice() { # matrice <fichier> : qui joint qui, sur le port 8080 (« - » : le pod lui-même)
  local i=0 p
  for p in $PODS; do i=$((i + 1)); echo "${p#*/} $(essais "$p")" >"$T/source-$i" & done; wait
  { echo "DEPUIS front api base DNS"
    cat "$T"/source-[1-5] | awk '{ if (NR <= 3) $(NR + 1) = "-"; print }'; } | column -t | tee "$T/$1"
}
pose() { show kubectl apply -f "manifests/$1.yaml"; sleep 2; }

step "1. Sans politique, tout le monde parle à tout le monde"
for ns in lab-54 lab-54-autre; do kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f - >/dev/null; done
kubectl -n lab-54 delete networkpolicy --all >/dev/null
for p in $PODS; do render manifests/pod.yaml NS="${p%/*}" NOM="${p#*/}" | kubectl apply -f - >/dev/null; done
for ns in lab-54 lab-54-autre; do kubectl -n $ns wait --for=condition=Ready pod --all --timeout=90s >/dev/null; done
IPS="$(ip_de front) $(ip_de api) $(ip_de base)"
matrice libre

step "2. Une connexion ouverte avant la politique"
kubectl -n lab-54-autre exec intrus -- sh -c "rm -f /tmp/echo
  (while sleep 1; do echo tic; done | nc $(ip_de base) 9000 >/tmp/echo) </dev/null >/dev/null 2>&1 &
  sleep 3; echo \"échos reçus : \$(wc -l </tmp/echo)\""

step "3. Tout interdire"
pose 1-refus
matrice refus

step "4. Rendre le DNS"
pose 2-dns
matrice dns

step "5. Ouvrir les deux flux de l'application, et eux seuls"
pose 3-flux
matrice flux

step "6. Un tiret en trop"
pose 4-tiret-en-trop
matrice tiret
pose 5-corrige
matrice corrige

step "7. Et la connexion de l'intrus, ouverte avant la politique ?"
avance() { kubectl -n lab-54-autre exec intrus -- sh -c 'wc -l </tmp/echo'; }
AVANT="$(avance)"; sleep 3; APRES="$(avance)"
echo "$AVANT $APRES" >"$T/ancienne"
info "échos reçus : $AVANT, puis $APRES trois secondes plus tard"
info "nouvelle connexion : $(kubectl -n lab-54-autre exec intrus -- sh -c "wget -qO- -T1 http://$(ip_de base):8080" 2>/dev/null || echo refusée)"
kubectl -n lab-54-autre delete pod intrus --now >/dev/null
