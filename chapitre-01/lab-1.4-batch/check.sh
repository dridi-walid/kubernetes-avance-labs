#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base
statut() { kubectl -n lab-14 get job lot -o jsonpath="{.status.$1}"; }
check_eq "index terminés" "0-2,4,5" "$(statut completedIndexes)"
check_eq "index en échec définitif" "3" "$(statut failedIndexes)"
check_eq "l'index 3 n'a été tenté qu'une fois" 1 "$(kubectl -n lab-14 get pods -l batch.kubernetes.io/job-completion-index=3,job-name=lot --no-headers | wc -l | tr -d ' ')"
check_eq "fuseau du CronJob" "Europe/Paris" "$(kubectl -n lab-14 get cronjob rapport -o jsonpath='{.spec.timeZone}')"
check_eq "un agent prêt par nœud" "$(kubectl get nodes --no-headers | wc -l | tr -d ' ')" "$(kubectl -n lab-14 get ds agent -o jsonpath='{.status.numberReady}')"
finish
