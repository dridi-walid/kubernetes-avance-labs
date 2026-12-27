# Rollout sans perte : mesurer, pas supposer

**Objectif.** Déployer deux versions du même service, l'une naïve, l'autre prête pour la production, provoquer un rollout sous charge et compter les erreurs.

**Durée** : 30 min. **Cluster** : `base`.

    ./lab.sh up 1.2
    ./lab.sh run 1.2
    ./lab.sh check 1.2

## À observer

- Le Deployment naïf est déclaré `available` alors que ses pods ne répondent pas encore : sans `readinessProbe`, un conteneur démarré est un conteneur prêt.
- La version de production ne perd aucune requête : `readinessProbe`, `maxUnavailable: 0` et `preStop.sleep` couvrent chacun une fenêtre différente.

## Pour aller plus loin

- Retirez le `preStop` de `prod.yaml` et relancez : combien d'erreurs ? Relancez trois fois, la mesure varie.
- Mettez `terminationGracePeriodSeconds: 3` avec un `preStop.sleep` de 5 s. Que se passe-t-il ?
