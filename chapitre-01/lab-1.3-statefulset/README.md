# StatefulSet : identité, canari par partition, cycle de vie des volumes

**Objectif.** Vérifier ce que garantit un StatefulSet (nom, DNS, volume) et piloter une mise à jour canari avec `partition`.

**Durée** : 25 min. **Cluster** : `base`.

    ./lab.sh up 1.3
    PAUSE=1 ./lab.sh run 1.3
    ./lab.sh check 1.3

## À observer

- `web-1` supprimé revient avec le même nom et le même volume.
- Avec `partition: 2`, seul `web-2` reçoit la nouvelle version : c'est votre canari.
- `persistentVolumeClaimRetentionPolicy.whenScaled: Delete` supprime le PVC de l'ordinal retiré.

## Pour aller plus loin

- Passez `podManagementPolicy` à `Parallel` (il faut recréer l'objet) et comparez l'ordre de création.
- Pourquoi `whenDeleted: Retain` est-il le bon choix pour une base de données ?
