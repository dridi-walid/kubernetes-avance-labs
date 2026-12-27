#!/usr/bin/env bash
# Valide les configurations de référence sans installer de cluster de production.
# Prérequis : docker, et le cluster "base" (./lab.sh up 1.1) pour l'étape 4.
. "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"; cd "$(dirname "$0")"
V="$UPGRADE_TO"; ICI="$PWD"; T="$STATE_DIR/production"; mkdir -p "$T"
binaire() { docker run --rm "registry.k8s.io/$1:$V" "$1" --help 2>/dev/null; }

step "1. kubeadm accepte les fichiers"
for f in init join-worker upgrade; do
  docker run --rm -v "$ICI:/p:ro" --entrypoint kubeadm "$NODE_IMAGE" config validate --config "/p/kubeadm/$f.yaml" >"$T/$f.log" 2>&1 || true
  if grep -q '^ok$' "$T/$f.log" && ! grep -qiE 'unknown|warning|error' "$T/$f.log"; then ok "kubeadm/$f.yaml"; else ko "kubeadm/$f.yaml"; sed 's/^/          /' "$T/$f.log"; fi
done

step "2. Chaque option existe dans le binaire $V"
options() { # options <composant> : noms des extraArgs du fichier init.yaml
  awk -v c="$1:" '/^[a-zA-Z]/ {dans = ($1 == c)} dans && /- \{ name: [a-z-]+, value:/ {sub(/.*name: /, ""); sub(/,.*/, ""); print}' kubeadm/init.yaml
}
for paire in apiServer=kube-apiserver controllerManager=kube-controller-manager scheduler=kube-scheduler; do
  bin="${paire#*=}"; binaire "$bin" >"$T/$bin.help" &
done; wait
for paire in apiServer=kube-apiserver controllerManager=kube-controller-manager scheduler=kube-scheduler; do
  bin="${paire#*=}"; n=0
  for o in $(options "${paire%%=*}"); do
    n=$((n + 1)); grep -q -- "--$o\b" "$T/$bin.help" || ko "$bin n'a pas d'option --$o"
  done
  if [ "$n" -gt 0 ]; then ok "$bin : $n options vérifiées"; else ko "$bin : aucune option trouvée"; fi
done

step "3. Un API server charge les fichiers"
# Sans etcd, il s'arrête forcément. S'il en arrive là, c'est qu'il a accepté toute sa configuration.
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=test -keyout "$T/sa.key" -out "$T/sa.crt" 2>/dev/null; chmod 644 "$T/sa.key"
docker run --rm -v "$ICI/apiserver:/c:ro" -v "$T:/t:ro" "registry.k8s.io/kube-apiserver:$V" kube-apiserver \
  --etcd-servers=http://127.0.0.1:1 --service-cluster-ip-range=10.96.0.0/16 --authorization-mode=Node,RBAC \
  --service-account-issuer=https://kubernetes.default.svc --service-account-key-file=/t/sa.crt --service-account-signing-key-file=/t/sa.key \
  --tls-cert-file=/t/sa.crt --tls-private-key-file=/t/sa.key --authentication-config=/c/authentification.yaml \
  --admission-control-config-file=/c/admission.yaml --audit-policy-file=/c/audit.yaml --audit-log-path=- >"$T/apiserver.log" 2>&1 || true
if grep -qE '127\.0\.0\.1:1.*(refused|deadline)|context deadline exceeded' "$T/apiserver.log"; then ok "authentification, admission et audit chargés"; else ko "configuration refusée"; tail -4 "$T/apiserver.log" | cut -c1-220; fi

step "4. Un cluster accepte les objets"
if [ -s "$STATE_DIR/base.kubeconfig" ]; then
  use_cluster base
  # Le namespace n'existe pas en simulation : on le crée, puis on le supprime.
  kubectl apply -f politiques/namespace.yaml >/dev/null
  for f in politiques/*.yaml etcd/sauvegarde.yaml; do check "$f" kubectl apply --dry-run=server -f "$f"; done
  kubectl apply -f politiques/socle.yaml >/dev/null
  # Un Deployment conforme, dont on dégrade un seul point à la fois : essai <nom> <filtre jq>
  essai() {
    kubectl -n paiement-prod create deployment "$1" --image=nginx:1.30.9 --dry-run=client -o json |
      jq '.metadata.labels.equipe = "paiement" | .spec.template.spec.containers[0].resources.requests.memory = "64Mi"
          | .spec.template.spec.containers[0] as $c |'"$2" |
      kubectl apply --dry-run=server -f - >"$T/$1.log" 2>&1
  }
  refuse() { if essai "$1" "$2"; then return 1; fi; grep -q "$3" "$T/$1.log"; }
  image() { echo ".spec.template.spec.containers[0].image = \"$1\""; }
  wait_until 30 "la politique est active" refuse sans-label 'del(.metadata.labels.equipe)' "equipe"
  check "refus : pas de label equipe"        refuse sans-label 'del(.metadata.labels.equipe)' "equipe"
  check "refus : pas de requests.memory"     refuse sans-memoire 'del(.spec.template.spec.containers[0].resources)' "requests.memory"
  check "refus : image sans version"         refuse sans-version "$(image nginx)" "version explicite"
  check "refus : image en latest"            refuse latest "$(image nginx:latest)" "version explicite"
  check "refus : port du registre pris pour une version" refuse port "$(image registre.example.com:5000/nginx)" "version explicite"
  check "refus : initContainer sans version" refuse init '.spec.template.spec.initContainers = [$c + {name: "init", image: "busybox"}]' "version explicite"
  check "accepté : version explicite"        essai conforme .
  check "accepté : empreinte sha256"         essai empreinte "$(image "nginx@sha256:$(printf 'a%.0s' $(seq 64))")"
  kubectl delete -f politiques/socle.yaml -f politiques/namespace.yaml --wait=true >/dev/null
else info "cluster base absent : étape ignorée"; fi
finish
