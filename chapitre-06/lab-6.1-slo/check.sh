#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster observ; T="$STATE_DIR/lab-6.1"
check_eq "trois sources de métriques" 3 "$(wc -l <"$T/cibles" | tr -d ' ')"
check_eq "Prometheus n'a pas nodes/proxy" no "$(cat "$T/proxy")"
check "le trafic est mesuré ($(cat "$T/trafic") requêtes/s)" test "$(cat "$T/trafic")" -ge 40
check_eq "1 % d'erreurs ne réveille personne" non "$(cat "$T/page-fuite")"
check "20 % d'erreurs : page en moins de 30 s ($(cat "$T/detection") s)" test "$(cat "$T/detection")" -le 30
check "retour au calme en moins de 30 s ($(cut -d' ' -f1 "$T/retour") s)" test "$(cut -d' ' -f1 "$T/retour")" -le 30
check "la fenêtre longue seule sonnerait encore" awk '{exit !($2 > 1.44)}' "$T/retour"
check "sans application, pas de taux d'erreur" grep -qE 'aucune donnée|NaN' "$T/absent"
check "mais une alerte dédiée" grep -q 'BoutiqueInvisible (page)' "$T/alertes"
check "le veilleur est toujours actif" grep -q 'Veilleur' "$T/alertes"
check "l'astreinte a reçu l'ouverture et la fin" grep -q 'resolved BudgetBruleVite' "$T/recu"
finish
