#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster observ
NS=lab-62; . ../../clusters/observ/pile.sh
T="$STATE_DIR/lab-6.2"; mkdir -p "$T"
loki() { service loki:3100 "/loki/api/v1/$1"; }
code() { jq -rn --arg q "$1" '$q | @uri'; }
journaux() { loki "query_range?since=15m&limit=20&query=$(code "$1")" | jq -r '.data.result[].values[][1]'; }
compte() { loki "query?query=$(code "$1")" | jq -r '.data.result[0].value[1] // "0"'; }

step "1. La pile : Prometheus, Loki, Alloy, Grafana"
espace; pose_boutique; reglage "erreurs=0&lenteur=0" >/dev/null
kubectl apply -f manifests/loki.yaml >/dev/null
k create configmap alloy --from-file=manifests/config.alloy --dry-run=client -o yaml | kubectl apply -f - >/dev/null
k create configmap grafana --from-file=manifests/sources.yaml --from-file=manifests/tableaux.yaml --from-file=manifests/tableau.json --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f manifests/alloy.yaml -f manifests/grafana.yaml >/dev/null
pose_prometheus manifests/prometheus.yml
for d in deployment/loki daemonset/alloy deployment/grafana; do k rollout status "$d" --timeout=240s; done
lignes() { [ "$(compte 'sum(count_over_time({app="boutique"}[1m]))')" -gt 50 ]; }
wait_until 120 "les journaux arrivent dans Loki" lignes
info "lignes reçues sur la dernière minute : $(compte 'sum(count_over_time({app="boutique"}[1m]))')"

step "2. Quelques requêtes deviennent lentes. Laquelle, et pourquoi ?"
DEBUT="$(chrono)"; reglage "lenteur=0.03" >/dev/null
P99='histogram_quantile(0.99, sum by (le) (rate(boutique_duree_seconds_bucket[10s])))'
lente() { promql "$P99 > 0.5" | jq -e 'length > 0'; }
wait_until 60 "le p99 grimpe" lente
info "p99    : $(valeur "$P99" | cut -c1-5) s"
info "médiane : $(valeur 'histogram_quantile(0.5, sum by (le) (rate(boutique_duree_seconds_bucket[10s])))' | cut -c1-5) s : elle ne montre rien"

step "3. De la métrique à la requête : l'exemplaire"
exemplaire() { service prometheus:9090 "/api/v1/query_exemplars?query=$(code 'boutique_duree_seconds_bucket')&start=$DEBUT&end=$(chrono)" |
  jq -c '[.data[].exemplars[] | select((.value | tonumber) > 0.5)] | last // empty' | grep trace_id >"$T/exemplaire"; }
wait_until 30 "un exemplaire lent est enregistré" exemplaire
cat "$T/exemplaire"; TRACE="$(jq -r .labels.trace_id "$T/exemplaire")"

step "4. De la requête au journal : le même identifiant"
trouve() { journaux "{app=\"boutique\"} | trace_id=\`$TRACE\`" | grep "$TRACE" >"$T/journal"; }
wait_until 30 "la ligne est dans Loki" trouve
cat "$T/journal"
reglage "lenteur=0" >/dev/null

step "5. Peu de flux, beaucoup de lignes"
loki "series?since=15m&match[]=$(code '{app="boutique"}')" | jq -c '.data[]' | sort | tee "$T/flux"
info "trace_id reste interrogeable, sans créer un flux par requête."

step "6. Deux sources, un même compte"
reglage "erreurs=0.1" >/dev/null; sleep 25
METRIQUE="$(valeur 'sum(increase(boutique_requetes_total{code="500"}[20s]))' | cut -d. -f1)"
JOURNAL="$(compte 'sum(count_over_time({app="boutique", niveau="error"}[20s]))')"
echo "$METRIQUE $JOURNAL" >"$T/comptes"; info "erreurs sur 20 s, selon Prometheus : $METRIQUE, selon Loki : $JOURNAL"
reglage "erreurs=0" >/dev/null

step "7. Le pod disparaît, ses journaux restent"
POD="$(k get pod -l app=boutique -o jsonpath='{.items[0].metadata.name}')"
k delete pod "$POD" >/dev/null; k rollout status deployment/boutique --timeout=60s >/dev/null
k logs "$POD" 2>&1 | tee "$T/kubectl" || true
journaux "{app=\"boutique\"} | pod=\`$POD\`" | head -2 | tee "$T/loki"

step "8. Le tableau de bord"
service grafana:3000 /api/dashboards/uid/boutique | jq -r '.dashboard | "\(.title) : \(.panels | length) panneaux"' | tee "$T/tableau"
for s in prometheus loki; do service grafana:3000 "/api/datasources/uid/$s/health" | jq -r --arg s "$s" '"\($s) : \(.status)"'; done | tee "$T/sources"
info "Pour le voir : kubectl -n $NS port-forward service/grafana 3000, puis http://localhost:3000/d/boutique"
