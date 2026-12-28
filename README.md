# Kubernetes avancé : les labs

Vingt-sept labs scriptés sur [kind](https://kind.sigs.k8s.io), pour l'ebook *Kubernetes avancé*. Chaque lab a un script qui le déroule et un script qui vérifie le résultat.

## Démarrer

    ./lab.sh doctor             # vérifie docker, kind, kubectl, jq, curl, openssl
    ./lab.sh up 1.1             # crée le cluster
    PAUSE=1 ./lab.sh run 1.1    # déroule le lab, une étape à la fois
    ./lab.sh check 1.1          # vérifie
    ./lab.sh clean 1.1          # supprime les objets du lab, garde le cluster
    ./lab.sh down 1.1           # supprime le cluster

Prérequis : macOS ou Linux, bash 3.2 ou plus récent, Docker avec 6 Gio de mémoire (3 libres, 4 pour le lab 3.1), kind, kubectl, jq, curl, openssl.

En option : Go pour la variante du lab 7.2, helm pour `production/reseau/essayer.sh`.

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
| [4.1](chapitre-04/lab-4.1-certificat/) | Un certificat client, et pourquoi on ne le révoque pas | `acces` | 30 min |
| [4.2](chapitre-04/lab-4.2-oidc/) | Brancher un fournisseur OIDC sans redémarrer l'API | `acces` | 45 min |
| [4.3](chapitre-04/lab-4.3-rbac/) | Jetons, délégation, et les détours de RBAC | `acces` | 40 min |
| [4.4](chapitre-04/lab-4.4-admission/) | PodSecurity, quotas, politiques CEL sur disque | `acces` | 40 min |
| [5.1](chapitre-05/lab-5.1-cni/) | Écrire un plug-in réseau en quarante lignes | `cni` | 50 min |
| [5.2](chapitre-05/lab-5.2-service/) | Suivre un paquet dans nftables, du Service au pod | `base` | 40 min |
| [5.3](chapitre-05/lab-5.3-dns/) | Compter les questions DNS, découvrir une grappe | `base` | 30 min |
| [5.4](chapitre-05/lab-5.4-networkpolicy/) | Fermer un réseau, un flux à la fois | `base` | 40 min |
| [6.1](chapitre-06/lab-6.1-slo/) | Un objectif, un budget d'erreur, deux alertes | `observ` | 45 min |
| [6.2](chapitre-06/lab-6.2-correlation/) | De la courbe à la ligne de journal | `observ` | 45 min |
| [6.3](chapitre-06/lab-6.3-cardinalite/) | La facture d'un label de trop | `observ` | 35 min |
| [7.1](chapitre-07/lab-7.1-crd/) | Une CRD qu'on durcit, puis dont on retire une version | `base` | 45 min |
| [7.2](chapitre-07/lab-7.2-operateur/) | Un opérateur complet, en Python puis en Go | `base` | 60 min |
| [7.3](chapitre-07/lab-7.3-webhook/) | Un webhook, son contournement, sa panne | `base` | 40 min |
| [7.4](chapitre-07/lab-7.4-api-agregee/) | Un second serveur d'API | `base` | 45 min |

Plusieurs labs partagent un cluster : `base` sert aux chapitres 1, 2, 5 et 7. Un cluster à la fois suffit : supprimez le précédent avec `./lab.sh down <lab>` avant de changer.

## Un environnement par personne

Chaque cluster porte le nom de l'apprenant. Plusieurs personnes peuvent partager une machine :

    LEARNER=alice ./lab.sh up 1.1      # crée kav-alice-base
    LEARNER=bruno ./lab.sh up 1.1      # crée kav-bruno-base

Sans `LEARNER`, c'est votre nom d'utilisateur qui sert.

**Votre configuration n'est jamais modifiée.** Les scripts n'écrivent pas dans `~/.kube/config`. Chaque cluster a son fichier dans `.state/`. Pour explorer à la main :

    eval "$(./lab.sh env 1.1)" && kubectl get nodes

## Les configurations de production

Le dossier [`production/`](production/) contient les fichiers complets commentés dans le livre : kubeadm, API server, etcd, droits, politiques, réseau, surveillance, webhook. La plupart ne s'installent pas sur kind tels quels : ils supposent un load balancer, un KMS et un fournisseur OIDC. `./production/valider.sh` les soumet aux vrais binaires de Kubernetes pour vérifier que chaque champ et chaque option existent.

Deux d'entre eux s'essaient sur un cluster jetable :

    bash production/reseau/essayer.sh         # Cilium sans kube-proxy, et une matrice de flux
    bash production/prometheus/essayer.sh     # la paire de Prometheus, et ses sept collectes

Ajoutez `supprimer` à la commande pour retirer le cluster.

## Dépannage

| Symptôme | Cause probable |
|---|---|
| Un nœud reste `NotReady`, des pods redémarrent | Mémoire Docker insuffisante : supprimez les autres clusters |
| `too many open files` sous Linux | `sudo sysctl fs.inotify.max_user_instances=512 fs.inotify.max_user_watches=524288` |
| Un `check` échoue juste après un `run` | Machine lente : relancez `check`, puis `run`, qui est rejouable |

Versions testées : voir [versions.env](versions.env). Licence : [MIT](LICENSE).
