#!/usr/bin/env bash
# Installs the campus time server on zt-core.  Usage: sudo bash installer-ntp.sh   (can be run again)
set -euo pipefail
cd "$(dirname "$0")"
IP_NTP=10.1.60.123
IP_ZTCORE=10.1.60.10
[ "$(id -u)" = 0 ] || { echo "Run it with: sudo bash $0"; exit 1; }
I=$(ip -o -4 addr show | awk -v ip="$IP_ZTCORE/" 'index($4,ip)==1{print $2; exit}')
[ -n "$I" ] || { echo "ERROR: $IP_ZTCORE not found. This script is for zt-core."; exit 1; }

echo "1/3 Installing chrony"   # replaces systemd-timesyncd, which can only be a client
if ! command -v chronyd >/dev/null; then
  apt-get update -q >/dev/null || { echo "ERROR: no Internet. Run this before removing the NAT card."; exit 1; }
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q chrony >/dev/null
fi

echo "2/3 Address $IP_NTP"
ip addr replace $IP_NTP/32 dev "$I"
if ! grep -rqs "$IP_NTP/" /etc/netplan; then   # to find it again after a restart
  ( umask 077; printf 'network:\n  version: 2\n  ethernets:\n    %s:\n      addresses: [%s/32]\n' "$I" "$IP_NTP" > /etc/netplan/99-ntp.yaml )
  netplan generate || { rm -f /etc/netplan/99-ntp.yaml; echo "ERROR: netplan refuses the address"; exit 1; }
fi

echo "3/3 Starting"
install -m 644 campus.conf /etc/chrony/conf.d/campus.conf
systemctl enable -q chrony
systemctl restart chrony
for _ in $(seq 10); do
  sleep 1
  if grep -q "$IP_NTP:123 " < <(ss -lnu); then
    chronyc tracking | grep -E 'Stratum|System time|Leap'
    echo "READY: campus time on $IP_NTP. This machine says $(date '+%F %T %Z'): compare with your phone."
    exit 0
  fi
done
echo "ERROR: nothing listens on $IP_NTP:123"; journalctl -u chrony -n 8 --no-pager -o cat; exit 1
