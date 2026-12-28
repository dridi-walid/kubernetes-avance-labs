#!/usr/bin/env bash
# Plugin d'identification pour kubectl : imprime un ExecCredential.
# Usage : connexion.sh <dossier> <utilisateur> [durée en secondes] [audience]
# Un vrai plugin ouvrirait un navigateur. Celui-ci lit un annuaire et signe lui-même.
set -euo pipefail
D="$1"; QUI="$2"; DUREE="${3:-600}"; POUR="${4:-kubernetes}"
b64url() { base64 | tr '+/' '-_' | tr -d '=\n'; }

FICHE="$(jq -ce --arg q "$QUI" '.[$q] | select(.actif)' "$D/annuaire.json")" ||
  { echo "connexion : compte '$QUI' inconnu ou fermé" >&2; exit 1; }
MAINTENANT="$(date +%s)"
# Un jeton est toujours émis dans le passé : iat = expiration - durée.
if [ "$DUREE" -gt 0 ]; then IAT="$MAINTENANT"; EXP=$((MAINTENANT + DUREE)); else IAT=$((MAINTENANT - 600)); EXP=$((MAINTENANT + DUREE)); fi

ENTETE="$(printf '{"alg":"RS256","typ":"JWT","kid":"cle1"}' | b64url)"
CORPS="$(jq -cj --arg iss "$(cat "$D/emetteur")" --arg aud "$POUR" --argjson iat "$IAT" --argjson exp "$EXP" \
  '{iss: $iss, aud: $aud, iat: $iat, exp: $exp, sub: .id, email: .email, email_verified: .verifie, groups: .groupes}' <<<"$FICHE" | b64url)"
SIGNATURE="$(printf '%s.%s' "$ENTETE" "$CORPS" | openssl dgst -sha256 -sign "$D/${CLE:-idp.key}" | b64url)"

jq -n --arg jeton "$ENTETE.$CORPS.$SIGNATURE" --argjson exp "$EXP" '{
  apiVersion: "client.authentication.k8s.io/v1", kind: "ExecCredential",
  status: {token: $jeton, expirationTimestamp: ($exp | todate)}}'
