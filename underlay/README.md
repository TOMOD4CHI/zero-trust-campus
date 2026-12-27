# Underlay

**Owner:** Frozedy

**Holds:** the WireGuard gateways, the hub, and their firewalls

**Tasks:** F1 in [the plan](../docs/plan.md)

## Deploy

WireGuard plays the Internet between our homes. It runs on a **gateway** outside the campus, never on a campus router: VyOS has no card on a real network. Windows forwards nothing.

```
VyOS ── isolated network ── gateway ── NAT ── Internet ── hub (Shino's laptop) ── the other sites
172.16.x.2              172.16.x.1 │ 10.200.0.x
```

| | Site A | Site B | Site C |
|---|---|---|---|
| Gateway | EVE-NG VM | EVE-NG VM | The laptop, also the hub |
| WireGuard address | `10.200.0.1` | `10.200.0.2` | `10.200.0.3` |
| Address towards VyOS | `172.16.1.1` | `172.16.2.1` | `172.16.3.1` |

| File | Use |
|---|---|
| `gateway/setup.sh` | Prepares the gateway of Site A or B |
| `gateway/ztc-gateway.nft`, `gateway/wg0.conf.example` | Its firewall and tunnel, filled in by `setup.sh` |
| `hub/ztc-hub.nft`, `hub/wg0.conf.example` | The same for the hub |

**Gateway, Sites A and B**, as root on the EVE-NG VM:

1. The EVE-NG VM needs one card with Internet access (NAT) and one on VyOS's outside network. Site B: Cloud1. Site A: add a card on VMnet10.
2. Remove `172.16.x.1` from the Windows PC: two machines can't share an address.
3. Copy the `gateway` folder to the VM, then run it with the hub's public key and address, which Shino sends privately:

   ```
   bash setup.sh b HUB_PUBLIC_KEY HUB_ADDRESS
   ```

   Site A uses `a`. If VyOS's outside network is not on `pnet1`, add the card's name at the end.
4. Send Shino the **public** key it prints. The private key never leaves the VM.
5. When Shino has added it: `systemctl enable --now wg-quick@wg0`. It also starts with the VM.

The firewall loads before the tunnel. If it fails, the tunnel does not start. Never run `apt upgrade` on EVE-NG: it has its own kernel.

**EVE-NG also upgrades itself:** Ubuntu's automatic updates are on by default. Turn them off before anything else:

```
systemctl disable --now unattended-upgrades apt-daily.timer apt-daily-upgrade.timer
```

**Hub**, on the laptop: forward UDP 51820 on the home router to the laptop, and open it on the laptop's firewall. Create `/etc/wireguard/wg0.key`, copy the two `hub/` files to `/etc/wireguard/`, name the config `wg0.conf` and put both public keys in it. Then start it like the gateways.

**Site C on the hub:** its packets cross from `virbr-cwan`, the libvirt network of VyOS-C, to `wg0`. Two other firewalls of the laptop refuse that:

1. firewalld, for packets going to VyOS-C (`172.16.3.2`):

   ```
   firewall-cmd --permanent --new-policy=hub-to-site-c
   firewall-cmd --permanent --policy=hub-to-site-c --add-ingress-zone=dmz
   firewall-cmd --permanent --policy=hub-to-site-c --add-egress-zone=libvirt
   firewall-cmd --permanent --policy=hub-to-site-c --add-rich-rule='rule family="ipv4" source address="172.16.0.0/16" destination address="172.16.3.2" accept'
   firewall-cmd --reload
   ```

2. libvirt, in both directions, because `campus-wan` is an isolated network. Shut down the EVE-NG VM, then `virsh net-edit campus-wan` and add this line under `<uuid>`. libvirt then leaves this network to the other firewalls:

   ```xml
   <forward mode='open'/>
   ```

   Also add `zone='libvirt'` inside the `<bridge ...>` line, so that the card always gets its firewalld zone. Then `virsh net-destroy campus-wan` and `virsh net-start campus-wan`.

**GNOME disconnects the tunnel at a restart** if NetworkManager manages it. Create `/etc/NetworkManager/conf.d/90-ztc.conf`, then `systemctl reload NetworkManager`:

```
[keyfile]
unmanaged-devices+=interface-name:wg0,interface-name:virbr-cwan
```

All of this survives a restart of the laptop, checked on 27 December.

`ztc-hub.nft` still decides: only ping and IPsec pass.

**If the hub's public IP changes:** on both gateways, edit `Endpoint` in `/etc/wireguard/wg0.conf`, then `systemctl restart wg-quick@wg0`. The campus routers don't change.

**IPsec:** one file per site, `sites/site-<x>/vyos-<x>.stage2.example`. It goes on top of that site's stage 1.

1. Agree on three keys, one per link, for example with `openssl rand -hex 16`. Share them privately, never in the repo.
2. Replace `PSK_A_B`, `PSK_A_C` and `PSK_B_C` in your file.
3. In VyOS, type `configure`, paste the file, then `commit` and `save`.

Both ends start the tunnel on purpose. With only one end starting it, a restart of the other end left it down.

## Check

**WireGuard:**

| Where | Command | Expected |
|---|---|---|
| Gateway | `ping -c 3 10.200.0.3` | Replies: the hub |
| VyOS-B | `ping 172.16.1.2 count 3` | Replies: the other site's router |
| Gateway | `nft list table inet ztc_gateway \| grep counter` | The drops, counted |

If the ping to the hub fails, compare the public keys first: WireGuard ignores a wrong key without any message.

**The home network must stay closed.** `bash gateway/test-home-leak.sh YOUR_HOME_ROUTER` on the gateway guides the test and gives the verdict. By hand: on the gateway, `tcpdump -nni pnet0 host YOUR_HOME_ROUTER`. On VyOS, add a route to your home network through `172.16.x.1`, ping your home router, then delete the route. Expected: 0 packets captured, and the drop counter goes up.

**IPsec:**

1. On VyOS, `show vpn ipsec sa` shows both tunnels `up` with `AES_GCM_16_256`.
2. From Site B, `sudo ping -I 10.2.10.1 10.1.10.1` answers. Change the numbers for the other sites.
3. On the path between the sites, `tcpdump` shows only ESP and UDP 500/4500, and no `10.x` address.

**Tested on 26 December 2026**, on Shino's laptop, with no WireGuard inside any VyOS:

| Part | In the test |
|---|---|
| Site A | VyOS-A with the three stage files of the repo, behind a gateway in a Linux network namespace |
| Site B | VyOS-B with its three stage files, in a real EVE-NG 6 VM that is also its gateway |
| Hub | The laptop, with the files of `hub/` |
| Site C | VyOS-C with its three stage files, in EVE-NG on the laptop. Tested with Site A only |

| Check | Result |
|---|---|
| 31 access rules from the Site B networks | 31 of 31 pass |
| A site opens SSH on the hub | Blocked |
| VyOS-A pings the home network behind its gateway | 5 lost of 5 ([screenshot](../tests/evidence/eve_ng_wireguard_setup/no_home_net_leaks.png)), 0 packets captured on that side |
| The same test on the real Site A, 27 December (`test-home-leak.sh`) | 5 pings reached the gateway, 5 dropped, 0 left towards the home ([screenshot](../tests/evidence/home-leak/site-a.png)) |
| Restart of the EVE-NG VM | The gateway comes back by itself |
| The laptop, staff PC of Site C (`10.3.40.10`), opens Envoy and the posture collector | Both answer, and a 300 kB page arrives whole ([screenshot](../tests/evidence/site-c-access/site_c_through_hub.png)) |
| The same laptop tries an app directly, TACACS+, and SSH on `zt-core` | Three timeouts |

The [screenshot of the 31 checks](../tests/evidence/eve_ng_wireguard_setup/stage3_checks.png) is from an earlier run of the same script, when the Site A lab router still had WireGuard inside. The run with both gateways gave the same result.

**Tested on 27 December 2026 from Site B, over the Internet:**

| Check | Result |
|---|---|
| IPsec from VyOS-B to Sites A and C | Both `up`, `AES_GCM_16_256` ([screenshot](../tests/evidence/f3-wireguard/1-tunnels-and-wire.png)) |
| `10.2.10.1` pings `10.3.10.1` and `10.1.10.1` | 3 of 3 each |
| `tcpdump` on `wg0` | Only ESP and IKE, no `10.1`, `10.2` or `10.3` address |
| Student PC in VLAN 20 opens `https://lms.campus.internal` | The Keycloak login page ([screenshot](../tests/evidence/g2-site-b/1-lms-login-page.png)) |

**From Site C, the same day:** the agent's reports reach the real collector, and `admin01` opens records ([evidence](../tests/evidence/scenario_03/)).

**Not tested yet:** a login from Site B. The three-router IPsec test of 25 December is in [tests/evidence/f3-ipsec](../tests/evidence/f3-ipsec/).

## Why Windows does not carry the tunnel

**Never turn on Windows forwarding.** With WireGuard on Windows, the routers only reach each other if Windows forwards packets between `wg0` and the network of VyOS. **Forwarding also lets the other PCs send packets into your home network**, even when it is off on your home network card.

Tested on 26 December 2026 on Windows 11, with a temporary tunnel and a VM playing a teammate:

| From the teammate | Result |
|---|---|
| Ping `10.200.0.2` and `172.16.2.1`, the hub | Replies |
| Ping `192.168.1.254`, the home router | No reply, **but the packets leave through the home network card** |

There is no reply only because the home router does not know the way back. A missing reply is not proof: capture on the home network card.

```
pktmon filter add -i 10.200.0.3
pktmon start --capture --comp nics
pktmon stop
```

`AllowedIPs` does not help here: it limits who may send, not where the packets go. This is why the gateway is a Linux machine with its own firewall.

Evidence: [tests/evidence/f1-wireguard](../tests/evidence/f1-wireguard/).
