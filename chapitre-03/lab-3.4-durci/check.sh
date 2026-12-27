#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster durci; T="$STATE_DIR/lab-3.4"
code() { awk -v p="$1" '$1 == p {print $2}' "$T/anonyme"; }
en_clair() { grep -aq 'FR76-SECRET' "$T/brut"; }
check "kubectl logs échouait avant l'approbation du certificat" grep -qi 'tls\|certificate' "$T/logs-avant"
check "le Secret est chiffré avec secretbox dans etcd" grep -aq 'k8s:enc:secretbox:v1:cle1:' "$T/brut"
if en_clair; then ko "l'IBAN est lisible dans etcd"; else ok "l'IBAN n'est pas lisible dans etcd"; fi
check_eq "le Secret reste lisible par l'API" "FR76-SECRET" "$(kubectl -n epreuve get secret banque -o jsonpath='{.data.iban}' | base64 -d)"
check_eq "/livez reste ouvert aux sondes" 200 "$(code /livez)"
check_eq "/version exige une identité" 401 "$(code /version)"
check "le pod privilégié est refusé" grep -q 'violates PodSecurity "baseline' "$T/privilegie"
check "le Service avec externalIPs est refusé" grep -qi 'externalIPs' "$T/externalip"
check_eq "TLS 1.2" refuse "$(cat "$T/tls")"
finish
