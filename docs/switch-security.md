# Switch security

The routers filter what passes **between** VLANs. Two PCs in the same VLAN never cross a router, so only the switch can protect them from each other.

| Protection | Stops | How |
|---|---|---|
| Port security | Another PC plugged in place of ours, or thousands of false card addresses | One known card per port |
| VLAN hardening | A PC that tries to enter another VLAN | No trunk negotiation, no tag from a PC, unused native VLAN |
| DHCP snooping | A PC that gives false network settings to the others | Only the router's side may answer as a DHCP server |
| `login block-for` | Password guessing over SSH | A pause after 3 failures |

We use no DHCP: addresses are typed by hand. So DHCP snooping only blocks false servers.

## State

| | Site A (Baha) | Site B (Ayoub) | Site C (Saif) |
|---|---|---|---|
| Switch | Cisco, in EVE-NG | Linux bridge | Cisco, in EVE-NG |
| File | `sites/site-a/sw-a.security.txt` | `sites/site-b/sw-b-security.sh` | `sites/site-c/sw-c.security.txt` |
| Tested | **Yes, on 27 December**, on the real switch ([screenshots](../tests/evidence/switch-site-a/)) | **Yes, on 30 December**, on the real EVE-NG VM ([screenshot](../tests/evidence/switch-site-b/)) | **Yes, on 27 December**, on the real switch |
| `login block-for` | Yes | Yes, per account | In `sw-c.aaa.example`, not loaded yet |
| TACACS+ logins, local backup | **Yes**, in `switch.cfg.example`. Local backup tested on 30 December, server stopped ([screenshot](../tests/evidence/switch-site-a/4-local-backup.png)) | **Yes, on 31 December**, in `switch-aaa/` | Ready in `sw-c.aaa.example`, **not loaded yet** |

**Our Cisco image may not support everything.** It has no ARP inspection. Port security, VLAN hardening and DHCP snooping work on it: tested at Site C. A command can also be accepted and do nothing. A protection counts as done only when its attack fails.

## Before starting, Sites A and C

On the switch, these change nothing. `% Invalid input` means the image does not have the feature: skip that part and say so in the PR.

```
show port-security
show ip dhcp snooping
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

## Administrator logins

Over SSH, a switch asks the TACACS+ server first. `local` comes second: the account `secours` works only when the server does not answer. The console always uses `secours`.

| Switch | Address | Server |
|---|---|---|
| Site A | `10.1.60.2` | `10.1.60.30`, port 49 |
| Site B | `10.2.10.2` | the same, through IPsec |
| Site C | `10.3.10.2` | the same, through IPsec |

Site B's path was tested on 31 December, from `10.2.10.2` to the real server ([output](../tests/evidence/f5-switch-aaa/site-b-path.txt)): the server knows this address and our key. The Cisco lines were not run at Site B, which has no Cisco image.

### Site B, the Linux bridge

`sites/site-b/switch-aaa/setup.sh` gives the bridge an SSH login at `10.2.10.2`, in its own network, with its own settings: the logins of the EVE-NG VM don't change. Behind it, `sw-cli` offers a few Cisco-like commands and asks the server before each one.

1. Copy the folder to the EVE-NG VM, after `sw-b-bridge.sh`.
2. Put the TACACS+ key in `/etc/sw-b/tacacs.key`, then run `bash setup.sh on`, at each start of the lab.
3. The first time, run `passwd secours`.
4. Test: `SECOURS='...' bash test-aaa.sh full`.

Results on 31 December ([output](../tests/evidence/f5-switch-aaa/site-b-switch.txt), [screenshot](../tests/evidence/f5-switch-aaa/site-b-switch.png)):

| Test | Result |
|---|---|
| SSH as `itadm01` with its real password, then `configure terminal` | Allowed ([screenshot](../tests/evidence/f5-switch-aaa/site-b-real-logins.png)) |
| SSH as `noc01` with its real password: `show version`, then `configure terminal` | Allowed, then refused |
| `secours`, server on | Refused |
| `secours`, server cut | Allowed |
| `secours`, right password after three wrong ones | Refused, then allowed 2 minutes later |

The block is per account, not for the whole switch as on Cisco. Only VLAN 15 can reach this SSH, so only an IT admin PC could block an account on purpose. The console of the VM is the last resort. Port changes are lost at the next start, when `sw-b-bridge.sh` sets the ports again.

### Site C, and any Cisco switch

To load a file, use the console and keep it open. The first `ssh` may need the old algorithms of this image: `-oKexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa -c aes128-cbc`. Then, from the IT admin PC (`10.2.15.10`):

| # | Test | Expected |
|---|---|---|
| 1 | SSH as `itadm01`, then `configure terminal` | Allowed |
| 2 | SSH as `noc01`: `show vlan brief`, then `configure terminal` | Allowed, then refused |
| 3 | SSH as `secours`, server on | **Refused**: the server answers, so the local account is not used |
| 4 | From the console: `tacacs server ZT-CORE`, `address ipv4 10.1.60.31`. SSH as `secours` | Allowed after a few seconds: the backup works |
| 5 | Put `address ipv4 10.1.60.30` back, then test 1 again | Allowed |

## Prove it

Take a screenshot of the counter **before and after** each attack.

| Protection | Attack, only on our own lab | Expected | Counter |
|---|---|---|---|
| Port security | Site C, on `e0/1`: `shutdown`, `do clear port-security sticky interface e0/1`, `no switchport port-security mac-address sticky`, `switchport port-security mac-address 0000.0000.0001`, `no shutdown`. The student PC is now a stranger. **Wait 40 seconds** before the ping: a port that comes up blocks everything for 30 | It no longer pings `10.3.20.1`, and the counter goes up | `show port-security interface e0/1` |
| DHCP snooping | On the router: `monitor traffic interface eth1.40 filter 'udp port 67'`. From a real PC of that VLAN, before and after: `sudo python3 tests/l2-attack.py dhcp CARD` | The router sees the first offer, not the second | `show ip dhcp snooping statistics` |
| VLAN hardening | None: read the setting | Native VLAN 999, negotiation off | `show interfaces e0/0 switchport` |
| `login block-for` | Three wrong passwords over SSH | `Quiet-Mode` | `show login` |

Evidence of Site C: [port security](../tests/evidence/port_security/), [DHCP snooping](../tests/evidence/dhcp_snooping/) and [VLAN hardening](../tests/evidence/vlan_hardening/).

Put the normal settings back after each one. For Site B, `status` gives the three counters.

## Limits

- **Site A:** VyOS-A and the servers also share VMware networks. Their traffic does not all cross the Cisco switch, which can only protect what crosses it.
- **The first card seen is trusted.** Turn the protections on when only our own PCs are plugged in.
- **No ARP inspection:** our Cisco image does not support it, so we left it out everywhere. A PC can still say "I am the router" to the others in its VLAN and receive their traffic. HTTPS keeps that traffic unreadable, and it still cannot enter another VLAN.
- **A card address can be copied.** These protections slow an attacker down. The device certificate is what proves a PC's identity.
- **Not done:** 802.1X, which checks who is on each port. It needs a RADIUS server.

## Undo

```
no ip dhcp snooping
interface range e0/1 - 3
 no switchport port-security
```

At Site A, also `no login block-for`.
