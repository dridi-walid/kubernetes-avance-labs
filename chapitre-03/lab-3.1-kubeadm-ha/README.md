# kubeadm à la main : trois control planes, un worker, une panne

**Objectif.** Installer un cluster hautement disponible sans l'aide de `kind create cluster`. Le lab démarre de simples machines (des conteneurs `kindest/node` avec systemd, containerd et kubeadm) et vous exécutez chaque commande vous-même.

**Durée** : 60 min. **Cluster** : `ha` (5 conteneurs, prévoir 4 Gio de mémoire libre).

    ./lab.sh up 3.1       # démarre des machines nues et un load balancer
    PAUSE=1 ./lab.sh run 3.1
    ./lab.sh check 3.1
    ./lab.sh down 3.1

## À observer

- `kubeadm init` est une suite de phases, chacune rejouable.
- CoreDNS reste `Pending` jusqu'à l'arrivée du worker : un patch kubeadm lui interdit le control plane.
- Le load balancer interroge `/readyz` : il ne teste pas un port ouvert, il teste un API server prêt.
- La perte d'un control plane sur trois laisse le cluster en lecture **et** en écriture.
- Le quorum etcd est de 2 sur 3 : une seconde panne arrêterait les écritures.

## Pour aller plus loin

- Arrêtez deux control planes : que répond `kubectl get nodes` ? Et une création de ConfigMap ?
- Remplacez définitivement `cp1` : `etcdctl member remove`, puis `kubeadm join --control-plane` sur une machine neuve.
