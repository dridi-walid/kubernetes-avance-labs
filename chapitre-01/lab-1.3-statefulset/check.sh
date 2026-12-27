#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-1.3"
check_eq "le volume de web-1 a survécu" "né sur web-1" "$(cat "$T/contenu")"
check_eq "le canari n'a touché que web-2" "web-0=v1 web-1=v1 web-2=v2" "$(cat "$T/canari")"
check_eq "les pods restants sont en v2" "v2 v2" "$(kubectl -n lab-13 get pods -l app=web -o jsonpath='{.items[*].spec.containers[0].env[0].value}')"
check_eq "il reste deux PVC" 2 "$(kubectl -n lab-13 get pvc --no-headers | wc -l | tr -d ' ')"
finish
