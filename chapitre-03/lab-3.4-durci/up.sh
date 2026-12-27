#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
C="$STATE_DIR/durci"; mkdir -p "$C"
# Une clé propre à chaque apprenant, jamais versionnée.
if [ ! -s "$C/chiffrement.yaml" ]; then
  ( umask 077; render manifests/chiffrement.yaml CLE="$(head -c 32 /dev/urandom | base64)" >"$C/chiffrement.yaml" )
fi
cp manifests/authentification.yaml manifests/admission.yaml "$C/"
cp "$LABS_ROOT/clusters/audit/policy.yaml" "$C/audit.yaml"
render manifests/cluster.yaml CONFIG="$C" >"$STATE_DIR/durci.yaml"
kind_up durci "$NODE_IMAGE" "$STATE_DIR/durci.yaml"
kubectl wait --for=condition=Ready nodes --all --timeout=120s
