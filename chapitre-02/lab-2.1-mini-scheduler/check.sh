#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-2.1"
check_eq "les six pods attendaient sans scheduler" 6 "$(grep -c Pending "$T/avant")"
check_eq "le jeton ne lit pas les secrets" "   403 Forbidden" "$(cat "$T/secrets")"
check_eq "six décisions prises par notre script" 6 "$(grep -c -- '->' "$T/decisions")"
check_eq "les six pods tournent" 6 "$(kubectl -n lab-21 get deploy app -o jsonpath='{.status.availableReplicas}')"
check_eq "aucun pod sur le control plane" 0 "$(kubectl -n lab-21 get pods -o jsonpath='{.items[*].spec.nodeName}' | tr ' ' '\n' | grep -c control-plane || true)"
finish
