#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster base; T="$STATE_DIR/lab-2.3"
rejets="$(grep -c '^429$' "$T/codes" || true)"
if [ "$rejets" -gt 0 ]; then ok "le client bavard a été freiné ($rejets réponses 429)"; else ko "aucune réponse 429"; fi
check "le client bavard a quand même été servi en partie" grep -q '^200$' "$T/codes"
check_eq "l'administrateur n'a rien vu" 3 "$(grep -c 200 "$T/admin")"
check "la métrique de rejet cite notre FlowSchema" grep -q 'flow_schema="lab-23-bavard"' "$T/metrique"
check "l'audit identifie le lecteur du Secret" grep -q 'system:serviceaccount:lab-23:bavard' "$T/audit"
check_eq "le contenu du Secret n'est pas dans l'audit" 0 "$(cat "$T/fuite")"
finish
