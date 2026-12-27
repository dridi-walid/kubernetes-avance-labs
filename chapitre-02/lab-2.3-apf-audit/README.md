# Protéger l'API server : priorité, équité et audit

**Objectif.** Reproduire en petit la panne la plus courante des grands clusters, un client qui inonde l'API, puis la contenir avec API Priority and Fairness (APF) et retrouver le coupable dans l'audit.

**Durée** : 30 min. **Cluster** : `base` (l'audit y est déjà activé, voir `clusters/audit/policy.yaml`).

    ./lab.sh up 2.3
    PAUSE=1 ./lab.sh run 2.3
    ./lab.sh check 2.3

## À observer

- Le client bruyant reçoit des réponses `429 Too Many Requests` avec un en-tête `Retry-After`.
- Pendant ce temps, les autres clients ne voient rien : chaque niveau de priorité a ses propres places.
- L'audit dit qui a lu quel Secret, sans jamais écrire le contenu du Secret.

## Pour aller plus loin

- Remplacez `Reject` par `Queue` : que deviennent les erreurs 429 ? Et la latence ?
- Quelle alerte écririez-vous sur `apiserver_flowcontrol_rejected_requests_total` ?
