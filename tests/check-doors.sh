#!/bin/bash
# Which doors of Site A are open from this PC? Run it on a user PC of Site B or C (students, teachers, staff).
# No sudo needed. Takes about 5 seconds. Usage: bash check-doors.sh
check() {
  local want=$1 name=$2 ip=$3 port=$4 got=closed r=FAIL
  timeout 5 bash -c "</dev/tcp/$ip/$port" 2>/dev/null && got=OPEN
  [ $got = $want ] && r=PASS
  printf '%s  %-20s %-17s expected %-6s got %s\n' $r "$name" "$ip:$port" $want $got
}
out=$(
  check OPEN   "Envoy"             10.1.60.10 443 &
  check OPEN   "Posture collector" 10.1.60.20 8443 &
  check OPEN   "Campus DNS"        10.1.60.53 53 &
  check closed "App without Envoy" 10.1.70.10 8001 &
  check closed "TACACS+"           10.1.60.30 49 &
  check closed "OPA"               10.1.60.10 8181 &
  check closed "Keycloak direct"   10.1.60.10 8080 &
  check closed "SSH to zt-core"    10.1.60.10 22 &
  check closed "SSH to VyOS-A"     10.1.60.1 22 &
  check closed "SSH to logs"       10.1.90.10 22 &
  wait
)
sort -k1,1r -k2 <<< "$out"
bad=$(grep -c ^FAIL <<< "$out")
grep -q "expected OPEN   got OPEN" <<< "$out" || echo "Nothing is open: the path is down, so the 'closed' lines prove nothing."
echo "$((10 - bad)) of 10 pass"
[ "$bad" = 0 ]
