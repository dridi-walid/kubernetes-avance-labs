# D'un objectif à une alerte

**Objectif.** Partir d'une promesse (99,9 % de requêtes réussies) et construire la chaîne complète : mesure, règles, alerte, notification. Puis la mettre à l'épreuve avec une fuite, une panne et une disparition.

**Durée** : 45 min. **Cluster** : `observ` (1 worker). Le temps est compressé : une seconde du lab vaut une minute en production.

    ./lab.sh up 6.1
    PAUSE=1 ./lab.sh run 6.1
    ./lab.sh check 6.1
    ./lab.sh clean 6.1

## À observer

- La même mesure donne un ticket ou une page, selon la vitesse à laquelle le budget brûle.
- La fenêtre longue évite les fausses alertes. La fenêtre courte éteint l'alerte dès la réparation.
- Une application arrêtée ne produit aucune erreur. Il faut une alerte sur l'absence de mesure.
- `Veilleur` est toujours active. C'est son silence qui doit inquiéter, vu de l'extérieur.

## Pour aller plus loin

- Ajoutez un objectif de latence : 99 % des paiements en moins de 250 ms. Quelle borne de l'histogramme faut-il ?
- Coupez Alertmanager. Qui s'en aperçoit ? Ajoutez une alerte sur `prometheus_notifications_alertmanagers_discovered`.
