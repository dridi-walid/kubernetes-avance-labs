#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster acces; T="$STATE_DIR/lab-4.1"
check "alice est reconnue par le champ CN" grep -qE 'Username +alice$' "$T/whoami"
check "son groupe vient du champ O" grep -q 'equipe-paiement' "$T/whoami"
check "sans RoleBinding, elle n'a aucun droit" grep -q 'Forbidden' "$T/avant"
check "un certificat system:masters est refusé" grep -q 'system:masters' "$T/masters"
check "l'audit désigne ce certificat" grep -q "X509SHA256=$(cat "$T/empreinte")" "$T/audit"
check "après le départ, le certificat est toujours accepté" grep -q '^alice ' "$T/apres"
check_eq "fusion : premier utilisateur, premier contexte défini" "premier preprod" "$(cat "$T/fusion")"
finish
