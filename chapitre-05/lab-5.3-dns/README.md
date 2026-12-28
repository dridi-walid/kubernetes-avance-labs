# Compter les questions DNS

**Objectif.** Placer un serveur DNS qui journalise tout, mesurer le coût réel d'une résolution, puis utiliser les noms que Kubernetes donne aux membres d'un StatefulSet.

**Durée** : 30 min. **Cluster** : `base`.

    ./lab.sh up 5.3
    PAUSE=1 ./lab.sh run 5.3
    ./lab.sh check 5.3
    ./lab.sh clean 5.3

## À observer

- Avec `ndots:5`, un nom externe est d'abord essayé dans chaque domaine de recherche, en IPv4 et en IPv6. Six questions sur huit ne servent à rien.
- Un point final, ou `ndots:2`, ramène le compte à deux.
- Un Service `clusterIP: None` rend les adresses des pods. Le client choisit, et garde son choix aussi longtemps qu'il veut.
- `publishNotReadyAddresses` sert aux membres qui doivent se trouver avant d'être prêts.

## Pour aller plus loin

- Refaites l'étape 2 avec une image basée sur glibc. Le compte change-t-il ? L'ordre des questions ?
- Avec `ndots:2`, résolvez `base.lab-53.svc`. Combien de questions, et pourquoi ?
