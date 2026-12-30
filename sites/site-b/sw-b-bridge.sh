#!/bin/bash
# Run on the EVE-NG VM after starting the Site-B lab. Turns the lab's "sw-b" bridge into a VLAN
# switch with the same ports as sw-b.txt, until the Cisco IOL image is available.
set -e
br=vnet0_2
ip link set $br type bridge vlan_filtering 1
port(){ bridge vlan del dev $1 vid 1 2>/dev/null || true; }
# The router's port: VyOS inside the lab, or in its own VM through the EVE VM's card 6
[ -d /sys/class/net/eth5 ] && ip link set eth5 master $br up
for r in vunl0_1_1 eth5; do
  [ -d /sys/class/net/$r ] || continue
  port $r; for v in 10 15 20 30 40 50 80; do bridge vlan add dev $r vid $v; done
done
while read -r p v; do port $p; bridge vlan add dev $p vid $v pvid untagged; done <<< "vunl0_2_0 20
vunl0_3_0 50
vunl0_4_0 40"
# Real machines, each in its own VM, come in through the EVE VM's cards 3 to 5
while read -r p v; do
  [ -d /sys/class/net/$p ] || continue
  ip link set $p master $br up
  port $p; bridge vlan add dev $p vid $v pvid untagged
done <<< "eth2 20
eth3 15
eth4 80"
bridge vlan show | grep -A7 -E 'vunl|^eth[2-5]'
