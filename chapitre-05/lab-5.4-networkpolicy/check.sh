#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-5.4"
ligne() { awk -v p="$2" '$1 == p {print $2, $3, $4, $5}' "$T/$1"; }
ouverts() { tail -n +2 "$T/$1" | cut -d' ' -f2- | grep -o oui | wc -l | tr -d ' '; }
check_eq "au départ, tout est ouvert" 17 "$(ouverts libre)"
check_eq "refus : front n'a plus rien, pas même le DNS" "- . . ." "$(ligne refus front)"
check_eq "refus : l'intrus garde son propre DNS" ". . . oui" "$(ligne refus intrus)"
check_eq "le DNS revient" "- . . oui" "$(ligne dns front)"
check_eq "front ne joint que l'API" "- oui . oui" "$(ligne flux front)"
check_eq "l'API ne joint que la base" ". - oui oui" "$(ligne flux api)"
check_eq "la base ne joint personne" ". . - oui" "$(ligne flux base)"
check_eq "tiret en trop : l'intrus entre" ". oui . oui" "$(ligne tiret intrus)"
check_eq "corrigé : l'intrus est dehors" ". . . oui" "$(ligne corrige intrus)"
check_eq "corrigé : collecte lit l'API" ". oui . oui" "$(ligne corrige collecte)"
check "l'ancienne connexion survit avec ce plug-in" awk '{exit !($2 > $1)}' "$T/ancienne"
finish
