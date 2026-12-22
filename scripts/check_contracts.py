"""Check that the shared contracts agree with each other."""
import ipaddress as ip
import sys
from pathlib import Path

import yaml

root = Path(__file__).resolve().parent.parent / "contracts"
plan = yaml.safe_load((root / "addressing-plan.yml").read_text())
matrix = yaml.safe_load((root / "access-matrix.yml").read_text())
errors = []

sites = plan["sites"]
number = {s: i for i, s in enumerate(sites, 1)}
subnets = {}
for vlan, v in plan["vlans"].items():
    for s in v["sites"]:
        net = ip.ip_network(f"10.{number[s]}.{vlan}.0/24")
        subnets[net] = v["zone"]
        if not net.subnet_of(ip.ip_network(sites[s]["prefix"])):
            errors.append(f"{net} is outside site {s}")

nets = [ip.ip_network(s[k]) for s in sites.values() for k in ("prefix", "wan")]
nets += [ip.ip_network(n) for n in plan["ipsec_links"].values()]
nets.append(ip.ip_network(plan["underlay"]["wireguard"]))
for i, a in enumerate(nets):
    errors += [f"{a} overlaps {b}" for b in nets[i + 1:] if a.overlaps(b)]

for name, h in plan["hosts"].items():
    if not any(ip.ip_address(h["ip"]) in n for n in subnets):
        errors.append(f"host {name} ({h['ip']}) is in no declared VLAN")

allowed = [ip.ip_network(n) for n in plan["underlay"]["allowed_prefixes"]]
for s, v in sites.items():
    if any(ip.ip_network(v["prefix"]).overlaps(n) for n in allowed):
        errors.append(f"WireGuard would carry site {s} campus traffic outside IPsec")

zones = set(subnets.values())
roles = {"STUDENT", "FACULTY", "GUEST", "ADMIN_STAFF", "IT_ADMIN"}
for name, r in matrix["resources"].items():
    if name not in plan["names"]["envoy"]:
        errors.append(f"resource {name} has no name behind Envoy")
    for rule in r.get("rules", [r]):
        errors += [f"{name}: unknown role {x}" for x in set(rule["roles"]) - roles]
        errors += [f"{name}: unknown zone {x}" for x in set(rule.get("zones", [])) - zones]
        if (r["client"] == "campus-high") != (rule["level"] == 2):
            errors.append(f"{name}: level {rule['level']} does not fit client {r['client']}")

print("\n".join(errors) or "Contracts agree.")
sys.exit(bool(errors))
