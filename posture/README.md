# Device posture

**Owner:** Shino

**Holds:** the collector, the agent for real PCs, and their tests

**Tasks:** S3, S4 in [the plan](../docs/plan.md)

The collector receives health reports and gives OPA the facts. It never decides who gets access.

| Fact | Where it comes from | Why |
|---|---|---|
| Device ID | The TLS certificate | A device cannot report for another one |
| `last_seen` | The collector's clock | A device cannot invent a fresh report |
| `ip` | The connection | A device cannot claim another address |
| `owner`, `revoked`, `flagged` | The register, changed by an administrator | A device cannot change its own status |
| The four health fields | The report itself | **Self-declared: the known weakness** |

## Report format

`POST https://posture.campus.internal:8443/report` with the device certificate, and exactly these fields:

```json
{"firewall_enabled": true, "disk_encrypted": true, "security_agent_running": true, "updates_ok": true}
```

| Answer | Meaning |
|---|---|
| 204 | Recorded |
| 400 or 413 | Wrong format, or too large |
| 403 | No device ID in the certificate, not registered, or revoked |
| Connection refused by TLS | No certificate, or not signed by our CA |

## Deploy

Put `ca.crt`, `posture.crt` and `posture.key` in `posture/secrets/` (ignored by Git). See the [certificate steps](../pki/README.md). The server name is `posture.campus.internal`. User 1000 must be able to read the key and write to `posture/registry/`.

```
mkdir -p registry
docker compose run --rm --no-deps collector python3 devices.py register ADMIN-PC-01 admin01
docker compose up -d
```

`compose.yaml` starts its own OPA for tests. **On `zt-core`:**

- Copy only the `collector` service, and set `OPA_URL` to the existing OPA.
- Set `LISTEN=10.1.60.20`, the address in the contract. Add it to the VLAN 60 interface first (in netplan, so it survives a restart): Docker cannot publish on an address the machine does not have.
- Do not publish OPA's port, and share its network only with Envoy and the collector. Anyone who reaches that port can rewrite the facts.
- **Still to fix:** `zt-core/docker-compose.yml` puts OPA on the `core` network with Keycloak and PostgreSQL, so both can reach that port. Give OPA and the collector their own `internal` network (the collector also keeps a normal one, for its published port), and update OPA's address in `zt-core/envoy/envoy.yaml`.
- **Still to add on the firewalls (F6):** TCP 8443 from the managed devices to `10.1.60.20`. Without it no report arrives, and sensitive applications answer 403.
- Install in this order: collector, device registration, then the new OPA rules. With the rules first, everyone gets 403.

## Agent, on each PC that opens records, finance or netmgmt

For a real Linux PC with systemd (Ubuntu or Debian). A VPCS cannot run it.

| Fact | True when |
|---|---|
| `firewall_enabled` | `firewalld` is running (not `ufw`) |
| `disk_encrypted` | The storage for campus data, `/mnt/campus`, is on LUKS. The rest of the disk is not checked |
| `security_agent_running` | `auditd` is running |
| `updates_ok` | No security update is waiting, from package lists less than a week old |

A check that fails or cannot answer counts as `false`. A report leaves every 30 seconds.

```
cd posture/agent
sudo apt install firewalld auditd cryptsetup-bin
sudo ./campus.sh create                              # asks for a new passphrase
sudo ./campus.sh install ADMIN-PC-01 ~/campus-ca     # folder with the .crt, the .key and ca.crt
journalctl -fu campus-agent
```

The name `posture.campus.internal` must lead to the collector: campus DNS, or a line in `/etc/hosts`. The device must be in the register.

**Each day:** `sudo ./campus.sh unlock`, then `./campus.sh browse` for the campus browser, and `sudo ./campus.sh lock` at the end.

**Locked storage:** the agent reports `disk_encrypted: false`. After a restart of the PC it cannot read its key, so it sends nothing until you unlock. Both close the sensitive applications.

**Remove it:** `sudo systemctl disable --now campus-agent`, `sudo rm -r /opt/campus-agent /etc/systemd/system/campus-agent.service`, `sudo userdel campus-agent`, then lock and delete `~/campus.img`.

## Manage devices

```
docker compose exec collector python3 devices.py list
docker compose exec collector python3 devices.py revoke ADMIN-PC-01
```

Also `restore`, `flag` and `unflag`. OPA has the change about 2 seconds later. There is no web page for this, on purpose.

## Check

```
(cd collector && python3 -m unittest)   # identity, forged reports, bad input
(cd agent && python3 -m unittest)       # the four checks, and sending to the real collector
./test_with_opa.sh                      # with a real OPA, from this folder
```

Measured on the real laptop: firewall off seen after 3 s, back on after 27 s. The worst case is about 32 s. See [the evidence](../tests/evidence/posture_agent_test/).

## Good to know

- **OPA restarts:** the collector sends everything again within 2 seconds.
- **The collector restarts:** health is forgotten, so devices count as unhealthy until their next report. Revocations are kept.
- **Silent devices:** the collector does nothing. OPA must compare `last_seen` with its own clock.
