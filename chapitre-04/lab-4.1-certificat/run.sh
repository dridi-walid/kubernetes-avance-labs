#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster acces
umask 077
T="$STATE_DIR/lab-4.1"; mkdir -p "$T"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"
kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d >"$T/ca.crt"
en_alice() { KUBECONFIG="$T/alice.kubeconfig" kubectl "$@"; }
demande() { # demande <nom> <sujet> : crée la clé, la demande, et l'objet CSR
  openssl ecparam -name prime256v1 -genkey -noout -out "$T/$1.key"
  openssl req -new -key "$T/$1.key" -subj "$2" -out "$T/$1.csr"
  kubectl delete csr "lab-41-$1" --ignore-not-found >/dev/null
  render manifests/csr.yaml NOM="lab-41-$1" CSR="$(base64 <"$T/$1.csr" | tr -d '\n')" | kubectl apply -f -
}

step "1. Alice crée sa clé. Seule la demande de signature part au cluster"
kubectl create namespace lab-41 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
demande alice "/O=equipe-paiement/CN=alice"
show kubectl certificate approve lab-41-alice
certificat() { kubectl get csr lab-41-alice -o jsonpath='{.status.certificate}' | grep .; }
wait_until 30 "le certificat est signé" certificat
certificat | base64 -d >"$T/alice.crt"
openssl x509 -in "$T/alice.crt" -noout -subject -enddate

step "2. Un groupe ne se demande pas : system:masters est refusé"
demande pirate "/O=system:masters/CN=pirate" 2>&1 | tee "$T/masters" || true

step "3. Un kubeconfig complet, dans son propre fichier"
rm -f "$T/alice.kubeconfig"
( export KUBECONFIG="$T/alice.kubeconfig"
  kubectl config set-cluster acces --server="$API" --certificate-authority="$T/ca.crt" --embed-certs
  kubectl config set-credentials alice --client-certificate="$T/alice.crt" --client-key="$T/alice.key" --embed-certs
  kubectl config set-context alice@acces --cluster=acces --user=alice --namespace=lab-41
  kubectl config use-context alice@acces ) >/dev/null
en_alice auth whoami | tee "$T/whoami"

step "4. Authentifiée ne veut pas dire autorisée"
en_alice get pods 2>&1 | tee "$T/avant" || true
show kubectl apply -f manifests/droits.yaml
wait_until 20 "les droits sont actifs" en_alice get pods
en_alice create configmap trace --from-literal=par=alice --dry-run=client -o yaml | en_alice apply -f -

step "5. L'audit relie l'action à ce certificat précis"
EMPREINTE="$(openssl x509 -in "$T/alice.crt" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr '[:upper:]' '[:lower:]')"
echo "$EMPREINTE" >"$T/empreinte"; info "empreinte du certificat : $EMPREINTE"
sleep 2
docker exec "$CLUSTER-control-plane" cat /var/log/kubernetes/audit.log |
  jq -r 'select(.objectRef.name=="trace" and .user.username=="alice") | "\(.verb) \(.objectRef.resource)/\(.objectRef.name) par \(.user.extra["authentication.kubernetes.io/credential-id"][0])"' | tail -1 | tee "$T/audit"

step "6. Alice quitte l'entreprise. On supprime tout ce qu'on peut"
kubectl delete csr lab-41-alice
kubectl -n lab-41 delete rolebinding equipe-paiement
sleep 1
info "Le certificat marche encore : rien ne le révoque."
en_alice auth whoami -o jsonpath='{.status.userInfo.username} {.status.userInfo.groups}' | tee "$T/apres"; echo

step "7. Fusionner deux kubeconfig : le premier fichier gagne"
printf 'apiVersion: v1\nkind: Config\nusers: [{ name: dev, user: { token: premier } }]\n' >"$T/a"
printf 'apiVersion: v1\nkind: Config\ncurrent-context: preprod\nusers: [{ name: dev, user: { token: second } }]\n' >"$T/b"
KUBECONFIG="$T/a:$T/b" kubectl config view --raw -o jsonpath='{.users[?(@.name=="dev")].user.token} {.current-context}' | tee "$T/fusion"; echo
