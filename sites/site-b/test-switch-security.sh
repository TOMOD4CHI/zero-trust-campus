#!/bin/bash
# Attacks sw-b before and after sw-b-security.sh, without EVE-NG. Run as root in an empty container or VM,
# never on the real EVE-NG VM: it creates cards with the same names.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
[ ! -e /sys/class/net/vnet0_2 ] && [ ! -e /sys/class/net/eth2 ] || { echo "Run this in an empty container"; exit 1; }
ip link add vnet0_2 type bridge; ip link set vnet0_2 up
in_() { ip netns exec "$@"; }
pc() {   # name, port of the switch, address, router
  ip netns add "$1"; ip link add "$2" type veth peer name c netns "$1"; ip link set "$2" master vnet0_2 up
  ip -n "$1" link set lo up; ip -n "$1" link set c up; ip -n "$1" addr add "$3/24" dev c
}
ip netns add router; ip link add vunl0_1_1 type veth peer name trunk netns router; ip link set vunl0_1_1 master vnet0_2 up
ip -n router link set trunk up
for v in 15 20 40 50 80; do ip -n router link add link trunk name v$v type vlan id $v; ip -n router addr add 10.2.$v.1/24 dev v$v; ip -n router link set v$v up; done
pc attacker vunl0_2_0 10.2.20.11; pc guest vunl0_3_0 10.2.50.10; pc staff vunl0_4_0 10.2.40.10
pc student eth2 10.2.20.10; pc itadmin eth3 10.2.15.10; pc portal eth4 10.2.80.10
in_ student sh -c "echo 0 > /proc/sys/net/ipv4/conf/all/rp_filter; echo 0 > /proc/sys/net/ipv4/conf/c/rp_filter"   # like a DHCP client
bash sw-b-bridge.sh >/dev/null
bad=0
pings() { in_ "$1" ping -c1 -W1 "$2" >/dev/null 2>&1 && echo works || echo blocked; }
check() { if [ "$2" = "$3" ]; then echo "PASS  $1: $2"; else echo "FAIL  $1: $2, expected $3"; bad=1; fi; }
mac() { in_ "$1" cat /sys/class/net/c/address; }
all_ping() { for x in "attacker 20" "student 20" "guest 50" "staff 40" "itadmin 15" "portal 80"; do set -- $x; [ "$(pings "$1" "10.2.$2.1")" = works ] || { echo "$1 blocked"; return; }; done; echo works; }

round() {   # expected result of the attacks
  check "the six PCs ping their router" "$(all_ping)" works
  check "student pings the other PC of VLAN 20" "$(pings student 10.2.20.11)" works
  old=$(mac attacker); in_ attacker ip link set c address 02:00:00:00:00:99
  check "port security: another card on the port" "$(pings attacker 10.2.20.1)" "$1"
  in_ attacker ip link set c address "$old"
  for v in 20 40; do
    in_ attacker ip link add link c name tag type vlan id $v; in_ attacker ip addr add 10.2.$v.66/32 dev tag; in_ attacker ip link set tag up
    in_ attacker ip route add 10.2.$v.1/32 dev tag
    want=$1; [ $v = 40 ] && want=blocked
    in_ router ip neigh flush all; in_ attacker ping -c1 -W1 -I tag 10.2.$v.1 >/dev/null 2>&1    # answers come back without a tag
    check "VLAN hardening: a frame tagged $v enters" "$(in_ router ip neigh show 10.2.$v.66 | grep lladdr >/dev/null && echo works || echo blocked)" $want
    in_ attacker ip link del tag
  done
  rm -f /tmp/got; in_ student timeout 2 python3 -c "
import socket; s=socket.socket(2,2); s.setsockopt(1,25,b'c'); s.bind(('',68)); s.recv(999); open('/tmp/got','w')" 2>/dev/null & 
  sleep .7; in_ attacker python3 ../../tests/l2-attack.py dhcp c >/dev/null; wait $!
  check "DHCP snooping: a fake DHCP server" "$([ -e /tmp/got ] && echo works || echo blocked)" "$1"
  pings student 10.2.20.1 >/dev/null
  in_ attacker python3 ../../tests/l2-attack.py arp c 10.2.20.1 10.2.20.10 "$(mac student)" >/dev/null; sleep .3
  check "ARP inspection: the PC says it is the router" "$(in_ student ip neigh show 10.2.20.1 | grep "$(mac attacker)" >/dev/null && echo works || echo blocked)" "$1"
  in_ student ip neigh flush all
}
echo "--- before"; round works
(sleep 1; all_ping >/dev/null) & bash sw-b-security.sh on; wait
echo "--- after"; round blocked
bash sw-b-security.sh status | grep -oE 'counter packets [0-9]+.*comment.*'
bash sw-b-security.sh off
check "after off, another card works again" "$(in_ attacker ip link set c address 02:00:00:00:00:99; pings attacker 10.2.20.1)" works
[ $bad = 0 ] && echo "ALL PASS"; exit $bad
