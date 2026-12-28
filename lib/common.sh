#!/usr/bin/env bash
# Fonctions communes à tous les labs. Compatible bash 3.2 (macOS).
set -euo pipefail

LABS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
. "$LABS_ROOT/versions.env"

# --- Isolation par apprenant -------------------------------------------------
# LEARNER suffixe chaque cluster : plusieurs apprenants peuvent partager une VM.
LEARNER="${LEARNER:-$(id -un)}"
LEARNER="$(printf '%s' "$LEARNER" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9' | cut -c1-12)"
[ -n "$LEARNER" ] || { echo "LEARNER doit contenir au moins une lettre ou un chiffre" >&2; exit 1; }
PREFIX="kav-${LEARNER}"
STATE_DIR="$LABS_ROOT/.state/$LEARNER"
mkdir -p "$STATE_DIR"

# --- Affichage ---------------------------------------------------------------
if [ -t 1 ]; then B=$'\033[1m'; D=$'\033[2m'; N=$'\033[0m'; else B=""; D=""; N=""; fi
step() {
  printf '\n%s== %s%s\n' "$B" "$*" "$N"
  if [ "${PAUSE:-0}" = "1" ]; then read -r -p "   [Entrée pour continuer] " _ </dev/tty; fi
}
info() { printf '   %s\n' "$*"; }
# Affiche la commande avant de l'exécuter : l'apprenant voit ce qui se passe.
show() { printf '%s$ %s%s\n' "$D" "$*" "$N"; "$@"; }
die()  { printf 'ERREUR : %s\n' "$*" >&2; exit 1; }

# --- Garde-fou kubeconfig ----------------------------------------------------
# Jamais ~/.kube/config : chaque cluster a son propre fichier.
use_cluster() {
  CLUSTER="$PREFIX-$1"
  export KUBECONFIG="$STATE_DIR/$1.kubeconfig"
  [ -s "$KUBECONFIG" ] || die "cluster '$1' absent. Lancez d'abord : ./lab.sh up $1"
}
kind_up() { # kind_up <nom> <image> <fichier-config>
  export KUBECONFIG="$STATE_DIR/$1.kubeconfig"
  if [ -n "$(kind get clusters 2>/dev/null | grep -x "$PREFIX-$1")" ]; then
    info "cluster $PREFIX-$1 déjà présent"; kind get kubeconfig --name "$PREFIX-$1" >"$KUBECONFIG"; return
  fi
  kind create cluster --name "$PREFIX-$1" --image "$2" --config "$3" --wait "${KIND_WAIT:-120s}"
}
kind_down() { kind delete cluster --name "$PREFIX-$1"; rm -f "$STATE_DIR/$1.kubeconfig"; }

# --- Attente et vérification -------------------------------------------------
wait_until() { # wait_until <secondes> <description> <commande...>
  local t="$1" what="$2" i=0; shift 2
  until "$@" >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -lt "$t" ] || die "délai dépassé (${t}s) : $what"; sleep 1
  done
}
FAILS=0
ok() { printf '  [ok]    %s\n' "$1"; }
ko() { printf '  [ÉCHEC] %s\n' "$1"; FAILS=$((FAILS + 1)); }
check() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else ko "$d"; fi; }
check_eq() { if [ "$2" = "$3" ]; then ok "$1 ($3)"; else ko "$1 : attendu '$2', obtenu '$3'"; fi; }
finish() { echo; if [ "$FAILS" -eq 0 ]; then echo "Lab validé."; else echo "$FAILS vérification(s) en échec."; exit 1; fi; }

# Remplace les variables __NOM__ d'un gabarit : render <gabarit> NOM=valeur...
render() {
  local f="$1" out kv; shift; out="$(cat "$f")"
  for kv in "$@"; do out="${out//__${kv%%=*}__/${kv#*=}}"; done
  printf '%s\n' "$out"
}
