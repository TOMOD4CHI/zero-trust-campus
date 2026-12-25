"""Posture collector: receives device health reports and gives OPA the facts.

It decides nothing about access. Device identity comes from the TLS certificate,
the date from this machine's clock, and the address from the connection.
"""
import json, os, ssl, sys, threading, time, urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import devices

HEALTH = ("firewall_enabled", "disk_encrypted", "security_agent_running", "updates_ok")
PREFIX = "urn:campus:device:"
NEVER = "1970-01-01T00:00:00Z"
MAX_BODY = 4096
TIMEOUT = 10        # seconds a client may stay silent
SYNC_EVERY = 2      # seconds between two updates of OPA


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()


def log(**event):
    print(json.dumps({"time": now(), "service": "posture", **event}), flush=True)


def device_id(cert):
    """The device named in a verified certificate, or None. Exactly one name is accepted."""
    uris = [value for kind, value in cert.get("subjectAltName", ()) if kind == "URI"]
    if len(uris) != 1 or not uris[0].startswith(PREFIX):
        return None
    name = uris[0][len(PREFIX):]
    return name if devices.ID.fullmatch(name) else None


def parse_report(body):
    """Exactly the four health fields, each true or false. Anything else is refused."""
    try:
        report = json.loads(body)
    except (ValueError, RecursionError):
        raise ValueError("not JSON") from None
    if not isinstance(report, dict) or set(report) != set(HEALTH):
        raise ValueError("wrong fields")
    if not all(isinstance(v, bool) for v in report.values()):
        raise ValueError("values must be true or false")
    return report


class State:
    """The register (from the file) plus the last report of each device (in memory)."""

    def __init__(self, registry):
        self.path = registry
        self.lock = threading.Lock()
        self.reports = {}
        self.known = devices.load(registry)

    def registered(self):
        try:
            self.known = devices.load(self.path)
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
            log(result="error", reason=f"register unreadable, keeping the last one: {type(e).__name__}")
        return self.known

    def add(self, device, health, ip):
        with self.lock:
            self.reports[device] = {**health, "ip": ip, "last_seen": now()}

    def document(self):
        """What OPA stores at data.devices. A device that never reported is unhealthy."""
        empty = {**dict.fromkeys(HEALTH, False), "ip": "", "last_seen": NEVER}
        with self.lock:
            return {name: {**d, **self.reports.get(name, empty)} for name, d in self.registered().items()}


class Handler(BaseHTTPRequestHandler):
    server_version = "posture"
    sys_version = ""

    def do_POST(self):
        device = device_id(self.connection.getpeercert())
        try:
            size = int(self.headers.get("Content-Length", ""))
        except ValueError:
            size = -1
        body = self.rfile.read(min(max(size, 0), 16 * MAX_BODY))
        if self.path != "/report":
            return self.answer(404, device, "unknown path")
        if device is None:
            return self.answer(403, device, "no device ID in certificate")
        entry = self.server.state.registered().get(device)
        if entry is None:
            return self.answer(403, device, "not registered")
        if entry["revoked"]:
            return self.answer(403, device, "revoked")
        if size > MAX_BODY:
            return self.answer(413, device, "report too large")
        try:
            health = parse_report(body)
        except ValueError as e:
            return self.answer(400, device, str(e))
        self.server.state.add(device, health, self.client_address[0])
        self.answer(204, device, None, health)

    def answer(self, status, device, reason, health=None):
        event = {"device": device, "ip": self.client_address[0]}
        if reason:
            event.update(result="refused", reason=reason)
        else:
            event.update(result="accepted", unhealthy=[k for k in HEALTH if not health[k]])
        self.server.log(**event)
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass  # replaced by our own JSON log


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def finish_request(self, request, client_address):
        # The TLS handshake runs here, in the client's own thread, with a time limit.
        request.settimeout(TIMEOUT)
        try:
            with self.tls.wrap_socket(request, server_side=True) as secure:
                super().finish_request(secure, client_address)
        except (OSError, ssl.SSLError) as e:
            self.log(device=None, ip=client_address[0], result="refused",
                     reason=getattr(e, "reason", None) or type(e).__name__)


def make_server(address, state, cert, key, ca, log=log):
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(cert, key)
    tls.load_verify_locations(ca)
    tls.verify_mode = ssl.CERT_REQUIRED     # no valid device certificate, no conversation
    server = Server(address, Handler)
    server.tls, server.state, server.log = tls, state, log
    return server


def push(opa_url, document):
    request = urllib.request.Request(f"{opa_url}/v1/data/devices", json.dumps(document).encode(),
                                     {"Content-Type": "application/json"}, method="PUT")
    urllib.request.urlopen(request, timeout=3).close()


def sync(opa_url, state):
    """Send everything every 2 s, so OPA also recovers its facts after a restart."""
    working = None
    while True:
        try:
            push(opa_url, state.document())
            ok, why = True, "OPA updated"
        except OSError as e:
            ok, why = False, f"OPA unreachable: {e}"
        if ok != working:
            log(result="ok" if ok else "error", reason=why)
            working = ok
        time.sleep(SYNC_EVERY)


def main():
    env = os.environ
    try:
        state = State(env.get("REGISTRY", "/registry/devices.json"))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        sys.exit(f"cannot read the device register, register a device first: {e}")
    server = make_server(("0.0.0.0", 8443), state, env.get("CERT", "/certs/posture.crt"),
                         env.get("KEY", "/certs/posture.key"), env.get("CA", "/certs/ca.crt"))
    threading.Thread(target=sync, args=(env.get("OPA_URL", "http://opa:8181"), state), daemon=True).start()
    log(result="ok", reason="listening on 8443")
    server.serve_forever()


if __name__ == "__main__":
    main()
