#!/usr/bin/env bash
# Démarre des machines nues : systemd + containerd + kubeadm, mais aucun cluster.
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
P="$PREFIX-ha"
render manifests/haproxy.cfg P="$P" >"$STATE_DIR/haproxy.cfg"
docker network inspect "$P" >/dev/null 2>&1 || docker network create "$P" >/dev/null

machine() { # mêmes options que kind pour faire tourner systemd dans un conteneur
  docker inspect "$P-$1" >/dev/null 2>&1 && return
  docker run -d --name "$P-$1" --hostname "$P-$1" --network "$P" \
    --privileged --security-opt seccomp=unconfined --security-opt apparmor=unconfined \
    --cgroupns=private --tmpfs /tmp --tmpfs /run --volume /var \
    --volume /lib/modules:/lib/modules:ro --tty "$NODE_IMAGE" >/dev/null
  info "machine $P-$1 démarrée"
}
for m in cp1 cp2 cp3 w1; do machine "$m"; done
docker inspect "$P-lb" >/dev/null 2>&1 ||
  docker run -d --name "$P-lb" --hostname "$P-lb" --network "$P" -p 127.0.0.1:0:6443 \
    -v "$STATE_DIR/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" "$HAPROXY_IMAGE" >/dev/null
for m in cp1 cp2 cp3 w1; do wait_until 60 "containerd sur $m" docker exec "$P-$m" crictl info; done
info "quatre machines prêtes, un load balancer, aucun Kubernetes en marche"
