#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-1.1"
check "l'écriture d'Alice a été refusée en conflit" grep -q "the object has been modified" "$T/conflit.txt"
check "Server-Side Apply a signalé le conflit sur .spec.replicas" grep -q ".spec.replicas" "$T/ssa.txt"
check_eq "le watch a rejoué deux modifications" 2 "$(jq -s '[.[] | select(.type=="MODIFIED")] | length' "$T/watch.json")"
check_eq "un seul ReplicaSet pour web" 1 "$(kubectl -n lab-11 get rs -l app=web --no-headers | wc -l | tr -d ' ')"
check_eq "le ReplicaSet orphelin a été adopté (même uid)" "$(cat "$T/rs-uid")" "$(kubectl -n lab-11 get rs -l app=web -o jsonpath='{.items[0].metadata.uid}')"
finish
