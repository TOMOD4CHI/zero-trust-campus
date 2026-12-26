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

**Hub**, on the laptop: forward UDP 51820 on the home router to the laptop, and open it on the laptop's firewall. Create `/etc/wireguard/wg0.key`, copy the two `hub/` files to `/etc/wireguard/`, name the config `wg0.conf` and put both public keys in it. Then start it like the gateways.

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

**The home network must stay closed.** On the gateway, `tcpdump -nni pnet0 host YOUR_HOME_ROUTER`. On VyOS, add a route to your home network through `172.16.x.1`, ping your home router, then delete the route. Expected: 0 packets captured, and the drop counter goes up.

**IPsec:**

1. On VyOS, `show vpn ipsec sa` shows both tunnels `up` with `AES_GCM_16_256`.
2. From Site B, `sudo ping -I 10.2.10.1 10.1.10.1` answers. Change the numbers for the other sites.
3. On the path between the sites, `tcpdump` shows only ESP and UDP 500/4500, and no `10.x` address.

**Tested on 26 December 2026**, on Shino's laptop: a real EVE-NG 6 VM as Site B's gateway, VyOS-B inside EVE-NG with the three stage files of the repo, an older lab router as Site A, and the laptop as hub. 31 of 31 access checks pass ([screenshot](../tests/evidence/eve_ng_wireguard_setup/stage3_checks.png)), the gateway sees only ESP, and VyOS-B can't reach the home network. Installed with `setup.sh`, the gateway comes back by itself after a restart of the VM, and the checks pass again.

**Limit of this test:** the Site A lab router ran WireGuard inside VyOS, which this design forbids. So it proves the gateway of Site B only.

The hub's files were tested in containers only, with real WireGuard.

**Not tested yet:** the gateway of Site A with a real VyOS, `hub/` on the laptop, Baha's and Frozedy's PCs over the Internet, the real Envoy (a small web server played it), and Site C through the hub. The three-router IPsec test of 25 December is in [tests/evidence/f3-ipsec](../tests/evidence/f3-ipsec/).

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
