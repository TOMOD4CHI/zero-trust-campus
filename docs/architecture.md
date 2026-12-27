# Zero Trust Campus: architecture

## 0. The project in one page

**Goal.** Simulate a faculty network in EVE-NG where access to each application is decided **per request**, based on **who the user is**, **how healthy and trusted their device is**, and **where and when they connect**. Being "inside the network" never grants anything on its own.

```mermaid
flowchart LR
  subgraph INET["Simulated Internet (WireGuard between our 3 PCs)"]
    WG((WG hub))
  end
  subgraph A["Site A — Datacenter (24 GB PC)"]
    FWA[VyOS-A firewall]
    ZT["ZT core<br/>Keycloak · Envoy · OPA<br/>Posture · TACACS+"]
    APP[Protected apps]
    MON[Monitoring]
  end
  subgraph B["Site B — Main campus (16 GB PC)"]
    FWB[VyOS-B firewall]
    USERS[Students · Faculty · Staff<br/>Guests · IT admins]
    DMZ[DMZ portal]
    IDS[Suricata IDS]
  end
  subgraph C["Site C — Annex (8 GB PC)"]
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

**Five things to remember**
1. **WireGuard** connects our three homes, through a gateway at each site. It plays the role of "the Internet".
2. **IPsec** connects the three simulated campus sites over that "Internet". It is the faculty's own VPN.
3. **VyOS firewalls** split each site into VLANs with default deny. This is coarse isolation only.
4. **Keycloak authenticates, OPA decides, Envoy enforces.** This happens on every web request, using identity + device + context.
5. **TACACS+** controls who may administer the routers and firewalls, and logs every command they run.

---

## 1. Brief and fixed decisions

> **In one line:** the brief asks for central identity, strong authentication, RBAC, access based on identity + device + context, and a performance and security analysis. Everything below serves those requirements.

| Brief requirement (FR → EN) | Our answer |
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
| Simulator | EVE-NG **Community**, one EVE VM per student PC (mandatory) |
| Physical PCs | 3 PCs in **different homes**: 8 GB, 24 GB, 16 GB |
| PC-to-PC transport | WireGuard |
| Site-to-site VPN | IPsec IKEv2 between VyOS firewalls |
| Firewall | VyOS (light L3/L4 firewall + router + IPsec in one node) |
| Zero Trust core | Keycloak · Envoy · OPA · posture service · lab CA |
| Network device admin | TACACS+ (`tac_plus-ng`) |
| Scope rule | Zero Trust is the grading target; any tool that doesn't serve it gets dropped |

---

## 2. Zero Trust in two minutes

> **Concept — Zero Trust:** a security model where **no user, device or network location is trusted by default**. Every access to every resource is checked explicitly, using as many signals as possible, and checked again over time. Slogan: *never trust, always verify*.

> **Concept — NIST SP 800-207:** the US reference document that defines Zero Trust Architecture. We use its vocabulary in the report.

The NIST logical components, and what implements each one here:

| NIST component | Meaning | Our implementation |
|---|---|---|
| **PE** — Policy Engine | The "brain" that decides allow or deny | **OPA** |
| **PA** — Policy Administrator | Opens and closes the session once the PE decides | Merged: Envoy session handling + Keycloak sessions (acceptable at lab scale) |
| **PEP** — Policy Enforcement Point | The "gate" that blocks or forwards traffic | **Envoy** (applications) · **VyOS** (network, coarse) · **network devices via TACACS+** (admin CLI) |
| **PIP** — Policy Information Point | A source of facts used in decisions | Keycloak (identity), posture service (device), lab CA (device identity), Suricata (threats), time and IP context |

**Our security layers. Only the last one grants access:**

| Layer | Real-world meaning | Tool | What it does **not** do |
|---|---|---|---|
| Underlay | "The Internet" between sites | WireGuard | Doesn't authorize anyone; only carries site WAN addresses |
| Site-to-site VPN | The faculty's own encrypted links | IPsec | Doesn't authorize users; traffic inside still meets the firewall and the PEP |
| Segmentation | Coarse isolation of user groups | VLANs + VyOS zones | Doesn't know who the user is |
| **Zero Trust access** | Per-request decision | Keycloak + Envoy + OPA + posture | **The only layer that grants access** |

**Why encrypt twice (WireGuard + IPsec)?** The two tunnels protect **different owners**. WireGuard is our lab plumbing, standing in for an ISP. IPsec is the campus protecting its own traffic across an untrusted Internet. Proof for the report: `tcpdump` on a PC's `wg0` shows **only ESP**, never campus IPs.

---

## 3. Sites and hardware allocation

> **In one line:** three simulated sites, one per PC. The heavy services go on the 24 GB PC, the user networks on the 16 GB PC, and a small annex on the 8 GB PC.

> **Concept — EVE-NG:** a network emulator that runs virtual routers, firewalls and Linux machines and wires them into topologies (`.unl` files). Ours runs as a VM on each PC (nested virtualization).

| PC | Site | EVE VM budget | Main nodes | Owner |
|---|---|---|---|---|
| 24 GB | **A — Datacenter** | ~13 GB / 6 vCPU | VyOS-A (1 GB), `zt-core` (6 GB), `apps` (1.5 GB), `mon` (1 GB, +1.5 GB at L2), L2 switch | Baha |
| 16 GB | **B — Main campus** | ~9 GB / 4 vCPU | VyOS-B, L2 switch, endpoints per VLAN, DMZ portal, Suricata (2 GB, on demand) | Frozedy |
| 8 GB | **C — Annex** | ~4 GB / 2 vCPU | VyOS-C (≤1 GB), L2 switch, VPCS; **the real laptop is bridged into a VLAN** | Shino |

- **Why an annex site?** It proves that *location ≠ trust*: the same user and device get the same decision from Site B or Site C, except where a context rule deliberately differs.
- **Fallback:** every site uses the same WAN hand-off, so Site C can be imported onto the 16 GB PC if the 8 GB one struggles.

---

## 4. Addressing and naming (contract: freeze first)

> **In one line:** each site owns one `/16`. The third octet is the VLAN ID. PCs only route the sites' WAN addresses, never campus networks.

> **Concept — VLAN:** a virtual LAN. One physical switch is split into isolated Layer-2 networks, one per user group. Traffic between VLANs must go through a router or firewall, which is where we filter it.

### 4.1 Campus prefixes — `10.<site>.<vlan>.0/24`

| VLAN | Zone | Site A `10.1.x` | Site B `10.2.x` | Site C `10.3.x` |
|---|---|---|---|---|
| 10 | MGMT — network devices | ✓ | ✓ | ✓ |
| 15 | ITADMIN — admin workstations | — | ✓ | — |
| 20 | STUDENTS | — | ✓ | ✓ |
| 30 | FACULTY | — | ✓ | ✓ |
| 40 | ADMIN — administrative staff | — | ✓ | ✓ |
| 50 | GUESTS | — | ✓ | ✓ |
| 60 | ZTCORE — Keycloak, Envoy, OPA, posture, TACACS+ | ✓ | — | — |
| 70 | APPS — protected backends | ✓ | — | — |
| 80 | DMZ — public portal | — | ✓ | — |
| 90 | MON — logs and monitoring | ✓ | — | — |

> **Concept — DMZ:** a "demilitarized zone": a separate network for public-facing services, so a compromise there doesn't reach the internal networks.

### 4.2 Underlay and WAN

| Network | Purpose |
|---|---|
| `10.200.0.0/24` | WireGuard overlay between the 3 PCs |
| `172.16.<site>.0/24` | Each site's "WAN": gateway `.1`, VyOS `eth0` `.2` |
| `10.255.0.0/24` | IPsec tunnel interfaces (`/30` per tunnel) |

**Key rule:** PCs and WireGuard only route `172.16.0.0/16`. Campus prefixes exist **only inside IPsec**. As a result, a PC on WireGuard **cannot reach any campus resource**, which closes a bypass path.

### 4.3 Names and time

- Domain `campus.internal` (not `.local`, which is reserved for mDNS). One DNS server (dnsmasq) on `zt-core`.
- Names: `auth.`, `lms.`, `teaching.`, `records.`, `finance.`, `netmgmt.`, `grafana.`, `posture.`, `portal.campus.internal`.
- **One clock:** chrony on `zt-core`, `10.1.60.123`. Token expiry and the posture "freshness" rule fail if clocks drift. Guests cannot reach it.

---

## 5. Underlay: WireGuard and IPsec

> **In one line:** WireGuard links the PCs, IPsec links the simulated sites over it, and no NAT is used anywhere, so the real client IP stays visible.

> **Concept — WireGuard:** a modern, minimal VPN built into Linux. Each peer has a key pair. `AllowedIPs` lists which destination addresses go through each peer.

> **Concept — IPsec (IKEv2):** the standard enterprise VPN protocol suite. IKE negotiates keys; ESP encrypts packets. *Route-based* IPsec uses a virtual tunnel interface (**VTI**) that you route traffic into, like a normal link.

### 5.1 WireGuard (on a gateway, outside the campus)

- **Gateway:** the EVE-NG VM at Sites A and B, the laptop at Site C. The campus is isolated: no campus router has WireGuard or a card on a real network. Not on Windows either, because its forwarding opens the home network (see [underlay](../underlay/README.md)).
- **Hub:** Shino's laptop (8 GB). Its home has a **public IPv4**, and its router forwards one UDP port (51820). Two known limits: traffic between Sites A and B crosses its ~2 Mbps upload, and if the laptop is off, no site reaches another. If the hub fails, a free-tier VPS can replace it; it would only ever see encrypted ESP.
- `AllowedIPs` contains only `10.200.0.0/24` and `172.16.0.0/16`. **Never add home LAN subnets.** All three homes probably use `192.168.1.0/24`.
- One key pair per peer, so revoking a peer means deleting one `[Peer]` block. `PersistentKeepalive = 25` for NAT traversal.
- The gateway's firewall (nftables) forwards only IKE/ESP/ping between `wg0` and VyOS. Everything else is dropped. It loads before the tunnel, or the tunnel does not start.
- Known limit: the gateway touches both sides, so its firewall is what keeps them apart.

> **Concept — CGNAT:** carrier-grade NAT. The ISP shares one public IP among many homes, so you can't receive incoming connections. Check by comparing the router's WAN IP with `curl ifconfig.me`.

### 5.2 Connecting EVE to the PC

- The EVE VM's second NIC goes on an **isolated** virtual network (`172.16.<site>.0/24`). Inside EVE it appears as `Cloud1`, which connects to VyOS `eth0`.
- The EVE management interface (`pnet0`) is **never** connected to campus nodes. Peers reach each other's EVE UI only through an SSH tunnel.
- `zt-core` gets temporary Internet (`Cloud0`, NAT) to pull Docker images, and is disconnected before testing.

### 5.3 IPsec between sites

- Full mesh of 3 tunnels. IKEv2, AES-256-GCM, DH group 19/20, PFS. Static routes `10.<site>.0.0/16` over the VTIs.
- Authentication: **pre-shared key** (L1), upgraded to **lab-CA certificates** (L2).
- **MTU:** 1500 → WireGuard 1420 → VTI ~1350 → **clamp TCP MSS to 1300**.

> **Concept — MTU / MSS:** MTU is the largest packet a link carries. Each tunnel adds headers, so the usable size shrinks. If it's too big, packets are silently dropped (web pages "hang"). Clamping MSS tells TCP to use smaller segments.

### 5.4 Safe bring-up order (each step can be undone)

1. Save each PC's current `ip addr`, `ip route` and firewall rules. Screenshot the port-forward page.
2. WireGuard with overlay IPs only. Check PC-to-PC ping.
3. Load the gateway's firewall **before** the tunnel (`wg0.conf` does it).
4. Attach one EVE site; ping its VyOS from the other PCs.
5. Bring up IPsec between two sites; check that `tcpdump wg0` shows ESP only. Then add the third site.
6. Bridge the laptop into Site C last. Check that the home Internet route is unchanged (the campus DHCP gives **no default gateway**).

Rollback: `wg-quick down wg0` · detach the EVE NIC in the hypervisor · remove the router port-forward.

---

## 6. Segmentation and firewall (VyOS)

> **In one line:** each site's VyOS routes between VLANs and applies a default-deny zone firewall. The only way into applications is through Envoy.

> **Concept — Zone-based firewall:** interfaces are grouped into zones (STUDENTS, GUESTS, …). Rules are written **between zones**, and anything not explicitly allowed is dropped ("default deny").

> **Concept — VyOS:** an open-source Linux router OS: routing, firewall, NAT, IPsec, DHCP, configured from a text CLI (Git-friendly). Use the free *rolling* or *Stream* builds.

| From | To | Allow | Purpose |
|---|---|---|---|
| All user zones except GUESTS | DNS, NTP | udp/53, udp/123 | Basic services |
| STUDENTS, FACULTY, ADMIN, ITADMIN | Envoy `10.1.60.10` | tcp/443 | **Only path to applications** |
| Managed endpoints | Posture collector `10.1.60.20` | tcp/8443 (mTLS) | Device reports |
| GUESTS | DMZ portal | tcp/443 | Public info only |
| GUESTS | any internal `10.0.0.0/8` | **drop + log** | Guest isolation |
| Envoy | APPS `10.1.70.0/24` | app ports | **Only source allowed into APPS** |
| anything else | APPS | **drop + log** | Prevents bypassing the PEP |
| ITADMIN (VLAN 15) | Network devices (VLAN 10) | tcp/22 | Admin SSH (then TACACS+ decides) |
| Network devices | TACACS+ `10.1.60.30` | tcp/49 | AAA queries |
| All zones | MON `10.1.90.10` | syslog | Logs |
| default | | **drop + log** | |

Firewall rules stay **coarse** ("can this subnet reach the gateway?"). The fine-grained question ("this user, this device, this resource, now?") belongs to the PEP.

---

## 7. Zero Trust control plane (Site A)

> **In one line:** a single Docker Compose file on the `zt-core` node runs the identity provider, the gate, the policy engine and the device-health service. The apps sit on a separate node behind the gate.

### 7.1 The stack: who does what

Analogy: a building with a security desk.

| Component | Analogy | Role | If it fails |
|---|---|---|---|
| **Keycloak** | ID-card office | Proves **who the user is** (login, MFA) and issues a signed token | No new logins; existing tokens work until they expire (3 min) |
| **PostgreSQL** | ID office's filing cabinet | Stores Keycloak's users, OTP secrets, sessions | Keycloak stops |
| **Envoy** | Guard at the door | Intercepts **every** request, enforces the verdict | No app reachable (fails safe) |
| **OPA** | Guard's rulebook | Decides **allow/deny + reason** | Envoy denies everything (fail-closed) |
| **Posture collector** | Device inspection desk | Knows whether **each device is healthy**, pushes the facts to OPA | Data goes stale, so sensitive apps are denied after 5 min |
| **Lab CA** | Device badge printer | Issues **device certificates** (scripts; not a running service at L1) | No new devices can be enrolled |
| **tac_plus-ng** | Logbook at the server-room door | AAA for **router/firewall logins and commands** (§8) | Emergency local account only |
| **dnsmasq / chrony** | Directory / clock | Names → IPs; synchronized time | Name lookups fail / token and posture checks break |
| **Apps** (`apps` node, VLAN 70) | Rooms behind the door | LMS, teaching, records, finance, netmgmt (one tiny FastAPI image ×5) | That app is down |

Docker details that matter:
- Envoy runs with `network_mode: host` so it sees the **real client IP**.
- Only Envoy publishes ports. Everything else is on `internal: true` networks, because published Docker ports bypass the host firewall.

### 7.2 One request, end to end

> **Concept — OIDC / OAuth2:** standard protocols for "log in with an identity provider". The app redirects you to the IdP, you log in there, and the app receives a token.

> **Concept — JWT:** JSON Web Token. A signed JSON document carrying claims (user, roles, `acr`, expiry). Anyone with the IdP's public key can verify it hasn't been forged.

> **Concept — mTLS:** mutual TLS. The *client* also presents a certificate, so the server knows **which device** is connecting, not only which user.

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

Envoy's filter chain: `oauth2` (browser login) → `jwt_authn` (token check) → `ext_authz` (ask OPA; `include_peer_certificate: true`; **`failure_mode_allow: false`**) → `router`.

> **Concept — ext_authz:** Envoy's "external authorization" hook. Before forwarding a request, Envoy asks an outside service (OPA) whether to allow it.

> **Concept — Fail-closed:** if the decision service is unreachable, the answer is **deny**, never "allow by default".

> **Concept — Continuous verification:** OPA is asked on **every** request, not just at login. If the device becomes non-compliant mid-session, the next click is denied.

### 7.3 Identity and strong authentication (Keycloak)

> **Concept — IdP:** identity provider. The single place where accounts live and logins happen (centralized identity).

> **Concept — MFA / step-up:** multi-factor authentication requires something you know (password) plus something you have (OTP app, security key). *Step-up* asks for the extra factor only when you reach a more sensitive resource.

> **Concept — ACR / LoA:** Authentication Context Class Reference: a token claim that says *how strongly* the user logged in. Keycloak maps it to a numeric Level of Authentication (LoA).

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
  - `campus-high` (records, finance, netmgmt, grafana): **Minimum ACR = gold**, enforced by Keycloak **and** re-checked by OPA.
- Token lifetimes: access token **3 min**, SSO idle 30 min. Disabling a user takes effect within ≤ 3 min (measured and reported as a limitation of stateless tokens).
- Keycloak's built-in **brute-force detection** locks an account after repeated failures.

### 7.4 Signals used in each decision

> **Concept — RBAC vs. context-aware access:** RBAC grants access by role ("admin staff may use finance"). Zero Trust adds **attributes** on top: device health, location, time, authentication strength.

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

> **Concept — Device posture:** a device's security state (firewall, encryption, updates, security agent). Zero Trust treats an unhealthy device as untrusted even if the user is legitimate.

> **Concept — Certificate Authority (CA):** an entity that signs certificates. Our *lab CA* signs one certificate per device; anything signed by it can be verified as "one of our devices".

- **Agent** (Python, on the laptop and Linux endpoints) reports every 30 s over mTLS: firewall active, encrypted storage, security agent running, updates done. The collector reads the IP from the connection.
- **Collector** (Python, standard library only) takes the device ID **from the certificate, not the JSON**, so a device can't claim to be another. It pushes the facts to OPA and offers `register` / `revoke` / `flag` admin actions.
- **OPA computes freshness itself**, so a silent agent becomes "stale" automatically.
- **Stated limitation:** posture is self-reported. Production systems use MDM/EDR and TPM hardware attestation.

### 7.6 Policies (OPA / Rego)

> **Concept — OPA / Rego:** Open Policy Agent is a general-purpose policy engine. Rules are written in **Rego**, a declarative language, and can be unit-tested (`opa test`) like code.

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

Files: `main.rego`, `rbac.rego`, `device.rego`, `context.rego`, `data/resources.json`, plus **one unit test per validation scenario**.

---

## 8. Network device administration — TACACS+

> **In one line:** every login to a router, switch or firewall is authenticated centrally, each command is authorized by role, and everything is logged. This is Zero Trust applied to the people who run the network.

> **Concept — AAA:** **A**uthentication (who are you?), **A**uthorization (what may you do?), **A**ccounting (what did you do?).

> **Concept — TACACS+:** a Cisco-originated AAA protocol (RFC 8907) for **device administration**. Unlike RADIUS, it handles authentication, authorization and accounting separately and can authorize **each CLI command** individually. It runs over TCP port 49.

> **Concept — RADIUS (for comparison):** an AAA protocol mostly used for **network access** (Wi-Fi/802.1X, VPN). It decides "can this device join the network/VLAN", not "can this admin run `configure`". Planned only as a Level 3 extension (§14).

**Why TACACS+ and not Envoy here?** Envoy protects **web applications**. Admins reach routers over **SSH/CLI**, which Envoy doesn't see. TACACS+ is the standard PEP for that path, and it covers the brief's *"administrateurs"* user type.

| Aspect | Design |
|---|---|
| Server | `tac_plus-ng` container on `zt-core` (`10.1.60.30`, tcp/49) |
| Clients | All VyOS firewalls and IOL switches (VLAN 10) |
| Roles | **NETADMIN** (`itadm01`): full privileges · **NOC** (`noc01`): read-only, `show` commands only |
| Network path | SSH to devices allowed **only from ITADMIN VLAN 15** (firewall), then TACACS+ authenticates and authorizes |
| Command authorization | Per-command on IOL. On VyOS, TACACS+ login is supported; check whether per-command authorization is available on your build, and if not, rely on role/privilege mapping |
| Accounting | Every login and command → rsyslog (MON). Answers *who changed what, when* |
| Fallback | Device AAA order: `TACACS+ → local`. The local emergency account works **only if the server is unreachable**, and every use is logged |
| Identity source | L1: TACACS+ user file (2 accounts, documented as a second identity store). L2 option: OTP/MFA via a `tac_plus-ng` backend (check which backends your build supports) |
| Known weakness | TACACS+ encrypts traffic with a shared-key MD5 scheme, which is weak. The traffic stays inside campus VLANs and IPsec; stated as a limitation |

---

## 9. Access-control matrix

> **In one line:** least privilege. Each role gets only what it needs, and sensitive resources also need LoA2 + a compliant, bound device + the right context.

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

> **In one line:** four kinds of sources (identity, access decisions, network, threats) feed one log server on a separate node. Alerts can flag a device, and OPA then cuts its access.

> **Concept — Syslog:** the standard protocol for sending log messages to a central server.

> **Concept — IDS (Suricata):** an intrusion detection system. It inspects copies of network traffic and raises alerts on known attack signatures or anomalies.

### 10.1 What is observed

| Layer | Source | What it sees |
|---|---|---|
| Identity | Keycloak events | Logins, failures, step-ups, lockouts, admin changes |
| Access | Envoy access logs + OPA decision logs | Every request: user, device, IP, resource, allow/deny **and why** |
| Network L3/L4 | VyOS firewall logs | Drops between zones, bypass attempts, IPsec up/down |
| Threats | Suricata (Site B) | Scans, exploit signatures, suspicious DNS, TLS metadata |
| Endpoints | Posture reports | Device health over time |
| Admin actions | TACACS+ accounting | Who ran which command on which device |
| Underlay | `wg show`, IPsec counters | Tunnel health and volume |

### 10.2 How traffic is analysed

- **Application layer:** every HTTP request is already a structured Envoy + OPA record, so no sniffing is needed to know *who accessed what*.
- **Network layer:** Suricata receives a **mirror of VyOS-B's internal interfaces** (before encryption; on the WAN side it would only see ESP). It uses the free **ET Open** ruleset plus ~5 custom lab rules (port scan, attempt to reach VLAN 70, SSH brute force, a "malicious" test domain).
- **Encrypted traffic is not decrypted.** Suricata sees metadata (IPs, ports, DNS, TLS server name), not content. That is a deliberate Zero Trust choice.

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
| Transport | L1 UDP/514 → L2 **TCP + TLS (6514)** |
| Storage | L1 daily files per source; L2 **Loki** (light, label-indexed) + **Grafana**. No Elasticsearch or Wazuh (too heavy). |
| Placement | **Separate MON node**, so a compromised `zt-core` can't erase its own logs |
| Retention | 30 days; per-scenario evidence exported to `tests/evidence/` |
| Integrity | Only syslog may enter VLAN 90; append-only files; daily SHA-256 of each file |
| Correlation | Envoy's `x-request-id` appears in Envoy and OPA logs, linking login → request → decision → response |
| Secrets | **OPA decision-log masking** removes tokens, cookies and `Authorization` headers; the Envoy log format excludes them too |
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
  4. The device's **next request is denied**.

  This implements NIST's idea of threat intelligence as a policy input.

---

## 11. Validation scenarios

> **In one line:** each scenario shows **(a)** what the user sees and **(b)** the log line explaining why.

| # | Scenario | Expected | Evidence |
|---|---|---|---|
| 1 | Student → LMS, registered compliant device | 200 | OPA allow |
| 2 | Student → finance | 403 | OPA: role |
| 3 | Admin → finance with LoA1 session | OTP step-up; forced acr=1 → 403 | Keycloak + OPA: acr |
| 4 | Admin → finance, LoA2, compliant bound device | 200 | full decision record |
| 5 | Admin, no device certificate / unregistered | 403 | OPA: device |
| 6 | Device firewall turned off | 403 at next report | OPA: posture |
| 7 | Agent stopped > 5 min | 403 | OPA: stale |
| 8 | Firewall off **while logged in** | next click 403 | continuous verification |
| 9 | Guest → internal subnet | dropped | VyOS log |
| 10 | Direct access to app backend | dropped | VyOS log |
| 11 | User disabled in Keycloak | denied ≤ token lifetime (measured) | Keycloak + OPA |
| 12 | Device revoked | immediate 403 | OPA: revoked |
| 13 | OPA stopped | 403 (fail-closed) | Envoy stats |
| 14 | `admin01` on another user's device | 403 | OPA: owner |
| 15 | Admin → finance from STUDENTS VLAN or at night | 403 | OPA: context |
| 16 | Same user and device from Site B vs. Site C | same decision | location ≠ trust |
| 17 | `tcpdump` on a gateway's `wg0` | only IKE/ESP visible | confidentiality |
| 18 | IPsec SA down | no cleartext fallback | VyOS + tcpdump |
| 19 | Student → another student's record | 403 | OPA: ownership |
| 20 | `noc01` runs `configure` on a router | rejected | TACACS+ accounting |
| 21 | Student-VLAN host SSH to a router | dropped by firewall | VyOS log |
| 22 | `itadm01` changes config | allowed, command logged | TACACS+ accounting |
| 23 *(L2)* | Suricata alert on an endpoint | device flagged → 403 | Suricata + OPA |

---

## 12. Performance and security analysis

> **In one line:** measure the cost of each layer separately, then argue security from the scenario results and an honest list of limitations.

> **State on 27 December:** the cost of Envoy and OPA is measured inside Site A (report, section 9.1). The network measurements between sites are dropped: everything the hub sends shares its ~2 Mbit/s home upload, so they would describe that link.

**Network** (ping + `iperf3`, 30 runs each): gateway↔gateway over WireGuard → VyOS↔VyOS WAN → campus↔campus over IPsec+WireGuard. The difference between steps is the cost of each layer. All traffic between sites crosses the hub's ~2 Mbps upload, so throughput between sites measures that link, not the cost of the tunnels. Compare the layers on latency.

**Access latency** (`hey` / `curl -w`, p50/p95, ≥ 200 requests):
1. Direct to app (test-only rule).
2. Envoy with TLS only.
3. Envoy + JWT + OPA.
4. Full login + step-up (timed manually).
5. Denied request.

Also report OPA's own evaluation time from decision-log metrics.

**Resources:** `docker stats`, `free`, EVE node CPU/RAM under load.

**Security:**
- A light **STRIDE** threat model per trust boundary.
- Scenario results.
- Limitations:
  - self-reported posture
  - token revocation delay
  - PSK at L1
  - TACACS+ MD5 obfuscation
  - single IdP (no high availability)
  - nested-virtualization performance

> **Concept — STRIDE:** a threat-modelling checklist: **S**poofing, **T**ampering, **R**epudiation, **I**nformation disclosure, **D**enial of service, **E**levation of privilege.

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
| **L1 — must ship** | by **Dec 28** | WireGuard; 3 sites with VyOS zones + VLANs; IPsec mesh (PSK); Keycloak (5 roles, LoA1/2, step-up); Envoy (OAuth2, JWT, ext_authz, fail-closed, mTLS); OPA + tests; posture agent/collector; **TACACS+**; 5 apps + DMZ; rsyslog on MON; scenarios 1–22; measurements |
| **L2 — if L1 is green** | only if the Dec 28 gate passes early | IPsec with certificates; `step-ca` 24 h device certificates + CRL; Suricata + feedback loop (scenario 23); Loki/Grafana; syslog over TLS; MFA for TACACS+ |
| **L3 — future work (report only)** | — | **RADIUS / 802.1X** network admission + dynamic VLAN; TPM attestation / MDM-EDR; Keycloak HA; risk scoring; automated response |

---

## 15. Team and schedule

See [plan.md](plan.md). It replaces the 17 December schedule.

---

## 16. Repository layout

See the [README](../README.md) and [CONTRIBUTING.md](../CONTRIBUTING.md).

---

## 17. Open questions for the team

1. ~~Who hosts the WireGuard hub?~~ **Decided on 26 December: Shino** (see 5.1).
2. Which **hypervisor** does each peer use? VirtualBox is weak for nested EVE; prefer KVM or VMware.
3. Do we have **IOL and VyOS images** for EVE? Without IOL, use Open vSwitch.
4. **Report language:** French, to match the brief?

---

## Appendix — Acronyms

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
