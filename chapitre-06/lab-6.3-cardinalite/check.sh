#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster observ; T="$STATE_DIR/lab-6.3"
col() { cut -d' ' -f"$2" "$T/$1"; }
poids() { awk -v n="$1" '$1 == n {print $2}' "$T/poids"; }
check "un seul pod ajoute 50 000 séries ($(col avant 1) puis $(col bombe 1))" test "$(( $(col bombe 1) - $(col avant 1) ))" -ge 50000
check "la mémoire suit ($(col avant 2) puis $(col bombe 2) Mio)" test "$(col bombe 2)" -gt "$(( $(col avant 2) + 20 ))"
check "le coupable est nommé" grep -q 'bavarde_requetes_total = 50000' "$T/coupable"
check "le label aussi" grep -q 'client = 50000' "$T/coupable"
check "un redémarrage double le compte ($(col double 1))" test "$(col double 1)" -ge 100000
check "la limite coupe toute la cible" grep -q 'bavarde : up = 0' "$T/limite"
check "sans toucher aux autres" grep -q 'boutique : up = 1' "$T/limite"
check_eq "avec la limite, la métrique saine est perdue" "aucune donnée" "$(cat "$T/perdue")"
check_eq "avec le tri, elle est gardée" 3 "$(cat "$T/gardee")"
check "avec le tri, peu de séries ($(cat "$T/tri"))" test "$(cat "$T/tri")" -lt 5000
check "une valeur constante ne coûte presque rien ($(poids constante))" awk -v x="$(poids constante)" 'BEGIN {exit !(x < 0.6)}'
check "du bruit coûte bien plus ($(poids bruit))" awk -v x="$(poids bruit)" 'BEGIN {exit !(x > 3)}'
finish
