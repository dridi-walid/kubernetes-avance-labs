#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-5.3"
lignes() { wc -l <"$T/$1" | tr -d ' '; }
check_eq "avec ndots:5, une résolution coûte" 8 "$(lignes ndots5)"
check_eq "dont en pure perte" 6 "$(grep -c NXDOMAIN "$T/ndots5")"
check_eq "avec ndots:2" 2 "$(lignes ndots2)"
check_eq "avec un point final" 2 "$(lignes point)"
check "un nom interne court fonctionne encore avec ndots:2" grep -q 'A base.lab-53.svc.cluster.local. NOERROR' "$T/interne"
check_eq "le Service sans adresse rend ses deux pods" 2 "$(lignes headless)"
check_eq "base-1 a son propre nom" "$(kubectl -n lab-53 get pod base-1 -o jsonpath='{.status.podIP}')" "$(cat "$T/membre")"
check_eq "l'enregistrement SRV donne port et membres" 2 "$(grep -c '5432 base-[01].base.lab-53' "$T/srv")"
check "un pod non prêt quitte le nom public" grep -q ' 1 adresse' "$T/public"
check "il reste visible de ses pairs" grep -q ' 2 adresse' "$T/membres"
finish
