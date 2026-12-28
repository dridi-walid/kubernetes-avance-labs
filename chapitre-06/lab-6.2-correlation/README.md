# De la courbe à la ligne de journal

**Objectif.** Monter Prometheus, Loki, Alloy et Grafana, puis suivre une requête lente : du 99e centile à l'exemplaire, de l'exemplaire à la ligne de journal.

**Durée** : 45 min. **Cluster** : `observ`. Premier lancement : environ 1 Gio d'images.

    ./lab.sh up 6.2
    PAUSE=1 ./lab.sh run 6.2
    ./lab.sh check 6.2

Le tableau de bord s'ouvre dans votre navigateur :

    eval "$(./lab.sh env 6.2)"
    kubectl -n lab-62 port-forward service/grafana 3000

Puis `http://localhost:3000/d/boutique`. Pour finir : `./lab.sh clean 6.2`.

## À observer

- La médiane ne montre rien quand trois requêtes sur cent sont lentes. Le 99e centile, si.
- Un exemplaire relie un point de courbe à une requête précise. Sans lui, il faut chercher à la main.
- Les mêmes noms de labels dans Prometheus et dans Loki : c'est toute la corrélation.
- `trace_id` va dans les métadonnées structurées, jamais dans les labels.

## Pour aller plus loin

- Mettez `trace_id` en label dans `config.alloy`. Combien de flux après une minute ? Que dit Loki ?
- Ajoutez Tempo et un vrai traçage OpenTelemetry : l'exemplaire ouvrira alors la trace complète.
