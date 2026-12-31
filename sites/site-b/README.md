# Site B, main campus

**Owner:** Ayoub

**Holds:** EVE topology and exported device configs, secrets removed

**Tasks:** F2 to F6 in [the plan](../../docs/plan.md)

## Deploy

| File | Use |
|---|---|
| `vyos-b.stage1.txt` | Router: VLANs, zones, default deny |
| `vyos-b.stage2.example` | Router: IPsec tunnels, to load after stage 1 with the real keys |
| `vyos-b.stage3.txt` | Router: what Site B may reach, to load after stage 2 |
| `vyos-b.stage4.txt` | Router: the campus time server, to load after stage 3 |
| `vyos-b.stage5.example` | Router: TACACS+ logins. Loaded and tested with the real server |
| `portal/` | Public portal in the DMZ: the page and the nginx config |
| `sw-b.txt` | Cisco IOL L2 switch. **Not tested yet** |
| `switch-aaa/` | Administrator logins of this bridge: TACACS+, local backup, block after 3 failures. See [switch security](../../docs/switch-security.md#administrator-logins) |
| `sw-b.aaa.example` | The same logins with TACACS+ and a local backup, for the day a Cisco switch replaces the bridge |
| `Site-B.unl` | EVE-NG lab: the router and three PCs |
| `sw-b-bridge.sh` | Makes the lab's `sw-b` network act as the VLAN switch, until we have the IOL image. It also plugs in the real PCs and the portal server |
| `sw-b-security.sh` | Switch protections for this bridge. See [switch security](../../docs/switch-security.md) |
| `test-switch-security.sh` | Attacks the bridge before and after them, in a container |
| `test-isolation.sh` | Tests stage 1 without EVE-NG |
| `test-access/` | Tests stage 3 and the portal without EVE-NG |

Boot VyOS Stream 2026.11 with `eth0` on the WAN side and `eth1` as the trunk. Type `configure`, paste `vyos-b.stage1.txt`, then `commit` and `save`.

Then load `vyos-b.stage2.example`, with the real keys inside. After it, load `vyos-b.stage3.txt` and `vyos-b.stage4.txt` the same way. If a commit prints `Commit failed`, don't save.

**A router that keeps its config, in EVE-NG:** the live ISO forgets everything at power-off. In VirtualBox, install VyOS on a disk, load the four stages and `save`. Then, on the EVE VM, `qemu-img convert -f vdi -O qcow2` that disk to `/opt/unetlab/addons/qemu/vyos-2026.11/virtioa.qcow2`, and wipe the node. VyOS also remembers the PCI slot of each card, and EVE-NG uses other slots than VirtualBox: before the first start, mount the disk with `qemu-nbd` and change `enp0s3` to `enp0s2`, then `enp0s8` to `enp0s3`, in `/config/interface-mapping.json` and `/etc/systemd/network/10-vyos-eth*.link`. Otherwise `eth1` never appears and the config does not load. **This disk holds the real IPsec keys: never share it.**

**The router beside EVE-NG:** without nested virtualization, VyOS takes 17 minutes to boot inside EVE-NG and freezes when the PC is busy. As its own VirtualBox VM it boots in about 2 minutes. Give it **one processor** (the EVE VM and the PCs too: with two, they froze on this PC) and two cards: the network of the EVE VM's card 2 (`ztc-b-wan`), then `ztc-b-router`, which is also the EVE VM's card 6 (`eth5`), all in promiscuous mode "Allow All". Start only the PCs of the lab, not its router, then run `sw-b-bridge.sh`.

**TACACS+ on VyOS, tested on 30 December 2026** on an isolated copy of VyOS-B, with the repo's server and a test key. VyOS reads the privilege level at login and never asks the server about each command:

| `noc01` on VyOS | Level 15, the server today | Level 1 on the routers |
|---|---|---|
| `show version` | yes | yes |
| Reads the keys in `config.boot` | **yes** | no |
| Changes the config | **yes** | no |
| `sudo` | **yes** | no |

`itadm01` keeps every right in both cases, and the local account still works with the server stopped ([screenshot](../../tests/evidence/f5-tacacs/1-noc01-on-vyos.png)). **Stage 5 is loaded on the real VyOS-B** with the real key ([screenshot](../../tests/evidence/f5-tacacs/2-vyos-b-stage5.png)), and the local account still logs in while the server is out of reach. **Tested on 31 December with the real server**, corrected by Baha: `itadm01` enters `configure` ([screenshot](../../tests/evidence/f5-tacacs/3-itadm01-real-server.png)), `noc01` is refused ([screenshot](../../tests/evidence/f5-tacacs/4-noc01-real-server.png)). The correction, in `tac_plus-ng.cfg`:

1. Remove `10.255.0.2/32` and `10.255.0.6/32` from `device reseau`: an address may appear only once.
2. Add a device with the same key and only the routers:

   ```
   device routeurs {
       address = 10.1.60.1/32, 10.2.10.1/32, 10.3.10.1/32, 10.255.0.2/32, 10.255.0.6/32
       key = "..."
   }
   ```

3. In `profile noc`, replace the first line with:

   ```
   if (cmd == "") { if (device == routeurs) set priv-lvl = 1 else set priv-lvl = 15 permit }
   ```

**Real machines**, each in its own VirtualBox VM on Ubuntu 24.04, with one card on an internal network:

| VM | Address | Internal network | EVE VM card | VLAN |
|---|---|---|---|---|
| Student PC, `STU-PC-01` | `10.2.20.10` | `ztc-b-vlan20` | 3 (`eth2`) | 20 |
| IT admin PC, `IT-PC-01` | `10.2.15.10` | `ztc-b-vlan15` | 4 (`eth3`) | 15 |
| Portal server | `10.2.80.10` | `ztc-b-vlan80` | 5 (`eth4`) | 80 |

Set these three cards of the EVE VM to promiscuous mode "Allow All". `sw-b-bridge.sh` puts each one in its VLAN. Don't give the simulated `student` the same address as the real one.

**Portal**, on a Linux server with nginx at `10.2.80.10/24`, gateway `10.2.80.1`:

1. Create the key and the request there. The key never leaves the server:

   ```
   sudo mkdir -p /etc/ssl/portal /var/www/portal && cd /etc/ssl/portal
   sudo openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj "/CN=portal.campus.internal" -addext "subjectAltName=DNS:portal.campus.internal" -keyout portal.key -out portal.csr
   ```

2. Send only `portal.csr` to the owner of the CA, and put the `portal.crt` you get back in the same folder.
3. Copy `portal/index.html` to `/var/www/portal/` and `portal/nginx.conf` to `/etc/nginx/conf.d/portal.conf`, then run `sudo nginx -t && sudo systemctl reload nginx`.

   Done on 30 December with the certificate signed by the campus CA ([screenshot](../../tests/evidence/site-b-portal/1-guest-opens-portal.png)).

## Check

**In EVE-NG**, tested on 25 December 2026 with EVE-NG 6.2.0-4:

1. Copy `Site-B.unl` to `/opt/unetlab/labs/` and start its four nodes.
2. On the EVE VM, run `bash sw-b-bridge.sh`. Run it again each time the lab restarts.
3. Give the PCs their addresses: `ip 10.2.20.10/24 10.2.20.1` (student), `ip 10.2.50.10/24 10.2.50.1` (guest), `ip 10.2.40.10/24 10.2.40.1` (staff).
4. Ping each gateway, then another VLAN. The gateway answers and the other VLAN times out.

The lab file has `accel=tcg` because Ayoub's PC has no nested virtualization: VyOS is emulated and takes more than 6 minutes to boot. It also needed `no_timer_check` in VyOS's boot options. With nested virtualization, change `tcg` to `kvm`.

**Without EVE-NG**, in VirtualBox:

1. Create two VMs from the VyOS live ISO (1 CPU, 1024 MB each), `vyos-b` and `clients`.
2. On both, put adapter 1 on the internal network `ztc-b-wan` and adapter 2 on `ztc-b-trunk`, with promiscuous mode set to "Allow All".
3. Load the config on `vyos-b`, then run `sudo bash test-isolation.sh` on `clients`. Reboot `clients` before running it again.
4. On `vyos-b`, run `sudo journalctl -k | grep zone_` to see the drops.

Expected: each PC pings its own gateway, no PC reaches another VLAN, and every line says `PASS`. Evidence for scenario 9 is in [tests/evidence/scenario-09](../../tests/evidence/scenario-09/) (`site-b-*.png`).

**Stage 3 and the portal**, tested on 26 December 2026 in VirtualBox with four VMs from the VyOS live ISO, and simple listeners in place of Site A's services:

1. Create the VMs with these internal networks, one adapter each, in this order:

   | VM | Adapters |
   |---|---|
   | `servers` | `ztc-a-wan`, `ztc-b-wan`, `ztc-a-core`, `ztc-a-apps`, `ztc-a-mon`, `ztc-a-mgmt` |
   | `vyos-a` | `ztc-a-wan`, `ztc-a-core`, `ztc-a-apps`, `ztc-a-mon`, `ztc-a-mgmt` |
   | `vyos-b` | `ztc-b-wan`, `ztc-b-trunk` |
   | `clients` | `ztc-b-trunk`, promiscuous mode "Allow All" |

2. Copy `test-access/listen.py` and `servers.sh` to `/tmp` on `servers`, and run `sudo bash /tmp/servers.sh`.
3. Copy the other files of `test-access/`, `listen.py`, `portal/index.html` and `portal/nginx.conf` (as `portal.conf`) to `/tmp` on `clients`, and run `sudo bash /tmp/pcs.sh`.
4. Load stages 1, 2 and 3 on both routers, with the same test key at both ends.
5. On `clients`, run `sudo python3 /tmp/access.py`. Expected: `28 of 28 pass`. Before stage 3, it is 12.

Evidence: [tests/evidence/site-b-access](../../tests/evidence/site-b-access/).
