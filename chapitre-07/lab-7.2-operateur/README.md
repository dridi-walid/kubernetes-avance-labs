# Un opérateur complet, de la boucle au relais

**Objectif.** Lire un opérateur de deux cents lignes, sans framework, puis le mettre à l'épreuve : dérive manuelle, perte du leader, suppression sans opérateur. Une variante en Go fait le même travail avec `controller-runtime`.

**Durée** : 60 min. **Cluster** : `base`. **En option** : Go 1.26 ou plus récent, pour la variante.

    ./lab.sh up 7.2
    PAUSE=1 ./lab.sh run 7.2
    ./lab.sh check 7.2
    ./lab.sh clean 7.2

## Les fichiers

- [operateur.py](operateur.py) : observation, file de travail, réconciliation, bail. Rien n'est caché.
- [go/main.go](go/main.go) : le même opérateur. Il ne reste que la règle métier.
- [variante-go.sh](variante-go.sh) : compile la version Go et remplace la version Python sur le cluster.

## À observer

- Sans opérateur, un `Site` n'est qu'une donnée. L'opérateur démarre après lui, et ne manque rien : il commence par lister.
- Une modification manuelle du Deployment est corrigée en moins d'une seconde.
- Deux pods, un seul actif. Quand il part, l'autre prend le bail. Le site servi ne s'arrête pas.
- Un `Site` supprimé sans son opérateur reste en attente : le finaliseur protège le ménage à faire dehors.

## Pour aller plus loin

- La version Python n'observe pas les Services. Supprimez-en un, puis comparez avec la version Go.
- Ajoutez un champ `spec.acces` qui crée une NetworkPolicy.
- Pour un vrai projet, partez de [kubebuilder](https://book.kubebuilder.io) : il génère la CRD, les droits et les tests.
