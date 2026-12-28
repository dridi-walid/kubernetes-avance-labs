#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-5.2"; mkdir -p "$T"
k() { kubectl -n lab-52 "$@"; }
client() { k exec client -- "$@"; }
tirage() { # tirage <n> : n connexions au Service, compte des réponses par zone
  client sh -c "for i in \$(seq $1); do wget -qO- -T2 http://web; done" | sort | uniq -c | while read -r n pod; do
    printf '%s %s\n' "$(awk -v p="$pod" '$1 == p {print $2}' "$T/zones")" "$n"; done | sort
}

step "1. Trois pods, un Service, un client dans la zone a"
kubectl create namespace lab-52 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k apply -f manifests/web.yaml
k patch service web --type=merge -p '{"spec":{"trafficDistribution":null,"externalTrafficPolicy":"Cluster"}}' >/dev/null
k rollout status deployment/web --timeout=90s >/dev/null; k wait --for=condition=Ready pod/client --timeout=60s >/dev/null
IP="$(k get service web -o jsonpath='{.spec.clusterIP}')"; NOEUD="$(k get pod client -o jsonpath='{.spec.nodeName}')"
nft() { docker exec "$NOEUD" nft "$@"; }
k get pods -l app=web -o json | jq -r '.items[] | "\(.metadata.name) \(.spec.nodeName) \(.status.podIP)"' |
  while read -r p n ip; do echo "$p $(kubectl get node "$n" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}') $ip"; done | tee "$T/zones"

step "2. Le chemin dans nftables, en deux sauts"
CHAINE="$(nft list map ip kube-proxy service-ips | grep -F "$IP " | grep -oE 'service-[^ ,]+' | head -1)"
points() { nft list chain ip kube-proxy "$CHAINE" | grep -oE '10\.244\.[0-9.]+' | sort -u | wc -l | tr -d ' '; }
points_a() { [ "$(points)" = "$1" ]; }
wait_until 30 "kube-proxy connaît les trois pods" points_a 3
info "ClusterIP $IP, vu du nœud $NOEUD"
nft list map ip kube-proxy service-ips | grep -F "$IP " | tr -s '\t ' ' ' | tee "$T/saut1"
nft list chain ip kube-proxy "$CHAINE" | tee "$T/saut2"

step "3. Le tirage est aléatoire, connexion par connexion"
tirage 300 | tee "$T/uniforme"

step "4. conntrack se souvient du choix"
client wget -qO- http://web >/dev/null
docker exec "$NOEUD" conntrack -L -p tcp --orig-dst "$IP" 2>/dev/null | tail -1 | tr -s ' ' | tee "$T/conntrack"

step "5. Un pod non prêt sort de la liste"
PERDU="$(awk '$2 == "zone-b" {print $1}' "$T/zones")"
k exec "$PERDU" -- rm /tmp/pret
wait_until 30 "kube-proxy retire le pod" points_a 2
k get endpointslices -l kubernetes.io/service-name=web -o json | jq -c '.items[].endpoints[] | {zone, ready: .conditions.ready}' | sort
tirage 100 | tee "$T/deux"
k exec "$PERDU" -- touch /tmp/pret
k wait --for=condition=Ready "pod/$PERDU" --timeout=30s >/dev/null

step "6. Rester dans sa zone"
k patch service web -p '{"spec":{"trafficDistribution":"PreferSameZone"}}'
wait_until 30 "chaque nœud garde le pod de sa zone" points_a 1
tirage 100 | tee "$T/zone"
LOCAL="$(awk '$2 == "zone-a" {print $1}' "$T/zones")"
k exec "$LOCAL" -- rm /tmp/pret
wait_until 30 "le trafic se replie sur les autres zones" points_a 2
info "le pod de la zone a n'est plus prêt :"
tirage 100 | tee "$T/repli"
k exec "$LOCAL" -- touch /tmp/pret
k patch service web --type=merge -p '{"spec":{"trafficDistribution":null}}' >/dev/null

step "7. Refuser ou se taire"
VIDE="$(k get service vide -o jsonpath='{.spec.clusterIP}')"
{ client wget -qO- -T3 "http://$VIDE" 2>&1 || true; } | grep -oE 'refused|timed out' | tee "$T/vide"
{ client wget -qO- -T3 "http://10.96.200.200" 2>&1 || true; } | grep -oE 'refused|timed out' | tee "$T/inconnue"
info "Service sans pod : refus immédiat. Adresse jamais attribuée : silence."

step "8. Qui a appelé ? L'adresse du client, de l'extérieur"
PORT="$(k get service web -o jsonpath='{.spec.ports[0].nodePort}')"; DEHORS="$CLUSTER-control-plane"
IP_DEHORS="$(kubectl get node "$DEHORS" -o jsonpath='{.status.addresses[0].address}')"
CIBLE="$(k get pod "$PERDU" -o jsonpath='{.status.hostIP}')"
appelants() { # les adresses vues par les trois serveurs pendant dix appels
  local depuis; depuis="$(docker exec "$DEHORS" date -u +%Y-%m-%dT%H:%M:%SZ)"
  docker exec "$DEHORS" sh -c "for i in 1 2 3 4 5 6 7 8 9 10; do curl -s -m2 http://$CIBLE:$PORT >/dev/null; done"
  k logs -l app=web --since-time="$depuis" --tail=-1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort | uniq -c
}
wait_until 30 "les trois pods sont prêts" k wait --for=condition=Ready pod -l app=web --timeout=1s
sleep 2
info "l'appelant est $IP_DEHORS, il vise $CIBLE:$PORT"
info "externalTrafficPolicy: Cluster"; appelants | tee "$T/cluster"
k patch service web -p '{"spec":{"externalTrafficPolicy":"Local"}}' >/dev/null; sleep 3
info "externalTrafficPolicy: Local"; appelants | tee "$T/local"
echo "$IP_DEHORS" >"$T/appelant"
