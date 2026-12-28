# Écrire un plug-in réseau en bash

**Objectif.** Démarrer un cluster sans réseau, écrire le plug-in CNI qui lui manque, puis ajouter à la main ce que fait l'agent d'un vrai produit : routes entre nœuds et sortie du cluster.

**Durée** : 45 min. **Cluster** : `cni` (3 nœuds, sans réseau de pods).

    ./lab.sh up 5.1
    PAUSE=1 ./lab.sh run 5.1
    ./lab.sh check 5.1
    ./lab.sh down 5.1

## À observer

- Un plug-in CNI est un programme ordinaire : des variables en entrée, du JSON en sortie. Il ne tourne pas en permanence.
- Les nœuds passent `Ready` dès que le fichier de configuration existe. `Ready` ne prouve pas que deux nœuds peuvent se parler.
- L'interface du pod porte une adresse en `/32`. Tout passe par la table de routage du nœud, aucun pont.
- L'API accepte une NetworkPolicy que personne n'applique. Aucun message ne le signale.

## Pour aller plus loin

- Faites tomber un nœud, puis recréez-le avec un autre `podCIDR`. Qui met les routes à jour ? Écrivez cet agent.
- Remplissez un sous-réseau `/28` et lisez l'erreur renvoyée par le plug-in dans les événements du pod.
