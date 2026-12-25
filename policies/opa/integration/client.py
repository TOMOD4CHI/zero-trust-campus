"""The user's PC. Runs inside the test network and checks each scenario from the outside."""
import http.client, json, ssl, sys, time
from datetime import datetime
from zoneinfo import ZoneInfo

tokens = json.load(open("/t/tokens.json"))
ENVOY = {"students": "10.3.20.10", "admin": "10.3.40.11", "itadmin": "10.2.15.10"}
failed = 0


def call(ip, port, name, pc, method, path, body=None, headers={}):
    ctx = ssl.create_default_context(cafile="/t/ca/ca.crt")
    if pc:
        ctx.load_cert_chain(f"/t/ca/{pc}.crt", f"/t/ca/{pc}.key")
    c = http.client.HTTPSConnection(name, port, context=ctx, timeout=8)
    real = c._create_connection
    c._create_connection = lambda addr, *a, **k: real((ip, port), *a, **k)   # no DNS here
    try:
        try:
            c.request(method, path, body, headers)
        except BrokenPipeError:   # Envoy hung up while we were sending: its reason is still waiting to be read
            pass
        r = c.getresponse()
        text = r.read().decode(errors="replace")
        reason = text.split("Raison : ")[1].split("<")[0] if "Raison : " in text else ""
        return f"{r.status} {reason}".strip()
    except ssl.SSLCertVerificationError as e:
        return f"client does not trust the server: {e.verify_message}"
    except (ssl.SSLError, ConnectionError, http.client.HTTPException) as e:
        return "server refused the certificate" if "unknown ca" in str(e).lower() else f"{type(e).__name__}: {e}"
    finally:
        c.close()


def visit(user, acr, pc, zone, app, path="/", method="GET", forged=False):
    client = "campus-std" if app in ("lms", "teaching") else "campus-high"
    t = tokens[f"{user}/{client}/{acr}"]
    if forged:
        t = t[:-8] + ("A" * 8)
    return call(ENVOY[zone], 443, f"{app}.campus.internal", pc, method, path, None, {"Authorization": f"Bearer {t}"})


def report(pc, firewall=True):
    body = {"firewall_enabled": firewall, "disk_encrypted": True, "security_agent_running": True, "updates_ok": True}
    return call("10.3.40.20", 8443, "posture.campus.internal", pc, "POST", "/report", json.dumps(body))


def check(name, got, want):
    global failed
    failed += got != want
    print(("PASS  " if got == want else "FAIL  ") + f"{name}: {got}" + ("" if got == want else f"   expected {want}"), flush=True)


def normal():
    check("     device that never reported opens records", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records"), "403 posture, stale")
    for pc in ("ADMIN-PC-01", "STU-PC-01", "IT-PC-01"):
        report(pc)
    time.sleep(3)
    check("s01  student opens LMS", visit("stu01", "silver", "STU-PC-01", "students", "lms"), "200")
    check("s02  student opens finance", visit("stu01", "gold", "STU-PC-01", "students", "finance"), "403 role")
    check("s03  staff, password only, opens records", visit("admin01", "silver", "ADMIN-PC-01", "admin", "records"), "403 level")
    check("s04  staff, everything right, opens records", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records"), "200")
    check("s05  no device certificate", visit("admin01", "gold", None, "admin", "records"), "403 device")
    check("s05  unregistered device", visit("admin01", "gold", "NEW-PC-99", "admin", "records"), "403 device")
    check("     certificate from a foreign CA", visit("admin01", "gold", "FAKE", "admin", "records"), "server refused the certificate")
    check("     forged token", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records", forged=True), "401")
    check("s14  staff on the student's PC", visit("admin01", "gold", "STU-PC-01", "admin", "records"), "403 owner")
    open_now = "07:00" <= datetime.now(ZoneInfo("Africa/Tunis")).strftime("%H:%M") < "20:00"
    check(f"s15  finance now, {'inside' if open_now else 'outside'} office hours", visit("admin01", "gold", "ADMIN-PC-01", "admin", "finance"), "200" if open_now else "403 hours")
    check("s15  finance from the students' VLAN", visit("admin01", "gold", "ADMIN-PC-01", "students", "finance"), "403 zone" if open_now else "403 hours, zone")
    check("     IT admin opens netmgmt from VLAN 15", visit("itadm01", "gold", "IT-PC-01", "itadmin", "netmgmt"), "200")
    check("     IT admin opens netmgmt from VLAN 40", visit("itadm01", "gold", "IT-PC-01", "admin", "netmgmt"), "403 zone")
    check("s19  student reads own record", visit("stu01", "gold", "STU-PC-01", "students", "records", "/students/S001"), "200")
    check("s19  student reads another record", visit("stu01", "gold", "STU-PC-01", "students", "records", "/students/S002"), "403 ownership")
    check("s19  the same, hidden with ..", visit("stu01", "gold", "STU-PC-01", "students", "records", "/students/S001/../S002"), "403 ownership")
    report("ADMIN-PC-01", firewall=False); time.sleep(3)
    check("s08  firewall turned off, next click", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records"), "403 posture")
    report("ADMIN-PC-01"); time.sleep(3)
    check("     firewall back on", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records"), "200")


def revoked():
    check("s12  revoked device", visit("admin01", "gold", "ADMIN-PC-01", "admin", "records"), "403 revoked")


def opa_down():
    check("s13  OPA stopped", visit("stu01", "silver", "STU-PC-01", "students", "lms"), "403")


globals()[sys.argv[1]]()
sys.exit(failed > 0)
