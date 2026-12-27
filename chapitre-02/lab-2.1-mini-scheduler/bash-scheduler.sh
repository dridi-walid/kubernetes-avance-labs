#!/usr/bin/env bash
# Un scheduler en bash : boucle de contrôle + API REST, rien d'autre.
# Variables attendues : API (https://...), CA (fichier), TOKEN, CYCLES (nombre de passes)
set -euo pipefail
api() { curl -sS --fail-with-body --cacert "$CA" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' "$@"; }

for _ in $(seq "${CYCLES:-10}"); do
  # 1. FILE D'ATTENTE : les pods qui nous sont confiés et n'ont pas encore de nœud.
  #    Le filtrage est fait par l'API server, pas par le client.
  api "$API/api/v1/pods?fieldSelector=spec.schedulerName%3Dbash-scheduler,spec.nodeName%3D" |
    jq -r '.items[] | "\(.metadata.namespace) \(.metadata.name)"' |
    while read -r ns pod; do
      # 2. FILTRE : nœuds Ready, ordonnançables et sans taint NoSchedule/NoExecute.
      noeuds="$(api "$API/api/v1/nodes" | jq -r '.items[]
        | select(.spec.unschedulable != true)
        | select([.spec.taints[]? | select(.effect != "PreferNoSchedule")] | length == 0)
        | select(.status.conditions[] | select(.type == "Ready" and .status == "True"))
        | .metadata.name')"
      # 3. SCORE : le nœud qui porte le moins de pods gagne.
      charge="$(api "$API/api/v1/pods" | jq -r '.items[].spec.nodeName // empty')"
      elu="$(for n in $noeuds; do
        echo "$(printf '%s\n' "$charge" | grep -cx "$n" || true) $n"
      done | sort -n | head -1 | cut -d' ' -f2)"
      [ -n "$elu" ] || { echo "aucun nœud pour $pod"; continue; }
      # 4. BIND : on crée un Binding ; le kubelet du nœud élu prend le relais.
      jq -n --arg pod "$pod" --arg n "$elu" \
        '{apiVersion:"v1", kind:"Binding", metadata:{name:$pod},
        target:{apiVersion:"v1", kind:"Node", name:$n}}' |
        api -X POST -d @- "$API/api/v1/namespaces/$ns/pods/$pod/binding" >/dev/null
      echo "   $pod -> $elu"
    done
  sleep 1
done
