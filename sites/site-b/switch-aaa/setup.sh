#!/bin/bash
# Administrator logins of the Site B switch, on the EVE-NG VM, after sw-b-bridge.sh.
#   bash setup.sh on | off | status
# SSH on 10.2.10.2 asks TACACS+ first, then the local account "secours" if the server does not answer.
# Before the first start: the TACACS+ key in /etc/sw-b/tacacs.key, and "passwd secours" after it.
set -euo pipefail
cd "$(dirname "$0")"
ns=sw-b; br=vnet0_2; pid=/run/sshd-sw-b.pid
stop(){
  if [ -f $pid ]; then kill "$(cat $pid)" 2>/dev/null || true; rm -f $pid; fi
  ip netns del $ns 2>/dev/null || true; ip link del sw-b-mgmt 2>/dev/null || true
}
case "${1:-}" in
off) stop; echo "The switch has no login over the network any more"; exit;;
status) ip netns exec $ns ss -Hltn; faillock --dir /run/faillock-sw-b; exit;;
on) ;;
*) sed -n 2,5p "$0"; exit 1;;
esac
[ -s /etc/sw-b/tacacs.key ] || { echo "Put the TACACS+ key in /etc/sw-b/tacacs.key first"; exit 1; }
[ -d /sys/class/net/$br ] || { echo "Start the lab and run sw-b-bridge.sh first"; exit 1; }
# One package only. Never "apt upgrade" on EVE-NG.
if [ ! -f /lib/security/pam_tacplus.so ]; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libpam-tacplus >/dev/null
fi
# The package adds itself to every login of the VM: take it out, only the switch uses it
DEBIAN_FRONTEND=noninteractive pam-auth-update --package --remove tacplus
if grep -q tacplus /etc/pam.d/common-*; then echo "TACACS+ is still in the VM's own logins"; exit 1; fi
chmod 700 /etc/sw-b; chmod 600 /etc/sw-b/tacacs.key
printf 'e0/1 vunl0_2_0\ne0/2 vunl0_3_0\ne0/3 vunl0_4_0\ne1/1 eth2\ne1/2 eth3\ne1/3 eth4\n' > /etc/sw-b/ports

install -m 755 sw-cli /usr/local/sbin/sw-cli
printf '#!/bin/sh\nexec sudo -n /usr/local/sbin/sw-cli\n' > /usr/local/bin/sw-shell; chmod 755 /usr/local/bin/sw-shell
getent group swadmins >/dev/null || groupadd swadmins
for u in itadm01 noc01 secours; do id $u >/dev/null 2>&1 || useradd -M -d / -s /usr/local/bin/sw-shell -g swadmins $u; done
cat > /etc/sudoers.d/sw-b <<'X'
Defaults!/usr/local/sbin/sw-cli env_keep += "SSH_CONNECTION", !lecture
%swadmins ALL=(root) NOPASSWD: /usr/local/sbin/sw-cli ""
X
chmod 440 /etc/sudoers.d/sw-b; visudo -cqf /etc/sudoers.d/sw-b

# 3 failures in 60 s block the account for 120 s, like "login block-for 120 attempts 3 within 60"
lock="deny=3 fail_interval=60 unlock_time=120 dir=/run/faillock-sw-b"
( umask 077; cat > /etc/pam.d/sshd-sw-b <<X
auth  required   pam_faillock.so preauth $lock
# Accepted: go to the end. Refused: skip the local account. No answer: try the local account.
auth  [success=2 authinfo_unavail=ignore default=1]  pam_tacplus.so server=10.1.60.30 secret=$(cat /etc/sw-b/tacacs.key) login=login timeout=5
auth  [success=1 default=ignore]  pam_unix.so
auth  [default=die]  pam_faillock.so authfail $lock
auth  required   pam_faillock.so authsucc $lock
account  required  pam_unix.so
session  required  pam_unix.so
X
)
[ -f /etc/sw-b/host_key ] || ssh-keygen -q -t ed25519 -N '' -f /etc/sw-b/host_key
cat > /etc/sw-b/sshd_config <<X
ListenAddress 10.2.10.2
HostKey /etc/sw-b/host_key
PidFile $pid
UsePAM yes
PasswordAuthentication no
KbdInteractiveAuthentication yes
PubkeyAuthentication no
PermitRootLogin no
AllowUsers itadm01 noc01 secours
MaxAuthTries 3
DisableForwarding yes
X
# OpenSSH reads the PAM file named after the program, so the VM's own SSH keeps its settings
ln -sf /usr/sbin/sshd /usr/local/sbin/sshd-sw-b

stop
# Its own network: the VM itself gets no address and no route in the campus
ip netns add $ns
ip link add sw-b-mgmt type veth peer name vlan10 netns $ns
ip link set sw-b-mgmt master $br up
bridge vlan del dev sw-b-mgmt vid 1; bridge vlan add dev sw-b-mgmt vid 10 pvid untagged
ip -n $ns link set lo up; ip -n $ns link set vlan10 up
ip -n $ns addr add 10.2.10.2/24 dev vlan10; ip -n $ns route add default via 10.2.10.1
mkdir -p /run/sshd
ip netns exec $ns /usr/local/sbin/sshd-sw-b -f /etc/sw-b/sshd_config
[[ $(passwd -S secours) == *' P '* ]] || echo "Now run: passwd secours"
echo "SSH ready on 10.2.10.2, for the IT admins of VLAN 15"
