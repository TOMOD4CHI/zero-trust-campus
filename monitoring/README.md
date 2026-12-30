# Log server

**Owner:** Baha

**Holds:** rsyslog config and evidence queries

**Tasks:** B6 in [the plan](../docs/plan.md)

## Deploy

On `logs` (`10.1.90.10`):

```
sudo cp 10-campus.conf /etc/rsyslog.d/
sudo install -d -o syslog -g adm -m 750 /var/log/campus
sudo systemctl restart rsyslog
```

One folder per source in `/var/log/campus` (envoy, opa, keycloak, posture, vyos-a, vyos-b, vyos-c, tacacs), one file per day.

## Check

```
sudo grep -rh '"status":403' /var/log/campus/envoy | tail -n 5
sudo grep -rh 'default-D' /var/log/campus/ | tail -n 5
sudo grep -rh 'AUTHZ-FAIL' /var/log/campus/ | tail -n 5
```
