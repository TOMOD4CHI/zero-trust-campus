# Zero Trust core

**Owner:** Baha

**Holds:** Compose file, Keycloak realm, Envoy config, posture collector service, `.env.example`

**Tasks:** B1 to B5 in [the plan](../docs/plan.md)

## Deploy

On Ubuntu 24.04 with Docker and Compose v2:

**1. Prepare the posture collector.** Without it OPA knows no device, and everyone gets 403.

- Put `ca.crt`, `posture.crt` and `posture.key` in `posture/secrets/`, and create `posture/registry/`. Both must belong to user 1000.
- Add `10.1.60.20` to the VLAN 60 interface, in netplan.

**2. Create the secrets, trust the group CA for devices, and give the collector its address:**

```
sudo bash setup.sh --secrets-only
sudo cp ../pki/ca.crt secrets/envoy/device-ca.pem
echo 'POSTURE_BIND=10.1.60.20' | sudo tee -a .env
```

**3. Register the devices,** then start everything:

```
sudo docker compose run --rm --no-deps collector python3 devices.py register ADMIN-PC-01 admin01
sudo bash setup.sh
```

The script creates `.env` and `secrets/` (both ignored by Git), then starts PostgreSQL, Keycloak, OPA, the collector and Envoy. It stops if a posture file is missing.

**Already installed with the old rules?** Do the same, but end with these two lines instead of `setup.sh`. Envoy must be recreated to read OPA's new address:

```
sudo docker compose up -d --build
sudo docker compose up -d --force-recreate envoy
```

The apps run on their own server, `10.1.70.10`: start them first (see [apps](../apps/README.md)).
`docker-compose.override.yml` sends the logs to the log server, `10.1.90.10`.
The campus DNS, `10.1.60.53`, has its own installer: see [dns](dns/README.md). So does the time server, `10.1.60.123`: see [ntp](ntp/README.md).
The OPA rules are in [policies/opa](../policies/opa/README.md). `opa-dev/config.yaml` only gives the path and port that Envoy calls.

## Check

```
sudo docker ps
curl -s http://10.78.0.20:8181/v1/data/devices
sudo ss -ltn | grep 8443
```

The `curl` must list the registered devices.

| User and device | Site | Expected |
|---|---|---|
| `stu01`, no certificate | `https://lms.campus.internal` | 403, reason `device` |
| `stu01` on `STU-PC-01`, once registered | `https://lms.campus.internal` | page opens |
| `stu01` on `STU-PC-01` | `https://teaching.campus.internal` | 403, reason `role` |
| `admin01` on `ADMIN-PC-01`, healthy | `https://records.campus.internal` | OTP asked, then page opens |

Finance also needs the staff network (VLAN 40) and office hours.

**Give a test account to a teammate:** `sudo bash comptes.sh stu01 admin01` gives each one its own new password and forgets the old phone code. Until then, all the accounts share one password.

## Not done yet

- `setup.sh` makes a temporary CA and server certificate. On the real `zt-core`, one signed by the group CA has replaced it: do the same on a new installation (see [pki](../pki/README.md)).
