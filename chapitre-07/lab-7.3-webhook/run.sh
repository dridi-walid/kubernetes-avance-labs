#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-7.3"; mkdir -p "$T"
w() { kubectl -n lab-73-webhook "$@"; }
essai() { # essai <image> : demande un pod sans le créer, affiche la réponse et la durée
  local debut fin; debut="$(jq -n now)"
  { kubectl -n lab-73 run essai --image="$1" --dry-run=server 2>&1 || true; } | cut -c1-240
  fin="$(jq -n now)"; jq -rn --argjson a "$debut" --argjson b "$fin" '"   durée : \(($b - $a) * 10 | round / 10) s"'
}
regle() { # regle <catalogue> <retard> : change la configuration et relance le serveur
  w create configmap conf --from-literal=catalogue="$1" --from-literal=retard="$2" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  w rollout restart deployment/catalogue >/dev/null; w rollout status deployment/catalogue --timeout=90s >/dev/null
  sleep 2                                              # l'ancien pod répond encore un instant
}
pose() { render "manifests/$1.yaml" CA="$(base64 <"$T/tls.crt" | tr -d '\n')" | kubectl apply -f -; sleep 2; }
arret_complet() { # tous les pods du webhook disparaissent, puis on en redemande un
  w scale deployment catalogue --replicas=0 >/dev/null; w wait --for=delete pod -l app=catalogue --timeout=30s >/dev/null
  sleep 2; w scale deployment catalogue --replicas=1 >/dev/null
}
CATALOGUE="busybox:1.38.0 python:3.14.11-alpine"

step "1. Un serveur HTTPS et son certificat"
kubectl delete validatingwebhookconfiguration lab-73-catalogue --ignore-not-found >/dev/null
for ns in lab-73 lab-73-webhook; do
  kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl label namespace $ns kav.example/lab=7.3 --overwrite >/dev/null
done
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=catalogue" \
  -addext "subjectAltName=DNS:catalogue.lab-73-webhook.svc" -keyout "$T/tls.key" -out "$T/tls.crt" 2>/dev/null
w create secret tls catalogue-tls --cert="$T/tls.crt" --key="$T/tls.key" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
w create configmap code --from-file=webhook.py --dry-run=client -o yaml | kubectl apply -f - >/dev/null
w create configmap conf --from-literal=catalogue="$CATALOGUE" --from-literal=retard=0 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f manifests/serveur.yaml; w scale deployment catalogue --replicas=1 >/dev/null
regle "$CATALOGUE" 0
pose 1-dangereux

step "2. Une décision qui dépend d'une donnée extérieure"
essai busybox:1.38.0 | tee "$T/accepte"
essai nginx:latest | tee "$T/refuse"
info "une image permise, puis changée après la création :"
kubectl -n lab-73 delete pod vitrine --ignore-not-found --now >/dev/null 2>&1
kubectl -n lab-73 run vitrine --image=busybox:1.38.0 --command -- sleep 3600 >/dev/null
changer() { { kubectl -n lab-73 set image pod/vitrine vitrine=nginx:latest --dry-run=server 2>&1 || true; } | cut -c1-200; }
changer | tee "$T/contourne"
info "Le webhook n'écoute que CREATE. L'image interdite est entrée par UPDATE."

step "3. Le serveur met trois secondes à répondre"
regle "$CATALOGUE" 3
info "délai par défaut (10 s) :"; essai busybox:1.38.0 | tee "$T/lent"
info "délai d'une seconde, failurePolicy Fail :"; pose 2-prudent >/dev/null; essai busybox:1.38.0 | tee "$T/fail"
info "délai d'une seconde, failurePolicy Ignore :"
kubectl patch validatingwebhookconfiguration lab-73-catalogue --type=json -p '[{"op":"replace","path":"/webhooks/0/failurePolicy","value":"Ignore"}]' >/dev/null; sleep 2
essai nginx:latest | tee "$T/ignore"
info "l'image interdite est passée : Ignore laisse entrer pendant la panne."

step "4. Le cercle vicieux"
kubectl delete validatingwebhookconfiguration lab-73-catalogue >/dev/null; regle "$CATALOGUE" 0
pose 1-dangereux
arret_complet; sleep 4
w get deployment catalogue | tee "$T/cercle"
w get events --field-selector reason=FailedCreate -o json | jq -r '.items[-1].message' | cut -c1-260 | tee "$T/evenement"
info "Le webhook doit approuver son propre pod. Il est arrêté : personne ne répond."

step "5. En sortir, puis ne plus y revenir"
show kubectl delete validatingwebhookconfiguration lab-73-catalogue
w delete replicaset -l app=catalogue >/dev/null        # n'attend pas le prochain essai du contrôleur
w rollout status deployment/catalogue --timeout=90s
pose 2-prudent
arret_complet
show kubectl -n lab-73-webhook rollout status deployment/catalogue --timeout=60s
w get deployment catalogue | tee "$T/sorti"

step "6. La porte de derrière est fermée, les appels inutiles sont évités"
repond() { kubectl -n lab-73 run sonde --image=busybox:1.38.0 --dry-run=server >/dev/null 2>&1; }
wait_until 30 "le webhook est joignable" repond       # prêt ne veut pas dire connu de l'API server
changer | tee "$T/ferme"
kubectl -n lab-73 label pod vitrine vu=oui --overwrite
appels() { sleep 1; w logs -l app=catalogue --tail=-1 | grep -c '^appel' || true; }
A="$(appels)"; essai registry.k8s.io/pause:3.10.1 >/dev/null; C="$(appels)"; essai busybox:1.38.0 >/dev/null; E="$(appels)"
echo "$((C - A)) $((E - C))" >"$T/appels"
info "appels reçus : $((C - A)) pour une image registry.k8s.io, $((E - C)) pour busybox"
kubectl get --raw /metrics | grep -E '^apiserver_admission_webhook_(rejection_count|fail_open_count)\{.*lab-73' | tee "$T/metriques"
