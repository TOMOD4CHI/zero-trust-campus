"""Check a pull request against CONTRIBUTING.md. Run by .github/workflows/pr-rules.yml."""
import json
import os
import re
import subprocess
import sys

MAX_MB = 5


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.splitlines()


def problems(pr, changed, approvals):
    title, body = pr["title"], pr["body"] or ""
    base, head = pr["base"]["ref"], pr["head"]["ref"]
    if base == "main" and head != "develop":
        yield "Only develop may be merged into main. Change the base branch to develop."
    if base == "main":
        return      # a release: its content was already checked on the way into develop
    kind = re.match(r"(feat|fix|docs|test|chore|ci|refactor)\([a-z0-9-]+\) ?: \S", title)
    if not kind:
        yield "The title must look like: feat(opa): deny stale posture"
    elif kind[1] == "feat" and not re.search(r"\b[SBFR]\d\b", body):
        yield "The description names no task of docs/plan.md, such as B2."
    if len(re.findall(r"^\s*[-*] \[[xX]\]", body, re.M)) < 2:
        yield "Tick both boxes of the template: no secret, and contracts."
    if not re.search(r"```|^\s*\|.*\||!\[", re.sub(r"<!--.*?-->", "", body, flags=re.S), re.M):
        yield "Show how you checked it: a command with its output, a table of results, or a screenshot."
    if any(f.startswith("contracts/") for f in changed) and len(approvals) < 2:
        yield (f"contracts/ changed: both teammates must approve ({len(approvals)} of 2). "
               "After the last approval, use 'Re-run jobs' on this check.")


def approvals(pr):
    """Who approves now: the last approval or refusal of each reviewer counts."""
    out = subprocess.run(["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/pulls/{pr['number']}/reviews?per_page=100"],
                         check=True, capture_output=True, text=True).stdout
    last = {r["user"]["login"]: r["state"] for r in json.loads(out)
            if r["state"] in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED")}
    return {u for u, state in last.items() if state == "APPROVED" and u != pr["user"]["login"]}


def main():
    pr = json.load(open(os.environ["GITHUB_EVENT_PATH"]))["pull_request"]
    changed = git("diff", "--name-only", f"origin/{pr['base']['ref']}...HEAD")
    touches_contracts = any(f.startswith("contracts/") for f in changed)
    found = list(problems(pr, changed, approvals(pr) if touches_contracts else set()))
    found += [f"{f} must not be in Git (see .gitignore)." for f in git("ls-files", "-ci", "--exclude-standard")]
    found += [f"{f} is larger than {MAX_MB} MB." for f in changed
              if os.path.isfile(f) and os.path.getsize(f) > MAX_MB * 2**20]
    for p in found:
        print(f"::error title=PR rules::{p}")
    print(f"{len(found)} problem(s)." if found else "The pull request follows the rules.")
    sys.exit(bool(found))


if __name__ == "__main__":
    main()
