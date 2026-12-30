# Zero Trust Campus: architecture

## 0. Overview

We simulate a faculty network in EVE-NG. Access to an application is decided on each request, from the user, the state of their device, and where and when they connect. Being inside the network gives no access.

```mermaid
flowchart LR
  subgraph INET["Simulated Internet (WireGuard between our 3 PCs)"]
    WG((WG hub))
  end
  subgraph A["Site A, datacenter (24 GB PC)"]
    FWA[VyOS-A firewall]
    ZT["ZT core<br/>Keycloak · Envoy · OPA<br/>Posture · TACACS+"]
    APP[Protected apps]
    MON[Monitoring]
  end
  subgraph B["Site B, main campus (16 GB PC)"]
    FWB[VyOS-B firewall]
    USERS[Students · Faculty · Staff<br/>Guests · IT admins]
    DMZ[DMZ portal]
    IDS[Suricata IDS]
  end
  subgraph C["Site C, annex (8 GB PC)"]
    FWC[VyOS-C firewall]
    LAP[Real laptop as endpoint]
  end
  FWA <== IPsec ==> FWB
  FWA <== IPsec ==> FWC
  FWB <== IPsec ==> FWC
  FWA --- WG
  FWB --- WG
  FWC --- WG
  FWA --- ZT --- APP
  FWA --- MON
  FWB --- USERS
  FWB --- DMZ
  FWB -. mirror .- IDS
  FWC --- LAP
```

- WireGuard connects our three homes, through a gateway at each site. For the campus, it plays the Internet.
- IPsec connects the three campus sites over it, like a faculty's own VPN.
- VyOS splits each site into VLANs and drops what is not allowed.
- For web applications, Keycloak logs the user in, OPA decides and Envoy applies the decision.
- TACACS+ controls who administers the routers and switches, and logs their commands.

---

## 1. Brief and fixed decisions

| Brief requirement | Our answer |
|---|---|
| Centralized identity for students, teachers, guests, admin staff, administrators | Keycloak realm `campus` (§7.3) + TACACS+ for network administrators (§8) |
| Strong authentication for sensitive resources | MFA + step-up via Keycloak LoA2 (§7.3) |
| Role-based access control (RBAC) | Roles in Keycloak, rules in OPA (§7.6, §9) |
| Access by identity, device state, connection context | OPA combines all three on each request (§7.4) |
| Segmented, secure infrastructure | VLANs + VyOS zones + IPsec (§4–§6) |
| Performance and security analysis | §12 |
| Report with tests and validation scenarios | §11 |

| Decision | Value |
|---|---|
| Simulator | EVE-NG Community, one EVE VM per student PC (mandatory) |
| Physical PCs | 3 PCs in different homes: 8 GB, 24 GB, 16 GB |
| PC-to-PC transport | WireGuard |
| Site-to-site VPN | IPsec IKEv2 between VyOS firewalls |
| Firewall | VyOS (light L3/L4 firewall + router + IPsec in one node) |
| Zero Trust core | Keycloak · Envoy · OPA · posture service · lab CA |
| Network device admin | TACACS+ (`tac_plus-ng`) |

---

## 2. Zero Trust

Zero Trust means that being on the right network, or having logged in once, is not enough: each access is checked, and checked again later.

The reference document is NIST SP 800-207. We use its vocabulary in the report:

| NIST component | Meaning | Our implementation |
|---|---|---|
| PE, Policy Engine | Decides | OPA |
| PA, Policy Administrator | Opens and closes the session once the PE decides | Shared between Envoy and Keycloak, which hold the sessions |
| PEP, Policy Enforcement Point | Blocks or lets through | Envoy for the applications, VyOS for the network, the devices themselves with TACACS+ |
| PIP, Policy Information Point | Gives facts to the PE | Keycloak (identity), posture service (device), lab CA (device identity), Suricata (threats), time and IP context |

The layers, from the outside in. Only the last one gives access to an application:

| Layer | Real-world meaning | Tool | What it does not do |
|---|---|---|---|
| Underlay | "The Internet" between sites | WireGuard | Doesn't authorize anyone; only carries site WAN addresses |
| Site-to-site VPN | The faculty's own encrypted links | IPsec | Doesn't authorize users; traffic inside still meets the firewall and the PEP |
| Segmentation | Coarse isolation of user groups | VLANs + VyOS zones | Doesn't know who the user is |
| Zero Trust access | Decision on each request | Keycloak, Envoy, OPA, posture | |

Why encrypt twice? WireGuard only replaces an Internet provider for the lab. IPsec is what the campus itself would use on a real Internet. `tcpdump` on `wg0` shows ESP and no campus address.

---

## 3. Sites and hardware allocation

One site per PC. The heavy services run on the 24 GB PC, the user networks on the 16 GB one, and a small annex on the 8 GB one.

EVE-NG emulates routers, switches and Linux machines and wires them together from a `.unl` lab file. It runs as a VM on each PC, so the PC needs nested virtualization.

| PC | Site | EVE VM budget | Main nodes | Owner |
|---|---|---|---|---|
| 24 GB | A, datacenter | ~13 GB / 6 vCPU | VyOS-A (1 GB), `zt-core` (6 GB), `apps` (1.5 GB), `mon` (1 GB, +1.5 GB at L2), L2 switch | Baha |
| 16 GB | B, main campus | ~9 GB / 4 vCPU | VyOS-B, L2 switch, endpoints per VLAN, DMZ portal, Suricata (2 GB, on demand) | Ayoub |
| 8 GB | C, annex | ~4 GB / 2 vCPU | VyOS-C (≤1 GB), L2 switch, VPCS; the real laptop is bridged into a VLAN | Saif |

The annex lets us check that the same user and device get the same answer from Site B and from Site C.

Every site uses the same WAN hand-off, so Site C can be imported onto the 16 GB PC if the 8 GB one struggles.

---

## 4. Addressing and naming

Each site has its own `/16`, and the third octet is the VLAN ID.

### 4.1 Campus prefixes: `10.<site>.<vlan>.0/24`

| VLAN | Zone | Site A `10.1.x` | Site B `10.2.x` | Site C `10.3.x` |
|---|---|---|---|---|
| 10 | MGMT: network devices | ✓ | ✓ | ✓ |
| 15 | ITADMIN: admin workstations | — | ✓ | — |
| 20 | STUDENTS | — | ✓ | ✓ |
| 30 | FACULTY | — | ✓ | ✓ |
| 40 | ADMIN: administrative staff | — | ✓ | ✓ |
| 50 | GUESTS | — | ✓ | ✓ |
| 60 | ZTCORE: Keycloak, Envoy, OPA, posture, TACACS+ | ✓ | — | — |
| 70 | APPS: protected backends | ✓ | — | — |
| 80 | DMZ: public portal | — | ✓ | — |
| 90 | MON: logs and monitoring | ✓ | — | — |

The DMZ is kept apart so that someone who breaks into the public portal is not in an internal network.

### 4.2 Underlay and WAN

| Network | Purpose |
|---|---|
| `10.200.0.0/24` | WireGuard overlay between the 3 PCs |
| `172.16.<site>.0/24` | Each site's "WAN": gateway `.1`, VyOS `eth0` `.2` |
| `10.255.0.0/24` | IPsec tunnel interfaces (`/30` per tunnel) |

The PCs and WireGuard only route `172.16.0.0/16`. Campus prefixes exist only inside IPsec, so a PC on WireGuard cannot go around the firewalls.

### 4.3 Names and time

- Domain `campus.internal` (not `.local`, which is reserved for mDNS). One DNS server (dnsmasq) on `zt-core`.
- Names: `auth.`, `lms.`, `teaching.`, `records.`, `finance.`, `netmgmt.`, `grafana.`, `posture.`, `portal.campus.internal`.
- One clock: chrony on `zt-core`, `10.1.60.123`. If the clocks drift, tokens and the age of device reports are judged wrongly. Guests cannot reach it.

---

## 5. Underlay: WireGuard and IPsec

WireGuard links the PCs and IPsec links the simulated sites over it. There is no NAT between the sites, so the services see the real client IP.

The IPsec tunnels are route-based: each one is a virtual interface (VTI) and we route the other sites' networks into it.

### 5.1 WireGuard (on a gateway, outside the campus)

- **Gateway:** the EVE-NG VM at Sites A and B, the laptop at Site C. The campus is isolated: no campus router has WireGuard or a card on a real network. Not on Windows either, because its forwarding opens the home network (see [underlay](../underlay/README.md)).
- **Hub:** Saif's laptop (8 GB). The home has a public IPv4, and the router forwards one UDP port (51820). Two known limits: traffic between Sites A and B crosses its ~2 Mbps upload, and if the laptop is off, no site reaches another. If the hub fails, a free-tier VPS can replace it; it would only ever see encrypted ESP.
- `AllowedIPs` contains only `10.200.0.0/24` and `172.16.0.0/16`. Never add a home network: all three probably use `192.168.1.0/24`.
- One key pair per peer, so revoking a peer means deleting one `[Peer]` block. `PersistentKeepalive = 25` for NAT traversal.
- The gateway's firewall (nftables) forwards only IKE/ESP/ping between `wg0` and VyOS. Everything else is dropped. It loads before the tunnel, or the tunnel does not start.
- Known limit: the gateway touches both sides, so its firewall is what keeps them apart.

A home behind CGNAT shares its public IP with other homes and cannot be the hub. To find out, compare the router's WAN address with `curl ifconfig.me`.

### 5.2 Connecting EVE to the PC

- The EVE VM's second NIC goes on an isolated virtual network (`172.16.<site>.0/24`). Inside EVE it appears as `Cloud1`, which connects to VyOS `eth0`.
- The EVE management interface (`pnet0`) is never connected to campus nodes. Peers reach each other's EVE UI only through an SSH tunnel.
- `zt-core` gets temporary Internet (`Cloud0`, NAT) to pull Docker images, and is disconnected before testing.

### 5.3 IPsec between sites

- Full mesh of 3 tunnels. IKEv2, AES-256-GCM, DH group 19/20, PFS. Static routes `10.<site>.0.0/16` over the VTIs.
- Authentication: pre-shared key (L1), upgraded to lab-CA certificates (L2).
- **MTU:** 1500 → WireGuard 1420 → VTI ~1350 → clamp TCP MSS to 1300.

Each tunnel adds headers. Without the MSS clamp, large packets are lost without any error and web pages hang.

### 5.4 Safe bring-up order (each step can be undone)

1. Save each PC's current `ip addr`, `ip route` and firewall rules. Screenshot the port-forward page.
2. WireGuard with overlay IPs only. Check PC-to-PC ping.
3. Load the gateway's firewall before the tunnel (`wg0.conf` does it).
4. Attach one EVE site; ping its VyOS from the other PCs.
5. Bring up IPsec between two sites; check that `tcpdump wg0` shows ESP only. Then add the third site.
6. Bridge the laptop into Site C last. Check that the home Internet route is unchanged (the campus DHCP gives no default gateway).

Rollback: `wg-quick down wg0` · detach the EVE NIC in the hypervisor · remove the router port-forward.

---

## 6. Segmentation and firewall (VyOS)

On each site, VyOS routes between the VLANs and filters them by zone. Anything we did not allow is dropped, and applications are only reachable through Envoy.

| From | To | Allow | Purpose |
|---|---|---|---|
| All user zones except GUESTS | DNS, NTP | udp/53, udp/123 | Basic services |
| STUDENTS, FACULTY, ADMIN, ITADMIN | Envoy `10.1.60.10` | tcp/443 | Only path to applications |
| Managed endpoints | Posture collector `10.1.60.20` | tcp/8443 (mTLS) | Device reports |
| GUESTS | DMZ portal | tcp/443 | Public info only |
| GUESTS | any internal `10.0.0.0/8` | drop + log | Guest isolation |
| Envoy | APPS `10.1.70.0/24` | app ports | Only source allowed into APPS |
| anything else | APPS | drop + log | Prevents bypassing the PEP |
| ITADMIN (VLAN 15) | Network devices (VLAN 10) | tcp/22 | Admin SSH (then TACACS+ decides) |
| Network devices | TACACS+ `10.1.60.30` | tcp/49 | AAA queries |
| All zones | MON `10.1.90.10` | syslog | Logs |
| default | | drop + log | |

The firewall only knows networks. Who the user is and which device they use is Envoy and OPA's part.

---

## 7. Zero Trust control plane (Site A)

Everything except the apps runs from one Docker Compose file on `zt-core`. The apps have their own server.

### 7.1 The stack: who does what

| Component | Role | If it fails |
|---|---|---|
| Keycloak | Proves who the user is (login, MFA) and issues a signed token | No new logins; existing tokens work until they expire (3 min) |
| PostgreSQL | Stores Keycloak's users, OTP secrets, sessions | Keycloak stops |
| Envoy | Intercepts every request, enforces the verdict | No app reachable (fails safe) |
| OPA | Decides allow/deny + reason | Envoy denies everything (fail-closed) |
| Posture collector | Knows whether each device is healthy, pushes the facts to OPA | Data goes stale, so sensitive apps are denied after 5 min |
| Lab CA | Issues device certificates (scripts; not a running service at L1) | No new devices can be enrolled |
| tac_plus-ng | AAA for router/firewall logins and commands (§8) | Emergency local account only |
| dnsmasq / chrony | Names → IPs; synchronized time | Name lookups fail / token and posture checks break |
| Apps (`apps` node, VLAN 70) | LMS, teaching, records, finance, netmgmt (one small image, run 5 times) | That app is down |

- Envoy runs with `network_mode: host` so it sees the real client IP.
- Only Envoy publishes ports. Everything else is on `internal: true` networks, because published Docker ports bypass the host firewall.

### 7.2 One request, end to end

The browser sends the device certificate (mTLS), logs in at Keycloak (OIDC), and Envoy then receives a signed token (JWT) with the user, the roles and the login level.

```mermaid
sequenceDiagram
  participant U as Laptop (browser + device cert)
  participant E as Envoy (PEP)
  participant K as Keycloak (IdP)
  participant O as OPA (PE)
  participant A as Finance app
  U->>E: HTTPS + device certificate (mTLS)
  E->>E: certificate signed by lab CA? ✓
  E->>K: no session → redirect to login (client needs LoA2)
  K->>U: password + OTP
  K-->>E: signed JWT (user, roles, acr)
  E->>E: JWT signature / expiry ✓
  E->>O: user + roles + acr + device + source IP + resource
  O->>O: role? acr? device registered, owned, compliant, fresh? zone + time?
  O-->>E: ALLOW / DENY + reason (logged)
  alt allow
    E->>A: forward
    A-->>U: 200
  else deny
    E-->>U: 403
  end
```

Envoy's filter chain: `oauth2` (browser login) → `jwt_authn` (token check) → `ext_authz` (ask OPA; `include_peer_certificate: true`; `failure_mode_allow: false`) → `router`.

With `failure_mode_allow: false`, Envoy refuses everything while OPA is down.

OPA is asked again on every request. If a device becomes unhealthy during a session, the next click is refused.

### 7.3 Identity and strong authentication (Keycloak)

Step-up means that the OTP is only asked for when the user opens a sensitive application.

The token's `acr` claim says how the user logged in. Keycloak maps it to a level (LoA).

| Group | Role | Demo users |
|---|---|---|
| students | STUDENT | `stu01`, `stu02` |
| faculty | FACULTY | `prof01` |
| guests | GUEST | `guest01` |
| administrative | ADMIN_STAFF | `admin01` |
| it-admins | IT_ADMIN | `itadm01` |

- LoA mapping: `silver` = 1 (password), `gold` = 2 (password + OTP or WebAuthn).
- Two OIDC clients:
  - `campus-std` (LMS, teaching): no minimum level.
  - `campus-high` (records, finance, netmgmt, grafana): Minimum ACR = gold, enforced by Keycloak and re-checked by OPA.
- Token lifetimes: access token 3 min, SSO idle 30 min. Disabling a user takes effect within ≤ 3 min (measured and reported as a limitation of stateless tokens).
- Keycloak's built-in brute-force detection locks an account after repeated failures.

### 7.4 Signals used in each decision

The role alone is not enough. OPA also looks at the device, the network, the time and the login level:

| Signal | Source (PIP) | Example rule |
|---|---|---|
| User, role | JWT (Keycloak) | Only ADMIN_STAFF → finance |
| Authentication strength | JWT `acr` | finance requires LoA2 |
| Device identity | mTLS certificate | Registered device required |
| Device ↔ user binding | Device registry | `admin01` only from `ADMIN-PC-01` |
| Device posture + freshness | Posture collector | Firewall on, disk encrypted, agent running, report ≤ 5 min old |
| Device revoked / flagged | Registry (+ Suricata at L2) | Immediate deny |
| Network zone | Source IP (no NAT, so reliable) | finance only from ADMIN zones |
| Time | OPA clock | finance 07:00–20:00 |

### 7.5 Device posture

- **Agent** (Python, on the laptop and Linux endpoints) reports every 30 s over mTLS: firewall active, encrypted storage, security agent running, updates done. The collector reads the IP from the connection.
- **Collector** (Python, standard library only) takes the device ID from the certificate, not the JSON, so a device can't claim to be another. It pushes the facts to OPA and offers `register` / `revoke` / `flag` admin actions.
- **OPA computes freshness itself**, so a silent agent becomes "stale" automatically.
- **Stated limitation:** posture is self-reported. Production systems use MDM/EDR and TPM hardware attestation.

### 7.6 Policies (OPA / Rego)

The rules are written in Rego and tested with `opa test`. In short:

```
default allow := false
allow if {
  user_authenticated
  role_permits_resource
  acr_sufficient
  device_requirement_met     # registered, not revoked, owner match, compliant, fresh
  context_permits            # zone + time window
}
decision := {"allow": allow, "reasons": deny_reasons}
```

The rules are in `policies/opa/campus.rego`, with at least one test per access scenario in `campus_test.rego`. They read the matrix and the address plan from `contracts/`.

---

## 8. Network device administration: TACACS+

Router and switch administrators log in through a central server, which also limits and logs their commands.

TACACS+ (RFC 8907, TCP port 49) handles login, authorization and logging separately, and can check each command.

RADIUS decides whether a machine may join the network, not whether an admin may type `configure`. We keep it for later (§14).

Envoy cannot do this job: administrators reach the routers over SSH, which it does not see.

| Aspect | Design |
|---|---|
| Server | `tac_plus-ng` container on `zt-core` (`10.1.60.30`, tcp/49) |
| Clients | All VyOS firewalls and IOL switches (VLAN 10) |
| Roles | NETADMIN (`itadm01`): full privileges · NOC (`noc01`): read-only, `show` commands only |
| Network path | SSH to devices allowed only from ITADMIN VLAN 15 (firewall), then TACACS+ authenticates and authorizes |
| Command authorization | Per command on IOL. VyOS only reads the privilege level at login (tested on 30 December, see [Site B](../sites/site-b/README.md)) |
| Accounting | Every login and command → rsyslog (MON). Answers *who changed what, when* |
| Fallback | Device AAA order: `TACACS+ → local`. The local emergency account works only if the server is unreachable, and every use is logged |
| Identity source | L1: TACACS+ user file (2 accounts, documented as a second identity store). L2 option: OTP/MFA via a `tac_plus-ng` backend (check which backends your build supports) |
| Known weakness | TACACS+ encrypts traffic with a shared-key MD5 scheme, which is weak. The traffic stays inside campus VLANs and IPsec; stated as a limitation |

---

## 9. Access-control matrix

| Resource | Student | Faculty | Guest | Admin staff | IT admin |
|---|---|---|---|---|---|
| Public portal (DMZ) | ✓ | ✓ | ✓ | ✓ | ✓ |
| LMS | ✓ ¹ | ✓ ¹ | ✗ | ✗ | ✗ |
| Teaching resources | ✗ | ✓ ¹ | ✗ | ✗ | ✗ |
| Student records | own only ² | ✗ | ✗ | ✓ ³ | ✗ |
| Finance | ✗ | ✗ | ✗ | ✓ ³ ⁴ | ✗ |
| Network management (web + Grafana) | ✗ | ✗ | ✗ | ✗ | ✓ ³ ⁵ |
| Router/firewall CLI (TACACS+) | ✗ | ✗ | ✗ | ✗ | ✓ ⁵ ⁶ |

1. LoA1 + registered device.
2. OPA compares `/students/{id}` with the token's `student_id`. Read-only.
3. LoA2 + registered, compliant device, posture ≤ 5 min old, device bound to the user.
4. Only from ADMIN zones, 07:00–20:00.
5. Only from ITADMIN VLAN 15.
6. NETADMIN = full; NOC = `show` only.

---

## 10. Monitoring and traffic analysis

All the logs go to one server, separate from `zt-core`.

### 10.1 What is observed

| Layer | Source | What it sees |
|---|---|---|
| Identity | Keycloak events | Logins, failures, step-ups, lockouts, admin changes |
| Access | Envoy access logs + OPA decision logs | Every request: user, device, IP, resource, allow/deny and why |
| Network L3/L4 | VyOS firewall logs | Drops between zones, bypass attempts, IPsec up/down |
| Threats | Suricata (Site B) | Scans, exploit signatures, suspicious DNS, TLS metadata |
| Endpoints | Posture reports | Device health over time |
| Admin actions | TACACS+ accounting | Who ran which command on which device |
| Underlay | `wg show`, IPsec counters | Tunnel health and volume |

### 10.2 How traffic is analysed

- **Application layer:** every HTTP request is already a structured Envoy + OPA record, so no sniffing is needed to know *who accessed what*.
- **Network layer:** Suricata receives a mirror of VyOS-B's internal interfaces (before encryption; on the WAN side it would only see ESP). It uses the free ET Open ruleset plus ~5 custom lab rules (port scan, attempt to reach VLAN 70, SSH brute force, a "malicious" test domain).
- We do not decrypt traffic. Suricata sees addresses, ports, DNS and TLS server names, not the content.

### 10.3 Collection and storage

```
Keycloak, Envoy, OPA, TACACS+ ─┐
VyOS A/B/C (firewall, IPsec) ──┼─ syslog ─▶ MON node (VLAN 90)
Suricata (eve.json) ───────────┘            ├─ L1: rsyslog → /var/log/campus/<source>/<date>.log
                                            └─ L2: Loki → Grafana dashboards + alert rules
```

| Item | Choice |
|---|---|
| Format | JSON wherever possible (Envoy, OPA, Keycloak, Suricata) |
| Transport | L1 UDP/514 → L2 TCP + TLS (6514) |
| Storage | L1 daily files per source; L2 Loki (light, label-indexed) + Grafana. No Elasticsearch or Wazuh (too heavy). |
| Placement | Separate MON node, so a compromised `zt-core` can't erase its own logs |
| Retention | 30 days; per-scenario evidence exported to `tests/evidence/` |
| Integrity | Only syslog may enter VLAN 90; append-only files; daily SHA-256 of each file |
| Correlation | Envoy's `x-request-id` appears in Envoy and OPA logs, linking login → request → decision → response |
| Secrets | OPA decision-log masking removes tokens, cookies and `Authorization` headers; the Envoy log format excludes them too |
| Access to Grafana | Behind Envoy: IT_ADMIN, LoA2, compliant device. The monitoring follows the same Zero Trust rules |

### 10.4 Analysis and the feedback loop

- **L1:** one `jq` query per scenario extracts the evidence lines.
- **L2 dashboards:**
  - allow vs. deny over time
  - deny reasons
  - top denied users and devices
  - login failures
  - firewall drops by zone pair
  - Suricata alerts
  - tunnel status
- **L2 alerts:**
  - more than 5 failed logins per minute
  - deny spike for one device
  - stale posture on an admin device
  - any drop toward VLAN 70
  - IPsec down
- **Feedback loop (L2):**
  1. Suricata raises an alert for IP X.
  2. A watcher script maps the IP to a device (from the posture reports).
  3. The collector's `/flag` marks the device in OPA.
  4. The device's next request is denied.

---

## 11. Validation scenarios

For each scenario we keep what the user saw and the log line that explains it.

| # | Scenario | Expected | Evidence |
|---|---|---|---|
| 1 | Student → LMS, registered compliant device | 200 | OPA allow |
| 2 | Student → finance | 403 | OPA: role |
| 3 | Admin → finance with LoA1 session | OTP step-up; forced acr=1 → 403 | Keycloak + OPA: acr |
| 4 | Admin → finance, LoA2, compliant bound device | 200 | full decision record |
| 5 | Admin, no device certificate / unregistered | 403 | OPA: device |
| 6 | Device firewall turned off | 403 at next report | OPA: posture |
| 7 | Agent stopped > 5 min | 403 | OPA: stale |
| 8 | Firewall off while logged in | next click 403 | continuous verification |
| 9 | Guest → internal subnet | dropped | VyOS log |
| 10 | Direct access to app backend | dropped | VyOS log |
| 11 | User disabled in Keycloak | denied ≤ token lifetime (measured) | Keycloak + OPA |
| 12 | Device revoked | immediate 403 | OPA: revoked |
| 13 | OPA stopped | 403 (fail-closed) | Envoy stats |
| 14 | `admin01` on another user's device | 403 | OPA: owner |
| 15 | Admin → finance from STUDENTS VLAN or at night | 403 | OPA: context |
| 16 | Same user and device from Site B and Site C | same decision | OPA |
| 17 | `tcpdump` on a gateway's `wg0` | only IKE/ESP visible | confidentiality |
| 18 | IPsec SA down | no cleartext fallback | VyOS + tcpdump |
| 19 | Student → another student's record | 403 | OPA: ownership |
| 20 | `noc01` runs `configure` on a router | rejected | TACACS+ accounting |
| 21 | Student-VLAN host SSH to a router | dropped by firewall | VyOS log |
| 22 | `itadm01` changes config | allowed, command logged | TACACS+ accounting |
| 23 *(L2)* | Suricata alert on an endpoint | device flagged → 403 | Suricata + OPA |

---

## 12. Performance and security analysis

The cost of Envoy and OPA was measured inside Site A on 27 December (report, section 9.1). We dropped the network measurements between sites: everything the hub sends shares its ~2 Mbit/s home upload, so they would describe that link.

Network (ping + `iperf3`, 30 runs each): gateway↔gateway over WireGuard → VyOS↔VyOS WAN → campus↔campus over IPsec+WireGuard. The difference between steps is the cost of each layer. All traffic between sites crosses the hub's ~2 Mbps upload, so throughput between sites measures that link, not the cost of the tunnels. Compare the layers on latency.

Access latency (`hey` / `curl -w`, p50/p95, ≥ 200 requests):
1. Direct to app (test-only rule).
2. Envoy with TLS only.
3. Envoy + JWT + OPA.
4. Full login + step-up (timed manually).
5. Denied request.

Also report OPA's own evaluation time from decision-log metrics.

Resources: `docker stats`, `free`, EVE node CPU/RAM under load.

Security:
- A light STRIDE threat model per trust boundary.
- Scenario results.
- Limitations:
  - self-reported posture
  - token revocation delay
  - PSK at L1
  - TACACS+ MD5 obfuscation
  - single IdP (no high availability)
  - nested-virtualization performance

Report only measured numbers, together with the hardware and network conditions.

---

## 13. Traceability to the brief

| Requirement | Sections | Scenarios |
|---|---|---|
| Centralized identity (5 user types) | §7.3, §8 | 1–4, 20–22 |
| Strong authentication | §7.3 | 3, 4 |
| RBAC | §7.6, §8, §9 | 2, 19, 20 |
| Identity + device + context | §7.4–7.6 | 5–8, 12, 14–16 |
| Segmented infrastructure | §4–§6 | 9, 10, 17, 18, 21 |
| Performance and security analysis | §12 | all |

---

## 14. Scope levels

| Level | When | Content |
|---|---|---|
| L1, required | by 28 December | WireGuard; 3 sites with VyOS zones + VLANs; IPsec mesh (PSK); Keycloak (5 roles, LoA1/2, step-up); Envoy (OAuth2, JWT, ext_authz, fail-closed, mTLS); OPA + tests; posture agent/collector; TACACS+; 5 apps + DMZ; rsyslog on MON; scenarios 1–22; measurements |
| L2, if L1 is done | only if the Dec 28 gate passes early | IPsec with certificates; `step-ca` 24 h device certificates + CRL; Suricata + feedback loop (scenario 23); Loki/Grafana; syslog over TLS; MFA for TACACS+ |
| L3, future work | not in this project | RADIUS / 802.1X network admission + dynamic VLAN; TPM attestation / MDM-EDR; Keycloak HA; risk scoring; automated response |

---

## 15. Team and schedule

See [plan.md](plan.md). It replaces the 17 December schedule.

---

## 16. Repository layout

See the [README](../README.md) and [CONTRIBUTING.md](../CONTRIBUTING.md).

---

## Appendix: acronyms

| Acronym | Meaning |
|---|---|
| AAA | Authentication, Authorization, Accounting |
| ACR / LoA | Authentication Context Class Reference / Level of Authentication |
| CA / CRL | Certificate Authority / Certificate Revocation List |
| CGNAT | Carrier-Grade NAT |
| DMZ | Demilitarized zone (public-facing network) |
| ESP / IKE | IPsec's encryption protocol / key-exchange protocol |
| IdP | Identity Provider |
| IDS | Intrusion Detection System |
| JWT | JSON Web Token |
| MFA / OTP | Multi-Factor Authentication / One-Time Password |
| mTLS | Mutual TLS (client also presents a certificate) |
| MTU / MSS | Maximum Transmission Unit / Maximum Segment Size |
| OIDC | OpenID Connect |
| OPA | Open Policy Agent |
| PE / PA / PEP / PIP | Policy Engine / Administrator / Enforcement Point / Information Point |
| RBAC | Role-Based Access Control |
| STRIDE | Spoofing, Tampering, Repudiation, Info disclosure, DoS, Elevation |
| TACACS+ | Terminal Access Controller Access-Control System Plus |
| VLAN / VTI | Virtual LAN / Virtual Tunnel Interface |
| ZT | Zero Trust |
