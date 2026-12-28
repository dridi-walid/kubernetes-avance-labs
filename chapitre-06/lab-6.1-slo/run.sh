#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster observ
NS=lab-61; . ../../clusters/observ/pile.sh
T="$STATE_DIR/lab-6.1"; mkdir -p "$T"
active() { promql "ALERTS{alertname=\"$1\",alertstate=\"firing\"}" | jq -e 'length > 0'; }
eteinte() { ! active "$1"; }
recu() { k logs deployment/recepteur --tail=-1 | grep '"alerte"' || true; }
taux() { valeur "100 * boutique:erreurs:ratio_$1" | cut -c1-5; }

step "1. Une application, ses clients, Prometheus et Alertmanager"
espace; pose_boutique; reglage "erreurs=0&lenteur=0" >/dev/null
kubectl apply -f manifests/alertmanager.yaml >/dev/null; k rollout restart deployment/recepteur >/dev/null
k rollout status deployment/alertmanager --timeout=120s >/dev/null; k rollout status deployment/recepteur --timeout=60s >/dev/null
pose_prometheus manifests/prometheus.yml manifests/objectif.yml
toutes() { [ "$(valeur 'count(up == 1)')" = 4 ]; }
wait_until 60 "les quatre cibles répondent" toutes
promql 'sum by (job) (up)' | jq -r '.[] | "\(.metric.job) : \(.value[1]) cible(s)"' | tee "$T/cibles"
info "Prometheus peut lire nodes/metrics : $(kubectl auth can-i get nodes --subresource=metrics --as="system:serviceaccount:$NS:prometheus" 2>/dev/null)"
info "Prometheus peut lire nodes/proxy   : $(kubectl auth can-i get nodes --subresource=proxy --as="system:serviceaccount:$NS:prometheus" 2>/dev/null | tee "$T/proxy")"

step "2. L'objectif devient une mesure"
trafic() { valeur 'round(sum(rate(boutique_requetes_total[10s])))'; }
mesure() { [ "$(trafic)" -ge 50 ] && valeur 'boutique:erreurs:ratio_1m' | grep '^0$'; }
wait_until 60 "le trafic et le taux d'erreur sont mesurés" mesure
info "requêtes par seconde : $(trafic | tee "$T/trafic")"
info "taux d'erreur        : $(taux 1m) %, objectif : moins de 0,1 %"

step "3. Une petite fuite : 1 % d'erreurs"
reglage "erreurs=0.01" >/dev/null; DEBUT="$(chrono)"
ticket() { active BudgetBruleLentement; }
wait_until 90 "le ticket s'ouvre" ticket
info "ticket après $(( $(chrono) - DEBUT )) s, taux sur 1 min : $(taux 1m) %"
info "page en cours ? $(if active BudgetBruleVite >/dev/null; then echo oui; else echo non; fi | tee "$T/page-fuite")"

step "4. Une vraie panne : 20 % d'erreurs"
reglage "erreurs=0.2" >/dev/null; DEBUT="$(chrono)"
page() { active BudgetBruleVite; }
wait_until 60 "la page se déclenche" page
echo "$(( $(chrono) - DEBUT ))" | tee "$T/detection" | sed 's/.*/   page après & s/'
notifie() { recu | grep BudgetBruleVite; }
wait_until 30 "l'astreinte est prévenue" notifie
recu | grep BudgetBruleVite | tail -1

step "5. Réparé : l'alerte s'éteint vite, grâce à la fenêtre courte"
reglage "erreurs=0" >/dev/null; DEBUT="$(chrono)"
finie() { eteinte BudgetBruleVite; }
wait_until 60 "la page se referme" finie
echo "$(( $(chrono) - DEBUT )) $(taux 1m)" >"$T/retour"
info "page refermée après $(cut -d' ' -f1 "$T/retour") s"
info "à cet instant, la fenêtre longue affiche encore $(cut -d' ' -f2 "$T/retour") % (seuil : 1,44 %)"

step "6. Le budget, en requêtes"
PERDUES="$(valeur 'round(sum(boutique_requetes_total{code="500"}))')"
QPS="$(cat "$T/trafic")"
info "requêtes en échec pendant le lab : $PERDUES"
info "budget de 30 jours à $QPS requêtes/s : $(( QPS * 86400 * 30 / 1000 )) échecs"

step "7. L'application disparaît : aucune erreur, et pourtant"
k scale deployment boutique --replicas=0 >/dev/null; sleep 12
info "taux d'erreur sur 10 s : $(valeur 'boutique:erreurs:ratio_10s' | tee "$T/absent")"
invisible() { active BoutiqueInvisible; }
wait_until 60 "l'absence est signalée" invisible
promql 'ALERTS{alertstate="firing"}' | jq -r '.[] | "\(.metric.alertname) (\(.metric.gravite))"' | sort | tee "$T/alertes"
k scale deployment boutique --replicas=1 >/dev/null
sleep 4; recu | jq -r '"\(.etat) \(.alerte)"' | sort | uniq -c | tee "$T/recu"
