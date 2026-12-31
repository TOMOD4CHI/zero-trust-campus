# Site A, datacenter

**Owner:** Baha

**Holds:** VyOS and switch commands, secrets removed

**Tasks:** B4 in [the plan](../../docs/plan.md)

## Machines

| Machine | Address | Network |
|---|---|---|
| zt-core | `10.1.60.10`, TACACS+ `10.1.60.30` | VLAN 60, VMnet11, switch e0/1 |
| apps | `10.1.70.10` | VLAN 70, VMnet12, switch e0/2 |
| logs | `10.1.90.10` | VLAN 90, VMnet13, switch e0/3 |
| VyOS-A | `172.16.1.2`, `.1` in each VLAN | VMnet10 to 14 |
| Switch | `10.1.60.2` | EVE-NG |

VyOS and the servers run in VMware, beside EVE-NG, so Windows Memory Integrity can stay on. Traffic between servers goes through VyOS.

## Deploy

- VyOS-A: load `vyos-a.stage1.txt`, then `vyos-a.stage2.example` with the real IPsec keys, then `vyos-a.stage3.txt`, then `vyos-a.stage4.txt` (time). Each time: `configure`, paste, `compare`, `commit`, `save`.
  Router already in use: add the fifth card (VMnet14, `eth4`) and type `delete firewall` before stage 1.
- `switch.cfg.example`: replace `CHANGE_ME_*` first.
- `sw-a.security.txt`: the switch protections, to load after it. See [switch security](../../docs/switch-security.md).
- The local backup account `secours` was tested on 30 December, with the TACACS+ server stopped: [screenshot](../../tests/evidence/switch-site-a/4-local-backup.png).

## Check

From `zt-core`: `ping 10.1.70.10` is blocked, `curl http://10.1.70.10:8001/` answers.
