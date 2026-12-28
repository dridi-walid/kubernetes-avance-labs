# Cinq contrôles d'admission, dans l'ordre où ils agissent

**Objectif.** Faire refuser un pod par PodSecurity, le réparer avec une `MutatingAdmissionPolicy`, éprouver l'exactitude d'un quota, puis tenter de retirer une politique chargée depuis le disque.

**Durée** : 40 min. **Cluster** : `acces`.

    ./lab.sh up 4.4
    PAUSE=1 ./lab.sh run 4.4
    ./lab.sh check 4.4
    ./lab.sh clean 4.4

## À observer

- PodSecurity avertit sur le Deployment et refuse les pods. `kubectl apply` réussit, rien ne démarre : l'erreur est dans les événements.
- Toutes les mutations passent avant toutes les validations. Un pod incomplet peut donc arriver conforme devant PodSecurity.
- `LimitRange` remplit, `ResourceQuota` compte. L'un sans l'autre bloque les pods sans `resources`.
- Quarante créations simultanées ne dépassent jamais le quota. La ConfigMap `kube-root-ca.crt` compte.
- Une politique `*.static.k8s.io` n'est pas dans l'API : personne ne peut la supprimer avec `kubectl`.

## Pour aller plus loin

- Essayez de retirer le label `kav.example/protege` avec `kubectl label`. Pourquoi est-ce refusé aussi ?
- Ajoutez un `initContainer` au Deployment `nu`. Est-il complété ? Corrigez la politique.
