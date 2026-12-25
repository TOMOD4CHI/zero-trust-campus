"""Throwaway certificates and tokens, and Baha's envoy.yaml with only the login replaced."""
import base64, json, subprocess, sys, time
from pathlib import Path
import yaml

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / "posture/collector"))
import devices, test_collector as certs

T = Path(sys.argv[1])
for d in ("ca", "envoy", "collector", "registry"):
    (T / d).mkdir()
ca = T / "ca"
certs.make_ca(ca, "ca")
certs.make_ca(ca, "foreign")
names = ["auth", "lms", "teaching", "records", "finance", "netmgmt"]
certs.make_cert(ca, "envoy", "ca", ",".join(f"DNS:{n}.campus.internal" for n in names))
certs.make_cert(ca, "posture", "ca", "DNS:posture.campus.internal")
for pc in ("ADMIN-PC-01", "STU-PC-01", "IT-PC-01", "NEW-PC-99"):
    certs.make_cert(ca, pc, "ca", f"URI:urn:campus:device:{pc}")
certs.make_cert(ca, "FAKE", "foreign", "URI:urn:campus:device:ADMIN-PC-01")
for src, dst in {"ca.crt": "envoy/device-ca.pem", "envoy.crt": "envoy/server.pem", "envoy.key": "envoy/server.key",
                 "posture.crt": "collector/posture.crt", "posture.key": "collector/posture.key"}.items():
    (T / dst).write_bytes((ca / src).read_bytes())
(T / "collector/ca.crt").write_bytes((ca / "ca.crt").read_bytes())
for pc, owner in (("ADMIN-PC-01", "admin01"), ("STU-PC-01", "stu01"), ("IT-PC-01", "itadm01")):
    devices.register(T / "registry/devices.json", pc, owner)

# --- tokens, signed like Keycloak's
key = T / "jwt.key"
certs.openssl("genrsa", "-out", str(key), "2048")
modulus = subprocess.run(["openssl", "rsa", "-in", key, "-noout", "-modulus"], check=True, capture_output=True, text=True)
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=").decode()
jwks = {"keys": [{"kty": "RSA", "alg": "RS256", "use": "sig", "kid": "t", "e": "AQAB",
                  "n": b64(bytes.fromhex(modulus.stdout.strip().split("=")[1]))}]}


def token(user, role, acr, client, **extra):
    claims = {"iss": "https://auth.campus.internal/realms/campus", "aud": client, "exp": int(time.time()) + 600,
              "preferred_username": user, "realm_access": {"roles": [role]}, "acr": acr, **extra}
    text = ".".join(b64(json.dumps(x).encode()) for x in ({"alg": "RS256", "kid": "t"}, claims))
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key], input=text.encode(), check=True, capture_output=True)
    return f"{text}.{b64(sig.stdout)}"


tokens = {}
for client in ("campus-std", "campus-high"):
    for acr in ("silver", "gold"):
        tokens[f"stu01/{client}/{acr}"] = token("stu01", "STUDENT", acr, client, student_id="S001")
        tokens[f"admin01/{client}/{acr}"] = token("admin01", "ADMIN_STAFF", acr, client)
        tokens[f"itadm01/{client}/{acr}"] = token("itadm01", "IT_ADMIN", acr, client)
(T / "tokens.json").write_text(json.dumps(tokens))

# --- Baha's config, minus the browser login
config = yaml.safe_load((ROOT / "zt-core/envoy/envoy.yaml").read_text())
changed = 0
for chain in config["static_resources"]["listeners"][0]["filter_chains"]:
    http = chain["filters"][0]["typed_config"]
    kept = [f for f in http["http_filters"] if f["name"] != "envoy.filters.http.oauth2"]
    changed += len(http["http_filters"]) - len(kept)
    http["http_filters"] = kept
    for f in kept:
        if f["name"] == "envoy.filters.http.jwt_authn":
            provider = f["typed_config"]["providers"]["keycloak"]
            del provider["remote_jwks"]
            provider["local_jwks"] = {"inline_string": json.dumps(jwks)}
            changed += 1
assert changed == 4, "envoy.yaml changed shape: check this script"
# The test apps share Envoy's 127.0.0.1, wherever the real ones run
(T / "envoy.yaml").write_text(yaml.safe_dump(config).replace("10.1.70.10", "127.0.0.1"))
subprocess.run(["chmod", "-R", "a+rwX", T], check=True)
