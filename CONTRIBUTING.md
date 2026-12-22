# Working together

**Branches.** `main` holds demo-ready states, tagged at each gate. `develop` is where work meets. Work on `feature/<area>-<topic>` or `fix/<area>-<topic>`, for one or two days at most, then open a PR to `develop`.

**Commits.** `feat(opa): deny stale posture`. The word in brackets is the folder or area.

**Reviews.** One teammate approves each PR. A PR that touches `contracts/` needs both of the others, because it can break their work.

**Done** means the task's "done when" check in [docs/plan.md](docs/plan.md) was run and its output is in the PR.

**Never commit:** private keys, pre-shared keys, `.env` files, raw Keycloak exports (they hold client secrets and password hashes), VyOS configs with secrets still in them, or IOL/VyOS images. Commit `*.example` files with placeholders. `.gitignore` catches file names, not secrets pasted inside a config, so read your diff.

**If a secret is pushed,** replace it at once. Deleting the commit is not enough.
