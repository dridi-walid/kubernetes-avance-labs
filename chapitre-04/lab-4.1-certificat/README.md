# Un certificat pour Alice, et pourquoi il pose problème

**Objectif.** Donner un accès par certificat à une personne, construire son kubeconfig, retrouver ses actions dans l'audit, puis constater qu'on ne peut pas lui retirer son identité.

**Durée** : 30 min. **Cluster** : `acces` (2 nœuds, partagé par les labs 4.x).

    ./lab.sh up 4.1
    PAUSE=1 ./lab.sh run 4.1
    ./lab.sh check 4.1

## À observer

- Le nom vient du champ `CN`, les groupes du champ `O`. Aucun objet `User` n'existe dans l'API.
- Un certificat pour `system:masters` est refusé à la création de la demande.
- L'audit contient l'empreinte SHA-256 du certificat : on sait quel fichier a servi, pas seulement quel nom.
- Une fois la demande et le RoleBinding supprimés, `kubectl auth whoami` répond toujours `alice`.

## Pour aller plus loin

- Rendez ses droits au groupe `equipe-paiement` pour une autre personne. Que peut faire Alice, partie hier ?
- Demandez un certificat de 60 secondes. Que répond l'API ?
