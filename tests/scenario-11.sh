#!/usr/bin/env bash
# Scenario 11: disable an account and time the refusal. On zt-core:  sudo bash scenario-11.sh [stu02]
# The account is always enabled again at the end, even after Ctrl+C.
set -euo pipefail
U=${1:-stu02}; HOTE=lms.campus.internal
KC=zt-core-keycloak-1; ENVOY=zt-core-envoy-1
[ "$(id -u)" = 0 ] || { echo "Lancez avec : sudo bash $0"; exit 1; }
[[ $U =~ ^[a-z0-9]+$ ]] || { echo "Nom d'utilisateur invalide"; exit 1; }
docker inspect $KC $ENVOY >/dev/null 2>&1 || { echo "ARRET : Keycloak ou Envoy ne tourne pas."; exit 1; }
# The password stays inside the container: it is already in its environment
kc() { docker exec -i $KC /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/s11.cfg; }
docker exec $KC sh -c '/opt/keycloak/bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user "$KC_BOOTSTRAP_ADMIN_USERNAME" --password "$KC_BOOTSTRAP_ADMIN_PASSWORD" --config /tmp/s11.cfg' >/dev/null 2>&1 \
  || { echo "ARRET : Keycloak refuse le compte administrateur."; exit 1; }
ID=$(kc get users -r campus -q username="$U" -q exact=true --fields id --format csv --noquotes | tr -d '\r' | head -n 1)
[ -n "$ID" ] || { echo "ARRET : $U n'existe pas."; exit 1; }
fin() { kc update "users/$ID" -r campus -s enabled=true >/dev/null 2>&1 && echo "Compte $U reactive." || echo "ATTENTION : reactivez $U dans Keycloak."
        docker exec $KC rm -f /tmp/s11.cfg 2>/dev/null || true; }
trap fin EXIT
# Last answer of Envoy for this host since a date: "status user"
lignes() { docker logs --since "$1" $ENVOY 2>/dev/null | grep "\"host\":\"$HOTE" | grep '"path":"/"' || true; }
D=$(date -u +%FT%TZ)
echo "1/3 Dans le navigateur, connectez-vous a https://$HOTE avec $U, puis appuyez sur F5."
for i in $(seq 180); do lignes "$D" | grep "\"user\":\"$U\"" | grep -q '"status":200' && break; [ "$i" = 180 ] && { echo "ARRET : aucune page ouverte par $U."; exit 1; }; sleep 1; done
IP=$(lignes "$D" | grep "\"user\":\"$U\"" | tail -n 1 | sed 's/.*"client_ip":"\([^"]*\)".*/\1/')
kc update "users/$ID" -r campus -s enabled=false
T0=$(date +%s); D=$(date -u +%FT%TZ)
echo "2/3 $(date +%T)  Compte $U desactive. Appuyez sur F5 toutes les 5 secondes, jusqu'a la page de connexion."
while :; do
  S=$(( $(date +%s) - T0 ))
  # The first answer that is not 200, from the same PC
  R=$(lignes "$D" | grep "\"client_ip\":\"$IP\"" | grep -v '"status":200' | head -n 1 || true)
  [ -n "$R" ] && break
  [ $S -gt 260 ] && { echo "ECHEC : pas de refus apres 260 s (avez-vous appuye sur F5 ?)"; exit 1; }
  printf '\r    %3d s ' $S; sleep 1
done
H=$(sed 's/.*"time":"\([^"]*\)".*/\1/' <<<"$R"); S=$(( $(date -d "$H" +%s) - T0 )); [ $S -ge 0 ] || S=0
N=$(lignes "$D" | grep "\"user\":\"$U\"" | grep -c '"status":200' || true)
echo; echo "3/3 RESULTAT  $(date -d "$H" +%T)  acces perdu apres $S s ($N pages encore ouvertes avant)"
[ $S -le 185 ] && echo "SCENARIO 11 REUSSI (180 s au plus attendues)" || echo "A VERIFIER : plus long que prevu"
