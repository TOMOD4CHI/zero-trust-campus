#!/usr/bin/env python3
"""Plays scenarios 1, 2, 5, 12, 13 and 19 on the real zt-core, then measures the delays. About 3 minutes.

  sudo python3 play-site-a.py STU-PC-02.p12        on zt-core, with the .p12 file in the same folder

It logs in as stu02 through the real Keycloak and Envoy, as a browser would. It stops OPA for a few seconds:
during that time nobody can open an application. Everything is put back at the end, even after Ctrl+C.
The result is in resultats-site-a.txt, with no password, code, token or key.
"""
import base64, getpass, hashlib, hmac, html, json, os, re, shutil, struct, subprocess, sys, tempfile, time

ZT = os.environ.get("ZT_CORE", "/home/baha/campus/zt-core")
IP = os.environ.get("ENVOY_IP", "10.1.60.10")
APP = os.environ.get("APP_URL", "http://10.1.70.10:8001/")
KC, OPA, COL = "zt-core-keycloak-1", "zt-core-opa-1", "zt-core-collector-1"
USER, PC, N = "stu02", "STU-PC-02", 200
NAMES = ("auth", "lms", "teaching", "records", "finance")


def stop(text):
    sys.exit("ARRET : " + text)


if os.geteuid() != 0 or len(sys.argv) != 2:
    sys.exit(__doc__)
P12 = sys.argv[1]
os.path.isfile(P12) or stop(f"{P12} introuvable. Mettez-le dans ce dossier avec WinSCP.")
try:
    PW = re.search(r"^DEMO_PASSWORD=(.+)$", open(f"{ZT}/.env").read(), re.M)[1].strip()
except (OSError, TypeError):
    stop(f"{ZT}/.env illisible")
T = tempfile.mkdtemp()       # readable by root only
CA = f"{ZT}/secrets/envoy/device-ca.pem"
out, bad = [], 0


def say(line=""):
    print(line, flush=True)
    out.append(line)


def run(*a, inp=None, check=True, both=False):
    r = subprocess.run(a, capture_output=True, text=True, input=inp)
    if check and r.returncode:
        stop(f"{a[0]} {a[1]} : {(r.stderr or r.stdout).strip()[-200:]}")
    return r.stdout + (r.stderr if both else "")


# --- The device certificate
p12pw = getpass.getpass(f"Mot de passe du fichier {os.path.basename(P12)} (rien ne s'affiche) : ")
for what, f in (("-clcerts", "crt"), ("-nocerts", "key")):
    kind = ["-nokeys"] if f == "crt" else ["-nodes"]
    r = subprocess.run(["openssl", "pkcs12", "-in", P12, what, *kind, "-passin", "stdin", "-out", f"{T}/{f}"],
                       input=p12pw + "\n", capture_output=True, text=True)
    if r.returncode:
        shutil.rmtree(T)
        stop("mauvais mot de passe du fichier .p12")


# --- A browser with its own cookies
class Browser:
    def __init__(self, cert=True):
        self.jar = tempfile.mktemp(dir=T)
        self.args = ["--noproxy", "*", "--cacert", CA, "-b", self.jar, "-c", self.jar, "--max-time", "20"]
        for n in NAMES:
            self.args += ["--resolve", f"{n}.campus.internal:443:{IP}"]
        if cert:
            self.args += ["--cert", f"{T}/crt", "--key", f"{T}/key"]
        self.typed = []

    def get(self, url, *more, follow=True):
        o = subprocess.run(["curl", "-sS", *self.args, *(["-L", "--max-redirs", "15"] if follow else []), *more,
                            "-w", "\n%{http_code} %{url_effective}", url], capture_output=True, text=True)
        body, last = o.stdout.rsplit("\n", 1)
        code, where = last.split(" ", 1)
        if code == "000":
            stop("Envoy ne repond pas : " + o.stderr.strip()[-150:])
        return code, where, body

    def open(self, url):
        global secret
        code, where, body = self.get(url)
        for _ in range(4):
            form = re.search(r'<form[^>]*action="([^"]+)"', body)
            if "auth.campus" not in where or not form:
                break
            if 'name="password"' in body:
                if "password" in self.typed:
                    stop(f"Keycloak refuse le mot de passe de {USER}")
                self.typed.append("password")
                d = ["--data-urlencode", "username=" + USER, "--data-urlencode", "password@-"]
                data = PW
            elif 'name="totpSecret"' in body:
                raw = re.search(r'name="totpSecret" value="([^"]+)"', body)[1]
                secret = raw.encode()
                self.typed.append("code")
                d, data = ["-d", "@-"], f"totpSecret={raw}&totp={code6()}&userLabel=essai"
            elif 'name="otp"' in body:
                self.typed.append("code")
                if secret:
                    time.sleep(31 - time.time() % 30)
                    c = code6()
                else:
                    c = input(f"Code du telephone pour {USER} : ").strip()
                d, data = ["-d", "@-"], f"otp={c}"
            else:
                break
            o = subprocess.run(["curl", "-sS", *self.args, "-L", *d, "-w", "\n%{http_code} %{url_effective}",
                                html.unescape(form[1])], capture_output=True, text=True, input=data)
            body, last = o.stdout.rsplit("\n", 1)
            code, where = last.split(" ", 1)
        reason = re.search(r"Raison : ([a-z, ]+)", body)
        return code, reason[1].strip() if reason else ""


secret = None


def code6():
    m = hmac.new(secret, struct.pack(">Q", int(time.time()) // 30), hashlib.sha1).digest()
    o = m[-1] & 15
    return "%06d" % ((struct.unpack(">I", m[o:o + 4])[0] & 0x7FFFFFFF) % 10**6)


def check(number, text, got, code, reason=""):
    global bad
    ok = got == (code, reason)
    bad += not ok
    say(f"{'OK   ' if ok else 'ECHEC'} {number:>3}  {text:<48} {got[0]} {got[1]}" + ("" if ok else f"   (attendu {code} {reason})"))


def device(action):
    run("docker", "exec", COL, "python3", "devices.py", action, PC)


def wait(browser, url, code, seconds=60):
    t = time.time()
    while time.time() - t < seconds:
        if browser.get(url, "-o", "/dev/null", follow=False)[0] == code:
            return time.time() - t
        time.sleep(0.2)
    return None


def kcadm(*a):
    return run("docker", "exec", "-i", KC, "/opt/keycloak/bin/kcadm.sh", *a, "--config", "/tmp/essai.cfg")


def delays(browser, url, expected):
    """N requests, one after the other: from the request sent to the first byte of the answer, in ms."""
    with open(f"{T}/urls", "w") as f:
        f.write(f'url = "{url}"\noutput = "/dev/null"\n' * N)
    fmt = "%{http_code} %{time_starttransfer} %{time_pretransfer}\n"
    o = run("curl", "-sS", *(browser.args if browser else ["--noproxy", "*"]), "-w", fmt, "-K", f"{T}/urls")
    rows = [line.split() for line in o.splitlines()]
    good = sorted((float(b) - float(a)) * 1000 for c, b, a in rows if c == expected)
    if len(good) < N:
        say(f"      attention : {len(good)} reponses {expected} sur {N}")
    return good


def p(values, q):
    return values[min(len(values) - 1, int(len(values) * q))]


enrolled = False
try:
    say(f"Essais sur le vrai zt-core, {time.strftime('%d/%m/%Y %H:%M %Z')}, compte {USER}, certificat {PC}")
    run("docker", "exec", KC, "sh", "-c", "/opt/keycloak/bin/kcadm.sh config credentials --server http://localhost:8080 "
        '--realm master --user "$KC_BOOTSTRAP_ADMIN_USERNAME" --password "$KC_BOOTSTRAP_ADMIN_PASSWORD" --config /tmp/essai.cfg')
    uid = kcadm("get", "users", "-r", "campus", "-q", f"username={USER}", "-q", "exact=true", "--fields", "id",
                "--format", "csv", "--noquotes").split()[0]
    had_code = "otp" in kcadm("get", f"users/{uid}/credentials", "-r", "campus", "--fields", "type")
    lms = "https://lms.campus.internal/"
    say()
    b = Browser()
    check(1, "Etudiant, PC connu : LMS", b.open(lms), "200")
    check("", "Le meme : espace des enseignants", b.open("https://teaching.campus.internal/"), "403", "role")
    enrolled = not had_code
    check(2, "Le meme, avec son code : finance", b.open("https://finance.campus.internal/"), "403", "role")
    check("", "Son propre dossier, S002", b.open("https://records.campus.internal/students/S002"), "200")
    check(19, "Le dossier d'un autre, S001", b.open("https://records.campus.internal/students/S001"), "403", "ownership")
    check(5, "Meme compte, sans certificat : LMS", Browser(cert=False).open(lms), "403", "device")

    say()
    device("revoke")
    d = wait(b, lms, "403")
    check(12, "PC revoque pendant la session : LMS", b.open(lms), "403", "revoked")
    say(f"           refus {d:.1f} s apres la revocation" if d is not None else "           pas de refus en 60 s")
    device("restore")
    d = wait(b, lms, "200")
    say(f"           PC remis : acces revenu apres {d:.1f} s" if d is not None else "ECHEC      l'acces n'est pas revenu")

    run("docker", "stop", "-t", "2", OPA)
    check(13, "OPA arrete, session valide : LMS", b.open(lms), "403")
    run("docker", "start", OPA)
    d = wait(b, lms, "200", 90)
    bad += d is None
    say(f"           OPA relance : acces revenu apres {d:.1f} s" if d is not None else "ECHEC      l'acces n'est pas revenu")

    say()
    say(f"Delais sur zt-core, {N} requetes chacun, connexion deja ouverte (ms)      p50      p95")
    b.open(lms)
    since = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    for text, br, url, code in (("Application sans Envoy", None, APP, "200"),
                                ("Application par Envoy, avec jeton et OPA", b, lms, "200"),
                                ("Requete refusee par OPA", b, "https://teaching.campus.internal/", "403")):
        v = delays(br, url, code)
        if v:
            say(f"  {text:<66} {p(v, .5):7.2f}  {p(v, .95):7.2f}")
    time.sleep(1)
    ms = []
    for line in run("docker", "logs", "--since", since, OPA, both=True).splitlines():
        try:
            ms.append(json.loads(line)["metrics"]["timer_rego_query_eval_ns"] / 1e6)
        except (ValueError, KeyError, TypeError):
            pass
    if ms:
        ms.sort()
        say(f"  {f'Decision d OPA seule ({len(ms)} decisions)':<66} {p(ms, .5):7.2f}  {p(ms, .95):7.2f}")
    say()
    say("TOUT EST BON" if not bad else f"{bad} probleme(s) : envoyez ce resultat")
finally:
    subprocess.run(["docker", "start", OPA], capture_output=True)
    subprocess.run(["docker", "exec", COL, "python3", "devices.py", "restore", PC], capture_output=True)
    if enrolled:      # forget the one-time code created by this test
        try:
            for c in json.loads(kcadm("get", f"users/{uid}/credentials", "-r", "campus", "--fields", "id,type")):
                if c["type"] == "otp":
                    kcadm("delete", f"users/{uid}/credentials/{c['id']}", "-r", "campus")
        except (SystemExit, ValueError):
            print(f"A verifier : le code de {USER} cree par ce test existe encore dans Keycloak.")
    subprocess.run(["docker", "exec", KC, "rm", "-f", "/tmp/essai.cfg"], capture_output=True)
    shutil.rmtree(T, ignore_errors=True)
    with open("resultats-site-a.txt", "w") as f:
        f.write("\n".join(out) + "\n")
    os.chmod("resultats-site-a.txt", 0o644)
