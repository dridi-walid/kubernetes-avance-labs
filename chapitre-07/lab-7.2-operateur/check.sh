#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-7.2"
check_eq "sans opérateur, un Site n'est qu'une donnée" 0 "$(cat "$T/sans")"
check_eq "le site répond" Bienvenue "$(cat "$T/page")"
check_eq "le domaine est inscrit dehors" '{"vitrine.example":"vitrine.lab-72"}' "$(cat "$T/annuaire")"
check "la dérive est corrigée en moins de 5 s ($(cat "$T/derive") s)" awk '{exit !($1 < 5)}' "$T/derive"
check "le relais est pris en moins de 10 s ($(cat "$T/relais") s)" awk '{exit !($1 < 10)}' "$T/relais"
check_eq "le finaliseur retient l'objet" '{"suppression":true,"finaliseurs":["lab-72.kav.example/annuaire"]}' "$(cat "$T/retenu")"
check_eq "l'annuaire est nettoyé" '{}' "$(cat "$T/vide")"
check_eq "aucun enfant ne reste" "" "$(kubectl -n lab-72 get deployments,services -o name)"
check_eq "un seul actif, deux pods" 2 "$(kubectl -n lab-72-operateur get pods -l app=operateur-sites --no-headers | wc -l | tr -d ' ')"
finish
