# Perdre etcd et le retrouver : sauvegarde et restauration

**Objectif.** Sauvegarder etcd, provoquer une suppression catastrophique, restaurer, et vérifier que les contrôleurs ne travaillent pas sur un cache périmé.

**Durée** : 35 min. **Cluster** : `etcd` (1 nœud).

    ./lab.sh up 3.2
    PAUSE=1 ./lab.sh run 3.2
    ./lab.sh check 3.2
    ./lab.sh down 3.2

## À observer

- La restauration ramène l'état exact du snapshot : ce qui a été créé après n'existe plus.
- `--bump-revision` et `--mark-compacted` font avancer le compteur de révisions : les `watch` ouverts avant la restauration sont invalidés au lieu de rester silencieusement faux.
- Un snapshot non restauré au moins une fois n'est pas une sauvegarde.

## Pour aller plus loin

- Chronométrez la procédure : c'est votre RTO. À quelle fréquence sauvegarder pour tenir votre RPO ?
- Sur trois membres, que faut-il changer dans la commande `etcdutl snapshot restore` ?
