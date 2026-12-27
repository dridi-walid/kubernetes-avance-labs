#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster etcd
T="$STATE_DIR/lab-3.2"; mkdir -p "$T"
CP="$CLUSTER-control-plane"
etcdctl() { kubectl -n kube-system exec "etcd-$CP" -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key "$@"; }

step "1. Une application en production"
kubectl create namespace boutique --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n boutique create deployment caisse --image=registry.k8s.io/pause:3.10.2 --replicas=2 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n boutique create configmap prix --from-literal=article=42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n boutique rollout status deploy/caisse --timeout=90s

step "2. Sauvegarde, sortie du répertoire de données"
show etcdctl snapshot save /var/lib/etcd/snapshot.db 2>&1 | grep -v '^{"level":"info"'
docker exec "$CP" sh -c 'mkdir -p /var/sauvegarde && mv /var/lib/etcd/snapshot.db /var/sauvegarde/ && chmod 600 /var/sauvegarde/snapshot.db && ls -lh /var/sauvegarde'
kubectl get --raw /api/v1/namespaces/boutique/configmaps/prix | jq -r .metadata.resourceVersion >"$T/rv-avant"

step "3. La catastrophe"
kubectl create configmap apres-snapshot -n default --from-literal=x=1 --dry-run=client -o yaml | kubectl apply -f -
show kubectl delete namespace boutique
kubectl get namespace boutique 2>&1 | tee "$T/catastrophe" || true

step "4. Restauration"
DEBUT="$(date +%s)"
docker cp restaurer.sh "$CP:/root/restaurer.sh" >/dev/null
docker exec "$CP" bash /root/restaurer.sh /var/sauvegarde/snapshot.db 2>&1 | grep -Ev '^\{|[[:space:]]info[[:space:]]' | cut -c1-140
wait_until 90 "API de nouveau joignable" kubectl get --raw /readyz
info "durée de la restauration : $(( $(date +%s) - DEBUT )) s"

step "5. Vérification"
wait_until 60 "namespace boutique de retour" kubectl get namespace boutique
kubectl -n boutique rollout status deploy/caisse --timeout=120s
show kubectl -n boutique get deploy,cm
kubectl -n boutique get cm prix -o jsonpath='{.data.article}' >"$T/prix"
kubectl -n default delete configmap sonde --ignore-not-found >/dev/null
kubectl -n default create configmap sonde --from-literal=x=1 -o jsonpath='{.metadata.resourceVersion}' >"$T/rv-apres"
info "resourceVersion avant : $(cat "$T/rv-avant"), après restauration : $(cat "$T/rv-apres")"
