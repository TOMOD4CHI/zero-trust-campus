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
if ! command -v dnsmasq >/dev/null || ! command -v dig >/dev/null; then
  apt-get update -q >/dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q dnsmasq-base bind9-dnsutils >/dev/null
fi
# Un service a part : celui du paquet dnsmasq ecouterait partout et changerait le DNS de zt-core
if systemctl cat dnsmasq >/dev/null 2>&1; then
  systemctl disable -q --now dnsmasq 2>/dev/null || true
  systemctl mask -q dnsmasq; systemctl reset-failed dnsmasq 2>/dev/null || true
fi
rm -f /etc/dnsmasq.d/campus.conf
install -m 644 campus.conf /etc/campus-dns.conf
dnsmasq --test -C /etc/campus-dns.conf
cat > /etc/systemd/system/campus-dns.service <<UNIT
[Unit]
Description=DNS du campus
Wants=network-online.target
After=network-online.target
[Service]
ExecStart=$(command -v dnsmasq) --keep-in-foreground --conf-file=/etc/campus-dns.conf --pid-file= --user=nobody
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
probleme() {
  echo "ERREUR : le DNS ne marche pas. Envoyez une photo de ces lignes :"
  journalctl -u campus-dns -n 8 --no-pager -o cat; echo "--- port 53"; ss -lnptu | grep ':53 ' || true; exit 1
}
systemctl daemon-reload
systemctl enable -q campus-dns
systemctl restart campus-dns || probleme

echo "3/3 Verification"
demande() { dig +short +time=2 +tries=1 @$IP_DNS "$1" A 2>/dev/null | grep -v "^;" | tail -n 1 || true; }
sleep 2; r=0
while IFS=, read -r nom ip; do
  nom=${nom#host-record=}; vu=$(demande "$nom")
  if [ "$vu" = "$ip" ]; then echo "OK     $nom -> $ip"; else echo "ECHEC  $nom -> ${vu:-pas de reponse}"; r=1; fi
done < <(grep '^host-record=' campus.conf)
[ -z "$(demande example.com)" ] && echo "OK     example.com refuse : le DNS sert seulement le campus" || { echo "ECHEC  example.com a une reponse"; r=1; }
[ $r = 0 ] && echo "PRET : DNS du campus sur $IP_DNS" || probleme
