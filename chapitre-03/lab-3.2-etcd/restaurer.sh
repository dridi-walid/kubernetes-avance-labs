#!/usr/bin/env bash
# À exécuter SUR le nœud control plane : restaurer.sh <snapshot>
# Restaure un etcd kubeadm à un seul membre. L'ancien répertoire est conservé.
set -euo pipefail
SNAP="$1"; NOM="$(hostname)"; M=/etc/kubernetes/manifests; ATTENTE=/etc/kubernetes/manifests-arret
PKI=/etc/kubernetes/pki/etcd
IP="$(sed -n 's#.*--initial-advertise-peer-urls=https://\(.*\):2380.*#\1#p' "$M/etcd.yaml")"
IMAGE="$(sed -n 's/^ *image: *//p' "$M/etcd.yaml" | head -1)"
NOUVEAU="/var/lib/etcd-restaure-$(date +%s)"

echo "1/5 arrêt du control plane (les manifests statiques sont déplacés)"
mkdir -p "$ATTENTE"; mv "$M"/*.yaml "$ATTENTE"/
for c in kube-apiserver etcd kube-controller-manager kube-scheduler; do
  while [ -n "$(crictl ps -q --name "^$c\$")" ]; do sleep 1; done
done

echo "2/5 restauration dans $NOUVEAU"
# etcdutl vient de l'image etcd du cluster : même version, rien à installer.
ctr -n k8s.io run --rm --net-host \
  --mount type=bind,src=/var/lib,dst=/var/lib,options=rbind:rw \
  --mount "type=bind,src=$(dirname "$SNAP"),dst=/sauvegarde,options=rbind:ro" \
  "$IMAGE" "restaure-$$" \
  etcdutl snapshot restore "/sauvegarde/$(basename "$SNAP")" \
  --data-dir "$NOUVEAU" --name "$NOM" \
  --initial-cluster "$NOM=https://$IP:2380" --initial-advertise-peer-urls "https://$IP:2380" \
  --bump-revision 1000000000 --mark-compacted

echo "3/5 bascule des répertoires"
mv /var/lib/etcd "/var/lib/etcd-ancien-$(date +%s)"
mv "$NOUVEAU" /var/lib/etcd; chmod 700 /var/lib/etcd

echo "4/5 redémarrage du control plane"
mv "$ATTENTE"/*.yaml "$M"/; rmdir "$ATTENTE"
until curl -sk --fail "https://$IP:6443/readyz" >/dev/null; do sleep 1; done

echo "5/5 redémarrage du kubelet pour vider ses caches"
systemctl restart kubelet
