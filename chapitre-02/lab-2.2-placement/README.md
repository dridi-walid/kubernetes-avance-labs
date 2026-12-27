# Attirer, répartir, repousser : affinités, taints et topologie

**Objectif.** Construire un pool de nœuds dédié qui résiste aux erreurs, répartir un service sur trois zones, puis évacuer un nœud avec un taint `NoExecute`.

**Durée** : 35 min. **Cluster** : `base`.

    ./lab.sh up 2.2
    PAUSE=1 ./lab.sh run 2.2
    ./lab.sh check 2.2

## À observer

- Un taint repousse les autres pods mais n'attire pas les vôtres : il faut toleration **et** affinité.
- `podTopologySpread` avec `DoNotSchedule` laisse un pod en `Pending` plutôt que de casser la répartition.
- `NoExecute` expulse les pods en place ; `tolerationSeconds` leur donne un sursis.

## Pour aller plus loin

- Passez `whenUnsatisfiable` à `ScheduleAnyway` : où atterrit le pod qui restait bloqué ?
- Pourquoi `matchLabelKeys: [pod-template-hash]` est-il important pendant un rollout ?
