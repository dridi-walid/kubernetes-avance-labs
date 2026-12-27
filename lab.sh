#!/usr/bin/env bash
# Point d'entrée unique des labs.
. "$(cd "$(dirname "$0")" && pwd)/lib/common.sh"

usage() {
  cat <<U
Usage : ./lab.sh <commande> [lab]

  doctor        vérifie les prérequis de votre poste
  list          liste les labs
  up    <lab>   crée le cluster du lab (1.x et 2.x partagent le cluster "base")
  run   <lab>   déroule le lab pas à pas    (PAUSE=1 pour valider chaque étape)
  check <lab>   vérifie automatiquement le résultat
  clean <lab>   supprime les objets du lab, garde le cluster
  down  <lab>   supprime le cluster du lab
  env   <lab>   affiche l'export KUBECONFIG à copier dans votre shell

Variables : LEARNER=alice (isolation), PAUSE=1 (mode pas à pas)
U
}
lab_dir() {
  local d; d="$(ls -d "$LABS_ROOT"/chapitre-*/lab-"$1"-* 2>/dev/null | head -1)"
  [ -n "$d" ] || die "lab inconnu : $1 (voir ./lab.sh list)"; echo "$d"
}
cluster_of() { case "$1" in base|1.*|2.*) echo base ;; 3.1) echo ha ;; 3.2) echo etcd ;; 3.3) echo upgrade ;; 3.4) echo durci ;; *) die "lab inconnu : $1" ;; esac; }

cmd="${1:-}"; lab="${2:-}"
case "$cmd" in
  doctor)
    check "docker répond" docker info
    check "kind installé" command -v kind
    check "kubectl installé" command -v kubectl
    check "jq installé" command -v jq
    check "curl installé" command -v curl
    info "kind : $(kind version 2>/dev/null || echo absent) (testé avec $KIND_VERSION_TESTED)"
    info "mémoire Docker : $(docker info --format '{{.MemTotal}}' 2>/dev/null | awk '{printf "%.1f Gio", $1/1073741824}') (3 Gio libres conseillés, 4 pour le lab 3.1)"
    finish ;;
  list) for d in "$LABS_ROOT"/chapitre-*/lab-*; do printf '%-5s %s\n' "$(basename "$d" | cut -d- -f2)" "$(head -1 "$d/README.md" | sed 's/^# *//')"; done ;;
  up)
    [ -n "$lab" ] || { usage; exit 1; }
    c="$(cluster_of "$lab")"
    if [ "$c" = base ]; then "$LABS_ROOT/clusters/base.sh"; else "$(lab_dir "$lab")/up.sh"; fi ;;
  run|check)
    [ -n "$lab" ] || { usage; exit 1; }
    "$(lab_dir "$lab")/$cmd.sh" ;;
  clean)
    case "$lab" in
      1.*|2.*) "$LABS_ROOT/lib/clean-ns.sh" "$lab" "lab-${lab/./}" ;;
      *) die "pour ce lab, utilisez : ./lab.sh down $lab" ;;
    esac ;;
  down)
    [ -n "$lab" ] || { usage; exit 1; }
    c="$(cluster_of "$lab")"
    if [ "$c" = ha ]; then "$(lab_dir 3.1)/down.sh"; else kind_down "$c"; fi ;;
  env)  [ -n "$lab" ] || { usage; exit 1; }; echo "export KUBECONFIG=$STATE_DIR/$(cluster_of "$lab").kubeconfig" ;;
  *) usage; [ -z "$cmd" ] || exit 1 ;;
esac
