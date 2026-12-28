#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster observ
NS=lab-63; . ../../clusters/observ/pile.sh
T="$STATE_DIR/lab-6.3"; mkdir -p "$T"
installe() { # installe <limite> <tri> : Prometheus repart d'une base vide
  render manifests/prometheus.yml LIMITE="$1" TRI="$2" >"$T/prometheus.yml"; pose_prometheus "$T/prometheus.yml"
}
series() { valeur 'prometheus_tsdb_head_series{job="prometheus"}'; }
memoire() { valeur 'round(go_memstats_heap_inuse_bytes{job="prometheus"} / 1048576)'; }
pret() { wait_until 60 "la première mesure arrive" mesure; }
mesure() { series | grep -E '^[0-9]+$'; }

step "1. Point de départ"
espace; pose_boutique; kubectl apply -f manifests/bavarde.yaml >/dev/null; k scale deployment bavarde --replicas=0 >/dev/null
installe 0 '[]'; pret; sleep 11
SERIES="$(series)"; MEMOIRE="$(memoire)"; echo "$SERIES $MEMOIRE" >"$T/avant"
info "séries en mémoire : $SERIES, tas de Prometheus : $MEMOIRE Mio"

step "2. Un seul pod, un label de trop"
k scale deployment bavarde --replicas=1 >/dev/null; k rollout status deployment/bavarde --timeout=60s >/dev/null
explose() { [ "$(series)" -gt 50000 ]; }
wait_until 60 "les séries arrivent" explose; sleep 11
echo "$(series) $(memoire)" >"$T/bombe"
info "séries en mémoire : $(cut -d' ' -f1 "$T/bombe"), tas de Prometheus : $(cut -d' ' -f2 "$T/bombe") Mio"

step "3. Trouver le coupable"
service prometheus:9090 "/api/v1/status/tsdb?limit=3" | jq -r '.data | (.seriesCountByMetricName[0] | "métrique : \(.name) = \(.value) séries"), (.labelValueCountByLabelName[0] | "label    : \(.name) = \(.value) valeurs")' | tee "$T/coupable"

step "4. Le pod redémarre : ses séries comptent double"
k delete pod -l app=bavarde >/dev/null; k rollout status deployment/bavarde --timeout=60s >/dev/null
double() { [ "$(series)" -gt 100000 ]; }
wait_until 60 "les nouvelles séries s'ajoutent" double; sleep 6
echo "$(series) $(memoire)" >"$T/double"
info "séries en mémoire : $(cut -d' ' -f1 "$T/double"), tas : $(cut -d' ' -f2 "$T/double") Mio. Le nom du pod est aussi un label."

step "5. Protection 1 : une limite par cible"
installe 1000 '[]'; pret; sleep 11
promql 'up{job="applications"}' | jq -r '.[] | "\(.metric.app) : up = \(.value[1])"' | sort | tee "$T/limite"
info "séries en mémoire : $(series)"
info "métrique saine de la même application : $(valeur 'bavarde_erreurs_total' | tee "$T/perdue")"
info "La limite protège Prometheus, et rend toute l'application invisible."

step "6. Protection 2 : écarter la métrique fautive avant stockage"
installe 60000 '[{ source_labels: [__name__], regex: bavarde_requetes_total, action: drop }]'; pret; sleep 11
info "séries en mémoire : $(series | tee "$T/tri")"
info "métrique saine de la même application : $(valeur 'bavarde_erreurs_total' | tee "$T/gardee")"
info "échantillons lus puis jetés à chaque collecte : $(valeur 'scrape_samples_scraped{app="bavarde"} - scrape_samples_post_metric_relabeling{app="bavarde"}')"
k scale deployment bavarde --replicas=0 >/dev/null

step "7. Combien pèse un échantillon ?"
P="$(k get pod -l app=prometheus -o jsonpath='{.items[0].metadata.name}')"
# 50 séries sur 24 h, une mesure toutes les 15 s : 288 000 échantillons.
genere() { # genere <nom> <expression awk>
  awk 'BEGIN { srand(1); print "# TYPE '"$1"' gauge"; for (s = 0; s < 50; s++) { v = 0
    for (t = 0; t < 5760; t++) { '"$2"'; printf "'"$1"'{serie=\"%d\"} %.6g %d\n", s, v, 1766000000 + t * 15 } }; print "# EOF" }'
}
for cas in "constante|v = 1" "compteur|v += 12" "bruit|v = rand()"; do
  nom="${cas%%|*}"; genere "$nom" "${cas#*|}" | k exec -i "$P" -- sh -c "cat >/prometheus/$nom.om && TMPDIR=/prometheus promtool tsdb create-blocks-from openmetrics /prometheus/$nom.om /prometheus/essai-$nom >/dev/null && rm /prometheus/$nom.om"
  octets="$(k exec "$P" -- sh -c "cat /prometheus/essai-$nom/*/chunks/* | wc -c")"
  echo "$nom $(awk -v o="$octets" 'BEGIN { printf "%.2f", o / 288000 }')"
done | tee "$T/poids" | sed 's/$/ octet(s) par échantillon/'
info "un million de séries, toutes les 15 s, 15 jours, à 1,5 octet : $(awk 'BEGIN { printf "%.0f", 1e6 / 15 * 86400 * 15 * 1.5 / 1e9 }') Go"
