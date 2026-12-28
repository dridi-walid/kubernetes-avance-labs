#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-5.2"
part() { awk -v z="$2" '$1 == z {n = $2} END {print n + 0}' "$T/$1"; }
entre() { [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }
check "saut 1 : l'adresse mène à la chaîne du Service" grep -q 'goto service-' "$T/saut1"
check "saut 2 : tirage aléatoire entre trois pods" grep -q 'dnat ip to numgen random mod 3' "$T/saut2"
for z in zone-a zone-b zone-c; do check "$z reçoit environ un tiers ($(part uniforme $z) sur 300)" entre "$(part uniforme $z)" 65 135; done
check "conntrack relie les deux adresses" grep -qE 'dst=10\.96.*src=10\.244' "$T/conntrack"
check_eq "un pod non prêt ne reçoit plus rien" 0 "$(part deux zone-b)"
check_eq "PreferSameZone garde le trafic dans la zone" 100 "$(part zone zone-a)"
check_eq "sans pod local, repli complet" 0 "$(part repli zone-a)"
check_eq "aucune requête perdue pendant le repli" 100 "$(( $(part repli zone-b) + $(part repli zone-c) ))"
check_eq "Service sans pod" refused "$(cat "$T/vide")"
check_eq "adresse non attribuée" "timed out" "$(cat "$T/inconnue")"
check "Cluster masque l'appelant au moins une fois" test "$(grep -vcF "$(cat "$T/appelant")" "$T/cluster")" -ge 1
check_eq "Local conserve l'appelant à chaque fois" "10 $(cat "$T/appelant")" "$(awk '{print $1, $2}' "$T/local")"
finish
