#!/usr/bin/env bash
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
use_cluster base
T="$STATE_DIR/lab-7.1"; mkdir -p "$T"
NOM=boutiques.lab-71.kav.example
k() { kubectl -n lab-71 "$@"; }
boutique() { # boutique <nom> <version> <spec en JSON>
  printf '{"apiVersion":"lab-71.kav.example/%s","kind":"Boutique","metadata":{"name":"%s","namespace":"lab-71"},"spec":%s}' "$2" "$1" "$3" | kubectl apply -f - 2>&1
}
dans_etcd() { # la version réellement écrite sur le disque
  kubectl -n kube-system exec "etcd-$CLUSTER-control-plane" -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt \
    --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
    get --print-value-only "/registry/lab-71.kav.example/boutiques/lab-71/$1" | jq -r '.apiVersion | split("/")[1]'
}
stockees() { kubectl get crd "$NOM" -o jsonpath='{.status.storedVersions}'; echo; }

step "1. Une première version, sans garde-fou"
kubectl create namespace lab-71 --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl delete storageversionmigration lab-71-boutiques --ignore-not-found >/dev/null
kubectl delete crd "$NOM" --ignore-not-found --timeout=60s >/dev/null
kubectl apply -f manifests/crd-v1alpha1.yaml
kubectl wait --for=condition=Established "crd/$NOM" --timeout=30s >/dev/null
cree() { boutique ancien v1alpha1 '{"domaine":"Pas Un Domaine","replicas":1,"niveau":"production"}'; }
wait_until 20 "la nouvelle API est servie" cree
boutique dormante v1alpha1 '{"domaine":"dormante.example","replicas":1,"niveau":"essai"}'
info "un objet absurde est accepté :"; k get boutiques.v1alpha1.lab-71.kav.example

step "2. La version v1 : le schéma devient strict"
kubectl apply -f manifests/crd-v1.yaml
strict() { ! boutique essai v1 '{"domaine":"a.example","replicas":99}'; }
wait_until 20 "le nouveau schéma est actif" strict
{ boutique trop v1 '{"domaine":"a.example","replicas":99}'
  boutique fragile v1 '{"domaine":"b.example","niveau":"production"}'
  boutique faute v1 '{"domaine":"c.example","replica":2}'; } | tee "$T/refus" || true
boutique vitrine v1 '{"domaine":"vitrine.example"}'
info "valeurs par défaut : $(k get boutique vitrine -o json | jq -c .spec | tee "$T/defauts")"

step "3. Une règle qui compare avec l'ancienne valeur"
k patch boutique vitrine --type=merge -p '{"spec":{"domaine":"autre.example"}}' 2>&1 | tee "$T/transition" || true

step "4. L'ancien objet est invalide, mais on peut encore le modifier"
k patch boutique ancien --type=merge -p '{"metadata":{"labels":{"vu":"oui"}}}' | tee "$T/tolere"
k patch boutique ancien --type=merge -p '{"spec":{"replicas":0}}' 2>&1 | tee "$T/intolere" || true

step "5. Une règle trop chère est refusée d'avance"
kubectl apply -f manifests/crd-couteuse.yaml 2>&1 | grep -oE 'estimated rule cost exceeds budget by factor of [^ ]+' | head -1 | tee "$T/cout" || true

step "6. Comme un objet natif : scale, colonnes, sélection par champ"
show kubectl -n lab-71 scale boutique/vitrine --replicas=3
AVANT="$(k get boutique vitrine -o jsonpath='{.metadata.generation}')"
k patch boutique vitrine --subresource=status --type=merge -p '{"status":{"replicas":3,"observedGeneration":2,"conditions":[{"type":"Ready","status":"True","reason":"Demo","lastTransitionTime":"2026-01-01T00:00:00Z"}]}}' >/dev/null
echo "$AVANT $(k get boutique vitrine -o jsonpath='{.metadata.generation}')" >"$T/generation"
k get boutiques --field-selector spec.niveau=essai | tee "$T/champ"
info "generation avant et après l'écriture du status : $(cat "$T/generation")"

step "7. Qu'y a-t-il dans etcd ?"
info "vitrine, créée en v1               : $(dans_etcd vitrine)"
info "ancien, modifié depuis par un label : $(dans_etcd ancien)"
info "dormante, jamais touchée            : $(dans_etcd dormante | tee "$T/etcd-avant")"
info "versions stockées selon la CRD : $(stockees)"
sans_alpha() { kubectl get crd "$NOM" -o json | jq 'del(.spec.versions[] | select(.name == "v1alpha1"))' | kubectl replace -f - 2>&1; }
info "retirer v1alpha1 maintenant :"; sans_alpha | cut -c1-220 | tee "$T/trop-tot" || true

step "8. Migrer, puis retirer"
kubectl apply -f manifests/migration.yaml
show kubectl wait --for=condition=Succeeded storageversionmigration/lab-71-boutiques --timeout=90s
info "dormante : $(dans_etcd dormante | tee "$T/etcd-apres")"
info "versions stockées selon la CRD : $(stockees | tee "$T/stockees")"
sans_alpha | tee "$T/retrait"
k get boutiques
