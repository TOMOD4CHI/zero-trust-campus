#!/usr/bin/env bash
# Installe le serveur TACACS+ (tac_plus-ng) sur zt-core.  Usage : sudo bash installer-tacacs.sh
# Peut etre relance : la cle et les mots de passe deja crees sont gardes.
set -euo pipefail
IP_SERVEUR=10.1.60.30          # adresse prevue dans le plan du groupe
IP_ZTCORE=10.1.60.10
RESEAU="10.1.60.0/24, 10.1.10.0/24, 10.2.10.0/24, 10.3.10.0/24"
# Les routeurs VyOS : ils lisent le niveau a la connexion, puis ne demandent plus rien au serveur
ROUTEURS="10.1.60.1/32, 10.2.10.1/32, 10.3.10.1/32, 10.255.0.2/32, 10.255.0.6/32"
IP_LOGS=10.1.90.10
COMMIT=f69cfa5942f767e30073c11ca5fcbd59e68e54db
SRC=/opt/tacacs-src
ACCES=/etc/tacacs/acces.txt

[ "$(id -u)" = 0 ] || { echo "Lancez avec : sudo bash $0"; exit 1; }
IFACE=$(ip -o -4 addr show | awk -v ip="$IP_ZTCORE/" 'index($4,ip)==1{print $2; exit}')
[ -n "$IFACE" ] || { echo "ERREUR : $IP_ZTCORE introuvable. Ce script va sur zt-core."; exit 1; }

if [ ! -x /usr/local/sbin/tac_plus-ng ]; then
  echo "1/4 Installation des outils..."
  apt-get update -q >/dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q git build-essential perl openssl libpcre2-dev libssl-dev zlib1g-dev >/dev/null
  echo "2/4 Construction du serveur (1 a 3 minutes)..."
  rm -rf "$SRC"; git init -q "$SRC"; cd "$SRC"
  git fetch -q --depth 1 https://github.com/MarcJHuber/event-driven-servers.git "$COMMIT"
  git checkout -q FETCH_HEAD
  { ./configure --minimum tac_plus-ng && make && make install; } >/tmp/tacacs-build.log 2>&1 \
    || { echo "ERREUR de construction :"; tail -n 15 /tmp/tacacs-build.log; exit 1; }
  ldconfig; cd /
fi

echo "3/4 Configuration..."
id tacacs >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin tacacs
install -d -m 750 -o root -g tacacs /etc/tacacs
install -d -m 750 -o tacacs -g tacacs /var/log/tacacs
if [ ! -f "$ACCES" ]; then
  ( umask 077
    { echo "CLE=$(openssl rand -hex 16)"
      echo "ITADM01=Net-$(openssl rand -hex 5)"
      echo "NOC01=Noc-$(openssl rand -hex 5)"; } > "$ACCES" )
fi
. "$ACCES"
H_ADM=$(printf '%s' "$ITADM01" | openssl passwd -6 -stdin)
H_NOC=$(printf '%s' "$NOC01" | openssl passwd -6 -stdin)

cat > /etc/tacacs/tac_plus-ng.cfg <<CFG
id = spawnd {
    listen { address = $IP_SERVEUR port = 49 }
    spawn { instances min = 1 instances max = 4 }
    background = no
}
id = tac_plus-ng {
    log fichier { destination = /var/log/tacacs/%Y-%m-%d.log }
    log serveur { destination = $IP_LOGS:514 syslog ident = tacacs }
    access log = fichier
    access log = serveur
    authorization log = fichier
    authorization log = serveur
    accounting log = fichier
    accounting log = serveur

    device reseau {
        address = $RESEAU
        key = "$CLE"
    }
    device routeurs {
        address = $ROUTEURS
        key = "$CLE"
    }

    # NETADMIN : tous les droits
    profile netadmin {
        script {
            if (service == shell) {
                if (cmd == "") set priv-lvl = 15
                permit
            }
            deny
        }
    }

    # NOC : regarder seulement
    profile noc {
        script {
            if (service == shell) {
                if (cmd == "") { if (device == routeurs) set priv-lvl = 1 else set priv-lvl = 15 permit }
                if (cmd =~ /^show (version|vlan|interfaces|ip|mac|clock)( |$)/) permit
                if (cmd =~ /^(ping|traceroute) /) permit
                if (cmd =~ /^(exit|logout|quit)( |$)/) permit
                deny
            }
            deny
        }
    }

    user itadm01 {
        password login = crypt $H_ADM
        profile = netadmin
    }
    user noc01 {
        password login = crypt $H_NOC
        profile = noc
    }
}
CFG
chown root:tacacs /etc/tacacs/tac_plus-ng.cfg; chmod 640 /etc/tacacs/tac_plus-ng.cfg
/usr/local/sbin/tac_plus-ng -P /etc/tacacs/tac_plus-ng.cfg || { echo "ERREUR : configuration refusee"; exit 1; }

cat > /etc/systemd/system/tacacs.service <<UNIT
[Unit]
Description=Serveur TACACS+ du campus
Wants=network-online.target
After=network-online.target
[Service]
User=tacacs
Group=tacacs
AmbientCapabilities=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ProtectSystem=strict
ReadWritePaths=/var/log/tacacs
ExecStartPre=+$(command -v ip) addr replace $IP_SERVEUR/32 dev $IFACE
ExecStart=/usr/local/sbin/tac_plus-ng -f /etc/tacacs/tac_plus-ng.cfg
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
echo "4/4 Demarrage..."
systemctl daemon-reload
systemctl enable -q tacacs
systemctl restart tacacs
for _ in $(seq 10); do
  sleep 1
  if ss -ltn | grep -q "$IP_SERVEUR:49 "; then
    echo; echo "PRET : TACACS+ ecoute sur $IP_SERVEUR port 49"
    echo "Pour voir la cle et les mots de passe : sudo cat $ACCES"
    exit 0
  fi
done
echo "ERREUR : le serveur n'a pas demarre."; journalctl -u tacacs -n 15 --no-pager; exit 1
