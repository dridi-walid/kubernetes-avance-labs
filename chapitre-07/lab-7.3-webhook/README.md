# Un webhook, sa panne et la sortie de panne

**Objectif.** Brancher un webhook de validation en HTTPS, contourner un contrôle incomplet, mesurer ce que sa lenteur coûte à l'API, provoquer le blocage classique où il empêche son propre redémarrage, puis écrire une configuration qui s'en relève.

**Durée** : 40 min. **Cluster** : `base`. **Outil en plus** : `openssl`.

    ./lab.sh up 7.3
    PAUSE=1 ./lab.sh run 7.3
    ./lab.sh check 7.3
    ./lab.sh clean 7.3

## À observer

- L'image d'un pod se change après sa création. Un webhook qui n'écoute que `CREATE` laisse entrer l'image interdite par un `UPDATE`.
- Le temps de réponse du webhook s'ajoute à chaque création de pod.
- `Fail` protège la règle et arrête les créations. `Ignore` protège les créations et abandonne la règle. Il n'y a pas de troisième choix, seulement un webhook plus disponible.
- Un webhook qui surveille son propre namespace ne peut pas redémarrer.
- Supprimer la configuration du webhook débloque tout : aucun webhook n'est appelé sur ces objets-là.

## Pour aller plus loin

- Passez à deux replicas avec un PodDisruptionBudget, puis drainez un nœud. Un refus apparaît-il ?
- Le certificat expire dans 30 jours. Que se passera-t-il ? Remplacez `openssl` par cert-manager.
