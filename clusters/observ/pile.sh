# shellcheck shell=bash
# Fonctions communes aux labs du chapitre 6. À sourcer après common.sh, avec NS défini.
k() { kubectl -n "$NS" "$@"; }
espace() { kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null; }
pose_boutique() {
  k create configmap boutique --from-file="$LABS_ROOT/clusters/observ/boutique.py" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  render "$LABS_ROOT/clusters/observ/boutique.yaml" NS="$NS" | kubectl apply -f - >/dev/null
  k rollout status deployment/boutique --timeout=120s >/dev/null
}
pose_prometheus() { # pose_prometheus <fichiers de configuration...> : le premier s'appelle prometheus.yml
  local f args=(); for f in "$@"; do args+=(--from-file="$f"); done
  k create configmap prometheus "${args[@]}" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  render "$LABS_ROOT/clusters/observ/prometheus.yaml" NS="$NS" | kubectl apply -f - >/dev/null
  k rollout restart deployment/prometheus >/dev/null
  k rollout status deployment/prometheus --timeout=120s >/dev/null
}
service() { kubectl get --raw "/api/v1/namespaces/$NS/services/$1/proxy$2"; }           # service <nom:port> <chemin>
promql() { service prometheus:9090 "/api/v1/query?query=$(jq -rn --arg q "$1" '$q | @uri')" | jq -c '.data.result'; }
valeur() { promql "$1" | jq -r '.[0].value[1] // "aucune donnée"'; }
reglage() { service boutique:8080 "/reglage?$1"; }
chrono() { date +%s; }
