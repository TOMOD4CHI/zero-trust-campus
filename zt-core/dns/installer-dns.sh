#!/usr/bin/env bash
# Installe le DNS du campus sur zt-core.  Usage : sudo bash installer-dns.sh   (peut etre relance)
set -euo pipefail
cd "$(dirname "$0")"
IP_DNS=10.1.60.53
IP_ZTCORE=10.1.60.10
[ "$(id -u)" = 0 ] || { echo "Lancez avec : sudo bash $0"; exit 1; }
I=$(ip -o -4 addr show | awk -v ip="$IP_ZTCORE/" 'index($4,ip)==1{print $2; exit}')
[ -n "$I" ] || { echo "ERREUR : $IP_ZTCORE introuvable. Ce script va sur zt-core."; exit 1; }

echo "1/3 Adresse $IP_DNS"
ip addr replace $IP_DNS/32 dev "$I"
if ! grep -rqs "$IP_DNS/" /etc/netplan; then   # pour la retrouver apres un redemarrage
  ( umask 077; printf 'network:\n  version: 2\n  ethernets:\n    %s:\n      addresses: [%s/32]\n' "$I" "$IP_DNS" > /etc/netplan/99-dns.yaml )
  netplan generate || { rm -f /etc/netplan/99-dns.yaml; echo "ERREUR : netplan refuse l'adresse"; exit 1; }
fi

echo "2/3 Installation de dnsmasq"
# La configuration d'abord : sinon dnsmasq demarre sur toutes les adresses et se bat avec systemd-resolved
install -d /etc/dnsmasq.d
install -m 644 campus.conf /etc/dnsmasq.d/campus.conf
if ! command -v dnsmasq >/dev/null || ! command -v dig >/dev/null || [ ! -f /etc/default/dnsmasq ]; then
  apt-get update -q >/dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q dnsmasq bind9-dnsutils >/dev/null
fi
# zt-core garde son propre DNS (Internet) : dnsmasq sert seulement le campus
grep -q '^DNSMASQ_EXCEPT=' /etc/default/dnsmasq || echo 'DNSMASQ_EXCEPT="lo"' >> /etc/default/dnsmasq
dnsmasq --test 2>&1 | tail -n 1
systemctl enable -q dnsmasq
systemctl restart dnsmasq

echo "3/3 Verification"
sleep 1; r=0
while IFS=, read -r nom ip; do
  nom=${nom#host-record=}; vu=$(dig +short +time=2 +tries=2 @$IP_DNS "$nom" A | tail -n 1)
  if [ "$vu" = "$ip" ]; then echo "OK     $nom -> $ip"; else echo "ECHEC  $nom -> ${vu:-pas de reponse}"; r=1; fi
done < <(grep '^host-record=' campus.conf)
[ -z "$(dig +short +time=2 +tries=1 @$IP_DNS example.com A | grep -v '^;')" ] && echo "OK     example.com refuse : le DNS sert seulement le campus" || { echo "ECHEC  example.com a une reponse"; r=1; }
[ $r = 0 ] && echo "PRET : DNS du campus sur $IP_DNS" || { echo "ERREUR"; journalctl -u dnsmasq -n 10 --no-pager; exit 1; }
