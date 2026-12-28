#!/usr/bin/env bash
# Valide les configurations de référence sans installer de cluster de production.
# Prérequis : docker, et le cluster "base" (./lab.sh up 1.1) pour les étapes 4 et 5. helm est facultatif.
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

# Les certificats du garde ne sont pas dans le dépôt : ceux du test en tiennent lieu.
G="$T/garde"; mkdir -p "$G"; cp apiserver/garde.kubeconfig "$G/"
for f in garde-ca.crt garde-client.crt; do cp "$T/sa.crt" "$G/$f"; done; cp "$T/sa.key" "$G/garde-client.key"
docker run --rm -v "$ICI/apiserver:/c:ro" -v "$T:/t:ro" -v "$G:/etc/kubernetes/config:ro" "registry.k8s.io/kube-apiserver:$V" kube-apiserver \
  --etcd-servers=http://127.0.0.1:1 --service-cluster-ip-range=10.96.0.0/16 --authorization-config=/c/autorisation.yaml \
  --service-account-issuer=https://kubernetes.default.svc --service-account-key-file=/t/sa.crt --service-account-signing-key-file=/t/sa.key \
  --tls-cert-file=/t/sa.crt --tls-private-key-file=/t/sa.key >"$T/autorisation.log" 2>&1 || true
if grep -qE '127\.0\.0\.1:1.*(refused|deadline)|context deadline exceeded' "$T/autorisation.log"; then ok "autorisation.yaml chargé"; else ko "autorisation refusée"; tail -4 "$T/autorisation.log" | cut -c1-220; fi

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

  step "5. Rôles, réseau, images, webhook"
  kubectl create namespace paiement-prod --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl create namespace plateforme-admission --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  for f in acces/roles.yaml extension/webhook.yaml; do check "$f" kubectl apply --dry-run=server -f "$f"; done
  # Les types ajoutés par d'autres projets : leur définition officielle, le temps du contrôle.
  g=https://raw.githubusercontent.com
  curl -sSfL "$g/kubernetes-sigs/network-policy-api/$NETPOL_API_VERSION/config/crd/standard/policy.networking.k8s.io_clusternetworkpolicies.yaml" -o "$T/crd-reseau.yaml"
  curl -sSfL "$g/kyverno/kyverno/$KYVERNO_VERSION/config/crds/policies.kyverno.io/policies.kyverno.io_imagevalidatingpolicies.yaml" -o "$T/crd-images.yaml"
  kubectl apply --server-side -f "$T/crd-reseau.yaml" -f "$T/crd-images.yaml" >/dev/null
  kubectl wait --for=condition=Established -f "$T/crd-reseau.yaml" -f "$T/crd-images.yaml" >/dev/null
  for f in reseau/cluster-network-policy.yaml images/verifier-images.yaml; do
    wait_until 20 "$f est lisible" kubectl apply --dry-run=server --validate=strict -f "$f"
    check "$f" kubectl apply --dry-run=server --validate=strict -f "$f"
  done
  kubectl delete -f "$T/crd-reseau.yaml" -f "$T/crd-images.yaml" >/dev/null
  kubectl delete namespace paiement-prod plateforme-admission >/dev/null
else info "cluster base absent : étapes 4 et 5 ignorées"; fi

step "6. Prometheus et Cilium"
outil() { docker run --rm -e POD_NAME=essai -v "$ICI/prometheus:/p:ro" -w /p --entrypoint promtool "$PROMETHEUS_IMAGE" "$@"; }
check "règles valides"                  outil check rules slo.yaml cluster.yaml
check "alertes : trois scénarios joués" outil test rules slo.test.yaml
check "prometheus.yml"                  outil check config --syntax-only prometheus.yml
check "alertmanager.yml"                docker run --rm -v "$ICI/prometheus:/p:ro" --entrypoint amtool "$ALERTMANAGER_IMAGE" check-config /p/alertmanager.yml
if command -v helm >/dev/null; then
  helm template cilium cilium --repo https://helm.cilium.io --version "$CILIUM_VERSION" -n kube-system -f reseau/cilium-values.yaml >"$T/cilium.yaml" 2>"$T/cilium.log" || true
  rendu() { grep -q "^  $1: \"\{0,1\}$2" "$T/cilium.yaml"; }
  check "cilium : sans kube-proxy" rendu kube-proxy-replacement true
  check "cilium : routage natif"   rendu routing-mode native
  check "cilium : Maglev"          rendu bpf-lb-algorithm maglev
else info "helm absent : cilium-values.yaml non contrôlé"; fi
finish
