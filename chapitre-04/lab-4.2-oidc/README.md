# Brancher un fournisseur d'identité, sans redémarrer l'API

**Objectif.** Monter un émetteur OIDC minimal, le déclarer dans `AuthenticationConfiguration`, écrire le plugin de connexion de `kubectl`, puis vérifier que chaque mauvais jeton est refusé.

**Durée** : 40 min. **Cluster** : `acces`. **Outils** : `openssl`, et `kubectl` 1.35 ou plus récent pour l'étape 6.

    ./lab.sh up 4.2
    PAUSE=1 ./lab.sh run 4.2
    ./lab.sh check 4.2

## À observer

- Un fournisseur OIDC, vu par l'API server, se résume à deux documents : la découverte et les clés publiques. L'API server ne lui envoie jamais vos jetons.
- Le kubeconfig de Bruno ne contient aucun secret. Le plugin en produit un, valable dix minutes, à chaque appel.
- L'annuaire change, les droits changent au jeton suivant. Aucun RoleBinding n'a bougé.
- Le nom et les groupes portent le préfixe `oidc:`. Un groupe `system:masters` venu de l'annuaire deviendrait `oidc:system:masters`, sans pouvoir.

## Pour aller plus loin

- Ajoutez un second émetteur pour votre CI, avec une autre audience et un préfixe `ci:`.
- Changez la clé de signature sans toucher au cluster : publiez `cle1` et `cle2`, puis retirez `cle1`.
