# Zero Trust Campus

A simulated faculty network (EVE-NG Community, 3 sites on 3 PCs) where every request is allowed or denied from the user's identity, the device's state and the connection context.

| Read this | For |
|---|---|
| [docs/architecture.md](docs/architecture.md) | The design, with every concept explained |
| [docs/diagrams/](docs/diagrams/) | Every architecture and workflow diagram |
| [docs/plan.md](docs/plan.md) | Who does what, by when, and what we cut if we slip |
| [contracts/](contracts/) | Addresses, access rules and data formats we all build against |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branches, reviews, secrets |

| Person | PC | Site | Main area |
|---|---|---|---|
| Shino | 8 GB | C, annex | Policies, posture, certificates, tests, report editing |
| Baha | 24 GB | A, datacenter | Keycloak, Envoy, apps, log server |
| Frozedy | 16 GB | B, main campus | WireGuard, VyOS, IPsec, DMZ, TACACS+ on devices |
