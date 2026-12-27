# Report

**Owner:** Everyone, edited by Shino

**Holds:** Report source and figures

**Tasks:** R1 to R3 in [the plan](../docs/plan.md)

| File | Content |
|---|---|
| `rapport_fr.pdf` | The report, in French |
| `report_en.pdf` | The same report, in English |
| `latex_sources/` | Their source: one `.tex` per language, with the shared preamble, figures and references |
| `site-a/` | Baha's first report on Site A, from 25 December. Older than the current router, rules and posture |

## Edit and build

Change **both** languages, `rapport_fr.tex` and `report_en.tex`, then from `report/latex_sources/`:

```
latexmk -pdf rapport_fr.tex report_en.tex
cp rapport_fr.pdf report_en.pdf ..
```

Overleaf works too: upload the content of the folder.

## Remaining parts

Each one is marked `[TODO]` in the reports. Drafts are due on 28 December, the final version on the 30th.

| Section | Missing | Who |
|---|---|---|
| 2. VyOS and IPsec | Addressing plan and VLANs of each site | Frozedy |
| 2 | Extract of the VyOS zones, with the default deny rule | Frozedy |
| 2 | IPsec settings and WireGuard gateway configuration | Frozedy |
| 3. Keycloak | Realm, and the clients `campus-std` and `campus-high` | Baha |
| 3 | What a token contains: role, login level, student number | Baha |
| 3 | The 13 login cases one by one, and scenario 11 (disabled account) | Baha |
| No section yet | Envoy, the five applications and the log server, part of R2 | Baha |
| 6. TACACS+ | Server configuration and the commands each account may run | Frozedy, with Shino |
| 6 | Log lines showing a command refused to `noc01` | Frozedy, with Baha: the switch is at Site A |
| 2 | Switch protections: port security, VLAN hardening, `login block-for`, DHCP snooping. **Only those proven on the real switch**, with the screenshot of the blocked attack. The others go in the limits, with ARP inspection, which our Cisco image does not support. Facts: [switch security](../docs/switch-security.md) | Each for their site, Shino edits |
| 7. Tests | Scenario 21: SSH from a student PC to a router | Frozedy |
| 5.4 | A source for the encrypted work space on personal computers | Shino |
| 8.1 | The measurements of table 17 | Shino, with both |
| Cover | Names of the authors | Everyone |

Never show a password, a key or a public IP in the text or in a screenshot.
