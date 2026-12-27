# Automatiser une mise à niveau : 1.36 vers 1.37 sous trafic

**Objectif.** Mettre à niveau un cluster complet avec un script qui refuse de démarrer si le cluster n'est pas prêt, pendant qu'un client externe mesure les erreurs.

**Durée** : 45 min. **Cluster** : `upgrade` (3 nœuds). Télécharge environ 500 Mo la première fois.

    ./lab.sh up 3.3
    ./lab.sh run 3.3
    ./lab.sh check 3.3
    ./lab.sh down 3.3

## À observer

- Le script `upgrade.sh` contrôle cinq conditions avant de toucher au cluster.
- L'ordre est imposé par la politique de compatibilité : control plane, puis kubelets.
- Le `PodDisruptionBudget` dicte le rythme du drain, et l'application ne perd aucune requête.
- Avant chaque drain, le script attend que les baux du controller manager et du scheduler avancent. Une API qui répond ne suffit pas.
- Le script est rejouable : une annotation marque les nœuds qu'il a mis en cordon. Un cordon posé par quelqu'un d'autre est respecté.

## Pour aller plus loin

- Interrompez `run` avec Ctrl-C pendant la mise à niveau d'un worker, puis lancez `upgrade.sh v1.37.4`. Que fait-il des nœuds déjà traités ?
- Mettez le PDB à `maxUnavailable: 0` et relancez `upgrade.sh` : à quelle étape s'arrête-t-il, et pourquoi est-ce une bonne chose ?
- Remplacez la fonction `sur()` par `ssh` : que manque-t-il pour utiliser ce script sur de vraies machines ?
