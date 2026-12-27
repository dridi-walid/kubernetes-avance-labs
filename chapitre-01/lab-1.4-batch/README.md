# Job, CronJob, DaemonSet : le lot, la planification et l'agent

**Objectif.** Traiter un lot indexé où un index est irrécupérable sans perdre les autres, planifier avec un fuseau horaire, et couvrir tous les nœuds avec un agent.

**Durée** : 25 min. **Cluster** : `base`.

    ./lab.sh up 1.4
    PAUSE=1 ./lab.sh run 1.4
    ./lab.sh check 1.4

## À observer

- L'index 3 sort avec le code 42. La `podFailurePolicy` le marque en échec tout de suite, sans nouvelle tentative.
- Les cinq autres index se terminent : `backoffLimitPerIndex` isole les échecs.
- Le DaemonSet tourne aussi sur le control plane, grâce à sa toleration.

## Pour aller plus loin

- Remplacez `FailIndex` par `FailJob` : que deviennent les index non traités ?
- Quand choisir `concurrencyPolicy: Replace` plutôt que `Forbid` ?
