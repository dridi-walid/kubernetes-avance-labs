# Suivre une connexion à travers un Service

**Objectif.** Lire les règles nftables écrites par kube-proxy, mesurer la répartition, garder le trafic dans une zone, et distinguer un refus d'un silence.

**Durée** : 35 min. **Cluster** : `base` (3 workers dans 3 zones, kube-proxy en mode nftables).

    ./lab.sh up 5.2
    PAUSE=1 ./lab.sh run 5.2
    ./lab.sh check 5.2
    ./lab.sh clean 5.2

## À observer

- Une adresse de Service n'existe sur aucune interface. C'est une entrée dans une table du noyau, sur chaque nœud.
- Le tirage a lieu une fois par connexion. Une connexion HTTP/2 qui dure ne sera jamais rééquilibrée.
- `PreferSameZone` donne tout le trafic au pod de la zone, même s'il est seul face à cent clients.
- Un Service sans pod refuse tout de suite. Une adresse jamais attribuée laisse le client attendre.

## Pour aller plus loin

- Avec `PreferSameZone`, passez à 5 clients en zone a et 1 en zone b. Quel pod souffre ? L'autoscaler le voit-il ?
- Remettez `externalTrafficPolicy: Local` et visez un nœud sans pod `web`. Que reçoit l'appelant ?
