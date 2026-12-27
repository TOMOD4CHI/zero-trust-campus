# Plan, 22 to 31 December 2026

The first schedule started on 17 December. This one starts on 22 December and assumes nothing is built yet. If you already have something working, close its task.

**What changed:** the freeze moves from 27 to 28 December, optional extras are dropped unless we are early, and each of us writes our report chapter while building.

## Gates

| Gate | When | We must be able to show | If not |
|---|---|---|---|
| G0 | Tue 22, tonight | Decisions below answered, contracts approved | Decide on a call; nobody starts on guesses |
| G1 | Thu 24, evening | PCs ping over WireGuard. In plain Docker: student gets 200 on LMS and 403 on finance. One VyOS site isolates its VLANs | No direct tunnel: rent a VPS relay. Envoy login stuck: put oauth2-proxy in front |
| G2 | Sat 26, evening | A Site B endpoint opens LMS through IPsec and Envoy | Run Sites A and B together on Baha's PC, and report the 3-PC link as partial |
| G3 | Mon 28, evening | **Feature freeze.** Scenarios 1 to 22 run, failures listed | Apply the cut list; only fixes after this |
| G4 | Wed 30, evening | Report complete, read by all three | Cut text, not evidence |
| Submit | Thu 31, **midday** | Report and repo handed in | The afternoon is the only spare time |

## Decisions needed tonight

1. **WireGuard hub:** decided on 26 December, Shino. The home has a public IPv4 address. The cost is an upload of about 2 Mbps, shared by all traffic between sites.
2. **Hypervisor:** what do Baha and Frozedy run EVE in, and is nested virtualization on?
3. **Images:** everyone needs the same VyOS build. IOL L2 and L3 images are already in the course folder.
4. **Report language:** French, like the brief?

## Tasks

"Waits for" lists what must be finished first. Everything else can start at once.

### Shino

| ID | Task | Due | Waits for | Done when |
|---|---|---|---|---|
| S0 | Repo on GitHub, contracts approved | 22 | | Both teammates can push a branch |
| S1 | OPA rules and tests from the access matrix | 24 | S0 | `opa test` passes for scenarios 1 to 8, 12, 14, 15 and 19 |
| S2 | CA and device certificate scripts | 23 | | `openssl verify` accepts a device certificate with its device ID |
| S3 | Posture collector | 25 | S2 | A report updates OPA; a report without a valid certificate is refused |
| S4 | Posture agent on the laptop | 26 | S3 | Turning the firewall off shows in OPA within 60 s |
| S5 | TACACS+ server config, two roles | 25 | | A test client logs in as `itadm01` and `noc01` |
| S6 | Site C and laptop bridge | 27 | F2, F3, B4 | The laptop opens LMS from Site C; home Internet still works |
| S7 | Scenario scripts, evidence run | 28 | G2 | Every scenario has a result and a log line |
| S8 | Performance measurements. Cost of Envoy and OPA: measured. **Between sites: dropped,** the hub's 2 Mbit/s home upload would be measured, not our architecture | | | Report, section 9.1 |

### Baha

| ID | Task | Due | Waits for | Done when |
|---|---|---|---|---|
| B1 | Keycloak: realm, 5 roles, demo users, token claims | 23 | S0 | A decoded token matches `contracts/interfaces.md` |
| B2 | Envoy with login, token check and OPA, in plain Docker | 24 | B1 | Browser login works; stopping OPA gives 403 |
| B3 | App image, 5 instances | 24 | | Each answers with its name and the user |
| B4 | Site A in EVE, stack moved in | 26 | B2, F2 | LMS opens from another Site A VLAN |
| B5 | Step-up login and device certificates at Envoy | 27 | B2, S2 | Finance asks for OTP; OPA receives the device ID |
| B6 | Log server | 27 | B4 | Envoy, OPA, Keycloak and VyOS lines arrive, without tokens |

### Frozedy

| ID | Task | Due | Waits for | Done when |
|---|---|---|---|---|
| F1 | WireGuard between the 3 PCs, host firewall | 23 | Decision 1 | All PCs ping; home LANs are not reachable |
| F2 | VyOS site template: VLANs, zones, default deny | 24 | S0 | A guest cannot reach the students VLAN and the drop is logged |
| F3 | IPsec, A to B first, then C | 26 | F1, F2 | Sites ping; `tcpdump` on `wg0` shows only IKE and ESP |
| F4 | Site B endpoints and DMZ portal | 26 | F2 | A guest opens the portal and nothing internal |
| F5 | TACACS+ on VyOS and the switches | 27 | S5, F3 | `noc01` cannot run `configure`; commands are logged |
| F6 | Final firewall rules | 27 | B4, F3 | Direct access to an app is dropped |

### Report

| ID | Chapter | Owner | Draft | Final |
|---|---|---|---|---|
| R1 | Introduction, policies, posture, tests, performance, limits | Shino | 28 | 30 |
| R2 | Identity, Envoy, apps, logs | Baha | 28 | 30 |
| R3 | Network, IPsec, firewall, TACACS+ | Frozedy | 28 | 30 |

## Where we are most exposed

F1 → F3 → G2 is the longest chain, and Frozedy carries all of it. Shino pairs with Frozedy on F1 tonight, and Baha tests F2 on their own PC on the 24th.

## If we fall behind, cut in this order

1. Suricata, Grafana, certificate-based IPsec and MFA for TACACS+ (already out unless G3 passes early)
2. Two of the five apps: keep LMS, finance and records
3. The IPsec link B to C, routing it through A
4. Site C in EVE; scenario 16 then becomes future work

**Never cut:** central login with 5 user types, MFA, roles, device posture, connection context, segmentation, measurements, the report. The brief asks for each of them.

## Each day

- **Morning:** merge `develop` into your branch and post three lines: done, next, blocked.
- **Evening:** push, even if unfinished, and update your tasks.
- **Stuck for two hours:** ask the group.
