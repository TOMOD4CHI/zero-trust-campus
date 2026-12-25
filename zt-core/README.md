# Zero Trust core

**Owner:** Baha

**Holds:** Compose file, Keycloak realm, Envoy config, temporary OPA policy, `.env.example`

**Tasks:** B1 to B5 in [the plan](../docs/plan.md)

## Deploy

On Ubuntu 24.04 with Docker and Compose v2:

```
sudo bash setup.sh
```

The script creates `.env` and `secrets/` (both ignored by Git), then starts PostgreSQL, Keycloak, OPA and Envoy.
The apps run on their own server, `10.1.70.10`: start them first (see [apps](../apps/README.md)).
`docker-compose.override.yml` sends the logs to the log server, `10.1.90.10`.

To verify device certificates against the group CA, copy its public certificate and restart Envoy:

```
sudo cp ca.crt secrets/envoy/device-ca.pem
sudo docker compose up -d --force-recreate envoy
```

## Check

```
sudo docker ps
opa test opa-dev -v
```

| User | Site | Expected |
|---|---|---|
| `stu01` | `https://lms.campus.internal` | page opens |
| `stu01` | `https://teaching.campus.internal` | 403, reason `role` |
| `admin01` | `https://finance.campus.internal` | OTP asked, then page opens |

## Not done yet

- `opa-dev/` is temporary: it checks role, login level and own record only. Device, zone and hours come with `policies/opa`.
- Those rules must expose `campus/authz/result`, the path Envoy's OPA plugin reads (`opa-dev/config.yaml`).
- The server certificate comes from a temporary CA made by `setup.sh`.
- DNS (dnsmasq) is not included.
