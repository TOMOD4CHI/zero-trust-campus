# TACACS+ server

**Owner:** Shino (first working version by Baha, on site A)

**Holds:** installer for `tac_plus-ng` with NETADMIN and NOC roles

**Tasks:** S5 in [the plan](../../docs/plan.md)

## Deploy

On `zt-core`:

```
sudo bash installer-tacacs.sh
```

It listens on `10.1.60.30:49`. It accepts VLAN 60, the network devices of the three sites (VLAN 10), and routers B and C seen from their tunnel address. The list is `RESEAU` in the script.
The shared key and both passwords are generated in `/etc/tacacs/acces.txt`. Never commit that file.

## Check

| User | Command on the switch | Expected |
|---|---|---|
| `itadm01` | `configure terminal` | allowed |
| `noc01` | `show vlan brief` | allowed |
| `noc01` | `configure terminal` | refused, `AUTHZ-FAIL` in the logs |
| `noc01` | `show running-config`, `show derived-config` | refused: they print keys and password hashes |

`noc01` may only run the `show` commands listed in the script: `version`, `vlan`, `interfaces`, `ip`, `mac`, `clock`. A new command must be added there.

Tested with a client container, before and after this list: see [the evidence](../../tests/evidence/s5/).
