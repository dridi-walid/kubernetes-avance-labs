# L'API à nu : versions, conflits, watch, adoption

**Objectif.** Parler à l'API sans filet pour observer les quatre mécanismes sur lesquels tout Kubernetes repose : le `resourceVersion`, la propriété des champs (Server-Side Apply), le `watch` et l'adoption par `ownerReferences`.

**Durée** : 25 min. **Cluster** : `base`.

    ./lab.sh up 1.1
    PAUSE=1 ./lab.sh run 1.1
    ./lab.sh check 1.1

## À observer

1. Une écriture avec un `resourceVersion` périmé est refusée (HTTP 409) : c'est le verrou optimiste.
2. Deux gestionnaires ne peuvent pas posséder le même champ sans le dire (`--force-conflicts`).
3. Un `watch` rejoue les événements depuis un `resourceVersion` donné.
4. Un Deployment recréé adopte le ReplicaSet orphelin au lieu d'en créer un autre.

## Pour aller plus loin

- Relancez l'étape 2 avec `--force-conflicts`, puis lisez `managedFields` : qui possède `spec.replicas` ?
- Que se passe-t-il si vous retirez `replicas` du manifeste avant que l'autoscaler ne prenne la main ?
