#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-2.2"
noeuds() { wc -l <"$1" | tr -d ' '; }
check "les pods de calcul sont tous sur worker3" sh -c "[ \$(wc -l <'$T/calcul') -eq 1 ] && grep -q worker3 '$T/calcul'"
if [ "$(noeuds "$T/tolere")" -gt 1 ]; then ok "la toleration seule n'attire pas : pods dispersés"; else ko "pods tous au même endroit"; fi
check_eq "trois zones occupées" 3 "$(noeuds "$T/zones")"
check "pendant la maintenance, un pod attend plutôt que de casser la répartition" grep -q Pending "$T/maintenance"
check "le scheduler explique le refus par la topologie" grep -q "topology spread constraints" "$T/raison"
check_eq "répartition rétablie sur trois nœuds" 3 "$(noeuds "$T/retour")"
finish
