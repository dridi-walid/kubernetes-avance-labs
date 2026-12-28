# Ajouter une API sans CRD : l'agrégation

**Objectif.** Écrire un serveur d'API qui calcule ses réponses, le brancher derrière l'API server, déléguer l'authentification et les droits, puis mesurer l'effet de sa panne sur tout le cluster.

**Durée** : 40 min. **Cluster** : `base`. **Outil en plus** : `openssl`.

    ./lab.sh up 7.4
    PAUSE=1 ./lab.sh run 7.4
    ./lab.sh check 7.4
    ./lab.sh clean 7.4

## À observer

- metrics-server fonctionne exactement ainsi : une API sans stockage, lue par `kubectl top`.
- L'identité arrive dans des en-têtes. Ils ne valent rien sans le certificat du front proxy.
- Un serveur agrégé en panne bloque la suppression de tous les namespaces : Kubernetes ne sait plus s'il reste des objets à effacer.

## Pour aller plus loin

- Retirez la vérification du certificat dans `serveur.py`, puis refaites l'étape 4. Que lit un simple pod ?
- Passez à deux replicas répartis sur deux nœuds, puis refaites l'étape 5 en supprimant un seul pod.
