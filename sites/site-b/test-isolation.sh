#!/bin/bash
# Tests vyos-b without EVE-NG. Run with sudo on a Linux VM (a VyOS live ISO works) wired to vyos-b:
# eth0 <-> vyos-b eth0 (the WAN side), eth1 <-> vyos-b eth1 (the trunk). See README.md.
# A Linux bridge stands in for sw-b and three namespaces for the PCs, with the ports' VLANs from sw-b.txt.
set -e
ip addr add 172.16.2.1/24 dev eth0; ip link set eth0 up
ip link add br0 type bridge vlan_filtering 1 vlan_default_pvid 0; ip link set br0 up
ip link set eth1 up master br0
for v in 10 15 20 30 40 50 80; do bridge vlan add dev eth1 vid $v; done
pc(){ ip netns add $1; ip link add p$2 type veth peer name eth0 netns $1; ip link set p$2 up master br0
 bridge vlan add dev p$2 vid $2 pvid untagged
 ip -n $1 addr add 10.2.$2.10/24 dev eth0; ip -n $1 link set lo up; ip -n $1 link set eth0 up; ip -n $1 route add default via 10.2.$2.1; }
pc student 20; pc guest 50; pc staff 40
sleep 3 # let the links come up

# t <from> <to> <expected>
d=$(mktemp -d); n=0
t(){ n=$((n+1)); ( if ip netns exec $1 ping -n -c 3 -W 2 $2 >$d/o$n 2>&1; then r=REPLY; else r=TIMEOUT; fi
 [ $r = $3 ] && v=PASS || v=FAIL; printf '%-5s %-8s -> %-11s expected %-8s got %s\n' $v $1 $2 $3 $r >$d/$n ) & }
t student 10.2.20.1 REPLY; t guest 10.2.50.1 REPLY; t staff 10.2.40.1 REPLY
t guest 10.2.20.10 TIMEOUT; t student 10.2.40.10 TIMEOUT
t guest 10.2.40.10 TIMEOUT; t staff 10.2.20.10 TIMEOUT; t student 10.2.50.10 TIMEOUT
( if ping -n -c 3 -W 2 172.16.2.2 >/dev/null; then echo "PASS  PC 172.16.2.1 -> 172.16.2.2  expected REPLY    got REPLY"; else echo "FAIL  PC -> VyOS eth0"; fi >$d/9 ) &
wait; cat $d/[1-9]; ! grep -q FAIL $d/[1-9]
