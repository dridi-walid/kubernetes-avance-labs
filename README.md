# Kubernetes avancé : les labs

Douze labs scriptés sur [kind](https://kind.sigs.k8s.io), pour l'ebook *Kubernetes avancé, partie 1 : rappels, architecture, installation*. Chaque lab a un script qui le déroule et un script qui vérifie le résultat.

## Démarrer

    ./lab.sh doctor             # vérifie docker, kind, kubectl, jq, curl
    ./lab.sh up 1.1             # crée le cluster
    PAUSE=1 ./lab.sh run 1.1    # déroule le lab, une étape à la fois
    ./lab.sh check 1.1          # vérifie
    ./lab.sh clean 1.1          # supprime les objets du lab, garde le cluster
    ./lab.sh down 1.1           # supprime le cluster

Prérequis : macOS ou Linux, bash 3.2 ou plus récent, Docker avec 6 Gio de mémoire (3 libres, 4 pour le lab 3.1), kind, kubectl, jq, curl.

## Les labs

| Lab | Sujet | Cluster | Durée |
|---|---|---|---|
| [1.1](chapitre-01/lab-1.1-api/) | Verrou optimiste, Server-Side Apply, watch | `base` | 25 min |
| [1.2](chapitre-01/lab-1.2-rollout/) | Un rollout sans perdre une requête | `base` | 30 min |
| [1.3](chapitre-01/lab-1.3-statefulset/) | StatefulSet : identité, canari, volumes | `base` | 25 min |
| [1.4](chapitre-01/lab-1.4-batch/) | Job indexé, CronJob, DaemonSet | `base` | 25 min |
| [2.1](chapitre-02/lab-2.1-mini-scheduler/) | Écrire un scheduler en bash, par l'API | `base` | 35 min |
| [2.2](chapitre-02/lab-2.2-placement/) | Affinités, taints, répartition par zone | `base` | 35 min |
| [2.3](chapitre-02/lab-2.3-apf-audit/) | Saturer l'API, la protéger, lire l'audit | `base` | 30 min |
| [2.4](chapitre-02/lab-2.4-binpacking/) | Un second scheduler qui remplit les nœuds | `base` | 25 min |
| [3.1](chapitre-03/lab-3.1-kubeadm-ha/) | Trois control planes avec kubeadm, et une panne | `ha` | 60 min |
| [3.2](chapitre-03/lab-3.2-etcd/) | Perdre etcd, puis le restaurer | `etcd` | 35 min |
| [3.3](chapitre-03/lab-3.3-upgrade/) | Passer de 1.36 à 1.37 sous charge | `upgrade` | 45 min |
| [3.4](chapitre-03/lab-3.4-durci/) | Attaquer un cluster durci | `durci` | 40 min |

Les labs 1.x et 2.x partagent le cluster `base`. Un cluster à la fois suffit : supprimez-le avant de commencer le chapitre 3.

## Un environnement par personne

Chaque cluster porte le nom de l'apprenant. Plusieurs personnes peuvent partager une machine :

    LEARNER=alice ./lab.sh up 1.1      # crée kav-alice-base
    LEARNER=bruno ./lab.sh up 1.1      # crée kav-bruno-base

Sans `LEARNER`, c'est votre nom d'utilisateur qui sert.

**Votre configuration n'est jamais modifiée.** Les scripts n'écrivent pas dans `~/.kube/config`. Chaque cluster a son fichier dans `.state/`. Pour explorer à la main :

    eval "$(./lab.sh env 1.1)" && kubectl get nodes

## Les configurations de production

Le dossier [`production/`](production/) contient les fichiers complets commentés dans le livre : kubeadm, API server, etcd, politiques. Ils ne s'installent pas sur kind tels quels : ils supposent un load balancer, un KMS et un fournisseur OIDC. `./production/valider.sh` les soumet aux vrais binaires de Kubernetes pour vérifier que chaque champ et chaque option existent.

## Dépannage

| Symptôme | Cause probable |
|---|---|
| Un nœud reste `NotReady`, des pods redémarrent | Mémoire Docker insuffisante : supprimez les autres clusters |
| `too many open files` sous Linux | `sudo sysctl fs.inotify.max_user_instances=512 fs.inotify.max_user_watches=524288` |
| Un `check` échoue juste après un `run` | Machine lente : relancez `check`, puis `run`, qui est rejouable |

Versions testées : voir [versions.env](versions.env). Licence : [MIT](LICENSE).
