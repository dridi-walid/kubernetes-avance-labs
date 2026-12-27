#!/usr/bin/env bash
# Mise à niveau d'un cluster kubeadm : upgrade.sh <version cible, ex. v1.37.4>
# Idempotent : un nœud déjà à la bonne version est ignoré, on peut relancer après un échec.
. "$(cd "$(dirname "$0")/../.." && pwd)/lib/common.sh"
use_cluster upgrade
CIBLE="${1:?version cible manquante}"
sur()    { local n="$1"; shift; docker exec "$n" "$@"; }        # sur de vraies machines : ssh "$n" sudo "$@"
copier() { docker cp "$2" "$1:$3" >/dev/null; }                 # sur de vraies machines : scp
mineure() { echo "$1" | cut -d. -f2; }
version_noeud() { kubectl get node "$1" -o jsonpath='{.status.nodeInfo.kubeletVersion}'; }
CPS="$(kubectl get nodes -l node-role.kubernetes.io/control-plane -o jsonpath='{.items[*].metadata.name}')"
WORKERS="$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[*].metadata.name}')"
PREMIER="${CPS%% *}"
MARQUE="kav/mise-a-niveau"                                        # nœud que CE script a mis en cordon

step "A. Contrôles préalables"
ACTUELLE="$(kubectl version -o json | jq -r .serverVersion.gitVersion)"
SAUT=$(( $(mineure "$CIBLE") - $(mineure "$ACTUELLE") ))
{ [ "$SAUT" -ge 0 ] && [ "$SAUT" -le 1 ]; } || die "saut de $SAUT versions mineures ($ACTUELLE -> $CIBLE) : une seule à la fois"
info "1. saut de version : $ACTUELLE -> $CIBLE"
[ -z "$(kubectl get nodes --no-headers | awk '$2 !~ /^Ready/')" ] || die "tous les nœuds ne sont pas Ready"
info "2. tous les nœuds sont Ready"
BLOQUANTS="$(kubectl get pdb -A -o json | jq -r '.items[] | select(.status.expectedPods > 0 and .status.disruptionsAllowed == 0) | "\(.metadata.namespace)/\(.metadata.name)"')"
[ -z "$BLOQUANTS" ] || die "ces PodDisruptionBudgets bloqueraient le drain : $BLOQUANTS"
info "3. aucun PodDisruptionBudget bloquant"
OBSOLETES="$(kubectl get --raw /metrics | grep '^apiserver_requested_deprecated_apis' | grep "removed_release=\"1.$(mineure "$CIBLE")\"" || true)"
[ -z "$OBSOLETES" ] || die "des clients appellent des API retirées dans la cible : $OBSOLETES"
info "4. aucune API retirée n'est encore appelée"
kubectl -n kube-system exec "etcd-$PREMIER" -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key snapshot save /var/lib/etcd/avant-upgrade.db >/dev/null 2>&1
sur "$PREMIER" sh -c 'mkdir -p /var/sauvegarde && mv /var/lib/etcd/avant-upgrade.db /var/sauvegarde/'
info "5. etcd sauvegardé dans /var/sauvegarde/avant-upgrade.db"

step "B. Binaires $CIBLE, somme SHA-256 vérifiée"
case "$(sur "$PREMIER" uname -m)" in aarch64|arm64) ARCH=arm64 ;; *) ARCH=amd64 ;; esac
CACHE="$LABS_ROOT/.cache/$CIBLE/$ARCH"; mkdir -p "$CACHE"
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
telecharger() {
  local url="https://dl.k8s.io/release/$CIBLE/bin/linux/$ARCH/$1" attendu
  attendu="$(curl -fsSL "$url.sha256")"
  [ -f "$CACHE/$1" ] && [ "$(sha256 "$CACHE/$1")" = "$attendu" ] && return
  curl -fsSL -o "$CACHE/$1" "$url"
  [ "$(sha256 "$CACHE/$1")" = "$attendu" ] || die "somme de contrôle invalide pour $1"
}
telecharger kubeadm & telecharger kubelet & wait
[ -s "$CACHE/kubeadm" ] && [ -s "$CACHE/kubelet" ] || die "téléchargement incomplet"
info "kubeadm et kubelet prêts ($ARCH)"

installer() { # installer <nœud> <binaire> : remplacement atomique
  copier "$1" "$CACHE/$2" "/usr/bin/$2.nouveau"
  sur "$1" sh -c "chmod 755 /usr/bin/$2.nouveau && chown root:root /usr/bin/$2.nouveau && mv /usr/bin/$2.nouveau /usr/bin/$2"
}
# Un kubelet neuf relance les pods statiques. Pendant quelques secondes, l'API server refuse les
# connexions, puis répond 403 le temps de charger RBAC. D'où wait_until partout, jamais un appel unique.
est_a_jour() { [ "$(version_noeud "$1")" = "$CIBLE" ]; }
est_en_cordon() { [ "$(kubectl get node "$1" -o jsonpath='{.spec.unschedulable}')" = true ]; }
est_marque() { kubectl get node "$1" -o json | jq -e --arg m "$MARQUE" '.metadata.annotations[$m]' >/dev/null; }
mettre_a_niveau_kubelet() {
  installer "$1" kubelet
  sur "$1" systemctl restart kubelet
  wait_until 120 "$1 en $CIBLE" est_a_jour "$1"
  remettre_en_service "$1"
}
remettre_en_service() {
  wait_until 90 "$1 Ready" kubectl wait --for=condition=Ready "node/$1" --timeout=2s
  wait_until 30 "API prête" kubectl get --raw /readyz
  if ! est_marque "$1"; then info "$1 était déjà en cordon avant nous : il y reste"; return; fi
  wait_until 60 "$1 hors cordon" kubectl uncordon "$1"
  wait_until 60 "marque retirée de $1" kubectl annotate node "$1" "$MARQUE-"
}
# Rend vrai si le nœud n'a plus besoin de rien. Termine le travail d'une exécution interrompue.
deja_fait() {
  est_a_jour "$1" || return 1
  if est_marque "$1"; then info "$1 : reprise d'une exécution interrompue"; remettre_en_service "$1"; fi
  info "$1 déjà en $CIBLE"
}
# Un nœud ne se vide que si les contrôleurs travaillent. Sinon, un pod s'arrête et
# personne ne retire son adresse des Services. Preuve de vie : leurs baux avancent.
baux() {
  kubectl -n kube-system get lease kube-controller-manager kube-scheduler \
    -o jsonpath='{.items[*].spec.renewTime}'
}
controleurs_actifs() {
  local a b; a="$(baux)"; sleep 4; b="$(baux)"
  [ -n "$a" ] && [ "${a% *}" != "${b% *}" ] && [ "${a#* }" != "${b#* }" ]
}
vider() {
  local debut; debut="$(date +%s)"
  wait_until 30 "controller manager et scheduler actifs" controleurs_actifs
  est_en_cordon "$1" ||      # déjà en cordon ? Quelqu'un a ses raisons : pas de marque
    wait_until 30 "marque posée sur $1" kubectl annotate node "$1" "$MARQUE=oui" --overwrite
  local journal="$STATE_DIR/drain-$1.log"
  kubectl drain "$1" --ignore-daemonsets --delete-emptydir-data --timeout=300s \
    >"$journal" 2>&1 ||
    { tail -5 "$journal"; die "le drain de $1 a échoué ; le nœud reste en cordon"; }
  info "$1 vidé en $(( $(date +%s) - debut )) s"
}
mettre_a_niveau_noeud() { # kubeadm upgrade node est rejouable : trois essais avant d'abandonner
  local essai journal="$STATE_DIR/upgrade-$1.log"
  for essai in 1 2 3; do
    if sur "$1" kubeadm upgrade node >"$journal" 2>&1; then return; fi
    info "$1 : essai $essai de 'kubeadm upgrade node' en échec, nouvelle tentative dans 15 s"; sleep 15
  done
  tail -15 "$journal"; die "kubeadm upgrade node a échoué sur $1"
}

step "C. Control planes, un par un"
for n in $CPS; do
  if deja_fait "$n"; then continue; fi
  installer "$n" kubeadm
  if [ "$n" = "$PREMIER" ]; then
    sur "$n" kubeadm upgrade plan "$CIBLE" --ignore-preflight-errors=SystemVerification 2>/dev/null | grep -E '^(kube-|etcd|CoreDNS)' || true
    sur "$n" kubeadm upgrade apply "$CIBLE" --yes --ignore-preflight-errors=SystemVerification >"$STATE_DIR/upgrade-$n.log" 2>&1 ||
      { tail -20 "$STATE_DIR/upgrade-$n.log"; die "kubeadm upgrade apply a échoué"; }
  else
    mettre_a_niveau_noeud "$n"
  fi
  wait_until 120 "API de retour" kubectl get --raw /readyz
  vider "$n"; mettre_a_niveau_kubelet "$n"
  info "$n en $CIBLE"
done

step "D. Workers, un par un"
for n in $WORKERS; do
  if deja_fait "$n"; then continue; fi
  installer "$n" kubeadm
  mettre_a_niveau_noeud "$n"
  vider "$n"; mettre_a_niveau_kubelet "$n"
  info "$n en $CIBLE"
done

step "E. Contrôle final"
wait_until 60 "API prête" kubectl get --raw /readyz
kubectl get --raw '/readyz?verbose' | tail -1
show kubectl get nodes
