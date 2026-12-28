#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster cni
T="$STATE_DIR/lab-5.1"; mkdir -p "$T"
N1="$CLUSTER-worker"; N2="$CLUSTER-worker2"
NOEUDS="$(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.podCIDR}{" "}{.status.addresses[?(@.type=="InternalIP")].address}{"\n"}{end}')"
sur() { local n="$1"; shift; docker exec "$n" "$@"; }
joint() { kubectl -n lab-51 exec "$1" -- ping -c1 -W2 "$2" >/dev/null 2>&1 && echo oui || echo non; }
ip_de() { kubectl -n lab-51 get pod "$1" -o jsonpath='{.status.podIP}'; }

step "1. Sans plug-in, aucun nœud n'est prêt"
kubectl get nodes -o jsonpath='{.items[0].status.conditions[?(@.type=="Ready")].message}' | tee "$T/avant"; echo
kubectl -n kube-system get pods -l k8s-app=kube-dns

step "2. Installer un plug-in : un programme et un fichier"
echo "$NOEUDS" | while read -r nom sous_reseau _; do
  docker cp -q kav-cni "$nom:/opt/cni/bin/kav-cni"; sur "$nom" chmod 755 /opt/cni/bin/kav-cni </dev/null
  render manifests/10-kav.conflist SOUS_RESEAU="$sous_reseau" | docker exec -i "$nom" sh -c 'cat >/etc/cni/net.d/10-kav.conflist'
  info "$nom : $sous_reseau"
done
show kubectl wait --for=condition=Ready nodes --all --timeout=90s

step "3. L'appeler à la main, comme containerd"
sur "$N1" ip netns del essai 2>/dev/null || true; sur "$N1" ip netns add essai
appel() { # appel <commande> : les variables CNI_*, la configuration sur stdin
  sur "$N1" bash -c 'jq "{cniVersion, name} + .plugins[0]" /etc/cni/net.d/10-kav.conflist |
    CNI_COMMAND='"$1"' CNI_CONTAINERID=essai123456789 CNI_NETNS=/var/run/netns/essai CNI_IFNAME=eth0 CNI_PATH=/opt/cni/bin /opt/cni/bin/kav-cni'
}
appel ADD | jq -c . | tee "$T/resultat"
info "dans l'espace réseau du faux pod :"
sur "$N1" ip netns exec essai ip -brief addr show eth0
sur "$N1" ip netns exec essai ip route
appel DEL; sur "$N1" ip netns del essai

step "4. Un nœud sait joindre ses pods, pas ceux des autres"
kubectl create namespace lab-51 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-51 delete pods,networkpolicies --all >/dev/null
echo "$NOEUDS" | while read -r _ sous_reseau _; do
  for n in $(echo "$NOEUDS" | awk '{print $1}'); do sur "$n" ip route del "$sous_reseau" </dev/null 2>/dev/null || true; done
done
for n in $(echo "$NOEUDS" | awk '{print $1}'); do sur "$n" nft delete table ip kav 2>/dev/null || true; done
render manifests/pods.yaml NOEUD1="$N1" NOEUD2="$N2" | kubectl apply -f - >/dev/null
kubectl -n lab-51 wait --for=condition=Ready pod --all --timeout=120s >/dev/null
kubectl -n lab-51 get pods -o wide | awk '{print $1, $3, $6, $7}' | column -t
info "a vers b, même nœud       : $(joint a "$(ip_de b)" | tee "$T/meme")"
info "a vers loin, autre nœud   : $(joint a "$(ip_de loin)" | tee "$T/autre-avant")"

step "5. Le rôle de l'agent : une route par nœud"
echo "$NOEUDS" | while read -r _ sous_reseau adresse; do
  echo "$NOEUDS" | while read -r nom _ _; do
    [ "$(echo "$NOEUDS" | awk -v n="$nom" '$1 == n {print $3}')" = "$adresse" ] || sur "$nom" ip route replace "$sous_reseau" via "$adresse" </dev/null
  done
done
sur "$N1" ip route | grep via
info "a vers loin               : $(joint a "$(ip_de loin)" | tee "$T/autre-apres")"

step "6. Sortir du cluster : il faut changer d'adresse source"
DEHORS="$(docker network inspect kind | jq -r '[.[0].IPAM.Config[] | select(.Gateway // "" | contains("."))][0].Gateway')"
info "a vers $DEHORS, hors du cluster : $(joint a "$DEHORS" | tee "$T/dehors-avant")"
echo "$NOEUDS" | while read -r nom sous_reseau _; do
  docker exec -i "$nom" nft -f - <<NFT
table ip kav {
  chain sortie {
    type nat hook postrouting priority srcnat;
    ip saddr $sous_reseau ip daddr != 10.244.0.0/16 masquerade
  }
}
NFT
done
info "avec une règle masquerade       : $(joint a "$DEHORS" | tee "$T/dehors-apres")"

step "7. Tout le reste fonctionne : Services et DNS"
show kubectl -n kube-system rollout status deployment/coredns --timeout=120s
resout() { kubectl -n lab-51 exec a -- nslookup -type=a kubernetes.default.svc.cluster.local; }
wait_until 30 "le DNS répond" resout
resout | tail -3 | tee "$T/dns"

step "8. Une NetworkPolicy acceptée par l'API, et ignorée par le réseau"
kubectl -n lab-51 apply -f manifests/interdit.yaml
sleep 3
info "a vers b, malgré l'interdiction : $(joint a "$(ip_de b)" | tee "$T/politique")"

step "9. Ce que containerd a demandé"
sur "$N1" sh -c 'grep lab-51 /var/log/kav-cni.log | tail -2 | cut -c1-150' | tee "$T/journal"
