"""Device register: who owns each device, and is it revoked or flagged?

Only an administrator runs this, on the server itself. There is no network access to it.
  python3 devices.py register ADMIN-PC-01 admin01
  python3 devices.py revoke|restore|flag|unflag ADMIN-PC-01
  python3 devices.py list
"""
import json, os, re, sys, tempfile
from pathlib import Path

ID = re.compile(r"[A-Z0-9][A-Z0-9-]{0,62}")
CHANGES = {"revoke": {"revoked": True}, "restore": {"revoked": False},
           "flag": {"flagged": True}, "unflag": {"flagged": False}}


def load(path):
    data = json.loads(Path(path).read_text())
    for name, d in data.items():
        if not (ID.fullmatch(name) and isinstance(d["owner"], str)
                and isinstance(d["revoked"], bool) and isinstance(d["flagged"], bool)):
            raise ValueError(f"bad entry for {name}")
    return data


def save(path, data):
    """Write a new file, then swap it in, so the collector never reads half a file."""
    path = Path(path)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".devices-")
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=2, sort_keys=True)
    os.replace(tmp, path)


def register(path, device, owner):
    if not ID.fullmatch(device):
        raise ValueError("device ID must look like ADMIN-PC-01")
    data = load(path) if Path(path).exists() else {}
    if device in data:
        raise ValueError(f"{device} is already registered")
    data[device] = {"owner": owner, "revoked": False, "flagged": False}
    save(path, data)


def change(path, device, **fields):
    data = load(path)
    if device not in data:
        raise ValueError(f"{device} is not registered")
    data[device].update(fields)
    save(path, data)


def main(args):
    path = os.environ.get("REGISTRY", "/registry/devices.json")
    if len(args) == 3 and args[0] == "register":
        register(path, args[1], args[2])
    elif len(args) == 2 and args[0] in CHANGES:
        change(path, args[1], **CHANGES[args[0]])
    elif args != ["list"]:
        sys.exit(__doc__)
    for name, d in (load(path) if Path(path).exists() else {}).items():
        print(f"{name:20} owner={d['owner']:10} revoked={d['revoked']} flagged={d['flagged']}")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except ValueError as e:
        sys.exit(f"error: {e}")
