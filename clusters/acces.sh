#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"
C="$STATE_DIR/acces"
# La configuration de l'API server est copiée : le lab 4.2 la modifie à chaud.
if [ -z "$(kind get clusters 2>/dev/null | grep -x "$PREFIX-acces")" ]; then
  mkdir -p "$C"; cp -R "$LABS_ROOT/clusters/acces/." "$C/"; cp "$LABS_ROOT/clusters/audit/policy.yaml" "$C/audit.yaml"
fi
render "$LABS_ROOT/clusters/acces.yaml" CONFIG="$C" >"$STATE_DIR/acces.yaml"
kind_up acces "$NODE_IMAGE" "$STATE_DIR/acces.yaml"
kubectl wait --for=condition=Ready nodes --all --timeout=120s >/dev/null
show kubectl get nodes
