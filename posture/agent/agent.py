"""Posture agent: every 30 s, tells the collector how healthy this PC is.

It sends four facts and nothing else. Who this PC is comes from its certificate,
and the date comes from the collector's clock.
A check that fails or cannot answer counts as false: doubt never opens access.
"""
import http.client, json, os, re, socket, ssl, subprocess, time
from pathlib import Path

EVERY = 30              # seconds between two reports: a change must show in OPA within 60
UPDATES_EVERY = 600     # the update check costs almost 2 s of processor
LISTS_MAX_AGE = 7 * 86400
APT_REFRESHED = ["/var/lib/apt/periodic/update-success-stamp", "/var/lib/apt/lists"]


# --- The four checks

def service_running(name):
    """Not for ufw: its service says "active" even when that firewall is turned off."""
    r = subprocess.run(["systemctl", "is-active", name], capture_output=True, text=True, timeout=10)
    return r.stdout.strip() == "active"


def on_luks(disk):
    """Is this disk LUKS, or made only of LUKS disks? `disk` is a folder of /sys/dev/block."""
    uuid = disk / "dm/uuid"
    if uuid.exists() and uuid.read_text().startswith("CRYPT-LUKS"):
        return True
    under = list((disk / "slaves").iterdir()) if (disk / "slaves").is_dir() else []
    return bool(under) and all(on_luks(d) for d in under)


def storage_encrypted(folder):
    """If the encrypted storage is locked, the folder sits on the ordinary disk: false."""
    dev = os.stat(folder).st_dev
    return on_luks(Path(f"/sys/dev/block/{os.major(dev)}:{os.minor(dev)}"))


def security_updates_done():
    """No security update is waiting, judged on package lists less than a week old."""
    refreshed = max(os.stat(p).st_mtime for p in APT_REFRESHED if os.path.exists(p))
    if time.time() - refreshed > LISTS_MAX_AGE:
        return False
    r = subprocess.run(["apt-get", "--simulate", "dist-upgrade"], capture_output=True, text=True,
                       timeout=20, env={**os.environ, "LC_ALL": "C"})
    # Inst openssl [old] (new Ubuntu:24.04/noble-security [amd64])
    waiting = re.search(r"^Inst .*\(.*-security\b", r.stdout, re.M)
    return r.returncode == 0 and not waiting


def remember(check, seconds, clock=time.monotonic):
    """Keep a good answer for a while. A bad one is checked again each time."""
    good_until = None

    def cached():
        nonlocal good_until
        if good_until is None or clock() >= good_until:
            good_until = clock() + seconds if check() is True else None
        return good_until is not None
    return cached


def checks(storage):
    return {
        "firewall_enabled": lambda: service_running("firewalld"),
        "disk_encrypted": lambda: storage_encrypted(storage),
        "security_agent_running": lambda: service_running("auditd"),
        "updates_ok": remember(security_updates_done, UPDATES_EVERY),
    }


def run_checks(todo):
    health = {}
    for name, check in todo.items():
        try:
            health[name] = check() is True
        except Exception as e:      # whatever went wrong, this fact is not proven
            log(result="error", check=name, reason=f"{type(e).__name__}: {e}")
            health[name] = False
    return health


# --- Sending

def send(health, server, port, cert, key, ca, address=None):
    """Mutual TLS: we trust only the campus CA, and the collector sees our certificate."""
    tls = ssl.create_default_context(cafile=ca)
    tls.load_cert_chain(cert, key)
    c = http.client.HTTPSConnection(server, port, timeout=5)
    try:
        raw = socket.create_connection((address or server, port), timeout=5)
        try:
            c.sock = tls.wrap_socket(raw, server_hostname=server)
        except BaseException:
            raw.close()
            raise
        c.request("POST", "/report", json.dumps(health))
        return c.getresponse().status
    finally:
        c.close()


def log(**event):
    print(json.dumps({"service": "posture-agent", **event}), flush=True)


class Reporter:
    def __init__(self, todo, send, log=log):
        self.todo, self.send, self.log, self.last = todo, send, log, None

    def once(self):
        health = run_checks(self.todo)
        event = {"unhealthy": [k for k, ok in health.items() if not ok]}
        try:
            status = self.send(health)
            event.update(result="accepted" if status == 204 else "refused", status=status)
        except (OSError, http.client.HTTPException) as e:     # try again next time, keep nothing
            event.update(result="error", reason=f"{type(e).__name__}: {e}")
        if event != self.last:      # only what changes, not a line every 30 s
            self.log(**event)
        self.last = event


def main():
    env = os.environ
    secrets = env.get("CREDENTIALS_DIRECTORY", ".")     # filled by systemd, see campus-agent.service
    server, port = env.get("SERVER", "posture.campus.internal"), int(env.get("PORT", "8443"))
    reporter = Reporter(checks(env.get("STORAGE", "/mnt/campus")), lambda health: send(
        health, server, port, f"{secrets}/device.crt", f"{secrets}/device.key", f"{secrets}/ca.crt",
        env.get("ADDRESS")))
    while True:
        start = time.monotonic()
        reporter.once()
        time.sleep(max(0, EVERY - (time.monotonic() - start)))


if __name__ == "__main__":
    main()
