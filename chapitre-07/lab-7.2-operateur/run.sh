#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-7.2"; mkdir -p "$T"
k() { kubectl -n lab-72 "$@"; }
o() { kubectl -n lab-72-operateur "$@"; }
maintenant() { jq -n now; }
ecart() { jq -n --argjson a "$1" 'now - $a | . * 10 | round / 10'; }
page() { k exec deploy/vitrine -- wget -qO- http://vitrine; }
annuaire() { o get configmap annuaire -o json | jq -c '.data // {}'; }

step "1. Une API de plus, et personne derrière"
o scale deployment operateur-sites --replicas=0 >/dev/null 2>&1 && o wait --for=delete pod -l app=operateur-sites --timeout=30s >/dev/null 2>&1 || true
k patch site vitrine --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]' >/dev/null 2>&1 || true
k delete site,deployment,service --all >/dev/null 2>&1 || true
kubectl create namespace lab-72 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f manifests/crd.yaml; kubectl wait --for=condition=Established crd/sites.lab-72.kav.example --timeout=30s >/dev/null
sed 's/replicas: 2 .*/replicas: 0/' manifests/operateur.yaml | kubectl apply -f - >/dev/null
o create configmap code --from-file=operateur.py --dry-run=client -o yaml | kubectl apply -f - >/dev/null
cree() { kubectl apply -f manifests/site.yaml; }
wait_until 20 "l'API sert les Sites" cree
sleep 2; k get sites; info "Deployments : $(k get deployments -o name | wc -l | tr -d ' ' | tee "$T/sans")"

step "2. L'opérateur arrive : il n'a manqué aucun événement"
kubectl apply -f manifests/operateur.yaml | grep deployment
show kubectl -n lab-72 wait --for=condition=Ready site/vitrine --timeout=90s
k get site,deployment,service,configmap -l 'app=vitrine' 2>/dev/null | grep -v '^$'; k get sites
info "page servie : $(page | tee "$T/page")"
info "annuaire    : $(annuaire | tee "$T/annuaire")"

step "3. Quelqu'un modifie le Deployment à la main"
AVANT="$(maintenant)"; k scale deployment vitrine --replicas=7
revenu() { [ "$(k get deployment vitrine -o jsonpath='{.spec.replicas}')" = 2 ]; }
revenu || wait_until 20 "l'opérateur corrige" revenu; info "corrigé en $(ecart "$AVANT" | tee "$T/derive") s"
k delete service vitrine; retour() { k get service vitrine; }
o logs -l app=operateur-sites --tail=30 | sort -n | cut -c1-160 | tee "$T/journal"
info "le Service supprimé n'est pas observé : il reviendra au prochain événement"
k annotate site vitrine reveil="$(date +%s)" --overwrite >/dev/null; wait_until 20 "le Service revient" retour

step "4. L'actif s'en va, l'autre prend le relais"
CHEF="$(o get lease operateur-sites -o jsonpath='{.spec.holderIdentity}')"; info "actif : $CHEF"
AVANT="$(maintenant)"; o delete pod "$CHEF" --wait=false >/dev/null
releve() { local c; c="$(o get lease operateur-sites -o jsonpath='{.spec.holderIdentity}')"; [ -n "$c" ] && [ "$c" != "$CHEF" ]; }
wait_until 40 "l'autre prend le relais" releve
info "relais pris en $(ecart "$AVANT" | tee "$T/relais") s par $(o get lease operateur-sites -o jsonpath='{.spec.holderIdentity}')"
info "le site n'a jamais cessé de répondre : $(page)"

step "5. Supprimer : le finaliseur retient l'objet"
o scale deployment operateur-sites --replicas=0 >/dev/null; o wait --for=delete pod -l app=operateur-sites --timeout=30s >/dev/null
k delete site vitrine --wait=false; sleep 2
info "sans opérateur, le Site reste : $(k get site vitrine -o json | jq -c '{suppression: (.metadata.deletionTimestamp != null), finaliseurs: .metadata.finalizers}' | tee "$T/retenu")"
o scale deployment operateur-sites --replicas=2 >/dev/null
parti() { [ -z "$(k get site,deployment,service -o name | grep -v kubernetes)" ]; }
wait_until 60 "le Site et ses enfants disparaissent" parti
info "annuaire après nettoyage : $(annuaire | tee "$T/vide")"
