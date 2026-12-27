#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster upgrade
T="$STATE_DIR/lab-3.3"; mkdir -p "$T"
CLIENT="$CLUSTER-client"
arreter_client() { docker rm -f "$CLIENT" >/dev/null 2>&1 || true; }
trap arreter_client EXIT

step "0. Un client extérieur envoie 50 req/s pendant toute l'opération"
arreter_client
docker run -d --name "$CLIENT" --network kind "$FORTIO_IMAGE" load -qps 50 -c 4 -t 0 -timeout 2s -keepalive=false \
  -allow-initial-errors "http://$CLUSTER-control-plane:30080" >/dev/null
sleep 3

DEBUT="$(date +%s)"
./upgrade.sh "$UPGRADE_TO"
info "durée totale : $(( $(date +%s) - DEBUT )) s"

step "F. Le verdict du client"
docker kill -s INT "$CLIENT" >/dev/null; docker wait "$CLIENT" >/dev/null
docker logs "$CLIENT" 2>&1 | grep '^Code ' | tee "$T/codes.txt"
