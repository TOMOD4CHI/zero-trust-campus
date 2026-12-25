# Working together

**Branches.** `main` holds demo-ready states, tagged at each gate. `develop` is where work meets. Work on `feature/<area>-<topic>` or `fix/<area>-<topic>`, for one or two days at most, then open a PR to `develop`.

**Commits.** `feat(opa): deny stale posture`. The word in brackets is the folder or area.

**Reviews.** One teammate approves each PR. A PR that touches `contracts/` needs both of the others, because it can break their work.

**Automatic checks** run on every PR. Open the red one to read what to fix.

| Check | Refuses |
|---|---|
| `checks` | Contracts that disagree; VyOS configs that break the address plan, use an undefined zone or rule, or let anything but Envoy reach APPS; secrets; failing policy or collector tests; broken scripts and Compose files |
| `scenarios` | Any access scenario that gives the wrong answer with the real Envoy, OPA and collector |
| `pr-rules` | A PR that does not target `develop`, a wrong title, a `feat` without its task, no proof of testing, boxes left empty, ignored or very large files, and a `contracts/` change without two approvals |

They cannot test a real VyOS, a Cisco switch, IPsec, EVE-NG or the Keycloak login. For those, the proof in the PR is still what counts.

**Done** means the task's "done when" check in [docs/plan.md](docs/plan.md) was run and its output is in the PR.

**Never commit:** private keys, pre-shared keys, `.env` files, raw Keycloak exports (they hold client secrets and password hashes), VyOS configs with secrets still in them, or IOL/VyOS images. Commit `*.example` files with placeholders. `.gitignore` catches file names, not secrets pasted inside a config, so read your diff.

**If a secret is pushed,** replace it at once. Deleting the commit is not enough.
