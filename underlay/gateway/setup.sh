#!/bin/bash
# Turns the EVE-NG VM of Site A or B into the site's WireGuard gateway. Run as root. It starts nothing.
# Usage: bash setup.sh SITE HUB_PUBLIC_KEY HUB_ADDRESS[:PORT] [CARD]
#   SITE   a or b
#   CARD   the EVE card on VyOS's outside network, pnet1 by default
set -euo pipefail
cd "$(dirname "$0")"
stop() { echo "ERROR: $*" >&2; exit 1; }

[ $# -ge 3 ] || { sed -n 2,5p "$0"; exit 1; }
[ "$(id -u)" = 0 ] || stop "run it as root"
case "$1" in a) n=1 ;; b) n=2 ;; *) stop "SITE is a or b. Site C uses the hub itself" ;; esac
hub_key=$2 hub=$3 card=${4:-pnet1}
[[ $hub_key =~ ^[A-Za-z0-9+/]{43}=$ ]] || stop "'$hub_key' is not a WireGuard public key"
[[ $hub =~ ^[0-9]+(\.[0-9]+){3}(:[0-9]+)?$ ]] || stop "'$hub' is not an IPv4 address"
[[ $hub == *:* ]] || hub=$hub:51820
[ -d "/sys/class/net/$card" ] || stop "no card named $card. See: ip -br link"
[ -d /sys/class/net/wg0 ] && stop "wg0 is running. First: wg-quick down wg0"
command -v nft >/dev/null || stop "nft is missing: apt install nftables"
modprobe wireguard 2>/dev/null || [ -d /sys/module/wireguard ] || stop "this kernel has no WireGuard"
# Never "apt upgrade" on EVE-NG: it has its own kernel and packages
command -v wg-quick >/dev/null || { apt-get update; apt-get install -y wireguard-tools; }

umask 077
mkdir -p /etc/wireguard
[ -s /etc/wireguard/wg0.key ] || wg genkey > /etc/wireguard/wg0.key
own_key=$(wg pubkey < /etc/wireguard/wg0.key)
[ "$own_key" != "$hub_key" ] || stop "this is your own public key. Shino sends you the hub's"

sed "s/VYOS_ADDRESS/172.16.$n.2/; s/LAB_CARD/$card/" ztc-gateway.nft > /etc/wireguard/ztc-gateway.nft
sed "s/SITE_NUMBER/$n/g; s/LAB_CARD/$card/; s|HUB_PUBLIC_KEY|$hub_key|; s/HUB_ADDRESS:PORT/$hub/" wg0.conf.example > /etc/wireguard/wg0.conf
nft -c -f /etc/wireguard/ztc-gateway.nft || stop "the firewall file has an error"

echo
echo "Ready, not started. Send Shino this PUBLIC key:  $own_key"
echo "When Shino has added it:  systemctl enable --now wg-quick@wg0"
