# Site B, main campus

**Owner:** Frozedy

**Holds:** EVE topology and exported device configs, secrets removed

**Tasks:** F2 to F6 in [the plan](../../docs/plan.md)

## Deploy

| File | Use |
|---|---|
| `vyos-b.stage1.txt` | Router: VLANs, zones, default deny |
| `sw-b.txt` | Cisco IOL L2 switch. **Not tested yet** |
| `Site-B.unl` | EVE-NG lab: the router and three PCs |
| `sw-b-bridge.sh` | Makes the lab's `sw-b` network act as the VLAN switch, until we have the IOL image |
| `test-isolation.sh` | Tests the router without EVE-NG |

Boot VyOS Stream 2026.11 with `eth0` on the WAN side and `eth1` as the trunk. Type `configure`, paste `vyos-b.stage1.txt`, then `commit` and `save`.

## Check

**In EVE-NG**, tested on 25 December 2026 with EVE-NG 6.2.0-4:

1. Copy `Site-B.unl` to `/opt/unetlab/labs/` and start its four nodes.
2. On the EVE VM, run `bash sw-b-bridge.sh`. Run it again each time the lab restarts.
3. Give the PCs their addresses: `ip 10.2.20.10/24 10.2.20.1` (student), `ip 10.2.50.10/24 10.2.50.1` (guest), `ip 10.2.40.10/24 10.2.40.1` (staff).
4. Ping each gateway, then another VLAN. The gateway answers and the other VLAN times out.

The lab file has `accel=tcg` because Frozedy's PC has no nested virtualization: VyOS is emulated and takes more than 6 minutes to boot. It also needed `no_timer_check` in VyOS's boot options. With nested virtualization, change `tcg` to `kvm`.

**Without EVE-NG**, in VirtualBox:

1. Create two VMs from the VyOS live ISO (1 CPU, 1024 MB each), `vyos-b` and `clients`.
2. On both, put adapter 1 on the internal network `ztc-b-wan` and adapter 2 on `ztc-b-trunk`, with promiscuous mode set to "Allow All".
3. Load the config on `vyos-b`, then run `sudo bash test-isolation.sh` on `clients`. Reboot `clients` before running it again.
4. On `vyos-b`, run `sudo journalctl -k | grep zone_` to see the drops.

Expected: each PC pings its own gateway, no PC reaches another VLAN, and every line says `PASS`. Evidence for scenario 9 is in [tests/evidence/scenario-09](../../tests/evidence/scenario-09/) (`site-b-*.png`).
