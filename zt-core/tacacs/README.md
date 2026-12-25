# TACACS+ server

**Owner:** Shino (first working version by Baha, on site A)

**Holds:** installer for `tac_plus-ng` with NETADMIN and NOC roles

**Tasks:** S5 in [the plan](../../docs/plan.md)

## Deploy

On `zt-core`:

```
sudo bash installer-tacacs.sh
```

It listens on `10.1.60.30:49` and accepts devices of `10.1.60.0/24` only: widen `RESEAU` in the script for the other sites.
The shared key and both passwords are generated in `/etc/tacacs/acces.txt`. Never commit that file.

## Check

| User | Command on the switch | Expected |
|---|---|---|
| `itadm01` | `configure terminal` | allowed |
| `noc01` | `show vlan brief` | allowed |
| `noc01` | `configure terminal` | refused, `AUTHZ-FAIL` in the logs |
