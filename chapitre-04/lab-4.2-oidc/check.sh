#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster acces; T="$STATE_DIR/lab-4.2"
http() { grep "  $1\$" "$T/refus" | cut -d" " -f2; }
check "la configuration a été rechargée à chaud" grep -q 'status="success"' "$T/rechargement"
check "le nom vient du jeton, avec son préfixe" grep -qE 'Username +oidc:bruno@kav.example' "$T/whoami"
check "le groupe vient du jeton" grep -q 'oidc:equipe-paiement' "$T/whoami"
check_eq "jeton conforme" 200 "$(http conforme)"
for cas in "expiré" "valable 24 heures" "destiné à une autre application" "adresse non vérifiée" "signé par une autre clé"; do
  check_eq "jeton refusé : $cas" 401 "$(http "$cas")"
done
check_eq "avant le changement d'équipe" yes "$(cat "$T/groupe-avant")"
check_eq "après, sans toucher au cluster" no "$(cat "$T/groupe-apres")"
check "un compte fermé n'obtient plus de jeton" grep -q 'inconnu ou fermé' "$T/ferme"
check "kuberc bloque l'exécution du plugin" grep -q 'DenyAll' "$T/kuberc.log"
finish
