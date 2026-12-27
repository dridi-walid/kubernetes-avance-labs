# Un control plane durci, et la preuve qu'il l'est

**Objectif.** Démarrer un cluster avec chiffrement des Secrets, audit, accès anonyme restreint et Pod Security par défaut, puis attaquer chaque réglage pour vérifier qu'il tient.

**Durée** : 40 min. **Cluster** : `durci` (2 nœuds).

    ./lab.sh up 3.4
    PAUSE=1 ./lab.sh run 3.4
    ./lab.sh check 3.4
    ./lab.sh down 3.4

## À observer

- Le Secret lu directement dans etcd commence par `k8s:enc:secretbox:v1:cle1:`.
- `/livez` répond sans authentification, `/version` non : les sondes de kubeadm et `kubeadm join` ont besoin de quelques chemins anonymes, et de rien d'autre.
- Un pod privilégié est refusé à l'admission dans tout namespace, sans étiquette à poser.
- Tant que le certificat serveur du kubelet n'est pas approuvé, `kubectl logs` échoue.

## Pour aller plus loin

- Ajoutez une clé `cle2` en première position, redémarrez l'API server et réécrivez les Secrets. Quand peut-on retirer `cle1` ?
- Remplacez `secretbox` par un plugin KMS v2 : où vit la clé, et qui peut la révoquer ?
