#!/bin/bash
# Protections of Site B's switch while it is a Linux bridge: port security, no VLAN tags from PCs,
# no fake DHCP server. Run on the EVE-NG VM, after sw-b-bridge.sh.
# Usage: bash sw-b-security.sh on | status | off
set -euo pipefail
br=vnet0_2
# The ports of the PCs. The router's port, vunl0_1_1, is trusted.
PORTS="vunl0_2_0 vunl0_3_0 vunl0_4_0 eth2 eth3 eth4"
seen() { bridge fdb show br $br dev "$1" | awk '/ master / && !/permanent/ {print $1}' | sort -u; }
present() { [ -e "/sys/class/net/$br/brif/$1" ]; }

case "${1:-}" in
on)
  [ -d /sys/class/net/$br ] || { echo "ERROR: $br not found. Start the lab, then run sw-b-bridge.sh"; exit 1; }
  nft delete table bridge sw_b_security 2>/dev/null || true
  ip link set $br type bridge fdb_flush      # forget the cards seen before
  echo "Make every PC ping its router now (30 seconds at most)..."
  for _ in $(seq 30); do
    missing=0
    for p in $PORTS; do if present "$p" && [ -z "$(seen "$p")" ]; then missing=1; fi; done
    [ $missing = 0 ] && break; sleep 1
  done
  ports=() cards=()
  for p in $PORTS; do
    present "$p" || continue
    ports+=("\"$p\"")      # a port without a known PC stays closed
    mac=$(seen "$p")
    case $(grep -c . <<< "$mac" || true) in
      0) echo "$p: no PC seen, port closed. Start the PC, then run this again" ;;
      1) echo "$p: $mac"; cards+=("\"$p\" . $mac") ;;
      *) echo "ERROR: several cards on $p:" $mac; exit 1 ;;
    esac
  done
  [ ${#cards[@]} -gt 0 ] || { echo "ERROR: no PC seen, nothing changed"; exit 1; }
  list() { local IFS=,; echo "$*"; }
  nft -f - <<NFT
table bridge sw_b_security {
  set users     { type ifname; elements = { $(list "${ports[@]}") } }
  set cards     { type ifname . ether_addr; elements = { $(list "${cards[@]}") } }
  chain from_users {
    type filter hook prerouting priority -300; policy accept;
    iifname != @users accept
    iifname . ether saddr != @cards counter drop comment "port security: unknown card"
    ether type { 8021q, 8021ad } counter drop comment "VLAN hardening: a PC sends no tag"
    udp sport 67 counter drop comment "DHCP snooping: a PC is not a DHCP server"
  }
}
NFT
  echo "ON. Lost when the lab or the VM restarts, like sw-b-bridge.sh" ;;
status) nft list table bridge sw_b_security 2>/dev/null || echo "OFF" ;;
off) nft delete table bridge sw_b_security 2>/dev/null || true; echo "OFF" ;;
*) sed -n 2,4p "$0"; exit 1 ;;
esac
