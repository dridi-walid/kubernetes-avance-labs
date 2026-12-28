#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster acces
umask 077
T="$STATE_DIR/lab-4.2"; mkdir -p "$T/www/.well-known"
CP="$CLUSTER-control-plane"; IDP="$PREFIX-idp"
API="$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')"
kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d >"$T/ca.crt"
b64url() { base64 | tr '+/' '-_' | tr -d '=\n'; }
connexion() { "$PWD/connexion.sh" "$T" "$@" | jq -r .status.token; }
code() { # code <jeton> : ce que répond l'API à ce jeton
  printf 'header = "Authorization: Bearer %s"\n' "$1" |
    curl -s -K - --cacert "$T/ca.crt" -o /dev/null -w '%{http_code}' "$API/apis/authentication.k8s.io/v1"
}

step "1. Un fournisseur d'identité en trois fichiers : une clé, deux JSON"
if [ ! -s "$T/idp.key" ]; then
  openssl genrsa -out "$T/idp.key" 2048 2>/dev/null
  openssl genrsa -out "$T/intrus.key" 2048 2>/dev/null
  printf '[req]\ndistinguished_name=dn\n[dn]\n[v3]\nsubjectAltName=DNS:%s\nbasicConstraints=CA:TRUE\n' "$IDP" >"$T/tls.cnf"
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$IDP" -config "$T/tls.cnf" -extensions v3 \
    -keyout "$T/tls.key" -out "$T/tls.crt" 2>/dev/null
fi
MODULE="$(openssl rsa -in "$T/idp.key" -noout -modulus 2>/dev/null | cut -d= -f2 | sed 's/../\\x&/g')"
CLE_PUBLIQUE="$(printf '%b' "$MODULE" | b64url)"
jq -n --arg n "$CLE_PUBLIQUE" '{keys: [{kty: "RSA", use: "sig", alg: "RS256", kid: "cle1", e: "AQAB", n: $n}]}' >"$T/www/jwks.json"
jq -n --arg u "https://$IDP" '{issuer: $u, jwks_uri: ($u + "/jwks.json"), response_types_supported: ["id_token"],
  subject_types_supported: ["public"], id_token_signing_alg_values_supported: ["RS256"]}' >"$T/www/.well-known/openid-configuration"
cp manifests/nginx.conf manifests/annuaire.json "$T/"
echo "https://$IDP" >"$T/emetteur"; chmod -R a+rX "$T/www"
docker rm -f "$IDP" >/dev/null 2>&1 || true
docker create --name "$IDP" --network kind "$NGINX_IMAGE" >/dev/null
docker cp -q "$T/nginx.conf" "$IDP:/etc/nginx/nginx.conf"
docker cp -q "$T/www" "$IDP:/www"; docker cp -q "$T/tls.crt" "$IDP:/tls.crt"; docker cp -q "$T/tls.key" "$IDP:/tls.key"
docker start "$IDP" >/dev/null
jq -c . "$T/www/.well-known/openid-configuration"

step "2. L'API server découvre ce fournisseur sans redémarrer"
info "avant : HTTP $(code "$(connexion bruno)")"
CA="$(sed 's/^/        /' "$T/tls.crt")"
render manifests/authentification.yaml EMETTEUR="https://$IDP" CA="$CA" >"$T/authentification.yaml"
# Écriture puis renommage : l'API server ne voit jamais un fichier à moitié écrit.
docker exec -i "$CP" sh -c 'cd /etc/kubernetes/acces && cat >auth.tmp && chmod 644 auth.tmp && mv auth.tmp authentification.yaml' <"$T/authentification.yaml"
accepte() { [ "$(code "$(connexion bruno)")" = 200 ]; }
wait_until 90 "le nouveau fournisseur est chargé" accepte
info "après : HTTP $(code "$(connexion bruno)")"
kubectl get --raw /metrics | grep '^apiserver_authentication_config_controller_automatic_reloads_total' | tee "$T/rechargement"

step "3. kubectl appelle un plugin pour obtenir le jeton"
rm -f "$T/bruno.kubeconfig"
( export KUBECONFIG="$T/bruno.kubeconfig"
  kubectl config set-cluster acces --server="$API" --certificate-authority="$T/ca.crt" --embed-certs
  kubectl config set-credentials bruno --exec-api-version=client.authentication.k8s.io/v1 --exec-interactive-mode=Never \
    --exec-command="$PWD/connexion.sh" --exec-arg="$T" --exec-arg=bruno
  kubectl config set-context bruno@acces --cluster=acces --user=bruno --namespace=lab-42
  kubectl config use-context bruno@acces ) >/dev/null
en_bruno() { KUBECONFIG="$T/bruno.kubeconfig" kubectl "$@"; }
if grep -qE 'token:|client-key' "$T/bruno.kubeconfig"; then info "ATTENTION : un secret est dans le fichier"; else info "Le fichier ne contient aucun secret."; fi
en_bruno auth whoami | tee "$T/whoami"

step "4. Les règles CEL trient les jetons"
: >"$T/refus"
essai() { printf 'HTTP %s  %s\n' "$(code "$2")" "$1" | tee -a "$T/refus"; }
essai "conforme"                       "$(connexion bruno)"
essai "expiré"                         "$(connexion bruno -60)"
essai "valable 24 heures"              "$(connexion bruno 86400)"
essai "destiné à une autre application" "$(connexion bruno 600 facturation)"
essai "adresse non vérifiée"           "$(connexion carole)"
essai "signé par une autre clé"        "$(CLE=intrus.key connexion bruno)"
sleep 1
kubectl -n kube-system logs "kube-apiserver-$CP" --since=20s | grep -oE 'validation expression.*heure[^"\\]*' | sort -u | cut -c1-200 | tee "$T/journal" || true

step "5. Les droits suivent l'annuaire"
kubectl create namespace lab-42 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-42 create rolebinding lecture --clusterrole=view --group=oidc:equipe-paiement --dry-run=client -o yaml | kubectl apply -f - >/dev/null
wait_until 20 "les droits sont actifs" en_bruno get pods
{ en_bruno auth can-i list pods || true; } | tee "$T/groupe-avant"
jq '.bruno.groupes = []' manifests/annuaire.json >"$T/annuaire.json"
info "Bruno change d'équipe dans l'annuaire. Rien n'est modifié dans le cluster :"
{ en_bruno auth can-i list pods || true; } | tee "$T/groupe-apres"
jq '.bruno.actif = false' manifests/annuaire.json >"$T/annuaire.json"
info "Son compte est fermé :"
en_bruno get pods 2>&1 | tee "$T/ferme" || true
cp manifests/annuaire.json "$T/"

step "6. Un kubeconfig peut exécuter un programme : kuberc choisit lesquels"
printf 'apiVersion: kubectl.config.k8s.io/v1beta1\nkind: Preference\ncredentialPluginPolicy: DenyAll\n' >"$T/kuberc"
KUBERC="$T/kuberc" en_bruno get pods 2>&1 | tee "$T/kuberc.log" || true
