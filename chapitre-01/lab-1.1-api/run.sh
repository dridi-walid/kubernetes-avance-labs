#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-1.1"; mkdir -p "$T"

step "1. Découverte : l'API se décrit elle-même"
info "Groupes servis (requête brute, sans kubectl get) :"
kubectl get --raw /apis | jq -r '.groups[].preferredVersion.groupVersion' | head -8
show kubectl api-resources --api-group=apps

step "2. Verrou optimiste : resourceVersion"
kubectl create namespace lab-11 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n lab-11 delete configmap compteur --ignore-not-found >/dev/null
show kubectl -n lab-11 create configmap compteur --from-literal=valeur=1
kubectl -n lab-11 get cm compteur -o json >"$T/alice.json"      # Alice lit l'objet
cp "$T/alice.json" "$T/bob.json"                                # Bob lit la même version
jq '.data.valeur="2"' "$T/bob.json"   | kubectl replace -f -     # Bob écrit le premier
info "Alice écrit avec un resourceVersion périmé :"
if jq '.data.valeur="99"' "$T/alice.json" | kubectl replace -f - 2>"$T/conflit.txt"; then die "conflit attendu"; fi
cat "$T/conflit.txt"

step "3. Server-Side Apply : à qui appartient spec.replicas ?"
show kubectl apply --server-side --field-manager=equipe-web -f manifests/deployment.yaml
info "Un autoscaler veut le même champ :"
kubectl apply --server-side --field-manager=autoscaler -f manifests/autoscaler-patch.yaml 2>"$T/ssa.txt" && die "conflit attendu" || true
head -3 "$T/ssa.txt"
show kubectl apply --server-side --field-manager=autoscaler --force-conflicts -f manifests/autoscaler-patch.yaml
kubectl -n lab-11 get deploy web -o json --show-managed-fields |
  jq -r '.metadata.managedFields[] | select(.fieldsV1["f:spec"]["f:replicas"]) | "   spec.replicas appartient à : \(.manager) (\(.operation))"'

step "4. Watch : reprendre le flux là où on l'a laissé"
RV="$(kubectl -n lab-11 get cm compteur -o jsonpath='{.metadata.resourceVersion}')"
info "Point de reprise : resourceVersion=$RV"
kubectl -n lab-11 patch cm compteur --type=merge -p '{"data":{"valeur":"3"}}' >/dev/null
kubectl -n lab-11 patch cm compteur --type=merge -p '{"data":{"valeur":"4"}}' >/dev/null
kubectl get --raw "/api/v1/namespaces/lab-11/configmaps?watch=1&resourceVersion=$RV&fieldSelector=metadata.name=compteur&timeoutSeconds=3" |
  tee "$T/watch.json" | jq -r '"   \(.type)  rv=\(.object.metadata.resourceVersion)  valeur=\(.object.data.valeur)"'

step "5. Adoption : le lien parent/enfant est une ownerReference"
kubectl -n lab-11 rollout status deploy/web --timeout=120s
kubectl -n lab-11 get rs -l app=web -o jsonpath='{.items[0].metadata.uid}' >"$T/rs-uid"
show kubectl -n lab-11 delete deploy web --cascade=orphan
info "Le Deployment a disparu, le ReplicaSet et ses pods restent :"
kubectl -n lab-11 get rs,pods -l app=web --no-headers
show kubectl apply --server-side --field-manager=equipe-web -f manifests/deployment.yaml
kubectl -n lab-11 rollout status deploy/web --timeout=120s
kubectl -n lab-11 get rs -l app=web -o json | jq -r '.items[] | "   RS \(.metadata.name) uid=\(.metadata.uid) propriétaire=\(.metadata.ownerReferences[0].kind)/\(.metadata.ownerReferences[0].name)"'
