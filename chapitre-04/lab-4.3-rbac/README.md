# Donner des droits, les déléguer, et trouver les détours

**Objectif.** Observer la durée de vie réelle d'un jeton, tenter une escalade de droits avec RBAC, déléguer proprement, puis lire un Secret sans avoir le droit de le lire.

**Durée** : 40 min. **Cluster** : `acces`.

    ./lab.sh up 4.3
    PAUSE=1 ./lab.sh run 4.3
    ./lab.sh check 4.3
    ./lab.sh clean 4.3

## À observer

- Un jeton nomme son destinataire (`aud`). Celui du coffre ne vaut rien devant l'API server.
- Un jeton lié à un pod est refusé dès que le pod disparaît, même s'il valait encore une heure.
- RBAC interdit de créer un rôle plus fort que soi. Le verbe `bind` ouvre une exception, limitée à un rôle nommé.
- Le droit de créer des pods donne accès à tous les Secrets du namespace. C'est la vraie frontière : le namespace, pas le rôle.

## Pour aller plus loin

- Remplacez `bind` par `escalate` sur les rôles. Que peut faire Dalia maintenant ?
- Écrivez une politique d'admission qui interdit de monter un Secret portant le label `kav.example/sensible`.
