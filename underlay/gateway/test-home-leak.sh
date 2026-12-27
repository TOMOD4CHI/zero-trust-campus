#!/usr/bin/env bash
# Can the campus reach the home network? On the EVE-NG VM of Site A or B, as root:  bash test-home-leak.sh HOME_ROUTER
# Expected: the pings of VyOS arrive here, and none leaves towards the home network.
set -euo pipefail
BOX=${1:-}
[ "$(id -u)" = 0 ] || { echo "Connectez-vous avec root"; exit 1; }
command -v tcpdump >/dev/null || { echo "ARRET : il manque tcpdump (apt-get install --no-install-recommends tcpdump)"; exit 1; }
[[ $BOX =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "Usage : bash $0 ADRESSE_DE_LA_BOX   (dans Windows : ipconfig, ligne Passerelle par defaut)"; exit 1; }
read -r LAB GW < <(ip -o -4 addr | awk '$4 ~ /^172\.16\.[12]\.1\//{sub("/.*","",$4); print $2, $4; exit}') || true
[ -n "${GW:-}" ] || { echo "ARRET : la passerelle n'est pas demarree (systemctl start wg-quick@wg0)"; exit 1; }
VYOS=${GW%.1}.2
SORTIE=$(ip route get "$BOX" | sed -n 's/.* dev \([^ ]*\).*/\1/p')
[ "$SORTIE" != "$LAB" ] && [ "$SORTIE" != wg0 ] || { echo "ARRET : $BOX n'est pas du cote de la maison"; exit 1; }
jetes() { nft list chain inet ztc_gateway forward | awk '/iifname/ && /counter packets/{for(i=1;i<=NF;i++) if($i=="packets"){print $(i+1); exit}}'; }
AVANT=$(jetes); [ -n "$AVANT" ] || { echo "ARRET : le pare-feu de la passerelle n'est pas charge"; exit 1; }
# Without this, 0 packet would prove nothing
ping -c 2 -W 2 "$BOX" >/dev/null || { echo "ARRET : cette machine ne joint pas la box $BOX. Verifiez l'adresse."; exit 1; }
T=$(mktemp -d); trap 'kill $P1 $P2 2>/dev/null || true; rm -r "$T"' EXIT
tcpdump -lnni "$LAB" "icmp and src $VYOS and dst $BOX" >"$T/entre" 2>/dev/null & P1=$!
tcpdump -lnni "$SORTIE" "icmp[0] = 8 and dst $BOX" >"$T/sort" 2>/dev/null & P2=$!
sleep 1
echo "Dans la fenetre VMware de VyOS, tapez ces 3 lignes :"
echo "   sudo ip route add $BOX via $GW"
echo "   ping $BOX count 5"
echo "   sudo ip route del $BOX"
for i in $(seq 180); do [ "$(wc -l <"$T/entre")" -ge 5 ] && break; sleep 1; done
sleep 3
E=$(wc -l <"$T/entre"); S=$(wc -l <"$T/sort"); APRES=$(jetes)
echo; echo "pings de VyOS arrives sur la passerelle : $E"; echo "paquets jetes par le pare-feu          : $((APRES - AVANT))"; echo "pings sortis vers la maison            : $S"
if [ "$E" = 0 ]; then echo "TEST NON FAIT : aucun ping de VyOS. Recommencez."; exit 1; fi
if [ "$S" = 0 ] && [ $((APRES - AVANT)) -ge "$E" ]; then echo "TOUT EST BON : le reseau de la maison est ferme"; else echo "ECHEC : arretez la passerelle (systemctl stop wg-quick@wg0)"; exit 1; fi
