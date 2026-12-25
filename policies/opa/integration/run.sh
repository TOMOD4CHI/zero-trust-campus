#!/usr/bin/env bash
# Real Envoy, OPA and collector, with throwaway certificates. About 30 seconds. Needs Docker and python3-yaml.
set -euo pipefail
cd "$(dirname "$0")"
export T; T=$(mktemp -d); chmod 755 "$T"
trap 'docker compose down -t 1 --rmi local >/dev/null 2>&1 || true; rm -r "$T"' EXIT
PYTHONDONTWRITEBYTECODE=1 python3 prepare.py "$T"
docker compose build -q 2>"$T/build.log" || { cat "$T/build.log"; exit 1; }
docker compose up -d 2>"$T/up.log" || { cat "$T/up.log"; exit 1; }
sleep 5
client() { docker compose exec -T client python3 /client.py "$1" || FAILED=1; }
FAILED=0
client normal
docker compose exec -T collector python3 devices.py revoke ADMIN-PC-01 >/dev/null; sleep 3
client revoked
docker compose logs --no-log-prefix opa > "$T/opa.log" 2>&1
docker compose stop -t 1 opa 2>/dev/null
client opa_down
if grep -qE 'eyJ[A-Za-z0-9_-]{10}' "$T/opa.log"; then echo "FAIL  a token is in OPA's log"; FAILED=1; else echo "PASS  no token in OPA's log"; fi
[ -z "${SAVE_LOG:-}" ] || cp "$T/opa.log" "$SAVE_LOG"
if [ $FAILED = 1 ]; then echo "--- envoy"; docker compose logs --no-log-prefix envoy | tail -5; echo "--- opa"; tail -2 "$T/opa.log" | cut -c1-1500; fi
exit $FAILED
