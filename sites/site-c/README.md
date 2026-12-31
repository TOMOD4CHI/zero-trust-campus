# Site C, annex

**Owner:** Saif

**Holds:** EVE topology and exported device configs, secrets removed

**Tasks:** S6 in [the plan](../../docs/plan.md)

**State on 27 December:** stages 1 to 3 run with the real Sites A and B through IPsec. The laptop is a staff PC in VLAN 40, and `admin01` opens records from it. Stage 4, the time server, is not loaded yet.

| File | Use |
|---|---|
| `Site-C.unl` | EVE-NG lab: router, switch, one student PC and one guest PC |
| `vyos-c.stage1.txt` | Router: VLANs, zones, default deny |
| `vyos-c.stage2.example` | Router: IPsec tunnels, to load after stage 1 with the real keys |
| `vyos-c.stage3.txt` | Router: what Site C may reach in the datacenter, to load after stage 2 |
| `vyos-c.stage4.txt` | Router: the campus time server, to load after stage 3 |
| `sw-c.txt` | Cisco IOL L2 switch |
| `sw-c.security.txt` | Its protections, to load after it. See [switch security](../../docs/switch-security.md) |
| `sw-c.aaa.example` | Its administrator logins with TACACS+ and a local backup. **Not loaded yet**, steps in [switch security](../../docs/switch-security.md#administrator-logins) |

## Deploy

**1. EVE-NG VM.** 4 GB of RAM, 2 processors, nested virtualization, and three network cards on the PC (virt-manager):

| Card | Network | In EVE | Used for |
|---|---|---|---|
| 1 | `default` (NAT) | Cloud0, `pnet0` | EVE's web page |
| 2 | `campus-wan`, isolated, PC = `172.16.3.1/24` | Cloud1, `pnet1` | VyOS `eth0`, outside |
| 3 | `campus-lan`, isolated, PC = `10.3.40.10/24` | Cloud2, `pnet2` | The laptop, staff PC in VLAN 40 |

For `campus-lan`, `virsh net-edit campus-lan` needs these lines before `</network>`. They apply when the network restarts, with the EVE-NG VM off:

```xml
<dns enable='no'/>
<ip address='10.3.40.10' netmask='255.255.255.0'/>
<route family='ipv4' address='10.1.0.0' prefix='16' gateway='10.3.40.1'/>
<route family='ipv4' address='10.3.0.0' prefix='16' gateway='10.3.40.1'/>
```

Not `10.0.0.0/8`: on a Wi-Fi that uses `10.x` addresses, it could cut the laptop's Internet.

**2. Images.** They are not in Git. The names must match the lab file:

- VyOS Stream 2026.11, installed in `/opt/unetlab/addons/qemu/vyos-2026.11/`
- `i86bi_linux_l2-adventerprisek9-15.1a.bin` and its licence, in `/opt/unetlab/addons/iol/bin/`

**3. Lab.** Copy `Site-C.unl` to `/opt/unetlab/labs/`, then start its four nodes.

**4. Router.** Log in, type `configure`, paste `vyos-c.stage1.txt`, then `commit`, `save` and `exit`. If the console loses characters, paste one block at a time.

**5. Switch.** Type `enable`, then `configure terminal`, and paste `sw-c.txt`.

**6. PCs.** In each console, then `save`:

| PC | VLAN | Command |
|---|---|---|
| student | 20 | `ip 10.3.20.10/24 10.3.20.1` |
| guest | 50 | `ip 10.3.50.10/24 10.3.50.1` |

## Check

On the router, `show interfaces` lists `172.16.3.2/24` on `eth0` and `10.3.<vlan>.1/24` on `eth1.10` to `eth1.50`.

| From | Command | Expected |
|---|---|---|
| student | `ping 10.3.20.1` | Replies: its own gateway |
| guest | `ping 10.3.50.1` | Replies: its own gateway |
| guest | `ping 10.3.20.10` | **Timeout**: scenario 9 |
| The laptop | `ping 10.3.40.1` | Replies: its own gateway |
| The laptop | `ping 10.3.20.10` | **Timeout**: staff cannot reach students |
| The laptop | `ip route get 1.1.1.1` | The home Internet, not `virbr-clan` |
| The PC | `ping 172.16.3.2` | Replies |
| The PC | `ssh vyos@172.16.3.2` | **Timeout**: the router accepts only ping |

Check the gateways first: a timeout proves nothing if the PC is not connected.

Each blocked packet leaves a line on the router, with the zone it tried to enter:

```
sudo journalctl -k --no-pager | grep zone_STUDENTS | tail -5
```

Evidence for scenario 9 is in [tests/evidence/scenario-09](../../tests/evidence/scenario-09/): `timeout_intervlan.png` (the guest) and `vyos_logs.png` (the router).

## Good to know

- **No default route, on purpose.** The router only knows the way to the other sites, so nothing goes out to the Internet or to the home network.
- **Stage 2** loads on top of stage 1 without error on VyOS 2026.11. The tunnels stay down until the other sites are reachable through WireGuard.
- **The staff PC is the real laptop**, on switch port `e0/3`. A new port waits about 30 seconds before it passes traffic.
