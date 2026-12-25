#!/usr/bin/env bash
# Cree les secrets et certificats (une seule fois), puis lance tout.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
[ "$(id -u)" = 0 ] || { echo "Lancer avec : sudo ./setup.sh"; exit 1; }
mkdir -p secrets/envoy
rnd() { openssl rand -hex 24; }
if [ ! -f .env ]; then
  cat > .env <<EOF
POSTGRES_PASSWORD=$(rnd)
KC_ADMIN_PASSWORD=$(rnd)
CAMPUS_STD_SECRET=$(rnd)
CAMPUS_HIGH_SECRET=$(rnd)
DEMO_PASSWORD=Campus-$(openssl rand -hex 4)
EOF
fi
. ./.env
sds() { printf 'resources:\n- "@type": type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret\n  name: %s\n  generic_secret: {secret: {inline_string: "%s"}}\n' "$1" "$2" > "secrets/envoy/$1.yaml"; }
sds std_token "$CAMPUS_STD_SECRET"
sds high_token "$CAMPUS_HIGH_SECRET"
[ -f secrets/envoy/hmac.yaml ] || sds hmac "$(rnd)"
if [ ! -f secrets/envoy/server.pem ]; then
  # CA provisoire. Elle sera remplacee par celle de Shino (tache S2).
  openssl req -x509 -newkey rsa:2048 -nodes -days 60 -subj "/CN=Campus CA provisoire" \
    -keyout secrets/ca.key -out secrets/ca.pem 2>/dev/null
  openssl req -newkey rsa:2048 -nodes -subj "/CN=campus.internal" \
    -keyout secrets/envoy/server.key -out secrets/server.csr 2>/dev/null
  printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' \
    "$(printf 'DNS:%s.campus.internal,' auth lms teaching records finance netmgmt | sed 's/,$//')" > secrets/san.txt
  openssl x509 -req -in secrets/server.csr -CA secrets/ca.pem -CAkey secrets/ca.key -CAcreateserial \
    -days 60 -extfile secrets/san.txt -out secrets/envoy/server.pem 2>/dev/null
fi
# CA des appareils : celle de Shino si elle est la, sinon la CA provisoire
[ -f secrets/envoy/device-ca.pem ] || cp secrets/ca.pem secrets/envoy/device-ca.pem
chmod 644 keycloak/*.json opa-dev/* envoy/*.yaml; chmod 755 keycloak opa-dev
[ "${1:-}" = "--secrets-only" ] && exit 0
# Sans ces fichiers, OPA ne connait aucun appareil et tout le monde recoit 403
for f in secrets/ca.crt secrets/posture.crt secrets/posture.key registry/devices.json; do
  [ -f "../posture/$f" ] || { echo "ERREUR : il manque posture/$f. Voir posture/README.md"; exit 1; }
done
essai() { for i in 1 2 3 4 5; do "$@" && return 0; echo "Internet lent, nouvel essai ($i/5)..."; sleep 15; done; return 1; }
echo "Telechargement des programmes (plusieurs minutes)..."
essai docker compose pull -q
docker compose up -d
echo "Attente de Keycloak (2 a 5 minutes la premiere fois)..."
for _ in $(seq 120); do
  curl -sf http://10.77.0.10:8080/realms/campus >/dev/null && { ok=1; break; }; sleep 5
done
[ "${ok:-}" ] || { echo "ERREUR : Keycloak ne repond pas. Voir : sudo docker logs zt-core-keycloak-1"; exit 1; }
docker compose restart envoy >/dev/null 2>&1
ok=
for _ in $(seq 15); do
  curl -skf --resolve auth.campus.internal:443:127.0.0.1 https://auth.campus.internal/realms/campus >/dev/null && { ok=1; break; }; sleep 2
done
[ "${ok:-}" ] || { echo "ERREUR : Envoy ne repond pas. Voir : sudo docker logs --tail 15 zt-core-envoy-1"; exit 1; }
IP=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
echo
echo "=================== PRET ==================="
echo "Adresse de zt-core : $IP"
echo "Mot de passe des utilisateurs de test : $DEMO_PASSWORD"
echo "Utilisateurs : stu01 stu02 prof01 guest01 admin01 itadm01"
echo
echo "Ligne a mettre dans le fichier hosts de Windows :"
echo "$IP auth.campus.internal lms.campus.internal teaching.campus.internal records.campus.internal finance.campus.internal netmgmt.campus.internal"
