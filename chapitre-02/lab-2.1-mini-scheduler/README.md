# Piloter l'API : écrire un scheduler en 30 lignes de bash

**Objectif.** Comprendre que le scheduler n'a rien de magique : c'est un client de l'API qui lit des pods sans `nodeName` et crée des objets `Binding`. Vous allez en écrire un avec `curl`.

**Durée** : 35 min. **Cluster** : `base`.

    ./lab.sh up 2.1
    PAUSE=1 ./lab.sh run 2.1
    ./lab.sh check 2.1

## À observer

- Les pods restent `Pending` sans aucun événement : personne ne s'occupe de `schedulerName: bash-scheduler`.
- Un jeton de ServiceAccount et quatre droits RBAC suffisent pour planifier des pods.
- Un `Binding` est une création (`POST`) sur la sous-ressource `pods/binding`, pas une modification du pod.

## Pour aller plus loin

- Le script ignore les taints et les ressources. Quel nœud choisit-il si vous ajoutez un taint sur `worker` ?
- Remplacez la lecture périodique par un `watch` (indice : `?watch=1&resourceVersion=...`).
