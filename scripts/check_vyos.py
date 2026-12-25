"""Check each site's VyOS commands against contracts/addressing-plan.yml.

It reads the text only: a config that passes here must still be committed on a real VyOS.
"""
import ipaddress as ip
import re
import shlex
import sys
from pathlib import Path

import yaml

root = Path(__file__).resolve().parent.parent
plan = yaml.safe_load((root / "contracts/addressing-plan.yml").read_text())
links = [ip.ip_network(n) for n in plan["ipsec_links"].values()]
envoy = plan["hosts"]["envoy"]["ip"]


def commands(files):
    for f in files:
        for line in f.read_text().splitlines():
            if line.startswith("set "):
                yield shlex.split(line)[1:]


def check(site, number, cmds):
    """Yield one message per mistake."""
    text = [" ".join(c) for c in cmds]

    def find(pattern):
        return [m.groups() for m in (re.fullmatch(pattern, t) for t in text) if m]

    # --- addresses
    expected = {f"10.{number}.{v}.1/24": v for v, d in plan["vlans"].items() if site in d["sites"]}
    wan = str(ip.ip_network(plan["sites"][site]["wan"])[2]) + "/24"
    interfaces, seen = set(), set()
    for kind, name, vif, address in find(r"interfaces (ethernet|vti) (\S+)(?: vif (\d+))? address (\S+)"):
        interfaces.add(f"{name}.{vif}" if vif else name)
        seen.add(address)
        if kind == "vti":
            if not any(ip.ip_interface(address).network == n for n in links):
                yield f"{name}: {address} is not an IPsec link of the plan"
        elif address != wan and address not in expected:
            yield f"{name}: {address} is not a VyOS address of site {site} in the plan"
        elif vif and expected.get(address) != int(vif):
            yield f"{name}.{vif}: {address} belongs to another VLAN"
    for address, vlan in expected.items():
        if address not in seen:
            yield f"VLAN {vlan} ({plan['vlans'][vlan]['zone']}) is missing: no interface has {address}"
    if wan not in seen:
        yield f"no interface has the WAN address {wan}"

    # --- zones: everything belongs to one, and everything is refused and logged by default
    members = {i: z for z, i in find(r"firewall zone (\S+) member interface (\S+)")}
    local = {z for z, in find(r"firewall zone (\S+) local-zone")}
    zones = set(members.values()) | local
    if not local:
        yield "no local-zone: nothing protects the router itself"
    for i in sorted(interfaces - set(members)):
        yield f"{i} is in no firewall zone"
    for z in sorted(zones):
        if f"firewall zone {z} default-action drop" not in text:
            yield f"zone {z} does not drop by default"
        if f"firewall zone {z} default-log" not in text:
            yield f"zone {z} does not log its drops"

    # --- every name that is used must exist, or VyOS refuses the commit
    rulesets = {n for n, in find(r"firewall ipv4 name (\S+) default-action \S+")}
    for n, action in find(r"firewall ipv4 name (\S+) default-action (\S+)"):
        if action != "drop":
            yield f"rules {n} do not drop by default"
    for to, source, name in find(r"firewall zone (\S+) from (\S+) firewall name (\S+)"):
        for z in {to, source} - zones:
            yield f"zone {z} is used but never defined"
        if name not in rulesets:
            yield f"rules {name} are used but never defined"
        if to == "APPS" and source not in local:
            for rule, in find(rf"firewall ipv4 name {re.escape(name)} rule (\d+) action accept"):
                if f"firewall ipv4 name {name} rule {rule} source address {envoy}" not in text:
                    yield f"rules {name}, rule {rule}: only Envoy ({envoy}) may reach APPS"
    groups = {g for g, in find(r"firewall group \S+-group (\S+) .*")}
    for g, in find(r"firewall ipv4 .* group \S+-group (\S+)"):
        if g not in groups:
            yield f"group {g} is used but never defined"

    # --- IPsec and secrets
    if any(t.startswith("vpn ipsec site-to-site") for t in text):
        if not find(r"(protocols static route 172\.16\.0\.0/16 next-hop) \S+"):
            yield "IPsec needs a route to the other sites: 172.16.0.0/16"
    for secret, in find(r"vpn ipsec authentication psk \S+ secret (\S+)"):
        if not secret.startswith("PSK_"):
            yield "an IPsec key looks real: commit a PSK_... placeholder, and replace the key"
    if find(r"(system login user \S+ authentication (?:plaintext|encrypted)-password) .*"):
        yield "a login password is in the file"


failed = False
for number, site in enumerate(plan["sites"], 1):
    files = sorted((root / f"sites/site-{site}").glob(f"vyos-{site}*"), key=lambda f: ("stage2" in f.name, f.name))
    if not files or "stage2" in files[0].name:
        print(f"site {site}: skipped, no first-stage VyOS config yet")
        continue
    errors = list(dict.fromkeys(check(site, number, list(commands(files)))))
    failed |= bool(errors)
    print(f"site {site}: {', '.join(f.name for f in files)}: {'OK' if not errors else f'{len(errors)} problem(s)'}")
    for e in errors:
        print(f"::error title=Site {site.upper()} VyOS::{e}")
sys.exit(failed)
