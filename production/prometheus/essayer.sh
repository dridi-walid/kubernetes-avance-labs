#!/usr/bin/env bash
# Installe la paire de Prometheus sur un cluster jetable, et vérifie que chaque collecte rapporte des mesures.
# Suppression : bash essayer.sh supprimer
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
if [ "${1:-}" = supprimer ]; then kind_down prometheus; exit; fi
cat >"$STATE_DIR/prometheus.yaml" <<'C'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        apiVersion: kubeadm.k8s.io/v1beta4
        kind: ClusterConfiguration
        etcd: { local: { extraArgs: [{ name: listen-metrics-urls, value: "http://0.0.0.0:2381" }] } }
  - { role: worker, labels: { topology.kubernetes.io/zone: zone-a } }
  - { role: worker, labels: { topology.kubernetes.io/zone: zone-b } }
C
step "1. Un cluster dont etcd publie ses métriques"
kind_up prometheus "$NODE_IMAGE" "$STATE_DIR/prometheus.yaml"; use_cluster prometheus
k() { kubectl -n surveillance "$@"; }

step "2. La paire, avec ses fichiers de production"
# Trois adaptations pour un poste : le certificat des kubelets de kind, la mémoire, l'intervalle.
sed -e 's/&ca-noeud { ca_file: [^}]*}/\&ca-noeud { insecure_skip_verify: true }/' -e 's/scrape_interval: 30s/scrape_interval: 5s/' \
  -e 's/evaluation_interval: 30s/evaluation_interval: 5s/' prometheus.yml >"$STATE_DIR/prometheus.yml"
sed -e 's/cpu: "2", memory: 12Gi/cpu: 50m, memory: 256Mi/' -e 's/memory: 16Gi/memory: 768Mi/' -e 's/storage: 100Gi/storage: 1Gi/' deploiement.yaml >"$STATE_DIR/deploiement.yaml"
kubectl create namespace surveillance --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k create configmap prometheus --from-file=prometheus.yml="$STATE_DIR/prometheus.yml" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k create configmap prometheus-regles --from-file=slo.yaml --from-file=cluster.yaml --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f "$STATE_DIR/deploiement.yaml" >/dev/null
# Une application qui s'inscrit par annotation.
k apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: { name: paiement, namespace: surveillance, labels: { app: paiement }, annotations: { prometheus.io/scrape: "true", prometheus.io/port: "8080" } }
spec:
  terminationGracePeriodSeconds: 0
  securityContext: { runAsNonRoot: true, runAsUser: 65534, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: c
      image: $BUSYBOX_IMAGE
      command: [sh, -c, 'exec nc -lk -p 8080 -e sh /conf/reponse']
      volumeMounts: [{ name: conf, mountPath: /conf }]
      securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
  volumes: [{ name: conf, configMap: { name: paiement } }]
---
apiVersion: v1
kind: ConfigMap
metadata: { name: paiement, namespace: surveillance }
data:
  # Prometheus 3 refuse une réponse sans Content-Type.
  reponse: |
    while read -r l; do [ \${#l} -le 1 ] && break; done     # lire toute la requête avant de répondre
    printf 'HTTP/1.1 200 OK\\r\\nContent-Type: text/plain; version=0.0.4\\r\\nConnection: close\\r\\n\\r\\n'
    printf 'http_requests_total{code="200"} 100\\nhttp_requests_total{code="500"} 0\\n'
Y
k rollout status statefulset/prometheus --timeout=240s | tail -1

step "3. Chaque collecte rapporte-t-elle quelque chose ?"
api() { kubectl get --raw "/api/v1/namespaces/surveillance/pods/$1:9090/proxy/api/v1/$2"; }
q() { api "$1" "query?query=$(jq -rn --arg q "$2" '$q | @uri')" | jq -r "${3:-.data.result[0].value[1] // \"0\"}"; }
complet() { # les deux répliques voient les sept collectes, et le même nombre de cibles
  for r in 0 1; do [ "$(q prometheus-$r 'count(count by (job) (up == 1))')" = 7 ] || return 1; done
  [ "$(q prometheus-0 'count(up)')" = "$(q prometheus-1 'count(up)')" ]
}
wait_until 90 "sept collectes en marche sur les deux répliques" complet
q prometheus-0 'sort_desc(sum by (job) (scrape_samples_post_metric_relabeling))' '.data.result[] | "\(.metric.job) \(.value[1])"' | awk '{printf "   %-16s %6d mesures\n", $1, $2}' | tee "$STATE_DIR/prometheus.collectes"
q prometheus-0 'up == 0' '.data.result[] | "   en échec : \(.metric.job) \(.metric.instance)"'

step "Vérification"
check_eq "sept collectes en marche" 7 "$(q prometheus-0 'count(count by (job) (up == 1))')"
check_eq "aucune cible en échec" 0 "$(q prometheus-0 'count(up == 0)')"
check_eq "les deux répliques mesurent la même chose" "$(q prometheus-0 'count(up)')" "$(q prometheus-1 'count(up)')"
check_eq "deux zones différentes" 2 "$(k get pods -l app=prometheus -o json | jq -r '.items[].spec.nodeName' | sort -u | wc -l | tr -d ' ')"
check_eq "chaque règle se calcule" 0 "$(api prometheus-0 rules | jq '[.data.groups[].rules[] | select(.health == "err")] | length')"
for m in apiserver_request_total kubernetes_healthcheck etcd_disk_wal_fsync_duration_seconds_bucket etcd_server_quota_backend_bytes coredns_dns_responses_total \
  container_pressure_memory_stalled_seconds_total container_cpu_usage_seconds_total apiserver_client_certificate_expiration_seconds_bucket; do
  check "la métrique $m existe" test "$(q prometheus-0 "count($m)")" -gt 0
done
finish
