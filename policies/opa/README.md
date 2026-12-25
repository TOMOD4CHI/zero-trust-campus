# Access rules

**Owner:** Shino

**Holds:** the OPA rules, their tests, and an end-to-end test with the real Envoy

**Tasks:** S1 in [the plan](../../docs/plan.md)

`campus.rego` says **how** to check. The files in `contracts/` say **who** may open **what**, and OPA reads them directly. To change a permission, edit `contracts/access-matrix.yml`, not the code.

## The checks

One failure is enough to refuse. The code appears on the 403 page and in OPA's log.

| Code | Refused because | Scenario |
|---|---|---|
| `token` | No usable token | |
| `resource` | Unknown application | |
| `role` | This role may not open it | 2 |
| `level` | Password only, and the application needs the OTP | 3 |
| `device` | No certificate, or device not registered | 5 |
| `revoked`, `flagged` | An administrator blocked the device | 12 |
| `owner` | The device belongs to someone else | 14 |
| `posture` | Firewall, encryption, agent or updates not in order | 6, 8 |
| `stale` | Last health report older than 5 minutes | 7 |
| `zone`, `hours` | Wrong network, or outside office hours (Tunis time) | 15 |
| `method`, `ownership` | A student writing, or opening another student's record | 19 |
| `policy` | Mistake in the matrix, for example `zone` instead of `zones` | |

LMS and teaching need a registered device only. The `owner`, `posture` and `stale` checks apply where the matrix says `compliant`.

## Deploy

### Switch zt-core to these rules

**First** install the posture collector and register the devices. Until then every device is unknown and **everyone gets 403**.

In `zt-core/docker-compose.yml`, change the `opa` service:

```yaml
    command: [run, --server, --addr=0.0.0.0:8181, --config-file=/config.yaml,
              /policy/campus.rego, /policy/mask.rego, /contracts/access-matrix.yml, /contracts/addressing-plan.yml]
    volumes:
      - ../policies/opa:/policy:ro
      - ../contracts:/contracts:ro
      - ./opa-dev/config.yaml:/config.yaml:ro
```

Then run `sudo docker compose up -d --force-recreate opa`. Envoy needs no change. Restart OPA after any change in `contracts/`.

Zones come from the client's address. While `zt-core` is on a VMware NAT network, finance and netmgmt answer `zone`.

## Check

From the root of the repo:

```
docker run --rm -v "$PWD/policies/opa:/p:ro" -v "$PWD/contracts:/c:ro" openpolicyagent/opa:1.23.3 test /p/campus.rego /p/campus_test.rego /c/access-matrix.yml /c/addressing-plan.yml -v
policies/opa/integration/run.sh
```

The second command starts the Envoy config from `zt-core/`, these rules and the posture collector on the campus addresses, then plays the scenarios. It takes about 30 seconds. **Only the Keycloak login is replaced:** the test signs its own tokens.

`tests/sample-input.json` is a real request from that test, without its token.
