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

## Do not turn on Windows forwarding yet

The routers only reach each other if Windows forwards packets between `wg0` and the network of VyOS. **Forwarding also lets the other PCs send packets into your home network**, even when it is off on your home network card.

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

`AllowedIPs` does not help here: it limits who may send, not where the packets go. We need a fix, tested the same way, before the real tunnel forwards anything.

Not tested yet: a ping to VyOS-B itself, and a real teammate over the Internet.

Evidence: [tests/evidence/f1-wireguard](../tests/evidence/f1-wireguard/).
