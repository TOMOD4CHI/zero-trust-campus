# Applications

**Owner:** Baha

**Holds:** One small app, run once per resource (lms, teaching, records, finance, netmgmt)

**Tasks:** B3 in [the plan](../docs/plan.md)

## Deploy

On the `apps` server (`10.1.70.10`), with Docker and Compose v2:

```
cp .env.example .env
sudo docker compose up -d
```

## Check

From `zt-core`: `curl http://10.1.70.10:8001/` answers. Ports: 8001 lms, 8002 teaching, 8003 records, 8004 finance, 8005 netmgmt.
Users must go through Envoy: VyOS lets only `10.1.60.10` reach these ports.
