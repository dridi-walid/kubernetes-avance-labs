#!/usr/bin/env bash
# Prépare une machine Debian 13 ou Ubuntu 24.04 pour kubeadm. À intégrer dans une image, pas à lancer à la main.
# usage : sudo ./preparer.sh 1.37.4
set -euo pipefail
. /etc/os-release                         # donne ID et VERSION_CODENAME, mais écrase aussi VERSION
VERSION="${1:?version, ex. 1.37.4}"; MINEURE="${VERSION%.*}"
export DEBIAN_FRONTEND=noninteractive

echo "1/5 noyau : modules et routage"
printf 'overlay\nbr_netfilter\n' >/etc/modules-load.d/k8s.conf
modprobe overlay; modprobe br_netfilter
cat >/etc/sysctl.d/90-k8s.conf <<'EOF'
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
fs.inotify.max_user_instances = 8192
fs.inotify.max_user_watches = 1048576
EOF
sysctl --system >/dev/null

echo "2/5 swap désactivé"
swapoff -a; sed -i '/\sswap\s/s/^/#/' /etc/fstab

echo "3/5 containerd 2.x, cgroups gérés par systemd"
# Debian 13 livre la 1.7, que le kubelet va cesser d'accepter. Le dépôt de Docker donne la même 2.x partout.
apt-get update -qq && apt-get install -y -qq ca-certificates curl gpg >/dev/null
install -d -m 755 /etc/apt/keyrings
curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID $VERSION_CODENAME stable" >/etc/apt/sources.list.d/docker.list
apt-get update -qq && apt-get install -y -qq containerd.io >/dev/null
case "$(containerd --version)" in *" v2."*|*" 2."*) ;; *) echo "containerd 2.x attendu" >&2; exit 1 ;; esac
mkdir -p /etc/containerd && containerd config default >/etc/containerd/config.toml
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
grep -q 'SystemdCgroup = true' /etc/containerd/config.toml || { echo "SystemdCgroup absent : à ajouter à la main" >&2; exit 1; }
systemctl enable --now containerd >/dev/null; systemctl restart containerd

echo "4/5 kubeadm, kubelet, kubectl en version $VERSION, figés"
curl -fsSL "https://pkgs.k8s.io/core:/stable:/v$MINEURE/deb/Release.key" | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes.gpg] https://pkgs.k8s.io/core:/stable:/v$MINEURE/deb/ /" >/etc/apt/sources.list.d/kubernetes.list
apt-get update -qq && apt-get install -y -qq "kubelet=$VERSION-*" "kubeadm=$VERSION-*" "kubectl=$VERSION-*" >/dev/null
apt-mark hold kubelet kubeadm kubectl containerd.io >/dev/null

echo "5/5 aucune mise à jour automatique en place"
systemctl disable --now unattended-upgrades apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
kubeadm config images pull --kubernetes-version "v$VERSION"
