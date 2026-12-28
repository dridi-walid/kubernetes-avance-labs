#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster acces
T="$STATE_DIR/lab-4.4"; mkdir -p "$T"
Q=lab-44-quota
pod() { kubectl -n "$Q" run "$@" --image=busybox:1.38.0 --restart=Never --command -- sleep infinity; }

# Retirer la politique protégée demande un accès au disque du control plane.
STATIQUE=/etc/kubernetes/acces/politiques/validation
retire() { kubectl delete mutatingadmissionpolicybinding,mutatingadmissionpolicy lab-44-durcir --ignore-not-found; }
refuse_privilege() { ! kubectl -n "$Q" run intrus --image=busybox:1.38.0 --privileged --dry-run=server; }
par_le_disque() {
  docker exec "$CLUSTER-control-plane" mv "$STATIQUE/socle.yaml" "$STATIQUE/socle.retire"
  if ! ( wait_until 90 "le retrait du fichier est pris en compte" retire ); then info "suppression toujours refusée"; fi
  docker exec "$CLUSTER-control-plane" mv "$STATIQUE/socle.retire" "$STATIQUE/socle.yaml"
  wait_until 90 "la politique sur disque est de retour" refuse_privilege
}

step "1. Le Deployment passe, ses pods non"
kubectl apply -f manifests/namespaces.yaml
retire >/dev/null 2>&1 || par_le_disque
kubectl -n lab-44 delete deployment nu --ignore-not-found >/dev/null
kubectl -n lab-44 delete events --all >/dev/null
kubectl apply -f manifests/nu.yaml 2>&1 | tee "$T/avertissement"
bloque() { kubectl -n lab-44 get events --field-selector reason=FailedCreate -o name | grep .; }
wait_until 30 "le ReplicaSet signale son échec" bloque
kubectl -n lab-44 get deployment nu
kubectl -n lab-44 get events --field-selector reason=FailedCreate -o jsonpath='{.items[-1:].message}' | cut -c1-330 | tee "$T/evenement"

step "2. Une politique complète les pods avant le contrôle"
kubectl apply -f manifests/durcir.yaml
# Le ReplicaSet espace ses essais : on le recrée au lieu d'attendre.
sleep 2; kubectl -n lab-44 delete replicaset -l app=nu >/dev/null
show kubectl -n lab-44 rollout status deployment/nu --timeout=90s
kubectl -n lab-44 get pods -l app=nu -o json |
  jq -c '.items[0].spec | {pod: .securityContext, conteneur: .containers[0].securityContext}' | tee "$T/complete"

step "3. Un quota sans valeurs par défaut bloque les pods trop simples"
kubectl -n "$Q" delete pod,configmap,resourcequota,limitrange --all >/dev/null
kubectl apply -f manifests/quota.yaml
calcule() { kubectl -n "$Q" get resourcequota equipe -o jsonpath='{.status.hard}' | grep requests; }
wait_until 30 "le quota est calculé" calcule
pod simple 2>&1 | tee "$T/sans-valeurs" || true
show kubectl apply -f manifests/limites.yaml
wait_until 20 "les valeurs par défaut sont actives" pod simple
kubectl -n "$Q" get pod simple -o json | jq -c '.spec.containers[0].resources' | tee "$T/defaut"
info "LimitRange est passé avant ResourceQuota : l'un remplit, l'autre compte."

step "4. Le quota est exact, même sous 40 créations simultanées"
for i in $(seq 40); do
  kubectl -n "$Q" create configmap "c$i" >/dev/null 2>&1 &
  [ $((i % 10)) -ne 0 ] || wait
done; wait
kubectl -n "$Q" get configmaps -o name | sort >"$T/configmaps"
info "configmaps présentes : $(wc -l <"$T/configmaps" | tr -d ' '), quota : 10"
info "dont une que personne n'a demandée : $(grep kube-root "$T/configmaps")"

step "5. Une politique sur disque ne se retire pas par l'API"
kubectl -n "$Q" run intrus --image=busybox:1.38.0 --privileged 2>&1 | cut -c1-260 | tee "$T/statique" || true
info "politiques visibles dans l'API : $(kubectl get validatingadmissionpolicies -o name | wc -l | tr -d ' ' | tee "$T/visibles")"
retire 2>&1 | grep 'mutatingadmissionpolicies' | cut -c1-300 | tee "$T/protegee" || true
info "La demande venait pourtant de : $(kubectl auth whoami -o jsonpath='{.status.userInfo.groups[0]}')"

step "6. Seul le disque du control plane décide"
DEBUT="$(date +%s)"
par_le_disque
kubectl get mutatingadmissionpolicies -o name | wc -l | tr -d ' ' >"$T/retiree"
info "fichier retiré, politique supprimée, fichier remis : $(( $(date +%s) - DEBUT )) s"
