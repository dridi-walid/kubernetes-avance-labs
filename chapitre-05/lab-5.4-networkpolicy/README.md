# Fermer une application, flux par flux

**Objectif.** Interdire tout le trafic d'un namespace, rouvrir seulement les flux utiles, et mesurer le résultat après chaque règle avec une matrice de connectivité.

**Durée** : 35 min. **Cluster** : `base` (kindnet applique les NetworkPolicy).

    ./lab.sh up 5.4
    PAUSE=1 ./lab.sh run 5.4
    ./lab.sh check 5.4
    ./lab.sh clean 5.4

## À observer

- Interdire la sortie coupe aussi le DNS. L'erreur vue par l'application parle de nom introuvable, pas de réseau.
- Un flux demande deux accords : la sortie côté client, l'entrée côté serveur.
- Un tiret de trop change un ET en OU, et ouvre l'API à tout un namespace.
- Une connexion ouverte avant la politique peut survivre. La spécification laisse ce choix au plug-in.

## Pour aller plus loin

- Fermez aussi `lab-54-autre`. Quelles règles de sortie faut-il à `collecte` ?
- Lancez un pod avec `hostNetwork: true` et l'image du lab. Peut-il joindre `base` ? Sur le même nœud ? Depuis un autre ?
