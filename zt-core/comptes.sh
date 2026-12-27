#!/usr/bin/env bash
# Gives test accounts their own new password.  On zt-core:  sudo bash comptes.sh stu01 admin01
# Also forgets their old phone code: the next person to log in scans a new QR code.
set -euo pipefail
KC=zt-core-keycloak-1
[ "$(id -u)" = 0 ] || { echo "Lancez avec : sudo bash $0 stu01 admin01"; exit 1; }
[ $# -gt 0 ] || { echo "Usage : sudo bash $0 stu01 admin01"; exit 1; }
for U; do [[ $U =~ ^[a-z0-9]+$ ]] || { echo "Nom invalide : $U"; exit 1; }; done
kc() { docker exec -i $KC /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/comptes.cfg; }
trap 'docker exec $KC rm -f /tmp/comptes.cfg 2>/dev/null || true' EXIT
docker exec $KC sh -c '/opt/keycloak/bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user "$KC_BOOTSTRAP_ADMIN_USERNAME" --password "$KC_BOOTSTRAP_ADMIN_PASSWORD" --config /tmp/comptes.cfg' >/dev/null 2>&1 \
  || { echo "ARRET : Keycloak ne repond pas ou refuse le compte administrateur."; exit 1; }
for U; do
  ID=$(kc get users -r campus -q username="$U" -q exact=true --fields id --format csv --noquotes | tr -d '\r' | head -n 1)
  [ -n "$ID" ] || { echo "$U : ce compte n'existe pas"; exit 1; }
  P=Campus-$(openssl rand -hex 6)
  # The password goes through standard input, so it never appears in the list of processes
  printf '{"type":"password","temporary":false,"value":"%s"}' "$P" | kc update "users/$ID/reset-password" -r campus -f - -n
  for C in $(kc get "users/$ID/credentials" -r campus --fields id,type --format csv --noquotes | tr -d '\r' | awk -F, '$2=="otp"{print $1}'); do
    kc delete "users/$ID/credentials/$C" -r campus
  done
  kc create "users/$ID/logout" -r campus >/dev/null 2>&1 || true
  echo "$U   $P"
done
echo "Envoyez chaque ligne en message prive, seulement a la bonne personne. Pas de photo."
