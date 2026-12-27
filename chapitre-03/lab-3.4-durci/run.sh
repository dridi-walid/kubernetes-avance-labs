#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster durci
T="$STATE_DIR/lab-3.4"; mkdir -p "$T"
CP="$CLUSTER-control-plane"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"

step "1. Certificats serveur des kubelets : personne ne les approuve à votre place"
kubectl create namespace epreuve --dry-run=client -o yaml | kubectl apply -f - >/dev/null
show kubectl get csr --field-selector spec.signerName=kubernetes.io/kubelet-serving
POD_PROXY="$(kubectl -n kube-system get pods -l k8s-app=kube-proxy -o jsonpath='{.items[0].metadata.name}')"
EN_ATTENTE="$(kubectl get csr -o json | jq -r '.items[] | select(.spec.signerName=="kubernetes.io/kubelet-serving" and (.status.conditions == null)) | "\(.metadata.name) \(.spec.username)"')"
if [ -n "$EN_ATTENTE" ]; then
  info "kubectl logs avant approbation :"
  kubectl -n kube-system logs "$POD_PROXY" --tail=1 2>&1 | cut -c1-150 | tee "$T/logs-avant" || true
fi
info "On vérifie le demandeur (system:node:...) avant d'approuver :"
[ -z "$EN_ATTENTE" ] || echo "$EN_ATTENTE" |
  while read -r csr qui; do
    case "$qui" in system:node:"$CLUSTER"-*) kubectl certificate approve "$csr" </dev/null ;; *) info "demande suspecte ignorée : $qui" ;; esac
  done
wait_until 60 "kubectl logs fonctionne" kubectl -n kube-system logs "$POD_PROXY" --tail=1

step "2. Chiffrement au repos : lire le Secret directement dans etcd"
kubectl -n epreuve create secret generic banque --from-literal=iban=FR76-SECRET --dry-run=client -o yaml | kubectl apply -f -
kubectl -n kube-system exec "etcd-$CP" -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key get /registry/secrets/epreuve/banque --print-value-only >"$T/brut"
info "premiers octets : $(head -c 30 "$T/brut" | LC_ALL=C tr -cd '[:print:]')"

step "3. Accès anonyme : quelques chemins, rien d'autre"
: >"$T/anonyme"
for p in /livez /readyz /version /api /apis; do
  printf '%-10s %s\n' "$p" "$(curl -sk -o /dev/null -w '%{http_code}' "$API$p")" | tee -a "$T/anonyme"
done

step "4. Pod Security : un pod privilégié est refusé partout"
kubectl -n epreuve run attaque --image=busybox:1.38.0 --privileged 2>&1 | tee "$T/privilegie" || true

step "5. ExternalIPs (CVE-2020-8554) : refusé"
printf 'apiVersion: v1\nkind: Service\nmetadata: { name: vol, namespace: epreuve }\nspec: { ports: [{ port: 443 }], externalIPs: [203.0.113.10] }\n' |
  kubectl apply -f - 2>&1 | tee "$T/externalip" || true

step "6. TLS 1.2 est refusé"
if curl -sk --tls-max 1.2 -o /dev/null "$API/livez"; then echo accepte; else echo refuse; fi | tee "$T/tls"
