#!/bin/bash
# Three attacks from the student PC on its own switch port. Only on our lab.
C=enp0s8; old=$(cat /sys/class/net/$C/address)
r() { ping -c 3 -W 1 10.2.20.1 | grep -q ' 0% ' && echo "router answers" || echo "no answer"; }
clear; echo "Student PC $(hostname -I), card $old, protections $1"
echo "normal ping          : $(r)"
echo "fake DHCP offer      : $(python3 /root/l2.py dhcp $C)"
ip link set $C down; ip link set $C address 02:00:00:00:00:99; ip link set $C up; sleep 3
ip addr replace 10.2.20.10/24 dev $C
echo "another network card : $(r)"
ip link set $C down; ip link set $C address $old; ip link set $C up; sleep 3; ip addr replace 10.2.20.10/24 dev $C; ip route replace default via 10.2.20.1
for v in 20 40; do
  ip link add link $C name t$v type vlan id $v; ip addr add 10.2.$v.66/32 dev t$v; ip link set t$v up
  ip route add 10.2.$v.1/32 dev t$v; ping -c 2 -W 1 -I t$v 10.2.$v.1 >/dev/null; ip link del t$v; echo "frames tagged VLAN $v : sent"
done
echo "normal ping again    : $(r)"
