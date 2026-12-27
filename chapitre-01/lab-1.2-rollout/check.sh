#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-1.2"
err() { awk '$2 != 200 {e += $4} END {print e + 0}' "$T/$1.txt"; }
check_eq "aucune requête perdue par la version de production" 0 "$(err prod)"
if [ "$(err naif)" -gt 0 ]; then ok "la version naïve a perdu des requêtes ($(err naif))"; else ko "la version naïve n'a rien perdu : relancez le lab"; fi
check_eq "trois réplicas de production disponibles" 3 "$(kubectl -n lab-12 get deploy prod -o jsonpath='{.status.availableReplicas}')"
finish
