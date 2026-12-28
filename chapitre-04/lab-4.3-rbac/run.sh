#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster acces
umask 077
T="$STATE_DIR/lab-4.3"; mkdir -p "$T"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"
kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d >"$T/ca.crt"
code() { # code <jeton> <chemin>
  printf 'header = "Authorization: Bearer %s"\n' "$1" | curl -s -K - --cacert "$T/ca.crt" -o /dev/null -w '%{http_code}' "$API$2"
}
contenu() { cut -d. -f2 | tr '_-' '/+' | awk '{while (length($0) % 4) $0 = $0 "="; print}' | base64 -d | jq "$1"; }
dalia() { kubectl --as=dalia -n lab-43 "$@"; }

step "1. Un jeton pour chaque destinataire"
kubectl create namespace lab-43 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-43 delete pod caisse detour --ignore-not-found --wait=true >/dev/null
kubectl apply -f manifests/caisse.yaml
kubectl -n lab-43 wait --for=condition=Ready pod/caisse --timeout=90s >/dev/null
kubectl -n lab-43 exec caisse -- cat /var/run/jetons/coffre >"$T/jeton-coffre"
contenu '{aud, sub, duree: (.exp - .iat), pod: ."kubernetes.io".pod.name, noeud: ."kubernetes.io".node.name}' <"$T/jeton-coffre" | tee "$T/contenu"
info "ce jeton présenté à l'API server : HTTP $(code "$(cat "$T/jeton-coffre")" /version | tee "$T/mauvaise-audience")"

step "2. Un jeton meurt avec son pod"
UID_POD="$(kubectl -n lab-43 get pod caisse -o jsonpath='{.metadata.uid}')"
JETON="$(kubectl -n lab-43 create token caisse --bound-object-kind=Pod --bound-object-name=caisse --bound-object-uid="$UID_POD" --duration=1h)"
info "pod vivant    : HTTP $(code "$JETON" /version | tee "$T/pod-vivant")"
kubectl -n lab-43 delete pod caisse --wait=true >/dev/null
refuse() { [ "$(code "$JETON" /version)" = 401 ]; }
wait_until 30 "le jeton est refusé" refuse
info "pod supprimé  : HTTP $(code "$JETON" /version | tee "$T/pod-supprime"), alors que le jeton valait encore une heure"

step "3. Dalia tente de se donner plus de droits"
kubectl -n lab-43 create secret generic banque --from-literal=iban=FR76-SECRET --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f manifests/roles.yaml >/dev/null
kubectl -n lab-43 delete role lit-secrets --ignore-not-found >/dev/null
kubectl -n lab-43 delete rolebinding admin equipe delegue-lecture --ignore-not-found >/dev/null
wait_until 20 "les droits sont actifs" dalia get pods
dalia get secret banque 2>&1 | tee "$T/secret" || true
dalia create role lit-secrets --verb=get --resource=secrets 2>&1 | tee "$T/escalade" || true
dalia create rolebinding admin --clusterrole=cluster-admin --user=dalia 2>&1 | cut -c1-260 | tee "$T/liaison" || true

step "4. Déléguer un rôle précis avec le verbe bind"
dalia create rolebinding equipe --clusterrole=lab-43-lecture --user=emile 2>&1 | cut -c1-260 | tee "$T/bind-avant" || true
show kubectl apply -f manifests/delegation.yaml
delegue() { dalia create rolebinding equipe --clusterrole=lab-43-lecture --user=emile; }
wait_until 20 "la délégation fonctionne" delegue
kubectl --as=emile -n lab-43 auth can-i list deployments | tee "$T/emile"

step "5. Un rôle composé s'enrichit tout seul"
regles() { kubectl get clusterrole lab-43-lecture -o json | jq -c '[.rules[].resources[]]'; }
kubectl delete clusterrole lab-43-lecture-bassins --ignore-not-found >/dev/null
info "avant : $(regles)"
kubectl create clusterrole lab-43-lecture-bassins --verb=get,list --resource=configmaps >/dev/null
kubectl label clusterrole lab-43-lecture-bassins kav.example/ajoute-a=lecture >/dev/null
enrichi() { regles | grep configmaps >/dev/null; }
wait_until 20 "le rôle est recomposé" enrichi
info "après : $(regles | tee "$T/agrege")"

step "6. Le détour : créer un pod, c'est lire les Secrets du namespace"
dalia create -f manifests/detour.yaml
dalia wait --for=jsonpath='{.status.phase}'=Succeeded pod/detour --timeout=60s >/dev/null 2>&1 ||
  kubectl -n lab-43 wait --for=jsonpath='{.status.phase}'=Succeeded pod/detour --timeout=60s >/dev/null
info "Dalia lit les journaux de son pod : $(dalia logs detour | tee "$T/detour")"

step "7. Dépanner au nom de quelqu'un, sans tous ses pouvoirs"
kubectl apply -f manifests/support.yaml >/dev/null
SUPPORT="$(kubectl -n lab-43 create token support --duration=10m)"
rm -f "$T/support.kubeconfig"
( export KUBECONFIG="$T/support.kubeconfig"
  kubectl config set-cluster acces --server="$API" --certificate-authority="$T/ca.crt" --embed-certs
  kubectl config set-credentials support --token="$SUPPORT"
  kubectl config set-context s --cluster=acces --user=support --namespace=lab-43; kubectl config use-context s ) >/dev/null
support() { KUBECONFIG="$T/support.kubeconfig" kubectl "$@"; }
wait_until 20 "l'imitation fonctionne" support --as=dalia get pods
support --as=dalia get pods 2>&1 | tee "$T/support-liste"
support --as=dalia delete pod detour 2>&1 | cut -c1-220 | tee "$T/support-supprime" || true
