# Une API qui se défend, puis qui change de version

**Objectif.** Écrire une CRD dont le schéma refuse seul les mauvais objets, puis passer de `v1alpha1` à `v1` jusque dans etcd, sans perdre un objet.

**Durée** : 40 min. **Cluster** : `base`.

    ./lab.sh up 7.1
    PAUSE=1 ./lab.sh run 7.1
    ./lab.sh check 7.1
    ./lab.sh clean 7.1

## À observer

- Les règles CEL remplacent la plupart des webhooks de validation. Elles tournent dans l'API server.
- Un objet devenu invalide reste modifiable, tant qu'on ne touche pas au champ fautif.
- Une règle trop chère est refusée à la création de la CRD, pas le jour où la liste grandit.
- Changer la version stockée ne réécrit rien. Un objet passe à la nouvelle version à sa prochaine écriture. Un objet dormant n'y passe jamais, sauf migration.
- On ne retire une version qu'une fois absente de `status.storedVersions`.

## Pour aller plus loin

- Ajoutez `maxItems` et `maxLength` à `crd-couteuse.yaml` jusqu'à ce qu'elle passe. Quelles valeurs suffisent ?
- Renommez un champ entre `v1` et une `v2`. Pourquoi faut-il alors un webhook de conversion ?
