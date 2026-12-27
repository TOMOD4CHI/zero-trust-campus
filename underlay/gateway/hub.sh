#!/bin/bash
# Changes where this gateway (the EVE-NG VM of Site A or B) calls the hub. Run as root. VyOS and IPsec don't change.
# Usage: bash hub.sh lan ADDRESS     same room: the Wi-Fi or cable address of Shino's laptop
#        bash hub.sh home ADDRESS    separate homes: the hub's public IP
#        bash hub.sh status
# ADDRESS may end with :PORT, 51820 by default. A public IP is never printed, so the output can go in a screenshot.
set -euo pipefail
conf=/etc/wireguard/wg0.conf
hub=10.200.0.3
stop() { echo "ERROR: $*" >&2; exit 1; }
private() { [[ $1 =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.) ]]; }
shown() { private "$1" && echo "lan, $1" || echo "home, public address hidden"; }
running() { [ -d /sys/class/net/wg0 ]; }
written() { sed -n 's/^Endpoint *= *//p' $conf; }
live() { wg show wg0 endpoints | cut -f2; }
answers() { for _ in 1 2 3 4; do ping -c1 -W2 $hub >/dev/null 2>&1 && return; done; return 1; }

mode=${1:-}
case "$mode:$#" in lan:2|home:2|status:1) ;; *) sed -n 2,6p "$0"; exit 1 ;; esac
[ "$(id -u)" = 0 ] || stop "run it as root"
[ -f $conf ] || stop "$conf is missing. Run setup.sh first"
[ "$(written | wc -l)" = 1 ] || stop "$conf must have exactly one Endpoint line"

if [ "$mode" = status ]; then
  echo "In wg0.conf:   $(shown "$(written)")"
  running || { echo "Tunnel:        stopped. Start it: systemctl start wg-quick@wg0"; exit 1; }
  echo "In the tunnel: $(shown "$(live)")"
  [ "$(live)" = "$(written)" ] || echo "They differ: run hub.sh again with the right address"
  if answers; then echo "Hub $hub:  answers"; else echo "Hub $hub:  no answer"; exit 1; fi
  exit
fi

ip=${2%%:*} port=51820
[[ $2 == *:* ]] && port=${2#*:}
[[ $ip =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || stop "'$ip' is not an IPv4 address"
for n in "${BASH_REMATCH[@]:1}"; do [ $((10#$n)) -le 255 ] || stop "'$ip' is not an IPv4 address"; done
[[ $port =~ ^[0-9]{1,5}$ ]] && [ $((10#$port)) -ge 1 ] && [ $((10#$port)) -le 65535 ] || stop "'$port' is not a port"
# WireGuard would send its own packets into the tunnel, or the laptop would mix the room with the campus
[[ $ip =~ ^(172\.16\.|10\.200\.0\.|10\.[123]\.) ]] && stop "$ip belongs to the campus. Use another local network, such as a phone hotspot"
if [ "$mode" = lan ]; then private "$ip" || stop "a local address starts with 192.168, 10 or 172.17 to 172.31"
else private "$ip" && stop "$ip is a local address. From home, use the hub's public IP"; fi

sed -i "s/^Endpoint *=.*/Endpoint = $ip:$port/" $conf
echo "Written in wg0.conf: $(shown "$ip:$port")"
running || { echo "The tunnel is stopped. Start it: systemctl start wg-quick@wg0"; exit; }
wg set wg0 peer "$(wg show wg0 peers)" endpoint "$ip:$port"
# WireGuard goes back to the old address by itself if the hub still sends from there: check the address too
if answers && [ "$(live)" = "$ip:$port" ]; then echo "OK: the hub answers at the new address"; exit; fi
echo "The hub does not answer at this address. Check, in this order:"
echo "  1. The address: on Shino's laptop, 'ip -br addr' (lan) or 'curl -4 -s https://ifconfig.me' (home)"
[ "$mode" = lan ] && echo "  2. The Wi-Fi: many public networks stop PCs from talking to each other. Try a hotspot or a small router" \
                  || echo "  2. UDP port $port is forwarded to the laptop on Shino's home router"
echo "  3. The hub: on the laptop, 'ip -br addr show wg0' must show $hub"
exit 1
