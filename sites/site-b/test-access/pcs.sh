#!/bin/bash
# One PC per VLAN of Site B, the switch and the portal. Run with sudo.
e=$(ls /sys/class/net | grep '^eth' | head -1)
ip link add br0 type bridge vlan_filtering 1 vlan_default_pvid 0; ip link set br0 up; ip link set $e up master br0
for v in 10 15 20 30 40 50 80; do bridge vlan add dev $e vid $v; done
pc(){ ip netns add $1; ip link add p$2 type veth peer name eth0 netns $1; ip link set p$2 up master br0; bridge vlan add dev p$2 vid $2 pvid untagged
 ip -n $1 addr add 10.2.$2.10/24 dev eth0; ip -n $1 link set lo up; ip -n $1 link set eth0 up; ip -n $1 route add default via 10.2.$2.1; }
pc switch 10; pc itadmin 15; pc student 20; pc faculty 30; pc staff 40; pc guest 50; pc portal 80
ip netns exec switch python3 /tmp/listen.py 22 443 >/dev/null 2>&1 &
ip netns exec student python3 /tmp/listen.py 22 443 >/dev/null 2>&1 &
mkdir -p /etc/ssl/portal /var/www/portal /tmp/ng; cp /tmp/index.html /var/www/portal/
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=portal.campus.internal -addext subjectAltName=DNS:portal.campus.internal -keyout /etc/ssl/portal/portal.key -out /etc/ssl/portal/portal.crt 2>/dev/null
printf 'pid /tmp/ng/pid; events {} http { include /etc/nginx/mime.types; include /tmp/portal.conf; }\n' > /tmp/ng/n.conf
ip netns exec portal python3 /tmp/listen.py 22 >/dev/null 2>&1 &
sleep 1; ip netns exec portal nginx -c /tmp/ng/n.conf && echo NGINX-OK; ip netns list | wc -l
