#!/bin/bash
# Site A services and the link between the two routers. Run with sudo.
ip addr add 172.16.1.1/24 dev eth0; ip addr add 172.16.2.1/24 dev eth1; ip link set eth0 up; ip link set eth1 up; sysctl -qw net.ipv4.ip_forward=1
n(){ ip netns add $1; ip link set $2 netns $1; ip -n $1 link set lo up; ip -n $1 link set $2 up; for a in $4; do ip -n $1 addr add $a/24 dev $2; done; ip -n $1 route add default via $3; ip netns exec $1 python3 /tmp/listen.py 22 49 53 443 8001 8443 >/dev/null 2>&1 & }
n core eth2 10.1.60.1 "10.1.60.10 10.1.60.20 10.1.60.30 10.1.60.53"; n apps eth3 10.1.70.1 10.1.70.10; n mon eth4 10.1.90.1 10.1.90.10; n mgmt eth5 10.1.10.1 10.1.10.2
sleep 2; for x in core apps mon mgmt; do echo "$x $(ip -n $x -br -4 addr | grep eth | tr -s ' ') listeners $(ip netns exec $x ss -tlnH | wc -l)"; done
