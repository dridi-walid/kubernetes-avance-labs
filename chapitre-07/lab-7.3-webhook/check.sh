#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-7.3"
duree() { awk '/durée/ {print $3}' "$T/$1"; }
entre() { awk -v x="$1" -v a="$2" -v b="$3" 'BEGIN {exit !(x >= a && x <= b)}'; }
check "image au catalogue : acceptée" grep -q 'pod/essai created' "$T/accepte"
check "image hors catalogue : refusée" grep -q 'hors catalogue : nginx:latest' "$T/refuse"
check "avec CREATE seul, l'image se change après coup" grep -q 'image updated' "$T/contourne"
check "avec UPDATE, le changement est refusé" grep -q 'hors catalogue : nginx:latest' "$T/ferme"
check "le retard du webhook devient celui de l'API ($(duree lent) s)" entre "$(duree lent)" 3 5
check "délai court et Fail : refus en une seconde ($(duree fail) s)" entre "$(duree fail)" 1 2.5
check "délai court et Ignore : une image interdite passe" grep -q 'pod/essai created' "$T/ignore"
check "le webhook empêche son propre retour" grep -q 'failed calling webhook' "$T/evenement"
check "aucun pod pendant le blocage" grep -q '0/1' "$T/cercle"
check "la version prudente se relève seule" grep -q '1/1' "$T/sorti"
check_eq "matchConditions évite l'appel" "0 1" "$(cat "$T/appels")"
check "les refus sont comptés par l'API server" grep -q 'rejection_count.*error_type="calling_webhook_error"' "$T/metriques"
check "les passages en force aussi" grep -q 'fail_open_count' "$T/metriques"
finish
