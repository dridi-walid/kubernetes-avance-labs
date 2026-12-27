#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
P="$PREFIX-ha"; T="$STATE_DIR/lab-3.1"; mkdir -p "$T"
docker inspect "$P-cp1" >/dev/null 2>&1 || die "machines absentes : ./lab.sh up 3.1"
sur() { local m="$1"; shift; docker exec -i "$P-$m" "$@"; }          # en production : ssh
ip_de() { docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$P-$1"; }
etcdctl() { local m="$1"; shift; kubectl -n kube-system exec "etcd-$P-$m" -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key "$@"; }
etat_etcd() { # un membre par ligne : adresse, version, taille, index Raft, rôle
  etcdctl "$1" endpoint status --cluster -w json | jq -r '.[] | [.Endpoint, .Status.version, "\(.Status.dbSize / 1048576 * 10 | round / 10) Mio", "index=\(.Status.raftIndex)",
    (if .Status.leader == .Status.header.member_id then "leader" else "suiveur" end)] | "   " + join("   ")'
}
IGNORE='[SystemVerification, Swap, FileContent--proc-sys-net-bridge-bridge-nf-call-iptables]'

step "1. Les machines sont nues : un runtime, des binaires, rien d'autre"
show sur cp1 kubeadm version -o short
show sur cp1 crictl ps
info "Les phases que kubeadm init va enchaîner :"
sur cp1 kubeadm init --help | sed -n '/^preflight/,/^show-join-command/p' | grep -v '^  ' | cut -c1-90

step "2. Premier control plane"
TOKEN="$(sur cp1 kubeadm token generate)"; CERTKEY="$(sur cp1 kubeadm certs certificate-key)"
render manifests/init.yaml IP="$(ip_de cp1)" LB="$P-lb" TOKEN="$TOKEN" CERTKEY="$CERTKEY" VERSION="$K8S_VERSION" IGNORE="$IGNORE" |
  sur cp1 sh -c 'umask 077; cat >/root/init.yaml'
docker cp ../../production/kubeadm/patches/corednsdeployment+strategic.yaml "$P-cp1:/root/" >/dev/null
sur cp1 sh -c 'mkdir -p /root/patches && mv /root/corednsdeployment+strategic.yaml /root/patches/'
show sur cp1 kubeadm config validate --config /root/init.yaml
sur cp1 kubeadm init --config /root/init.yaml --upload-certs >"$T/init.log" 2>&1 || { tail -30 "$T/init.log"; die "kubeadm init a échoué"; }
grep -E '^\[(certs|etcd|control-plane|upload-certs|mark-control-plane|addons)\]' "$T/init.log" | awk '!vu[$1]++' | cut -c1-110

step "3. kubeconfig local, à travers le load balancer"
PORT="$(docker port "$P-lb" 6443/tcp | head -1 | sed 's/.*://')"
export KUBECONFIG="$STATE_DIR/ha.kubeconfig"
( umask 077; sur cp1 cat /etc/kubernetes/admin.conf | sed "s#https://$P-lb:6443#https://127.0.0.1:$PORT#" >"$KUBECONFIG" )
wait_until 60 "API via le load balancer" kubectl get --raw /readyz
show kubectl get nodes
info "NotReady : normal, aucun réseau de pods n'est installé."

step "4. Réseau de pods (kindnet ici, Cilium ou Calico en production)"
sur cp1 cat /kind/manifests/default-cni.yaml | sed 's#{{ .PodSubnet }}#10.244.0.0/16#' | kubectl apply -f - >/dev/null
kubectl wait --for=condition=Ready "node/$P-cp1" --timeout=120s

step "5. Deux autres control planes, un par un"
CAHASH="$(sur cp1 sh -c "openssl x509 -pubkey -in /etc/kubernetes/pki/ca.crt | openssl pkey -pubin -outform der 2>/dev/null | openssl dgst -sha256 | sed 's/^.* //'")"
rejoindre() { # rejoindre <machine> [control-plane]
  { render manifests/join.yaml IP="$(ip_de "$1")" LB="$P-lb" TOKEN="$TOKEN" CAHASH="$CAHASH" IGNORE="$IGNORE"
    [ "${2:-}" != control-plane ] || render manifests/join-control-plane.yaml IP="$(ip_de "$1")" CERTKEY="$CERTKEY"
  } | sur "$1" sh -c 'umask 077; cat >/root/join.yaml'
  sur "$1" kubeadm join --config /root/join.yaml >"$T/join-$1.log" 2>&1 || { tail -30 "$T/join-$1.log"; die "kubeadm join a échoué sur $1"; }
  info "$1 a rejoint le cluster"
}
rejoindre cp2 control-plane
rejoindre cp3 control-plane

step "6. Un worker"
info "CoreDNS attend un nœud de travail : notre patch lui interdit le control plane."
kubectl -n kube-system get pods -l k8s-app=kube-dns --no-headers | awk '{print "   " $1, $3}'
rejoindre w1
kubectl wait --for=condition=Ready nodes --all --timeout=120s >/dev/null
kubectl -n kube-system rollout status deployment/coredns --timeout=180s
show kubectl get nodes
info "Membres etcd :"
etat_etcd cp1 | tee "$T/etcd-avant"

step "7. Panne : on coupe le control plane qui porte le leader etcd"
LEADER=""
trouver_leader() {
  local url m; url="$(etcdctl cp1 endpoint status --cluster -w json | jq -r '.[] | select(.Status.leader == .Status.header.member_id) | .Endpoint')"
  for m in cp1 cp2 cp3; do [ "$url" != "https://$(ip_de "$m"):2379" ] || LEADER="$m"; done
  [ -n "$LEADER" ]
}
wait_until 30 "leader etcd identifié" trouver_leader
SURVIVANT=cp2; [ "$LEADER" != cp2 ] || SURVIVANT=cp3
info "leader etcd : $LEADER"; echo "$LEADER" >"$T/leader"
kubectl create namespace panne --dry-run=client -o yaml | kubectl apply -f - >/dev/null
show docker kill "$P-$LEADER"
: >"$T/ecritures"
for i in $(seq 1 40); do   # une écriture toutes les ~500 ms pendant la bascule
  if kubectl -n panne create configmap "e$i" --from-literal=n="$i" --request-timeout=2s >/dev/null 2>&1; then echo ok; else echo echec; fi >>"$T/ecritures"
  sleep 0.4
done
info "écritures pendant la bascule : $(grep -c ok "$T/ecritures") réussies, $(grep -c echec "$T/ecritures" || true) en échec"
info "Le cluster vit avec deux control planes sur trois :"
etcdctl "$SURVIVANT" endpoint health --cluster 2>&1 | grep '^https' | cut -c1-110 || true
wait_until 90 "le nœud perdu passe NotReady" sh -c "kubectl get node $P-$LEADER --no-headers | grep -q NotReady"
kubectl get nodes | tee "$T/pendant-panne"

step "8. Retour du nœud : etcd rattrape son retard tout seul"
show docker start "$P-$LEADER"
kubectl wait --for=condition=Ready "node/$P-$LEADER" --timeout=180s
wait_until 60 "trois membres etcd en bonne santé" etcdctl "$SURVIVANT" endpoint health --cluster
etat_etcd "$SURVIVANT"
