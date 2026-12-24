# Applications

**Owner:** Baha

**Holds:** One small app, run once per resource (lms, teaching, records, finance, netmgmt)

**Tasks:** B3 in [the plan](../docs/plan.md)

## Deploy

`zt-core/setup.sh` starts the apps on the same machine. To run them on their own node:

```
sudo APPS_BIND=10.1.70.10 docker compose up -d
```

Envoy still points to `127.0.0.1` for now, so its app addresses must change at the same time.

## Check

Each app answers with its name and the signed-in user, on ports 8001 to 8005.
