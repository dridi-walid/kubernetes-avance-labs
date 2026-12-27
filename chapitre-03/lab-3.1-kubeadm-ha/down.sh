#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
P="$PREFIX-ha"
for m in cp1 cp2 cp3 w1 lb; do docker rm -f -v "$P-$m" >/dev/null 2>&1 || true; done
docker network rm "$P" >/dev/null 2>&1 || true
rm -rf "$STATE_DIR/ha.kubeconfig" "$STATE_DIR/haproxy.cfg" "${STATE_DIR:?}/lab-3.1"
info "machines du lab 3.1 supprimées"
