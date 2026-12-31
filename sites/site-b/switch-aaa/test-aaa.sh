#!/bin/bash
# Tests the switch logins from a temporary PC in VLAN 15. Run on the EVE-NG VM, after "setup.sh on".
#   SECOURS='password' bash test-aaa.sh        about 1 minute, or 3 with "bash test-aaa.sh full"
# With ITADM01 and NOC01 set as well, it only tests these two real logins.
set -u
br=vnet0_2; down(){ ip -n sw-b route replace unreachable 10.1.60.30/32; }; up(){ ip -n sw-b route del 10.1.60.30/32 2>/dev/null; }
clean(){ up; ip netns del adm 2>/dev/null; rm -f /dev/shm/ask; faillock --dir /run/faillock-sw-b --user secours --reset; }
ip netns exec sw-b true || { echo "Run setup.sh on first"; exit 1; }
trap clean EXIT; clean
ip netns add adm; ip link add vadm type veth peer name e0 netns adm; ip link set vadm master $br up
bridge vlan del dev vadm vid 1; bridge vlan add dev vadm vid 15 pvid untagged
ip -n adm addr add 10.2.15.20/24 dev e0; ip -n adm link set e0 up; ip -n adm route add default via 10.2.15.1; sleep 2
printf '#!/bin/sh\nprintf "%%s\\n" "$PW"\n' > /dev/shm/ask; chmod 700 /dev/shm/ask
login(){ # user, password, commands
  printf '%b' "$3" | PW="$2" SSH_ASKPASS=/dev/shm/ask SSH_ASKPASS_REQUIRE=force timeout 40 ip netns exec adm ssh -T \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o NumberOfPasswordPrompts=1 "$1@10.2.10.2" 2>&1 | sed '$a\' | sed 's/^/   /'; }
rights(){ printf "   %-8s %-22s " "$1" "$2"; out=$(printf '%s\nexit\n' "$2" | SUDO_USER=$1 ip netns exec sw-b /usr/local/sbin/sw-cli 2>&1)
  case "$out" in *"ommand authorization failed"*) echo refused;; *"very command is checked"*) echo allowed;; *) echo "NOT TESTED: $out";; esac; }

if [ -n "${ITADM01:-}" ]; then
  for u in itadm01 noc01; do
    [ $u = itadm01 ] && pw=$ITADM01 || pw=$NOC01
    echo "$u, SSH to the switch with its TACACS+ password:"; login $u "$pw" 'show version\nconfigure terminal\nexit\nexit\n'; echo
  done; exit
fi
echo "1. TACACS+ server on: rights it gives for each command"
for u in itadm01 noc01; do for c in "show vlan brief" "show running-config" "configure terminal"; do rights $u "$c"; done; done
echo "2. Server on, local account: must be refused"; login secours "$SECOURS" 'exit\n'
faillock --dir /run/faillock-sw-b --user secours --reset
down; echo "3. Server cut, local account: must open"; login secours "$SECOURS" 'show version\nconfigure terminal\nexit\nexit\n'
echo "4. Server cut, itadm01: must be refused"; login itadm01 wrong 'exit\n'; faillock --dir /run/faillock-sw-b --user itadm01 --reset
echo "5. Three wrong passwords, then the right one: must stay refused"; for _ in 1 2 3; do login secours wrong 'exit\n'; done; login secours "$SECOURS" 'show version\nexit\n'
[ "${1:-}" = full ] && { sleep 125; echo "6. The right one again, 2 minutes later: must open"; login secours "$SECOURS" 'show version\nexit\n'; }
up; echo "Server back:"; rights itadm01 "configure terminal"
