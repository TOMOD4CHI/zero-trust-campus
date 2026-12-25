# Underlay

**Owner:** Frozedy

**Holds:** WireGuard templates (`*.conf.example`) and host firewall rules

**Tasks:** F1 in [the plan](../docs/plan.md)

## Deploy

**WireGuard:** in the Windows app, choose "Add empty tunnel", name it `wg0`, and copy in the matching `wg0-frozedy-*.conf.example`. Keep the `PrivateKey` line the app created. If you are the hub, forward UDP 51820 on your router.

**IPsec:** one file per site, `sites/site-<x>/vyos-<x>.stage2.example`. It goes on top of that site's stage 1.

1. Agree on three keys, one per link, for example with `openssl rand -hex 16`. Share them privately, never in the repo.
2. Replace `PSK_A_B`, `PSK_A_C` and `PSK_B_C` in your file.
3. In VyOS, type `configure`, paste the file, then `commit` and `save`.

Both ends start the tunnel on purpose. With only one end starting it, a restart of the other end left it down.

## Check

1. On VyOS, `show vpn ipsec sa` shows both tunnels `up` with `AES_GCM_16_256`.
2. From Site B, `sudo ping -I 10.2.10.1 10.1.10.1` answers. Change the numbers for the other sites.
3. On the path between the sites, `tcpdump` shows only ESP and UDP 500/4500, and no `10.x` address.

Tested on 25 December 2026 with three VyOS 2026.11 routers in VirtualBox and a plain Linux router between them. **Not yet tested over the real WireGuard link.** Screenshots: [tests/evidence/f3-ipsec](../tests/evidence/f3-ipsec/).
