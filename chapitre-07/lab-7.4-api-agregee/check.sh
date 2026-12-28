#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-7.4"
check "kubectl affiche les colonnes du serveur" grep -q 'EUROS/MOIS' "$T/couts"
check "le coût de kube-apiserver est calculé" grep -qE '^kube-apiserver.* 0\.25 ' "$T/couts"
check_eq "aucune CRD derrière" 0 "$(kubectl get crd -o name | grep -c lab-74 || true)"
check "sans droit, Dalia est refusée" grep -q 'Forbidden' "$T/interdit"
check "avec un Role ordinaire, elle lit" grep -q '^couts-' "$T/permis"
check "l'appel direct est refusé malgré ses en-têtes" grep -q '"code":401' "$T/direct"
check "la panne est visible dans l'APIService" grep -qE 'MissingEndpoints|FailedDiscoveryCheck' "$T/raison"
check "l'API principale répond à sa place : 503" grep -qi 'unavailable\|unable to handle' "$T/decouverte"
check "un namespace étranger reste bloqué" grep -q 'Terminating : DiscoveryFailed' "$T/victime"
check_eq "tout repart avec le serveur" "" "$(kubectl get namespace lab-74-victime --ignore-not-found -o name)"
finish
