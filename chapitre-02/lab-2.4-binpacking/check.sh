#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-2.4"
check_eq "profil par défaut : trois nœuds utilisés" 3 "$(wc -l <"$T/reparti" | tr -d ' ')"
check_eq "profil binpack : un seul nœud utilisé" 1 "$(wc -l <"$T/tasse" | tr -d ' ')"
check "les événements citent le scheduler binpack" sh -c "kubectl -n lab-24 get events -o json | jq -e '[.items[] | select(.reason==\"Scheduled\" and ((.reportingComponent==\"binpack\") or (.source.component==\"binpack\")))] | length > 0'"
finish
