#!/usr/bin/env bash
# Collector against a real OPA, with throwaway certificates. Takes under a minute. Needs Docker.
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); mkdir "$T/certs" "$T/registry"
export COMPOSE_PROJECT_NAME=posture-test CERTS="$T/certs" REGISTRY_DIR="$T/registry"
trap 'docker compose down -t 1 --rmi local >/dev/null 2>&1; rm -r "$T"' EXIT
cd collector && python3 - "$T" <<'P'
import sys, test_collector as t
d = sys.argv[1]
t.make_ca(d, "ca")
t.make_cert(d, "posture", "ca", "DNS:posture.campus.internal")
t.make_cert(d, "admin", "ca", "URI:urn:campus:device:ADMIN-PC-01")
P
cd ..; cp "$T"/{ca.crt,posture.crt,posture.key} "$T/certs/"; chmod 755 "$T" "$T/certs"; chmod 777 "$T/registry"; chmod 644 "$T"/certs/*
admin() { docker compose run --rm -T --no-deps collector python3 devices.py "$@" >/dev/null; }
report() { curl -s -o /dev/null -w '%{http_code}' --cacert "$T/ca.crt" --cert "$T/admin.crt" --key "$T/admin.key" \
  --resolve posture.campus.internal:8443:127.0.0.1 https://posture.campus.internal:8443/report \
  -d "{\"firewall_enabled\":$1,\"disk_encrypted\":true,\"security_agent_running\":true,\"updates_ok\":true}"; }
# Ask OPA itself, from inside the private network
opa() { docker compose exec -T collector python3 -c "import urllib.request,json;print(json.load(urllib.request.urlopen('http://opa:8181/v1/data/devices/ADMIN-PC-01')).get('result',{}).get('$1'))"; }
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1: expected $3, got $2"; FAILED=1; fi; }
FAILED=0
docker compose build -q
admin register ADMIN-PC-01 admin01
docker compose up -d 2>/dev/null; sleep 4
check "OPA knows the owner before any report" "$(opa owner)" admin01
check "never reported means unhealthy" "$(opa firewall_enabled)" False
check "healthy report accepted" "$(report true)" 204; sleep 3
check "OPA sees the firewall on" "$(opa firewall_enabled)" True
check "firewall-off report accepted" "$(report false)" 204; sleep 3
check "OPA sees the firewall off" "$(opa firewall_enabled)" False
report true >/dev/null; docker compose restart -t 1 opa 2>/dev/null; sleep 4
check "facts are back after an OPA restart" "$(opa firewall_enabled)" True
admin revoke ADMIN-PC-01; sleep 3
check "OPA sees the revocation" "$(opa revoked)" True
check "a revoked device cannot report" "$(report true)" 403
docker compose restart -t 1 collector 2>/dev/null; sleep 4
check "still revoked after a collector restart" "$(opa revoked)" True
check "health is forgotten after a collector restart" "$(opa last_seen)" 1970-01-01T00:00:00Z
echo "--- collector log"; docker compose logs --no-log-prefix collector | tail -8
exit $FAILED
