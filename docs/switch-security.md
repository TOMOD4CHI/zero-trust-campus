# Switch security

The routers filter what passes **between** VLANs. Two PCs in the same VLAN never cross a router, so only the switch can protect them from each other.

| Protection | Stops | How |
|---|---|---|
| Port security | Another PC plugged in place of ours, or thousands of false card addresses | One known card per port |
| VLAN hardening | A PC that tries to enter another VLAN | No trunk negotiation, no tag from a PC, unused native VLAN |
| DHCP snooping | A PC that gives false network settings to the others | Only the router's side may answer as a DHCP server |
| ARP inspection | A PC that says "I am the router" and receives the others' traffic | Each PC may only claim its own address |
| `login block-for` | Password guessing over SSH | A pause after 3 failures |

We use no DHCP: addresses are typed by hand. So DHCP snooping only blocks false servers, and ARP inspection needs a written list of addresses.

## State

| | Site A (Baha) | Site B (Frozedy) | Site C (Shino) |
|---|---|---|---|
| Switch | Cisco, in EVE-NG | Linux bridge | Cisco, in EVE-NG |
| File | `sites/site-a/sw-a.security.txt` | `sites/site-b/sw-b-security.sh` | `sites/site-c/sw-c.security.txt` |
| Tested | **No** | In a container, with real attacks. Not on the real EVE-NG VM | **No** |
| `login block-for` | Yes | No SSH on this switch | No SSH on this switch |

**Our Cisco image may not support everything.** Some people report that DHCP snooping and ARP inspection do not work in EVE-NG. A command can also be accepted and do nothing. A protection counts as done only when its attack fails.

## Before starting, Sites A and C

On the switch, these change nothing. `% Invalid input` means the image does not have the feature: skip that part and say so in the PR.

```
show port-security
show ip dhcp snooping
show ip arp inspection
show mac address-table
show login
```

Then paste the file **one part at a time**. After each part, check that the PCs still ping their router.

## Site B

Start the lab, run `sw-b-bridge.sh`, then:

```
bash sw-b-security.sh on
```

While it waits, make each PC ping its router: it learns their cards. A port whose PC is off stays closed: start the PC, then run it again. The simulated `student` must use `10.2.20.11`, because the real PC has `10.2.20.10`. Run it again at each start of the lab. `status` shows the blocked packets, and `off` removes everything.

When a Cisco switch replaces the bridge, `sw-c.security.txt` is the model.

## Prove it

Take a screenshot of the counter **before and after** each attack.

| Protection | Attack, only on our own lab | Expected | Counter |
|---|---|---|---|
| Port security | Site C, on `e0/1`: `shutdown`, `no switchport port-security mac-address sticky`, `switchport port-security mac-address 0000.0000.0001`, `no shutdown`. The student PC is now a stranger | It no longer pings `10.3.20.1` | `show port-security interface e0/1` |
| ARP inspection | Site C, on the student PC: `ip 10.3.20.66/24 10.3.20.1`, then `ping 10.3.20.1` | No answer | `show ip arp inspection statistics` |
| DHCP snooping | From a real PC: `sudo python3 tests/l2-attack.py dhcp CARD` | The offer is dropped | `show ip dhcp snooping statistics` |
| VLAN hardening | None: read the setting | Native VLAN 999, negotiation off | `show interfaces e0/0 switchport` |
| `login block-for` | Three wrong passwords over SSH | `Quiet-Mode` | `show login` |

Put the normal settings back after each one. For Site B, `status` gives the four counters.

## Limits

- **Site A:** VyOS-A and the servers also share VMware networks. Their traffic does not all cross the Cisco switch, which can only protect what crosses it.
- **The first card seen is trusted.** Turn the protections on when only our own PCs are plugged in.
- **A card address can be copied.** These protections slow an attacker down. The device certificate is what proves a PC's identity.
- **Not done:** 802.1X, which checks who is on each port. It needs a RADIUS server.

## Undo

```
no ip arp inspection vlan 20,40,50
no ip dhcp snooping
interface range e0/1 - 3
 no switchport port-security
```

At Site A, use VLANs `60,70,90`, and `no login block-for`.
