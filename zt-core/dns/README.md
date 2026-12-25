# Campus DNS

**Owner:** Baha

**Holds:** dnsmasq config and its installer

**Tasks:** B4 in [the plan](../../docs/plan.md)

Answers only the campus names, on `10.1.60.53`. Every other name is refused: users reach no Internet name through it.

## Deploy

On `zt-core`:

```
sudo bash installer-dns.sh
```

It adds `10.1.60.53` to the VLAN 60 interface (netplan) and does not change the DNS that `zt-core` itself uses.
New name in `contracts/addressing-plan.yml`? Add its `host-record` line to `campus.conf` and run the installer again.

## Check

From a user PC of Site B or C, through IPsec:

```
nslookup lms.campus.internal 10.1.60.53
```

Expected: `10.1.60.10`.
