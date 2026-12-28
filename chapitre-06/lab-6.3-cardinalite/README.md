# La cardinalité : la panne numéro un de Prometheus

**Objectif.** Faire exploser le nombre de séries avec un seul label, trouver le coupable, comparer deux protections, puis mesurer le poids d'un échantillon sur le disque.

**Durée** : 35 min. **Cluster** : `observ`.

    ./lab.sh up 6.3
    PAUSE=1 ./lab.sh run 6.3
    ./lab.sh check 6.3
    ./lab.sh clean 6.3

## À observer

- Prometheus paie par série, pas par requête. Un identifiant de client en label crée une série par client.
- Un redémarrage double le compte : le nom du pod change, les anciennes séries restent en mémoire jusqu'à la prochaine compaction.
- `sample_limit` protège le serveur et sacrifie la cible entière. Le tri garde le reste.
- Le tri a lieu après la collecte. Le réseau et l'analyse sont déjà payés : corrigez l'application.

## Pour aller plus loin

- Remplacez `client` par une catégorie de client à trois valeurs. Combien de séries ?
- Écrivez une alerte sur `scrape_samples_post_metric_relabeling` à 80 % de la limite.
