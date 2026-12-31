# Zero Trust Campus

A faculty network spread over three sites, where plugging in a cable gives you nothing. Each request to an application is checked: who is asking, from which device, in what state, from where and at what time.

We built it as a three-person project. Each site runs in virtual machines on one of our PCs, in three different homes. WireGuard links the homes and plays the part of the Internet. The campus VPN is IPsec, on top of it.

![The three sites and the IPsec tunnels between them](docs/diagrams/architecture/00-sites.svg)

The full report is in [French](report/rapport_fr.pdf) and in [English](report/report_en.pdf).

## What happens when someone opens an application

```mermaid
sequenceDiagram
  participant U as Device
  participant E as Envoy
  participant K as Keycloak
  participant O as OPA
  participant A as Application
  U->>E: HTTPS with the device certificate
  E-->>U: No session yet, go and log in
  U->>K: Password, plus a one-time code for records, finance and netmgmt
  K-->>U: Authorization code
  U->>E: Authorization code
  E->>K: Exchange it for tokens
  K-->>E: Signed token
  E->>O: User, role, login level, device, address, page
  alt allowed
    O-->>E: Yes
    E->>A: Request
    A-->>U: Page
  else denied
    O-->>E: No, and why
    E-->>U: 403
  end
```

If OPA stops, Envoy refuses everything. The check adds about 3 ms to a request.

The firewalls do their part before that. Every VLAN is its own zone on the VyOS routers, closed by default, and users can reach Envoy but never the applications directly.

## Who can open what

| Application | Who | Login | Device |
|---|---|---|---|
| LMS | Students, faculty | Password | Registered |
| Teaching | Faculty | Password | Registered |
| Records | Admin staff | Password and code | Compliant |
| Records, own file, read only | Students | Password and code | Registered |
| Finance, 07:00 to 20:00, from the staff VLAN | Admin staff | Password and code | Compliant |
| NetMgmt, from the IT VLAN | IT admins | Password and code | Compliant |
| Guest portal | Guests of site B | None | Any |

A registered device has a certificate we issued and has not been revoked. A compliant one also belongs to the person using it and sent a healthy report in the last 5 minutes.

OPA follows [`contracts/access-matrix.yml`](contracts/access-matrix.yml). If this table and that file ever disagree, the file is right.

Routers and switches are separate: IT admins log in to them with TACACS+. `itadm01` can configure, `noc01` can only look. A local account takes over if the TACACS+ server is down.

## Addresses

Subnets are `10.<site>.<vlan>.0/24`, with site A = 1, B = 2, C = 3. The router is always `.1`.

| VLAN | Used for | Sites |
|---|---|---|
| 10 | Management | A, B, C |
| 15 | IT admins | B |
| 20 | Students | B, C |
| 30 | Faculty | B, C |
| 40 | Admin staff | B, C |
| 50 | Guests | B, C |
| 60 | Keycloak, Envoy, OPA, TACACS+, DNS, NTP | A |
| 70 | Applications | A |
| 80 | DMZ, guest portal | B |
| 90 | Logs | A |

## Setting it up

The order matters, because each step needs the one before. The exact commands are in each guide.

1. Link the three PCs: [underlay](underlay/README.md)
2. Load the routers and switches, one stage at a time: [site A](sites/site-a/README.md), [site B](sites/site-b/README.md), [site C](sites/site-c/README.md)
3. Issue the certificates: [pki](pki/README.md)
4. Start Keycloak, Envoy, OPA and the other core services: [zt-core](zt-core/README.md)
5. Start the applications: [apps](apps/README.md)
6. Start the log server: [monitoring](monitoring/README.md)
7. Install the agent on the user PCs: [posture](posture/README.md)

No secret is in the repository. Replace the `CHANGE_ME_*` and `PSK_*` values in your own copy, and don't commit it.

## Tests

We wrote 22 scenarios. 15 were played on the sites' own equipment, 6 on test machines, and 1 was only checked in the policy rules. The [report](report/report_en.pdf) lists them all, and the screenshots and logs are in [tests](tests/README.md).

| A guest gets the portal and nothing else | Finance refused after 20:00 |
|---|---|
| ![Guest PC: the portal opens, SSH is blocked](tests/evidence/site-b-portal/1-guest-opens-portal.png) | ![403, reason: hours](tests/evidence/scenario_15/finance_403_hours_crop.png) |

Site B's tunnels to A and C, over the real link between our homes. During the pings, no campus address could be read on the wire:

![IPsec tunnels up from site B](report/latex_sources/img/tunnels.png)

GitHub runs the policy, collector, agent and access tests on every PR. To run most of them yourself, you need Python with PyYAML, and OPA 1.23:

```bash
python3 scripts/check_contracts.py
python3 scripts/check_vyos.py
opa test policies/opa/campus.rego policies/opa/campus_test.rego contracts/access-matrix.yml contracts/addressing-plan.yml
(cd posture/collector && python3 -m unittest)
(cd posture/agent && python3 -m unittest)
```

## What it doesn't do

- A PC reports its own health, so someone with admin rights on it can lie. A real campus would need a TPM or an MDM.
- A disabled account can keep working for up to 3 minutes, until its token expires.
- Nothing is duplicated. If Keycloak goes down, nobody can log in.
- Site B's switch is a Linux bridge, not a Cisco one, because we had no image for it there.
- Site C's switch doesn't use TACACS+ yet. The configuration is written but not loaded.

## Finding your way around

| Folder | Contains |
|---|---|
| [contracts](contracts/) | Addresses, access rules and data formats that everything else follows |
| [docs](docs/) | [Architecture](docs/architecture.md), [design decisions](docs/adr/), [diagrams](docs/diagrams/), [switch security](docs/switch-security.md), [plan](docs/plan.md) |
| [sites](sites/) | Router and switch configurations |
| [policies](policies/opa/README.md) | OPA rules and their tests |
| [report](report/README.md) | Report sources and PDFs |

Working on the repo? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.

## Who did what

| | Site | Main work |
|---|---|---|
| Saif | C, annex | Policies, posture, certificates, tests, report editing |
| Baha | A, datacenter | Keycloak, Envoy, applications, log server |
| Ayoub | B, main campus | WireGuard, VyOS, IPsec, DMZ, TACACS+ on the devices |
