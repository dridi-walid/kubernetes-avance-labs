# Changer la politique du scheduler : du « spread » au « bin packing »

**Objectif.** Déployer un second kube-scheduler dont le profil remplit les nœuds au lieu de les équilibrer, et comparer les deux placements.

**Durée** : 25 min. **Cluster** : `base`.

    ./lab.sh up 2.4
    PAUSE=1 ./lab.sh run 2.4
    ./lab.sh check 2.4

## À observer

- Le même Deployment occupe trois nœuds avec le profil par défaut, un seul avec `binpack`.
- Le changement tient dans une `KubeSchedulerConfiguration` : aucun code, aucune modification du control plane.
- Le second scheduler a son propre bail d'élection (`leases`), distinct de `kube-scheduler`.

## Pour aller plus loin

- Le bin packing réduit la facture avec un autoscaler de nœuds. Quel risque prend-il sur la disponibilité ?
- Ajoutez `NodeResourcesFit.ignoredResourceGroups` : dans quel cas est-ce utile ?
