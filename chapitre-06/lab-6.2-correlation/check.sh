#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster observ; T="$STATE_DIR/lab-6.2"
TRACE="$(jq -r .labels.trace_id "$T/exemplaire")"
check "un exemplaire désigne une requête lente" test "${#TRACE}" -eq 32
check "Loki rend la ligne de cette requête" grep -q "\"trace_id\": \"$TRACE\".*verrou attendu" "$T/journal"
check "moins de cinq flux pour la boutique ($(wc -l <"$T/flux" | tr -d ' '))" test "$(wc -l <"$T/flux")" -lt 5
check "trace_id n'est pas un label" sh -c "! grep -q trace_id '$T/flux'"
check "métriques et journaux s'accordent à 20 % près ($(cat "$T/comptes"))" awk '{d = $1 - $2; if (d < 0) d = -d; exit !($1 > 50 && d <= 0.2 * $1)}' "$T/comptes"
check "kubectl ne trouve plus le pod" grep -q 'not found' "$T/kubectl"
check "Loki garde ses journaux" grep -q trace_id "$T/loki"
check_eq "le tableau est en place" "Boutique : 5 panneaux" "$(cat "$T/tableau")"
check_eq "Grafana joint ses deux sources" 2 "$(grep -c ' : OK' "$T/sources")"
finish
